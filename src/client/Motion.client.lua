-- Клиент движения: читает ввод, гоняет то же самое предсказание, что сервер,
-- и приводит видимое тело к предсказанию. Сервер присылает снапшоты — по ним клиент
-- проверяет, не разъехался ли он, и жёстко встаёт на истину, если разъехался сильно.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Debris = game:GetService("Debris")
local SoundService = game:GetService("SoundService")
local ContextActionService = game:GetService("ContextActionService")

local Core = ReplicatedStorage:WaitForChild("Lockstep")
local Config = require(Core.Config)
local Commands = require(Core.Commands)
local Sim = require(Core.Sim)
local Bodies = require(Core.Bodies)
local Interp = require(Core.Interp)
local Weapon = require(Core.Weapon)
local Spread = require(Core.Spread)
local Recoil = require(Core.Recoil)
local View = require(Core.View)
local Viewmodel = require(Core.Viewmodel)
local Audio = require(Core.Audio)

local Net = ReplicatedStorage:WaitForChild("Net")
local Motion = Net:WaitForChild("Motion")
local Snapshot = Net:WaitForChild("Snapshot")
local ShotResult = Net:WaitForChild("shot_result")
local ShotFired = Net:WaitForChild("shot_fired")

local player = Players.LocalPlayer

local character, root
local bodyOffset = 3
local pred = { pos = Vector3.new(0, 5, 0), vel = Vector3.zero, yaw = 0, grounded = false }
print(string.format("[ls][spawn] pred=%.1f/%.1f/%.1f", pred.pos.X, pred.pos.Y, pred.pos.Z))
local tick = 0
local serverTickRef = 0
local simTickRef = 0
local pending = {}
local history = {}
local lastSnapshotError = 0
local ducking = false
local reloadPending = false
local firePending = false
local pendingShotSeed = nil
local clientWeapon = Weapon.new(Config.Weapon)
local clientRecoilState = Recoil.newState()
local predictedRecoilShots = {}
local bodyVisibilityAccumulator = 0
local spreadDebugAccumulator = 0
local latestSpreadInfo = Spread.calculate(0, {}, Config.Weapon.Spread, 0)
local latestSpreadSeed = 0
local latestSpreadViewTick = 0
local latestSpreadCommandTick = 0
local corr, lastRej, resync = 0, "-", 0
local worldSnapshots = Interp.new(8)
local latestWorldTick = 0
local bodyFolder = Instance.new("Folder")
bodyFolder.Name = "Bodies"
bodyFolder.Parent = workspace
local bodyModels = {}
local viewYaw, viewPitch = 0, 0
local settingsFolder = ReplicatedStorage:FindFirstChild("Settings")
local camera = workspace.CurrentCamera

local function viewSetting(name)
    settingsFolder = settingsFolder or ReplicatedStorage:FindFirstChild("Settings")
    if settingsFolder then
        local value = settingsFolder:GetAttribute(name)
        if value ~= nil then
            return value
        end
    end
    return Config.View[name]
end

local function settingValue(name, defaultValue)
    settingsFolder = settingsFolder or ReplicatedStorage:FindFirstChild("Settings")
    if settingsFolder then
        local value = settingsFolder:GetAttribute(name)
        if value ~= nil then
            return value
        end
    end
    return defaultValue
end

local function releaseAudioSlot(slot, generation)
    if not slot or not slot.busy or (generation and generation ~= slot.generation) then
        return
    end
    slot.sound:Stop()
    slot.sound.Parent = SoundService
    slot.carrier.Parent = nil
    Audio.release(slot)
end

local function createAudioSlot(name, definition)
    local carrier = Instance.new("Part")
    carrier.Name = "LockstepAudio_" .. name
    carrier.Size = Vector3.new(Config.Audio.CarrierSize[1], Config.Audio.CarrierSize[2], Config.Audio.CarrierSize[3])
    carrier.Anchored = true
    carrier.CanCollide = false
    carrier.CanQuery = false
    carrier.CanTouch = false
    carrier.Transparency = 1
    carrier.Parent = nil

    local sound = Instance.new("Sound")
    sound.Name = name
    sound.SoundId = definition.id
    sound.RollOffMode = Enum.RollOffMode[Config.Audio.RollOffMode]
    sound.RollOffMaxDistance = Config.Audio.MaxDistance
    sound.Parent = SoundService
    local slot = { sound = sound, carrier = carrier, generation = 0 }
    sound.Ended:Connect(function()
        releaseAudioSlot(slot)
    end)
    return slot
end

local audioPool = Audio.newPool(Config.Audio, Config.Audio.PoolSize, createAudioSlot)

local function playSound(name, position)
    local slot = Audio.acquire(audioPool, name)
    if not slot then
        return false
    end
    slot.generation = slot.generation + 1
    local generation = slot.generation
    slot.sound.SoundId = slot.definition.id
    slot.sound.Volume = Audio.volume(
        slot.definition,
        Config.Audio.MasterVolume,
        settingValue(Config.Audio.SettingsAttribute, Config.Audio.AudioVolume)
    )
    slot.sound.PlaybackSpeed = Audio.pitch(slot.definition)
    if position then
        slot.carrier.CFrame = CFrame.new(position)
        slot.carrier.Parent = workspace
        slot.sound.Parent = slot.carrier
    else
        slot.carrier.Parent = nil
        slot.sound.Parent = SoundService
    end
    slot.sound:Play()
    task.delay(Config.Audio.MaxLifetime, function()
        releaseAudioSlot(slot, generation)
    end)
    return true
end

local function nextRandomSeed()
    return math.random(0, 65535) * 65536 + math.random(0, 65535)
end

local function trace(origin, dir)
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = { character }
    local result = workspace:Raycast(origin, dir, params)
    if not result then
        return nil
    end
    return { position = result.Position, normal = result.Normal, distance = result.Distance }
end

local function rememberPrediction(commandTick)
    history[commandTick % Config.Net.History] = { pos = pred.pos, vel = pred.vel, tick = commandTick }
end

local function onCharacter(newCharacter)
    character = newCharacter
    root = newCharacter:WaitForChild("HumanoidRootPart", 5)
    local humanoid = newCharacter:FindFirstChildOfClass("Humanoid")
    if root then
        bodyOffset = 3
        if humanoid and root.Size and root.Size.Y > 0 then
            bodyOffset = root.Size.Y / 2 + humanoid.HipHeight
        end
        pred.pos = root.Position - Vector3.new(0, bodyOffset, 0)
    end
    history = {}
    predictedRecoilShots = {}
    Recoil.reset(clientRecoilState)
end

local function hideOwnFirstPersonCharacter()
    if not character then
        return
    end
    for _, descendant in ipairs(character:GetDescendants()) do
        if descendant:IsA("BasePart") or descendant:IsA("Decal") or descendant:IsA("Texture") then
            descendant.LocalTransparencyModifier = 1
        end
    end
end

local function makeBodyPart(model, name, size, color, transparency)
    local part = Instance.new("Part")
    part.Name = name
    part.Size = size
    part.Color = color
    part.Anchored = true
    part.CanCollide = false
    part.CanQuery = false
    part.CanTouch = false
    part.Transparency = transparency or 0
    part.Parent = model
    return part
end

local function hideParkedRig(rig)
    local function hideParts()
        if not Bodies.isParked(rig) then
            return
        end
        for _, descendant in ipairs(rig:GetDescendants()) do
            if descendant:IsA("BasePart") then
                descendant.LocalTransparencyModifier = 1
            end
        end
    end
    hideParts()
    rig:GetAttributeChangedSignal("Parked"):Connect(hideParts)
    rig.DescendantAdded:Connect(function(descendant)
        if descendant:IsA("BasePart") and Bodies.isParked(rig) then
            descendant.LocalTransparencyModifier = 1
        end
    end)
end

local function ensureBody(rig)
    local model = bodyModels[rig]
    if model and model.Parent then
        return model
    end
    model = Instance.new("Model")
    model.Name = "Body_" .. rig.Name
    local rootPart = makeBodyPart(model, "HumanoidRootPart", Vector3.new(1, 1, 1), Color3.new(1, 1, 1), 1)
    model.PrimaryPart = rootPart
    local torso = makeBodyPart(model, "Torso", Vector3.new(2, 2, 1), Color3.fromRGB(65, 105, 225))
    local head = makeBodyPart(model, "Head", Vector3.new(1, 1, 1), Color3.fromRGB(235, 190, 150))
    local leftLeg = makeBodyPart(model, "LeftLeg", Vector3.new(1, 2, 1), Color3.fromRGB(45, 45, 55))
    local rightLeg = makeBodyPart(model, "RightLeg", Vector3.new(1, 2, 1), Color3.fromRGB(45, 45, 55))
    model.Parent = bodyFolder
    bodyModels[rig] = model
    model:SetAttribute("TorsoPart", torso.Name)
    model:SetAttribute("HeadPart", head.Name)
    model:SetAttribute("LeftLegPart", leftLeg.Name)
    model:SetAttribute("RightLegPart", rightLeg.Name)
    return model
end

Bodies.setRenderer(function(char)
    return bodyModels[char]
end)

local function onLocalCharacter(newCharacter)
    onCharacter(newCharacter)
    hideParkedRig(newCharacter)
end

local function watchPlayer(otherPlayer)
    local function watchCharacter(char)
        hideParkedRig(char)
    end
    otherPlayer.CharacterAdded:Connect(watchCharacter)
    otherPlayer.CharacterRemoving:Connect(function(char)
        local model = bodyModels[char]
        if model then
            model:Destroy()
            bodyModels[char] = nil
        end
    end)
    if otherPlayer.Character then
        watchCharacter(otherPlayer.Character)
    end
end

for _, otherPlayer in ipairs(Players:GetPlayers()) do
    if otherPlayer ~= player then
        watchPlayer(otherPlayer)
    end
end
Players.PlayerAdded:Connect(function(otherPlayer)
    if otherPlayer ~= player then
        watchPlayer(otherPlayer)
    end
end)

player.CharacterAdded:Connect(onLocalCharacter)
if player.Character then
    onLocalCharacter(player.Character)
end

local cameraGui = Instance.new("ScreenGui")
cameraGui.Name = "LockstepHUD"
cameraGui.IgnoreGuiInset = true
cameraGui.ResetOnSpawn = false
cameraGui.Parent = player:WaitForChild("PlayerGui")
local crosshair = {}
for _, name in ipairs({ "Up", "Down", "Left", "Right", "Dot" }) do
    local frame = Instance.new("Frame")
    frame.Name = name
    frame.BorderSizePixel = 0
    frame.AnchorPoint = Vector2.new(0.5, 0.5)
    frame.Parent = cameraGui
    crosshair[name] = frame
end
local hitMarkerFrames = {}
for index = 1, 4 do
    local frame = Instance.new("Frame")
    frame.Name = "HitMarker" .. index
    frame.AnchorPoint = Vector2.new(0.5, 0.5)
    frame.Position = UDim2.fromScale(0.5, 0.5)
    frame.Size = UDim2.fromOffset(9, 2)
    frame.Rotation = index % 2 == 0 and -45 or 45
    frame.BorderSizePixel = 0
    frame.BackgroundColor3 = Color3.new(1, 1, 1)
    frame.Visible = false
    frame.Parent = cameraGui
    hitMarkerFrames[#hitMarkerFrames + 1] = frame
end
local hitMarkerGeneration = 0

local function makeHudLabel(name, size, position, anchor)
    local label = Instance.new("TextLabel")
    label.Name = name
    label.Size = size
    label.Position = position
    label.AnchorPoint = anchor
    label.BackgroundTransparency = 1
    label.TextColor3 = Color3.new(1, 1, 1)
    label.TextStrokeTransparency = 0.35
    label.Font = Enum.Font.GothamBold
    label.TextSize = 20
    label.Text = ""
    label.Visible = false
    label.Parent = cameraGui
    return label
end
local hudHealth = makeHudLabel("Health", UDim2.fromOffset(180, 32), UDim2.new(0, 24, 1, -24), Vector2.new(0, 1))
local hudAmmo = makeHudLabel("Ammo", UDim2.fromOffset(180, 32), UDim2.new(1, -24, 1, -24), Vector2.new(1, 1))
local hudScore = makeHudLabel("Score", UDim2.fromOffset(240, 32), UDim2.fromScale(0.5, 0), Vector2.new(0.5, 0))
local hudDeath = makeHudLabel("Death", UDim2.fromScale(0.5, 0.1), UDim2.fromScale(0.5, 0.45), Vector2.new(0.5, 0.5))
hudDeath.Text = ""
hudDeath.Visible = false
local hudDebug = makeHudLabel("CombatDebug", UDim2.fromOffset(360, 36), UDim2.fromOffset(18, 42), Vector2.new(0, 0))
hudDebug.TextSize = 14
local debugOverlayEnabled = false
local lastShotDebugText = ""
local spreadDebugEnabled = viewSetting("DebugSpread") ~= false
local hudSpreadDebug =
    makeHudLabel("SpreadDebug", UDim2.fromOffset(440, 66), UDim2.new(1, -18, 0, 42), Vector2.new(1, 0))
hudSpreadDebug.TextSize = 14
hudSpreadDebug.TextXAlignment = Enum.TextXAlignment.Right
hudSpreadDebug.TextYAlignment = Enum.TextYAlignment.Top
hudSpreadDebug.Text = "spread 0.00°  recoil 0.00° / 0.00°\nspeed 0.0  state stand\nseed 0  view 0  cmd 0"
hudSpreadDebug.Visible = spreadDebugEnabled
local reloadBar = Instance.new("Frame")
reloadBar.Name = "ReloadBar"
reloadBar.Size = UDim2.fromOffset(180, 8)
reloadBar.Position = UDim2.new(1, -24, 1, -66)
reloadBar.AnchorPoint = Vector2.new(1, 1)
reloadBar.BackgroundColor3 = Color3.fromRGB(55, 55, 55)
reloadBar.BorderSizePixel = 0
reloadBar.Visible = false
reloadBar.Parent = cameraGui
local reloadFill = Instance.new("Frame")
reloadFill.Name = "Fill"
reloadFill.Size = UDim2.fromScale(0, 1)
reloadFill.BackgroundColor3 = Color3.fromRGB(255, 205, 90)
reloadFill.BorderSizePixel = 0
reloadFill.Parent = reloadBar

local function updateHud(snapshot)
    if snapshot.ammo ~= nil then
        clientWeapon.magazine = snapshot.ammo
    end
    if snapshot.reserve ~= nil then
        clientWeapon.reserve = snapshot.reserve
    end
    clientWeapon.reloadStartTick = snapshot.reloadStartTick
    clientWeapon.reloadCompleteTick = snapshot.reloadCompleteTick
    clientWeapon.nextFireTick = snapshot.nextFireTick or clientWeapon.nextFireTick
    clientWeapon.lastShotTick = snapshot.lastShotTick
    if snapshot.health ~= nil then
        hudHealth.Text = string.format("HP: %d", snapshot.health)
        hudHealth.Visible = true
    end
    if snapshot.ammo ~= nil and snapshot.reserve ~= nil then
        hudAmmo.Text = string.format("%d / %d", snapshot.ammo, snapshot.reserve)
        hudAmmo.Visible = true
    end
    if snapshot.kills ~= nil and snapshot.deaths ~= nil then
        hudScore.Text = string.format("K %d  /  D %d", snapshot.kills, snapshot.deaths)
        hudScore.Visible = true
    end
    local serverTick = snapshot.serverTick or 0
    local reloadStart = snapshot.reloadStartTick
    local reloadComplete = snapshot.reloadCompleteTick
    if reloadStart and reloadComplete and reloadComplete > reloadStart and serverTick < reloadComplete then
        reloadBar.Visible = true
        reloadFill.Size =
            UDim2.fromScale(math.clamp((serverTick - reloadStart) / (reloadComplete - reloadStart), 0, 1), 1)
    else
        reloadBar.Visible = false
    end
    if snapshot.alive == false then
        local seconds = math.max(0, math.ceil(((snapshot.respawnAtTick or serverTick) - serverTick) / Config.Net.Tick))
        hudDeath.Text = string.format("ВЫ УБИТЫ · %d", seconds)
        hudDeath.Visible = true
    else
        hudDeath.Visible = false
    end
end

local viewModel = Instance.new("Model")
viewModel.Name = "LockstepViewmodel"
local viewParts = {}
local skinTone = Color3.fromRGB(194, 151, 119)
local darkMetal = Color3.fromRGB(32, 35, 39)
local steel = Color3.fromRGB(103, 108, 113)
local function makeViewPart(name, size, color, material, shape)
    local part = Instance.new("Part")
    part.Name = name
    part.Size = size
    part.Color = color
    part.Material = material
    part.Anchored = true
    part.CanCollide = false
    part.CanQuery = false
    part.CanTouch = false
    part.CastShadow = false
    if shape == "Cylinder" then
        part.Shape = Enum.PartType.Cylinder
    end
    part.Parent = viewModel
    viewParts[name] = part
end
makeViewPart("Frame", Vector3.new(1.0, 0.9, 2.6), darkMetal, Enum.Material.Metal)
makeViewPart("Slide", Vector3.new(0.9, 0.62, 2.2), steel, Enum.Material.Metal)
makeViewPart("Barrel", Vector3.new(0.34, 0.34, 1.2), darkMetal, Enum.Material.Metal, "Cylinder")
makeViewPart("Muzzle", Vector3.new(0.42, 0.12, 0.42), steel, Enum.Material.Metal, "Cylinder")
makeViewPart("Grip", Vector3.new(0.72, 1.35, 0.95), Color3.fromRGB(25, 27, 30), Enum.Material.Plastic)
makeViewPart("GuardFront", Vector3.new(0.07, 0.32, 0.1), steel, Enum.Material.Metal)
makeViewPart("GuardBottom", Vector3.new(0.07, 0.08, 0.52), steel, Enum.Material.Metal)
makeViewPart("Magazine", Vector3.new(0.62, 1.1, 0.5), darkMetal, Enum.Material.Metal)
makeViewPart("ReloadMagazine", Vector3.new(0.62, 1.1, 0.5), steel, Enum.Material.Metal)
makeViewPart("RearSight", Vector3.new(0.3, 0.16, 0.12), darkMetal, Enum.Material.Metal)
makeViewPart("FrontSight", Vector3.new(0.12, 0.18, 0.12), Color3.fromRGB(190, 104, 45), Enum.Material.Metal)
makeViewPart("SlideCatch", Vector3.new(0.14, 0.1, 0.28), steel, Enum.Material.Metal)
makeViewPart("Trigger", Vector3.new(0.08, 0.24, 0.12), steel, Enum.Material.Metal)
makeViewPart("RightHand", Vector3.new(0.55, 0.55, 0.95), skinTone, Enum.Material.Plastic)
makeViewPart("LeftHand", Vector3.new(0.55, 0.55, 0.95), skinTone, Enum.Material.Plastic)
local viewmodelShotTick
local viewmodelShakeTick
local footstepState = {}
local viewmodelBaseSizes = {}
for name, part in pairs(viewParts) do
    viewmodelBaseSizes[name] = part.Size
end
local appliedViewmodelScale = 1

local function drawViewmodel(scale, bob, swayDegrees, recoilBack, recoilDegrees, animation)
    if scale ~= appliedViewmodelScale then
        for name, part in pairs(viewParts) do
            part.Size = viewmodelBaseSizes[name] * scale
        end
        appliedViewmodelScale = scale
    end
    local vm = camera.CFrame
        * CFrame.new(
            Config.View.ViewmodelOffset[1] * scale,
            Config.View.ViewmodelOffset[2] * scale,
            Config.View.ViewmodelOffset[3] * scale
        )
        * CFrame.Angles(math.rad(swayDegrees + recoilDegrees), 0, 0)
        * CFrame.new(0, bob * scale, recoilBack * scale)
    local function place(name, x, y, z, rx, ry, rz)
        viewParts[name].CFrame = vm
            * CFrame.new(x * scale, y * scale, z * scale)
            * CFrame.Angles(math.rad(rx or 0), math.rad(ry or 0), math.rad(rz or 0))
    end
    place("Frame", 0, 0, -0.3)
    place("Slide", 0, 0.43, -0.05 + animation.slideZ)
    place("Barrel", 0, 0.06, -0.72, 0, 90, 0)
    place("Muzzle", 0, 0.06, -1.36, 0, 90, 0)
    place("Grip", 0, -0.78, 0.43, 12, 0, 0)
    place("GuardFront", 0.34, -0.34, -0.13)
    place("GuardBottom", 0.34, -0.5, -0.13)
    place("Magazine", 0, -0.72 + animation.magazineY, 0.4)
    place("ReloadMagazine", 0, -0.72 + animation.replacementY, 0.4)
    viewParts.Magazine.Transparency = animation.magazineVisible and 0 or 1
    viewParts.ReloadMagazine.Transparency = animation.replacementVisible and 0 or 1
    place("RearSight", 0, 0.77, 0.82)
    place("FrontSight", 0, 0.77, -0.96)
    place("SlideCatch", 0.52, 0.12, 0.23)
    place("Trigger", 0.05, -0.34, -0.12)
    place("RightHand", 0.16, -1.18, 0.55, -12, -8, 8)
    place("LeftHand", -0.38, -0.34, -0.18, 8, 4, -12)
end

local effectLimits = { flash = 2, tracer = 2, spark = 16 }
local effectPools = { flash = {}, tracer = {}, spark = {} }
local effectCreated = { flash = 0, tracer = 0, spark = 0 }
local activeEffects = 0
local function createEffectRecord(kind)
    local part = Instance.new("Part")
    part.Name = "ShotEffect_" .. kind
    part.Anchored = true
    part.CanCollide = false
    part.CanQuery = false
    part.CanTouch = false
    part.Material = Enum.Material.Neon
    part.CastShadow = false
    if kind == "flash" then
        local light = Instance.new("PointLight")
        light.Color = Color3.fromRGB(255, 210, 120)
        light.Brightness = 3
        light.Range = 8
        light.Parent = part
    end
    effectCreated[kind] = effectCreated[kind] + 1
    return { kind = kind, part = part, active = false }
end
local function acquireEffect(kind)
    local pool = effectPools[kind]
    local record = table.remove(pool)
    if not record and effectCreated[kind] < effectLimits[kind] then
        record = createEffectRecord(kind)
    end
    if not record then
        return nil
    end
    record.active = true
    record.part.Parent = workspace
    activeEffects = activeEffects + 1
    return record
end
local function releaseEffect(record)
    if not record or not record.active then
        return
    end
    record.active = false
    local light = record.part:FindFirstChildOfClass("PointLight")
    if light then
        light.Enabled = false
    end
    record.part.Parent = nil
    activeEffects = math.max(0, activeEffects - 1)
    table.insert(effectPools[record.kind], record)
end
local function scheduleEffectRelease(record, lifetime)
    task.delay(lifetime, function()
        releaseEffect(record)
    end)
end

UserInputService.MouseIconEnabled = false
UserInputService.MouseBehavior = Enum.MouseBehavior.LockCenter
UserInputService.InputChanged:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseMovement then
        local sensitivity = viewSetting("Sens") or 1
        local yawDelta = math.deg(input.Delta.X * sensitivity * 0.002)
        local pitchDelta = math.deg(input.Delta.Y * sensitivity * 0.002)
        viewYaw = (viewYaw - yawDelta + 180) % 360 - 180
        viewPitch = View.clampPitch(viewPitch - pitchDelta, Config.View)
    end
end)
UserInputService.WindowFocusReleased:Connect(function()
    UserInputService.MouseBehavior = Enum.MouseBehavior.Default
    UserInputService.MouseIconEnabled = false
end)
UserInputService.WindowFocused:Connect(function()
    UserInputService.MouseIconEnabled = false
    UserInputService.MouseBehavior = Enum.MouseBehavior.LockCenter
end)

local function createShotEffects(spreadOffset, yawDegrees, pitchDegrees)
    camera = workspace.CurrentCamera
    if not camera then
        return
    end
    local origin = camera.CFrame.Position + camera.CFrame.LookVector * 0.8
    local look = View.direction(yawDegrees + spreadOffset.yaw, pitchDegrees + spreadOffset.pitch)
    local direction = Vector3.new(look.x, look.y, look.z) * Config.Combat.Range
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    local exclusions = { bodyFolder, viewModel }
    if character then
        exclusions[#exclusions + 1] = character
    end
    for _, otherPlayer in ipairs(Players:GetPlayers()) do
        if otherPlayer.Character then
            exclusions[#exclusions + 1] = otherPlayer.Character
        end
    end
    params.FilterDescendantsInstances = exclusions
    local rayResult = workspace:Raycast(origin, direction, params)
    local hitPosition = rayResult and rayResult.Position or origin + direction
    local muzzle = viewParts.Muzzle and viewParts.Muzzle.CFrame
        or camera.CFrame
            * CFrame.new(Config.View.ViewmodelOffset[1], Config.View.ViewmodelOffset[2], Config.View.ViewmodelOffset[3])

    local flash = acquireEffect("flash")
    if flash then
        flash.part.Size = Vector3.new(0.22, 0.22, 0.22)
        flash.part.Color = Color3.fromRGB(255, 190, 85)
        flash.part.CFrame = muzzle
        local light = flash.part:FindFirstChildOfClass("PointLight")
        if light then
            light.Enabled = true
        end
        scheduleEffectRelease(flash, 0.06)
    end

    local tracer = acquireEffect("tracer")
    if tracer then
        local length = (hitPosition - origin).Magnitude
        tracer.part.Size = Vector3.new(0.035, 0.035, math.max(length, 0.05))
        tracer.part.Color = Color3.fromRGB(255, 235, 145)
        tracer.part.CFrame = CFrame.lookAt((origin + hitPosition) * 0.5, hitPosition)
        scheduleEffectRelease(tracer, 0.04)
    end

    if rayResult then
        local sparkCount = math.random(3, 5)
        for _ = 1, sparkCount do
            local spark = acquireEffect("spark")
            if spark then
                spark.part.Size = Vector3.new(0.07, 0.07, 0.07)
                spark.part.Color = Color3.fromRGB(255, 205, 100)
                local offset =
                    Vector3.new(math.random(-10, 10) / 100, math.random(-10, 10) / 100, math.random(-10, 10) / 100)
                spark.part.CFrame = CFrame.new(hitPosition + offset)
                local lifetimeMarker = Instance.new("Attachment")
                lifetimeMarker.Name = "SparkLifetime"
                lifetimeMarker.Parent = spark.part
                Debris:AddItem(lifetimeMarker, 0.3)
                scheduleEffectRelease(spark, 0.3)
            end
        end
    end
    if Config.Net.Debug then
        print(string.format("[ls][client][effects] active=%d", activeEffects))
    end
end

local function ejectCasing()
    camera = workspace.CurrentCamera
    if not camera then
        return
    end
    local casing = Instance.new("Part")
    casing.Name = "SpentCasing"
    casing.Shape = Enum.PartType.Cylinder
    casing.Size = Vector3.new(Config.View.CasingSize[1], Config.View.CasingSize[2], Config.View.CasingSize[3])
    casing.Material = Enum.Material.Metal
    casing.Color = Color3.fromRGB(184, 145, 75)
    casing.Anchored = false
    casing.CanCollide = false
    casing.CanQuery = false
    casing.CanTouch = false
    casing.CFrame = (viewParts.Muzzle and viewParts.Muzzle.CFrame or camera.CFrame)
        * CFrame.new(0.35, -0.08, 0)
        * CFrame.Angles(0, 0, math.rad(90))
    casing.AssemblyLinearVelocity = camera.CFrame.RightVector * Config.View.CasingEjectSpeed
        + Vector3.new(0, Config.View.CasingUpSpeed, 0)
    casing.Parent = workspace
    Debris:AddItem(casing, Config.View.CasingLifetime)
end

UserInputService.InputBegan:Connect(function(input, processed)
    if input.KeyCode == Enum.KeyCode.F3 and not processed then
        debugOverlayEnabled = not debugOverlayEnabled
        hudDebug.Visible = debugOverlayEnabled and lastShotDebugText ~= ""
        if lastShotDebugText ~= "" then
            hudDebug.Text = lastShotDebugText
        end
    end
    if input.KeyCode == Enum.KeyCode.F4 and not processed then
        spreadDebugEnabled = not spreadDebugEnabled
        hudSpreadDebug.Visible = spreadDebugEnabled
    end
    if input.KeyCode == Enum.KeyCode.R and not processed then
        reloadPending = true
    end
    if input.UserInputType == Enum.UserInputType.MouseButton1 and not processed then
        pendingShotSeed = nextRandomSeed()
        firePending = true
    end
end)

ShotResult.OnClientEvent:Connect(function(result)
    local distance = result.distance and string.format("%.1f", result.distance) or "-"
    local armorRoll = result.armorRoll and tostring(result.armorRoll) or "-"
    local durability = result.durability and string.format("%.1f", result.durability) or "-"
    lastShotDebugText = string.format(
        "ZONE %s · %s studs · %s roll %s · plate dur %s",
        result.zone or "MISS",
        distance,
        result.armor or "none",
        armorRoll,
        durability
    )
    if debugOverlayEnabled then
        hudDebug.Text = lastShotDebugText
        hudDebug.Visible = true
    end
    if not result.hit then
        return
    end
    playSound("Hitmark")
    hitMarkerGeneration = hitMarkerGeneration + 1
    local generation = hitMarkerGeneration
    for _, frame in ipairs(hitMarkerFrames) do
        frame.Visible = true
    end
    task.delay(0.12, function()
        if generation == hitMarkerGeneration then
            for _, frame in ipairs(hitMarkerFrames) do
                frame.Visible = false
            end
        end
    end)
end)

ShotFired.OnClientEvent:Connect(function(shooter, position, seed)
    if shooter ~= player and typeof(position) == "Vector3" and type(seed) == "number" then
        playSound("Shot", position)
    end
end)

local function axis(positive, negative)
    local a = UserInputService:IsKeyDown(positive) and 1 or 0
    local b = UserInputService:IsKeyDown(negative) and 1 or 0
    return a - b
end

ContextActionService:BindAction("Duck", function(_, inputState)
    ducking = inputState == Enum.UserInputState.Begin
    return Enum.ContextActionResult.Pass
end, false, Enum.KeyCode.LeftControl, Enum.KeyCode.C)

-- команды симулируются с фиксированной частотой 64 Гц; отправка остаётся 20 Гц
local sendAccum = 0
local acc = 0
local dropped = 0
RunService.Heartbeat:Connect(function(dt)
    if not character or not root then
        return
    end

    local fwd = axis(Enum.KeyCode.W, Enum.KeyCode.S)
    local str = axis(Enum.KeyCode.D, Enum.KeyCode.A)
    local buttons = 0
    if UserInputService:IsKeyDown(Enum.KeyCode.Space) then
        buttons = buttons + Commands.BUTTON_JUMP
    end
    if ducking then
        buttons = buttons + Commands.BUTTON_DUCK
    end
    acc = acc + dt
    while acc >= 1 / Config.Net.Tick do
        acc = acc - 1 / Config.Net.Tick
        if tick < simTickRef + Config.Net.MaxFutureTicks then
            tick = tick + 1
            Recoil.advance(clientRecoilState, tick, Config.Weapon, Config.Net.Tick)
            local commandYawDegrees = (viewYaw + clientRecoilState.yaw + 180) % 360 - 180
            local commandPitchDegrees = View.clampPitch(viewPitch + clientRecoilState.pitch, Config.View)
            pred.yaw = math.rad(commandYawDegrees)
            local commandButtons = buttons
            local randomSeed = firePending and pendingShotSeed or nextRandomSeed()
            Weapon.advance(clientWeapon, tick, Config.Weapon)
            if reloadPending then
                commandButtons = commandButtons + Commands.BUTTON_RELOAD
                if Weapon.beginReload(clientWeapon, tick, Config.Weapon) then
                    playSound("Click")
                end
                reloadPending = false
            end
            local shotFired = firePending and Weapon.fire(clientWeapon, tick, Config.Weapon) or false
            if shotFired then
                commandButtons = commandButtons + Commands.BUTTON_FIRE
            end
            local viewTick = math.min(
                tick,
                math.max(0, Interp.renderTick(latestWorldTick, Config.View.InterpTicks, Config.Combat.MaxUnlagTicks))
            )
            local cmd = Commands.build(
                tick,
                fwd,
                str,
                commandButtons,
                commandYawDegrees,
                commandPitchDegrees,
                viewTick,
                randomSeed
            )
            pending[#pending + 1] = cmd
            local wasGrounded = pred.grounded
            Sim.step(pred, cmd, { cfg = Config, trace = trace })
            local footPosition = pred.pos
            if wasGrounded and not pred.grounded and math.floor(commandButtons / Commands.BUTTON_JUMP) % 2 == 1 then
                playSound("Jump", footPosition)
            elseif not wasGrounded and pred.grounded then
                playSound("Land", footPosition)
            end
            local horizontalSpeed = Vector3.new(pred.vel.X, 0, pred.vel.Z).Magnitude
            if
                Audio.stepDue(
                    footstepState,
                    tick,
                    pred.grounded,
                    horizontalSpeed,
                    Config.Audio.StepTicks,
                    Config.Audio.StepSpeedThreshold
                )
            then
                playSound("Footstep", footPosition)
            end
            rememberPrediction(tick)
            if shotFired then
                local movement = Spread.movementFromVelocity(pred.vel, pred.ducked)
                local spreadOffset = Spread.calculate(randomSeed, movement, Config.Weapon.Spread, tick)
                latestSpreadInfo = spreadOffset
                latestSpreadSeed = randomSeed
                latestSpreadViewTick = viewTick
                latestSpreadCommandTick = tick
                predictedRecoilShots[tick] = { seed = randomSeed }
                if Config.Net.Debug then
                    print(
                        string.format(
                            "[ls][client][shot] spread=%.2f recoilP=%.2f recoilY=%.2f pitch=%.2f",
                            spreadOffset.magnitude,
                            clientRecoilState.pitch,
                            clientRecoilState.yaw,
                            cmd[6]
                        )
                    )
                end
                viewmodelShotTick = tick
                viewmodelShakeTick = tick
                playSound("Shot")
                createShotEffects(spreadOffset, cmd[5], cmd[6])
                ejectCasing()
                Recoil.fire(clientRecoilState, randomSeed, tick, Config.Weapon)
            end
            if firePending then
                firePending = false
                pendingShotSeed = nil
            end

            while #pending > Config.Net.MaxBatch * 2 do
                table.remove(pending, 1)
                dropped = dropped + 1
            end
        end

        if Config.Net.Debug and tick % Config.Net.LogEvery == 0 then
            print(
                string.format(
                    "[ls][client] tick=%d sim=%d lead=%d dist=%.2f corr=%d rej=%s pending=%d dropped=%d resync=%d",
                    tick,
                    simTickRef,
                    tick - simTickRef,
                    lastSnapshotError,
                    corr,
                    lastRej,
                    #pending,
                    dropped,
                    resync
                )
            )
        end
    end

    sendAccum = sendAccum + dt
    if sendAccum >= 1 / 20 then
        sendAccum = 0
        local batch = {}
        local first = math.max(1, #pending - Config.Net.MaxBatch + 1)
        for i = first, #pending do
            batch[#batch + 1] = pending[i]
        end
        for i = #pending, first, -1 do
            table.remove(pending, i)
        end
        if #batch > 0 then
            Motion:FireServer(batch)
        end
    end
end)

RunService.RenderStepped:Connect(function(dt)
    bodyVisibilityAccumulator = bodyVisibilityAccumulator + dt
    if bodyVisibilityAccumulator >= 0.2 then
        bodyVisibilityAccumulator = 0
        hideOwnFirstPersonCharacter()
    end
    if spreadDebugEnabled then
        spreadDebugAccumulator = spreadDebugAccumulator + dt
        if spreadDebugAccumulator >= 0.1 then
            spreadDebugAccumulator = 0
            local debugState, debugSpeed = Spread.movementStateFromVelocity(pred.vel, pred.ducked)
            hudSpreadDebug.Text = string.format(
                "spread %.2f°  recoil %.2f° / %.2f°\nspeed %.1f  state %s\nseed %s  view %d  cmd %d",
                latestSpreadInfo.magnitude,
                clientRecoilState.pitch,
                clientRecoilState.yaw,
                debugSpeed,
                debugState,
                tostring(latestSpreadSeed),
                latestSpreadViewTick,
                latestSpreadCommandTick
            )
        end
    else
        spreadDebugAccumulator = 0
    end
    camera = workspace.CurrentCamera
    if camera then
        camera.CameraType = Enum.CameraType.Scriptable
        camera.FieldOfView = viewSetting("Fov") or 90
        local effectiveYaw = viewYaw + clientRecoilState.yaw
        local effectivePitch = View.clampPitch(viewPitch + clientRecoilState.pitch, Config.View)
        local eyeHeight = pred.ducked and Config.Move.DuckEyeHeight or Config.Combat.EyeHeight
        local eye = pred.pos + Vector3.new(0, eyeHeight, 0)
        local shake = 0
        if viewmodelShakeTick then
            local shakeAge = tick - viewmodelShakeTick
            if shakeAge >= 0 and shakeAge < Config.View.RecoilReturnTicks then
                local shakeStrength = 1 - shakeAge / Config.View.RecoilReturnTicks
                shake = 0.15
                    * math.max(0, math.min(2, viewSetting("ScreenShake") or Config.View.ScreenShake))
                    * shakeStrength
            end
        end
        camera.CFrame = CFrame.new(eye)
            * CFrame.fromEulerAnglesYXZ(math.rad(effectivePitch), math.rad(effectiveYaw), 0)
            * CFrame.Angles(math.rad(shake), 0, 0)

        local size = viewSetting("CrosshairSize") or 6
        local gap = viewSetting("CrosshairGap") or 4
        local thickness = viewSetting("CrosshairThickness") or 2
        local color = viewSetting("CrosshairColor") or { 1, 1, 1 }
        if typeof(color) ~= "Color3" then
            color = Color3.new(color[1] or 1, color[2] or 1, color[3] or 1)
        end
        for _, frame in pairs(crosshair) do
            frame.BackgroundColor3 = color
            frame.Visible = true
        end
        crosshair.Up.AnchorPoint = Vector2.new(0.5, 1)
        crosshair.Up.Position = UDim2.new(0.5, 0, 0.5, -gap)
        crosshair.Up.Size = UDim2.fromOffset(thickness, size)
        crosshair.Down.AnchorPoint = Vector2.new(0.5, 0)
        crosshair.Down.Position = UDim2.new(0.5, 0, 0.5, gap)
        crosshair.Down.Size = UDim2.fromOffset(thickness, size)
        crosshair.Left.AnchorPoint = Vector2.new(1, 0.5)
        crosshair.Left.Position = UDim2.new(0.5, -gap, 0.5, 0)
        crosshair.Left.Size = UDim2.fromOffset(size, thickness)
        crosshair.Right.AnchorPoint = Vector2.new(0, 0.5)
        crosshair.Right.Position = UDim2.new(0.5, gap, 0.5, 0)
        crosshair.Right.Size = UDim2.fromOffset(size, thickness)
        crosshair.Dot.AnchorPoint = Vector2.new(0.5, 0.5)
        crosshair.Dot.Position = UDim2.fromScale(0.5, 0.5)
        crosshair.Dot.Size = UDim2.fromOffset(thickness, thickness)

        local viewmodelOn = viewSetting("ViewmodelOn") ~= false
        if viewmodelOn and not pred.ducked then
            viewModel.Parent = camera
            local scale = Viewmodel.clampScale(viewSetting("ViewmodelScale") or Config.View.ViewmodelScale, Config.View)
            local speed = Vector3.new(pred.vel.X, 0, pred.vel.Z).Magnitude
            local bob =
                Viewmodel.bob(speed, tick / Config.Net.Tick, Config.View.BobSpeedPerCycle, Config.View.BobAmplitude)
            local sway = Viewmodel.idleSway(
                tick,
                Config.Net.Tick,
                Config.View.IdleSwayPeriodSeconds,
                Config.View.IdleSwayDegrees
            )
            local recoilBack, recoilDegrees = Viewmodel.recoil(tick, viewmodelShotTick, Config.View)
            local animation = Viewmodel.reload(tick, clientWeapon.reloadStartTick, clientWeapon.magazine, Config.View)
            drawViewmodel(scale, bob, sway, recoilBack, recoilDegrees, animation)
        else
            viewModel.Parent = nil
        end
    end

    if latestWorldTick <= 0 then
        return
    end
    local renderTick = Interp.renderTick(latestWorldTick, Config.View.InterpTicks, Config.Combat.MaxUnlagTicks)
    for _, otherPlayer in ipairs(Players:GetPlayers()) do
        if otherPlayer ~= player and otherPlayer.Character then
            local char = otherPlayer.Character
            local entity = Interp.sample(worldSnapshots, otherPlayer, renderTick)
            if entity and entity.alive and camera then
                local position = Vector3.new(entity.x, entity.y, entity.z)
                if (position - camera.CFrame.Position).Magnitude <= Config.View.BodyMaxDist then
                    local model = ensureBody(char)
                    model.Parent = bodyFolder
                    local base = CFrame.new(position) * CFrame.Angles(0, math.rad(entity.yaw), 0)
                    model.PrimaryPart.CFrame = base * CFrame.new(0, 2, 0)
                    model.Torso.CFrame = base * CFrame.new(0, 2, 0)
                    model.Head.CFrame = base * CFrame.new(0, 3.5, 0)
                    model.LeftLeg.CFrame = base * CFrame.new(-0.5, 0.5, 0)
                    model.RightLeg.CFrame = base * CFrame.new(0.5, 0.5, 0)
                elseif bodyModels[char] then
                    bodyModels[char].Parent = nil
                end
            elseif bodyModels[char] then
                bodyModels[char].Parent = nil
            end
        end
    end
end)

local function reconcileRecoil(snapshot)
    if snapshot.recoilPitch == nil then
        return
    end
    clientRecoilState.pitch = snapshot.recoilPitch
    clientRecoilState.yaw = snapshot.recoilYaw or 0
    clientRecoilState.lastShotTick = snapshot.recoilLastShotTick
    clientRecoilState.lastUpdateTick = snapshot.recoilUpdateTick or snapshot.simTick or 0
    local confirmedTick = snapshot.recoilUpdateTick or snapshot.simTick or 0
    if snapshot.spawn then
        predictedRecoilShots = {}
        return
    end

    local replayTicks = {}
    for shotTick in pairs(predictedRecoilShots) do
        if shotTick <= confirmedTick then
            predictedRecoilShots[shotTick] = nil
        else
            replayTicks[#replayTicks + 1] = shotTick
        end
    end
    table.sort(replayTicks)
    for _, shotTick in ipairs(replayTicks) do
        local shot = predictedRecoilShots[shotTick]
        Recoil.advance(clientRecoilState, shotTick, Config.Weapon, Config.Net.Tick)
        Recoil.fire(clientRecoilState, shot.seed, shotTick, Config.Weapon)
    end
    if tick > (clientRecoilState.lastUpdateTick or 0) then
        Recoil.advance(clientRecoilState, tick, Config.Weapon, Config.Net.Tick)
    end
end

Snapshot.OnClientEvent:Connect(function(snap)
    updateHud(snap)
    reconcileRecoil(snap)
    if snap.entities then
        local entities = {}
        for _, entity in ipairs(snap.entities) do
            local pos = entity.pos
            entities[#entities + 1] = {
                id = entity.id,
                x = pos.x,
                y = pos.y,
                z = pos.z,
                yaw = entity.yaw,
                alive = entity.alive,
            }
        end
        latestWorldTick = snap.simTick or latestWorldTick
        Interp.push(worldSnapshots, { simTick = latestWorldTick, entities = entities })
    end
    if snap.spawn then
        predictedRecoilShots = {}
        pred.pos = snap.pos
        pred.vel = snap.vel or Vector3.zero
        pending = {}
        history = {}
        local snapshotSimTick = snap.simTick or simTickRef
        tick = math.max(tick, snapshotSimTick)
        serverTickRef = snap.serverTick or serverTickRef
        simTickRef = snapshotSimTick
        lastSnapshotError = 0
        print(
            string.format(
                "[ls][client][spawn] tick=%d sim=%d pos=%.1f/%.1f/%.1f",
                tick,
                simTickRef,
                pred.pos.X,
                pred.pos.Y,
                pred.pos.Z
            )
        )
        return
    end

    serverTickRef = snap.serverTick or serverTickRef
    simTickRef = snap.simTick or simTickRef
    local confirmed = snap.simTick or simTickRef
    local historyIndex = confirmed % Config.Net.History
    local confirmedState = history[historyIndex]
    local error_ = confirmedState and (confirmedState.pos - snap.pos).Magnitude or (pred.pos - snap.pos).Magnitude
    lastSnapshotError = error_

    if confirmedState and confirmedState.tick and confirmedState.tick ~= confirmed then
        print(string.format("[ls][client][stale] confirmed=%d entryTick=%d", confirmed, confirmedState.tick))
    end

    if snap.reject then
        lastRej = snap.reject
        pred.pos = snap.pos
        pending = {}
        history[historyIndex] = { pos = snap.pos, vel = pred.vel }
        return
    end

    if tick < simTickRef then
        tick = simTickRef
    end

    if error_ > Config.Net.SnapDistance then
        print(
            string.format(
                "[ls][client][resync] tick=%d sim=%d err=%.2f atTick=%s entryTick=%s entryVel=%.2f vel=%.2f velSrv=%.2f ground=%s pending=%d",
                tick,
                simTickRef,
                error_,
                tostring(confirmedState ~= nil),
                tostring(confirmedState and confirmedState.tick or "-"),
                confirmedState and confirmedState.vel and confirmedState.vel.Magnitude or -1,
                (pred.vel or Vector3.zero).Magnitude,
                (snap.vel and snap.vel.Magnitude) or -1,
                tostring(pred.grounded),
                #pending
            )
        )
        corr = corr + 1
        resync = resync + 1

        local replay = {}
        for _, cmd in ipairs(pending) do
            if cmd[1] > confirmed then
                replay[#replay + 1] = cmd
            end
        end
        pending = replay

        pred.pos = snap.pos
        pred.vel = snap.vel or pred.vel
        history[historyIndex] = { pos = pred.pos, vel = pred.vel }
        for _, cmd in ipairs(pending) do
            Sim.step(pred, cmd, { cfg = Config, trace = trace })
            rememberPrediction(cmd[1])
        end
    else
        if not confirmedState then
            confirmedState = { pos = pred.pos, vel = pred.vel }
            history[historyIndex] = confirmedState
        end
        confirmedState.pos =
            confirmedState.pos:Lerp(snap.pos, math.clamp(error_ / Config.Net.SnapDistance, 0, 1) * 0.35)
    end
end)

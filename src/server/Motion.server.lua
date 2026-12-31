-- Сервер движения. Единственный источник истины о позиции.
-- Клиент присылает только {tick, mx, my, buttons}; всё остальное считается здесь.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")

local Core = ReplicatedStorage:WaitForChild("Lockstep")
local Config = require(Core.Config)
local Map = require(script.Parent.Map)
local Match = require(Core.Match)
local Weapon = require(Core.Weapon)
local Spread = require(Core.Spread)
local Recoil = require(Core.Recoil)
local View = require(Core.View)
local Audio = require(Core.Audio)
local Hitboxes = require(Core.Hitboxes)
local Commands = require(Core.Commands)
local CmdQueue = require(Core.CmdQueue)
local CmdPump = require(Core.CmdPump)
local Tickbase = require(Core.Tickbase)
local Pipeline = require(Core.Pipeline)
local Sim = require(Core.Sim)
local LagComp = require(Core.LagComp)

local combatHistory = LagComp.new(Config.Combat.MaxRewindTicks + 1)
local characterAutoLoadsOk = pcall(function()
    Players.CharacterAutoLoads = false
end)

local mapResult
local mapCallOk = pcall(function()
    mapResult = Map.create(Config)
end)
local mapBuilt = mapCallOk
    and mapResult ~= nil
    and mapResult.folder ~= nil
    and mapResult.parts >= 60
    and #mapResult.spawnPoints > 0
if mapBuilt then
    local floorCheckOk, floorExists = pcall(function()
        return mapResult.folder:FindFirstChild("Floor") ~= nil
    end)
    mapBuilt = floorCheckOk and floorExists
end
local mapStatus = mapBuilt and "ok" or "fallback"
local fallbackUsed = false
local fallbackOk = true
if not mapBuilt then
    fallbackUsed = true
    fallbackOk = pcall(function()
        local fallbackFolder = Map.folder or workspace:FindFirstChild("LockstepFallback")
        if not fallbackFolder then
            fallbackFolder = Instance.new("Folder")
            fallbackFolder.Name = "LockstepFallback"
            fallbackFolder.Parent = workspace
        end
        local floorExists = (Map.folder and Map.folder:FindFirstChild("Floor"))
            or workspace:FindFirstChild("Baseplate")
            or workspace:FindFirstChild("Floor")
        if not floorExists then
            local floor = Instance.new("Part")
            floor.Name = "LockstepFallbackFloor"
            floor.Size = Vector3.new(
                Config.Map.FallbackFloorSize[1],
                Config.Map.FallbackFloorSize[2],
                Config.Map.FallbackFloorSize[3]
            )
            floor.Position = Vector3.new(
                Config.Map.FallbackFloorPosition[1],
                Config.Map.FallbackFloorPosition[2],
                Config.Map.FallbackFloorPosition[3]
            )
            floor.Anchored = true
            floor.CanCollide = true
            floor.Material = Enum.Material.Concrete
            floor.Parent = fallbackFolder
        end
        local fallbackSpawn = Instance.new("SpawnLocation")
        fallbackSpawn.Name = "LockstepFallbackSpawn"
        fallbackSpawn.Size = Vector3.new(Config.Map.SpawnSize[1], Config.Map.SpawnSize[2], Config.Map.SpawnSize[3])
        fallbackSpawn.Position = Vector3.new(
            Config.Map.FallbackSpawnPosition[1],
            Config.Map.FallbackSpawnPosition[2],
            Config.Map.FallbackSpawnPosition[3]
        )
        fallbackSpawn.Anchored = true
        fallbackSpawn.CanCollide = false
        fallbackSpawn.Neutral = true
        fallbackSpawn.Transparency = 1
        fallbackSpawn:SetAttribute("Team", 1)
        fallbackSpawn.Parent = fallbackFolder
        Map.folder = fallbackFolder
        Map.spawnPoints = { fallbackSpawn }
        pcall(print, "[ls][server][boot] fallback_spawn=yes")
    end)
end

local Net, Motion, Snapshot, ShotResult, ShotFired
local settingsFolder
local netOk = pcall(function()
    Net = ReplicatedStorage:FindFirstChild("Net")
    if Net and not Net:IsA("Folder") then
        Net:Destroy()
        Net = nil
    end
    if not Net then
        Net = Instance.new("Folder")
        Net.Name = "Net"
        Net.Parent = ReplicatedStorage
    end
    local function ensureRemote(name)
        local remote = Net:FindFirstChild(name)
        if remote and not remote:IsA("RemoteEvent") then
            remote:Destroy()
            remote = nil
        end
        if not remote then
            remote = Instance.new("RemoteEvent")
            remote.Name = name
            remote.Parent = Net
        end
        return remote
    end
    Motion = ensureRemote("Motion")
    Snapshot = ensureRemote("Snapshot")
    ShotResult = ensureRemote("shot_result")
    ShotFired = ensureRemote("shot_fired")

    settingsFolder = ReplicatedStorage:FindFirstChild("Settings")
    if not settingsFolder then
        settingsFolder = Instance.new("Folder")
        settingsFolder.Name = "Settings"
        settingsFolder.Parent = ReplicatedStorage
    end
    local settingDefaults = {
        [Config.Audio.SettingsAttribute] = Config.Audio.AudioVolume,
        ViewmodelScale = Config.View.ViewmodelScale,
        ScreenShake = Config.View.ScreenShake,
        BloodEnabled = Config.View.BloodEnabled,
        FovSlider = Config.View.FovSlider,
    }
    for name, value in pairs(settingDefaults) do
        if settingsFolder:GetAttribute(name) == nil then
            settingsFolder:SetAttribute(name, value)
        end
    end
end)
local netStatus = netOk and "ok" or "error"
local bootOk = characterAutoLoadsOk and netOk and fallbackOk and (mapBuilt or fallbackUsed)
local bootMapStatus = mapStatus
pcall(function()
    print(string.format("[ls][server][boot] map=%s net=%s ok=%s", bootMapStatus, netStatus, tostring(bootOk)))
end)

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
    carrier.Name = "LockstepWorldAudio_" .. name
    carrier.Size = Vector3.new(Config.Audio.CarrierSize[1], Config.Audio.CarrierSize[2], Config.Audio.CarrierSize[3])
    carrier.Anchored = true
    carrier.CanCollide = false
    carrier.CanQuery = false
    carrier.CanTouch = false
    carrier.Transparency = 1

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
local function playWorldSound(name, position)
    local slot = Audio.acquire(audioPool, name)
    if not slot then
        return false
    end
    slot.generation = slot.generation + 1
    local generation = slot.generation
    slot.sound.Volume = Audio.volume(
        slot.definition,
        Config.Audio.MasterVolume,
        settingsFolder:GetAttribute(Config.Audio.SettingsAttribute) or Config.Audio.AudioVolume
    )
    slot.sound.PlaybackSpeed = Audio.pitch(slot.definition)
    slot.carrier.CFrame = CFrame.new(position)
    slot.carrier.Parent = workspace
    slot.sound.Parent = slot.carrier
    slot.sound:Play()
    task.delay(Config.Audio.MaxLifetime, function()
        releaseAudioSlot(slot, generation)
    end)
    return true
end

local DT = 1 / Config.Net.Tick

local state = {} -- [player] = состояние симуляции + бухгалтерия сети

local function newState()
    local queue = CmdQueue.new({ maxDepth = 64 })
    local tickbase = Tickbase.new({ maxAllowed = Config.Net.MaxProcessPerTick })
    local pump = CmdPump.new({ maxPerTick = Config.Net.MaxProcessPerTick, queue = queue })
    local pipe = Pipeline.new({ commands = Commands, queue = queue, pump = pump, tickbase = tickbase })
    local matchState = Match.new(Config)

    return {
        pos = Vector3.new(0, 5, 0),
        vel = Vector3.zero,
        yaw = 0,
        grounded = false,
        queue = queue,
        pipe = pipe,
        lastTick = 0,
        lastApplied = 0,
        serverTick = 0,
        held = { 0, 0, 0, 0 },
        batches = {}, -- окно для рейт-лимита
        root = nil,
        humanoid = nil,
        spawnPending = false,
        health = matchState.health,
        alive = matchState.alive,
        kills = matchState.kills,
        deaths = matchState.deaths,
        respawnAtTick = matchState.respawnAtTick,
        respawnLoading = false,
        weapon = matchState.weapon,
        recoil = Recoil.newState(),
        armorDurability = Config.Armor.PlateDurability,
        lastFireTick = -math.huge,
    }
end

local function traceFor(character)
    return function(origin, dir)
        local params = RaycastParams.new()
        params.FilterType = Enum.RaycastFilterType.Exclude
        params.FilterDescendantsInstances = { character }
        local result = workspace:Raycast(origin, dir, params)
        if not result then
            return nil
        end
        return { position = result.Position, normal = result.Normal, distance = result.Distance }
    end
end

local function sendSnapshot(player, st, snapshot)
    snapshot.vel = st.vel
    snapshot.health = st.health
    snapshot.alive = st.alive
    snapshot.kills = st.kills
    snapshot.deaths = st.deaths
    snapshot.armorDurability = st.armorDurability
    snapshot.respawnAtTick = st.respawnAtTick
    if st.weapon then
        snapshot.ammo = st.weapon.magazine
        snapshot.reserve = st.weapon.reserve
        snapshot.reloadStartTick = st.weapon.reloadStartTick
        snapshot.reloadCompleteTick = st.weapon.reloadCompleteTick
        snapshot.nextFireTick = st.weapon.nextFireTick
        snapshot.lastShotTick = st.weapon.lastShotTick
    end
    snapshot.recoilPitch = st.recoil.pitch
    snapshot.recoilYaw = st.recoil.yaw
    snapshot.recoilLastShotTick = st.recoil.lastShotTick
    snapshot.recoilUpdateTick = st.recoil.lastUpdateTick
    if st.spawnPending then
        snapshot.spawn = true
        st.spawnPending = false
    end
    Snapshot:FireClient(player, snapshot)
end

local function onCharacter(player, character)
    local st = state[player]
    if not st then
        return
    end
    if Config.Net.Debug then
        st.acc = 0
        st.rej = 0
        st.drop = 0
        st.snap = 0
        st.lastRej = "-"
    end
    local hrp = character:WaitForChild("HumanoidRootPart", 5)
    local humanoid = character:FindFirstChildOfClass("Humanoid")
    if not hrp then
        return
    end

    local deadline = os.clock() + 5
    local wake = Instance.new("BindableEvent")
    local ancestryChanged = false
    local timedOut = false
    local connection = character.AncestryChanged:Connect(function()
        ancestryChanged = true
        wake:Fire()
    end)
    local timeoutTask = task.delay(5, function()
        timedOut = true
        wake:Fire()
    end)
    while not character:IsDescendantOf(workspace) and not timedOut do
        if os.clock() >= deadline then
            timedOut = true
            break
        end
        if not ancestryChanged then
            wake.Event:Wait()
        end
        ancestryChanged = false
    end
    connection:Disconnect()
    if not timedOut then
        task.cancel(timeoutTask)
    end
    wake:Destroy()
    if not character:IsDescendantOf(workspace) then
        return
    end

    -- ключевое: клиент не владеет телом и не двигает его физикой
    local ownerOk, err = pcall(hrp.SetNetworkOwner, hrp, nil)
    if not ownerOk then
        warn("network owner не снят: " .. tostring(err))
    end
    hrp.Anchored = true

    local bodyOffset = 3
    if humanoid and hrp.Size and hrp.Size.Y > 0 then
        bodyOffset = hrp.Size.Y / 2 + humanoid.HipHeight
    end
    st.bodyOffset = bodyOffset
    if humanoid then
        humanoid.WalkSpeed = 0
        humanoid.JumpPower = 0
        humanoid.AutoRotate = false
    end

    character:SetAttribute("Parked", true)
    local function disableRigCollision(instance)
        if instance:IsA("BasePart") then
            instance.CanCollide = false
            instance.CanQuery = false
        end
    end
    for _, descendant in ipairs(character:GetDescendants()) do
        disableRigCollision(descendant)
    end
    character.DescendantAdded:Connect(disableRigCollision)
    st.root = hrp
    st.humanoid = humanoid
    local spawnPoints = Map.spawnPoints or {}
    if #spawnPoints > 0 then
        local spawnPoint = spawnPoints[math.random(#spawnPoints)]
        st.pos = spawnPoint.Position - Vector3.new(0, Config.Map.SpawnSize[2] / 2, 0)
    else
        st.pos = hrp.Position - Vector3.new(0, bodyOffset, 0)
    end
    hrp.CFrame = CFrame.new(st.pos + Vector3.new(0, bodyOffset, 0)) * CFrame.Angles(0, st.yaw, 0)
    if humanoid then
        humanoid.MaxHealth = Config.Match.Health
        humanoid.Health = Config.Match.Health
    end
    if st.respawnLoading then
        Match.respawn(st, st.serverTick, Config)
        st.respawnLoading = false
    else
        st.health = Config.Match.Health
        st.alive = true
    end
    st.vel = Vector3.zero
    st.grounded = false
    st.armorDurability = Config.Armor.PlateDurability
    Recoil.reset(st.recoil)
    st.trace = traceFor(character)
    st.spawnPending = true
end

local function rateLimited(st, now)
    local window = 1.0
    local count = 0
    for i = #st.batches, 1, -1 do
        if now - st.batches[i] > window then
            table.remove(st.batches, i)
        else
            count = count + 1
        end
    end
    if count > Config.Net.Tick * 1.5 then
        return true
    end
    table.insert(st.batches, now)
    return false
end

Motion.OnServerEvent:Connect(function(player, batch)
    local st = state[player]
    if not st then
        return
    end
    if rateLimited(st, os.clock()) then
        if Config.Net.Debug then
            st.rej = (st.rej or 0) + 1
        end
        return
    end -- молча: спам не должен доходить до симуляции

    local result, reason = st.pipe:submit(batch, { lastTick = st.lastTick, serverTick = st.serverTick })
    if not result then
        -- отказ не «наказывает», а откатывает: клиент получит снапшот и встанет на истину
        if Config.Net.Debug then
            st.rej = (st.rej or 0) + 1
            st.lastRej = reason
            st.snap = (st.snap or 0) + 1
        end
        sendSnapshot(player, st, {
            serverTick = st.serverTick,
            simTick = st.lastApplied,
            pos = st.pos,
            reject = reason,
        })
        return
    end

    for _, cmd in ipairs(batch) do
        if type(cmd) == "table" and type(cmd[1]) == "number" then
            st.lastTick = math.max(st.lastTick, cmd[1])
        end
    end
    if Config.Net.Debug then
        st.acc = (st.acc or 0) + result.accepted
        st.drop = (st.drop or 0) + result.dropped
    end
end)

local function historyTickCount(upperTick)
    local oldestTick = combatHistory:oldest()
    if not oldestTick then
        return 0
    end
    return math.max(0, math.min(Config.Combat.MaxRewindTicks + 1, upperTick - oldestTick + 1))
end

local function processShot(player, st, cmd)
    local buttons = cmd[4] or 0
    if math.floor(buttons / Commands.BUTTON_FIRE) % 2 ~= 1 then
        return
    end

    local commandTick = cmd[1]
    if not st.root or not st.root.Parent then
        return
    end
    if not Weapon.fire(st.weapon, commandTick, Config.Weapon) then
        return
    end
    st.lastFireTick = commandTick
    local movement = Spread.movementFromVelocity(st.vel, st.ducked)
    local spreadOffset = Spread.calculate(cmd[8], movement, Config.Weapon.Spread, commandTick)
    Recoil.fire(st.recoil, cmd[8], commandTick, Config.Weapon)
    local directionYaw = (cmd[5] or 0) + spreadOffset.yaw
    local directionPitch = (cmd[6] or 0) + spreadOffset.pitch
    local unitDirection = View.direction(directionYaw, directionPitch)
    local direction = Vector3.new(unitDirection.x, unitDirection.y, unitDirection.z)

    local combat = Config.Combat
    local shotPosition = st.pos + Vector3.new(0, combat.EyeHeight, 0)
    for otherPlayer in pairs(state) do
        if otherPlayer ~= player then
            ShotFired:FireClient(otherPlayer, player, shotPosition, cmd[8])
        end
    end
    local rawView = cmd[7] == nil and commandTick or cmd[7]
    local rewind, clampFlag = LagComp.clampViewTick(cmd[7], commandTick, combat.MaxUnlagTicks)
    local badRewind = rewind > commandTick or commandTick - rewind > combat.MaxUnlagTicks
    local badRewindField = badRewind and " badrewind=1" or ""
    local own = combatHistory:sampleAt(player, rewind)
    if not own then
        print(
            string.format(
                "[ls][server][shot] shooter=%s target=- cmdTick=%d rewindTick=%d dist=-1 damage=0 health=- spread=%.2f dir=%.2f/%.2f rej=no-history clamp=%d rawView=%d hist=%d origin=na/na/na%s",
                player.Name,
                commandTick,
                rewind,
                spreadOffset.magnitude,
                directionYaw,
                directionPitch,
                clampFlag,
                rawView,
                historyTickCount(commandTick),
                badRewindField
            )
        )
        return
    end

    local origin = own.pos + Vector3.new(0, combat.EyeHeight, 0)
    local result = LagComp.resolve(combatHistory, player, rewind, origin, direction, {
        range = combat.Range,
        halfExtents = { combat.HitHalfX, combat.HitHalfY, combat.HitHalfZ },
        headOffset = combat.HeadOffset,
        headHalf = combat.HeadHalf,
        intersect = function(sample, rayOrigin, rayDirection, range)
            return Hitboxes.intersect(rayOrigin, rayDirection, sample, combat.Hitboxes, range, LagComp.rayBox)
        end,
        los = function(rayOrigin, hitPoint)
            local exclusions = {}
            for otherPlayer in pairs(state) do
                if otherPlayer.Character then
                    exclusions[#exclusions + 1] = otherPlayer.Character
                end
            end
            local params = RaycastParams.new()
            params.FilterType = Enum.RaycastFilterType.Exclude
            params.FilterDescendantsInstances = exclusions
            local ray = hitPoint - rayOrigin
            local obstruction = workspace:Raycast(rayOrigin, ray, params)
            return obstruction ~= nil and obstruction.Distance + 0.05 < ray.Magnitude
        end,
    })

    local target = result.targetId
    local targetState = target and state[target]
    local healthAfter = "-"
    local damage = 0
    local armorType = "none"
    local armorRoll = "-"
    local armorDurability = targetState and targetState.armorDurability or 0
    if targetState and targetState.alive and targetState.humanoid and targetState.health > 0 and result.zone then
        local humanoid = targetState.humanoid
        local damageResult = Hitboxes.applyDamage(
            { zone = result.zone, distance = result.dist, armored = result.armored },
            cmd[8],
            Config.Weapon.Damage,
            targetState.armorDurability,
            Config.Armor,
            Config.Weapon
        )
        targetState.armorDurability = damageResult.durability
        armorDurability = damageResult.durability
        armorType = damageResult.armor
        armorRoll = damageResult.armorRoll or "-"
        damage = math.min(damageResult.damage, targetState.health)
        local killed = Match.damage(targetState, damage, st.serverTick, Config)
        humanoid.Health = targetState.health
        healthAfter = targetState.health
        if killed then
            Match.awardKill(st)
            playWorldSound("Death", targetState.pos)
            playWorldSound("Bodyfall", targetState.pos)
            print(
                string.format("[ls][server][kill] killer=%s victim=%s tick=%d", player.Name, target.Name, commandTick)
            )
        end
    else
        target = nil
    end

    ShotResult:FireClient(player, {
        shooter = player,
        hit = target ~= nil,
        damage = damage,
        zone = target and result.zone or nil,
        distance = result.dist,
        armor = armorType,
        armorRoll = armorRoll,
        durability = armorDurability,
    })

    print(
        string.format(
            "[ls][server][shot] shooter=%s target=%s cmdTick=%d rewindTick=%d dist=%.2f damage=%.1f health=%s zone=%s armor=%s roll=%s dur=%.1f spread=%.2f dir=%.2f/%.2f origin=%.1f/%.1f/%.1f hist=%d clamp=%d rawView=%d%s",
            player.Name,
            target and target.Name or "-",
            commandTick,
            result.tick,
            result.dist or -1,
            damage,
            tostring(healthAfter),
            target and result.zone or "-",
            armorType,
            tostring(armorRoll),
            armorDurability,
            spreadOffset.magnitude,
            directionYaw,
            directionPitch,
            origin.X,
            origin.Y,
            origin.Z,
            historyTickCount(commandTick),
            clampFlag,
            rawView,
            badRewindField
        )
    )
end

local function applyCommand(player, st, cmd)
    st.held = cmd
    if not st.alive or not st.trace then
        return
    end

    Recoil.advance(st.recoil, cmd[1], Config.Weapon, Config.Net.Tick)
    Weapon.advance(st.weapon, cmd[1], Config.Weapon)
    local buttons = cmd[4] or 0
    if math.floor(buttons / Commands.BUTTON_RELOAD) % 2 == 1 then
        Weapon.beginReload(st.weapon, cmd[1], Config.Weapon)
    end
    Sim.step(st, cmd, { cfg = Config, trace = st.trace })
    if cmd[5] then
        st.yaw = math.rad(cmd[5])
    end
    combatHistory:record(player, cmd[1], st.pos, math.deg(st.yaw), st.alive)

    if st.pos.Y < -200 then -- упал с карты: на респавн, а не в бесконечность
        st.pos = Vector3.new(0, 1, 0)
        st.vel = Vector3.zero
    end

    st.lastApplied = st.lastApplied + 1

    if st.root and st.root.Parent then
        st.root.CFrame = CFrame.new(st.pos + Vector3.new(0, st.bodyOffset, 0)) * CFrame.Angles(0, st.yaw, 0)
    end

    processShot(player, st, cmd)

    if Config.Net.Debug and st.lastApplied % Config.Net.LogEvery == 0 then
        print(
            string.format(
                "[ls][server][%s] tick=%d cliTick=%d q=%d acc=%d rej=%d drop=%d snap=%d lastRej=%s y=%.2f vy=%.2f grd=%s",
                player.Name,
                st.lastApplied,
                st.lastTick,
                st.queue.size,
                st.acc or 0,
                st.rej or 0,
                st.drop or 0,
                st.snap or 0,
                st.lastRej or "-",
                st.pos.Y,
                st.vel.Y,
                tostring(st.grounded)
            )
        )
    end
end

local function attachPlayer(player)
    state[player] = newState()
    player.CharacterAdded:Connect(function(character)
        onCharacter(player, character)
    end)
    if player.Character then
        onCharacter(player, player.Character)
    else
        task.spawn(function()
            player:LoadCharacter()
        end)
    end
end

Players.PlayerAdded:Connect(attachPlayer)
for _, player in ipairs(Players:GetPlayers()) do
    attachPlayer(player)
end

Players.PlayerRemoving:Connect(function(player)
    combatHistory:drop(player)
    state[player] = nil
end)

-- Фиксированный шаг: heartbeat копит время и не даёт симуляции «прыгать» на лагах.
local accumulator = 0
RunService.Heartbeat:Connect(function(dt)
    accumulator = accumulator + math.min(dt, 0.25)
    local steps = 0
    while accumulator >= DT and steps < 8 do
        for player, st in pairs(state) do
            st.serverTick = st.serverTick + 1
            if
                not st.alive
                and not st.respawnLoading
                and st.respawnAtTick ~= nil
                and st.serverTick >= st.respawnAtTick
            then
                st.respawnLoading = true
                task.spawn(function()
                    player:LoadCharacter()
                end)
            end
        end
        for player, st in pairs(state) do
            local r = st.pipe:tick()
            for _, cmd in ipairs(r.commands) do
                applyCommand(player, st, cmd)
            end
        end
        local serverTickNow = 0
        for _, st in pairs(state) do
            serverTickNow = math.max(serverTickNow, st.serverTick)
        end
        if serverTickNow % Config.Net.SnapshotEvery == 0 then
            local entities = {}
            for entityPlayer, entityState in pairs(state) do
                entities[#entities + 1] = {
                    id = entityPlayer,
                    pos = { x = entityState.pos.X, y = entityState.pos.Y, z = entityState.pos.Z },
                    yaw = math.deg(entityState.yaw),
                    health = entityState.health,
                    alive = entityState.alive,
                    kills = entityState.kills,
                    deaths = entityState.deaths,
                }
            end
            for player, st in pairs(state) do
                if Config.Net.Debug then
                    st.snap = (st.snap or 0) + 1
                end
                sendSnapshot(player, st, {
                    serverTick = st.serverTick,
                    simTick = st.lastApplied,
                    pos = st.pos,
                    grounded = st.grounded,
                    entities = entities,
                })
            end
        end
        accumulator = accumulator - DT
        steps = steps + 1
    end
    if steps == 8 then
        accumulator = 0
    end -- мы не догоняем мир, мы сбрасываем долг
end)

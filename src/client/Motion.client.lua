-- Клиент движения: читает ввод, гоняет то же самое предсказание, что сервер,
-- и приводит видимое тело к предсказанию. Сервер присылает снапшоты — по ним клиент
-- проверяет, не разъехался ли он, и жёстко встаёт на истину, если разъехался сильно.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local ContextActionService = game:GetService("ContextActionService")

local Core = ReplicatedStorage:WaitForChild("Lockstep")
local Config = require(Core.Config)
local Commands = require(Core.Commands)
local MaxFutureTicks = Config.Net.MaxFutureTicks or Commands.limits().WINDOW
local Sim = require(Core.Sim)

local Net = ReplicatedStorage:WaitForChild("Net")
local Motion = Net:WaitForChild("Motion")
local Snapshot = Net:WaitForChild("Snapshot")

local player = Players.LocalPlayer

local character, root
local bodyOffset = 3
local pred = { pos = Vector3.new(0, 5, 0), vel = Vector3.zero, yaw = 0, grounded = false }
local tick = 0
local pending = {}
local ducking = false
local snapTick, snapPos, corr, lastRej, resync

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
    if Config.Net.Debug then
        snapTick = 0
        snapPos = pred.pos
        corr = 0
        lastRej = "-"
        resync = 0
    end
end

player.CharacterAdded:Connect(onCharacter)
if player.Character then
    onCharacter(player.Character)
end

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

    -- yaw берём с камеры: в FPS смотреть должен клиент, а движение считает сервер
    local look = workspace.CurrentCamera.CFrame.LookVector
    local yaw = math.atan2(-look.X, -look.Z)
    pred.yaw = yaw

    local fwd = axis(Enum.KeyCode.W, Enum.KeyCode.S)
    local str = axis(Enum.KeyCode.D, Enum.KeyCode.A)
    local buttons = 0
    if UserInputService:IsKeyDown(Enum.KeyCode.Space) then
        buttons = buttons + Commands.BUTTON_JUMP
    end
    if ducking then
        buttons = buttons + Commands.BUTTON_DUCK
    end
    if UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton1) then
        buttons = buttons + Commands.BUTTON_FIRE
    end

    acc = acc + dt
    while acc >= 1 / Config.Net.Tick do
        acc = acc - 1 / Config.Net.Tick
        tick = tick + 1
        local cmd = { tick, Commands.quantize(fwd), Commands.quantize(str), buttons, math.deg(yaw) }
        pending[#pending + 1] = cmd
        Sim.step(pred, cmd, { cfg = Config, trace = trace })

        while #pending > Config.Net.MaxBatch * 2 do
            table.remove(pending, 1)
            dropped = dropped + 1
        end

        if Config.Net.Debug and tick % Config.Net.LogEvery == 0 then
            print(
                string.format(
                    "[ls][client] tick=%d snapTick=%d drift=%d dist=%.2f corr=%d rej=%s pending=%d dropped=%d resync=%d",
                    tick,
                    snapTick or 0,
                    tick - (snapTick or 0),
                    (pred.pos - (snapPos or pred.pos)).Magnitude,
                    corr or 0,
                    lastRej or "-",
                    #pending,
                    dropped,
                    resync or 0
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

    -- видимое тело идёт за предсказанием; в продакшене вместо этого двигают
    -- локальную копию (см. Bodies), чтобы репликация сервера не дралась с клиентом
    root.CFrame = CFrame.new(pred.pos + Vector3.new(0, bodyOffset, 0)) * CFrame.Angles(0, pred.yaw, 0)
    root.AssemblyLinearVelocity = pred.vel
end)

Snapshot.OnClientEvent:Connect(function(snap)
    local gap = tick - snap.tick
    if gap > MaxFutureTicks * 2 then
        pred.pos = snap.pos
        pred.vel = snap.vel or pred.vel
        pred.yaw = pred.yaw
        tick = snap.tick
        pending = {}
        if Config.Net.Debug then
            resync = (resync or 0) + 1
        end
    end

    if snap.reject then
        -- сервер не принял батч: синхронизируемся и чистим очередь
        if Config.Net.Debug then
            snapTick = snap.tick
            snapPos = snap.pos
            lastRej = snap.reject
        end
        pred.pos = snap.pos
        pred.vel = snap.vel or Vector3.zero
        pending = {}
        tick = math.max(tick, snap.tick)
        return
    end

    if Config.Net.Debug then
        snapTick = snap.tick
        snapPos = snap.pos
    end
    local error_ = (pred.pos - snap.pos).Magnitude
    if error_ > Config.Net.SnapDistance then
        if Config.Net.Debug then
            corr = corr + 1
        end
        pred.pos = snap.pos
        pred.vel = snap.vel or pred.vel
        tick = math.max(tick, snap.tick)
        pending = {}
    else
        -- мягкая коррекция: подтягиваем предсказание к истине, не дёргая камеру
        pred.pos = pred.pos:Lerp(snap.pos, math.clamp(error_ / Config.Net.SnapDistance, 0, 1) * 0.35)
    end
end)

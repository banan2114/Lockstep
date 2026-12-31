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
local Sim = require(Core.Sim)

local Net = ReplicatedStorage:WaitForChild("Net")
local Motion = Net:WaitForChild("Motion")
local Snapshot = Net:WaitForChild("Snapshot")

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
local corr, lastRej, resync = 0, "-", 0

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
    local pitch = math.deg(math.asin(math.clamp(look.Y, -1, 1)))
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
        if tick < simTickRef + Config.Net.MaxFutureTicks then
            tick = tick + 1
            local cmd =
                { tick, Commands.quantize(fwd), Commands.quantize(str), buttons, math.deg(yaw), pitch, simTickRef }
            pending[#pending + 1] = cmd
            Sim.step(pred, cmd, { cfg = Config, trace = trace })
            rememberPrediction(tick)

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

    -- видимое тело идёт за предсказанием; в продакшене вместо этого двигают
    -- локальную копию (см. Bodies), чтобы репликация сервера не дралась с клиентом
    root.CFrame = CFrame.new(pred.pos + Vector3.new(0, bodyOffset, 0)) * CFrame.Angles(0, pred.yaw, 0)
    root.AssemblyLinearVelocity = pred.vel
end)

Snapshot.OnClientEvent:Connect(function(snap)
    if snap.spawn then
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

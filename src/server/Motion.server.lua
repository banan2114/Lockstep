-- Сервер движения. Единственный источник истины о позиции.
-- Клиент присылает только {tick, mx, my, buttons}; всё остальное считается здесь.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Core = ReplicatedStorage:WaitForChild("Lockstep")
local Config = require(Core.Config)
local Commands = require(Core.Commands)
local CmdQueue = require(Core.CmdQueue)
local CmdPump = require(Core.CmdPump)
local Tickbase = require(Core.Tickbase)
local Pipeline = require(Core.Pipeline)
local Sim = require(Core.Sim)

local Net = ReplicatedStorage:WaitForChild("Net")
local Motion = Net:WaitForChild("Motion")
local Snapshot = Net:WaitForChild("Snapshot")

local DT = 1 / Config.Net.Tick

local state = {} -- [player] = состояние симуляции + бухгалтерия сети

local function newState()
    local queue = CmdQueue.new({ maxDepth = 64 })
    local tickbase = Tickbase.new({ maxAllowed = Config.Net.MaxProcessPerTick })
    local pump = CmdPump.new({ maxPerTick = Config.Net.MaxProcessPerTick, queue = queue })
    local pipe = Pipeline.new({ commands = Commands, queue = queue, pump = pump, tickbase = tickbase })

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

    st.root = hrp
    st.pos = hrp.Position - Vector3.new(0, bodyOffset, 0)
    st.vel = Vector3.zero
    st.grounded = false
    st.trace = traceFor(character)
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
        Snapshot:FireClient(player, {
            serverTick = st.serverTick,
            simTick = st.lastApplied,
            pos = st.pos,
            vel = st.vel,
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

local function applyCommand(player, st, cmd)
    st.held = cmd
    if not st.trace then
        return
    end

    Sim.step(st, cmd, { cfg = Config, trace = st.trace })
    if cmd[5] then
        st.yaw = math.rad(cmd[5])
    end

    if st.pos.Y < -200 then -- упал с карты: на респавн, а не в бесконечность
        st.pos = Vector3.new(0, 1, 0)
        st.vel = Vector3.zero
    end

    st.lastApplied = st.lastApplied + 1

    if st.root and st.root.Parent then
        st.root.CFrame = CFrame.new(st.pos + Vector3.new(0, st.bodyOffset, 0)) * CFrame.Angles(0, st.yaw, 0)
    end

    if Config.Net.Debug and st.lastApplied % Config.Net.LogEvery == 0 then
        print(
            string.format(
                "[ls][server][%s] tick=%d cliTick=%d q=%d acc=%d rej=%d drop=%d snap=%d lastRej=%s",
                player.Name,
                st.lastApplied,
                st.lastTick,
                st.queue.size,
                st.acc or 0,
                st.rej or 0,
                st.drop or 0,
                st.snap or 0,
                st.lastRej or "-"
            )
        )
    end
end

Players.PlayerAdded:Connect(function(player)
    state[player] = newState()
    player.CharacterAdded:Connect(function(character)
        onCharacter(player, character)
    end)
    if player.Character then
        onCharacter(player, player.Character)
    end
end)

Players.PlayerRemoving:Connect(function(player)
    state[player] = nil
end)

-- Фиксированный шаг: heartbeat копит время и не даёт симуляции «прыгать» на лагах.
local accumulator = 0
RunService.Heartbeat:Connect(function(dt)
    accumulator = accumulator + math.min(dt, 0.25)
    local steps = 0
    while accumulator >= DT and steps < 4 do
        for player, st in pairs(state) do
            st.serverTick = st.serverTick + 1
            local r = st.pipe:tick()
            for _, cmd in ipairs(r.commands) do
                applyCommand(player, st, cmd)
            end
            if st.serverTick % Config.Net.SnapshotEvery == 0 then
                if Config.Net.Debug then
                    st.snap = (st.snap or 0) + 1
                end
                Snapshot:FireClient(player, {
                    serverTick = st.serverTick,
                    simTick = st.lastApplied,
                    pos = st.pos,
                    vel = st.vel,
                    grounded = st.grounded,
                })
            end
        end
        accumulator = accumulator - DT
        steps = steps + 1
    end
    if steps == 4 then
        accumulator = 0
    end -- мы не догоняем мир, мы сбрасываем долг
end)

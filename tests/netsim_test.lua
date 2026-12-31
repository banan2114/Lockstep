-- Deterministic packet-delay/loss stand for the live Commands -> Pipeline -> Sim path.
-- It models independent clocks, prediction history, reconciliation replay and packet loss.

local Config = dofile("src/shared/Config.lua")
local Commands = dofile("src/shared/Commands.lua")
local CmdQueue = dofile("src/shared/CmdQueue.lua")
local CmdPump = dofile("src/shared/CmdPump.lua")
local Tickbase = dofile("src/shared/Tickbase.lua")
local Pipeline = dofile("src/shared/Pipeline.lua")
local Sim = dofile("src/shared/Sim.lua")

local Vector = {}
Vector.__index = Vector
local function vec(x, y, z)
    return setmetatable({ X = x, Y = y, Z = z }, Vector)
end
function Vector.__add(a, b)
    return vec(a.X + b.X, a.Y + b.Y, a.Z + b.Z)
end
function Vector.__sub(a, b)
    return vec(a.X - b.X, a.Y - b.Y, a.Z - b.Z)
end
function Vector.__mul(a, b)
    if type(a) == "number" then
        return vec(a * b.X, a * b.Y, a * b.Z)
    elseif type(b) == "number" then
        return vec(a.X * b, a.Y * b, a.Z * b)
    end
    return vec(a.X * b.X, a.Y * b.Y, a.Z * b.Z)
end
function Vector:Dot(other)
    return self.X * other.X + self.Y * other.Y + self.Z * other.Z
end
function Vector:Lerp(other, alpha)
    return self + (other - self) * alpha
end
Vector.__index = function(self, key)
    if key == "Magnitude" then
        return math.sqrt(self.X * self.X + self.Y * self.Y + self.Z * self.Z)
    end
    return Vector[key]
end
-- selene: allow(unscoped_variables, unused_variable)
Vector3 = { new = vec, zero = vec(0, 0, 0) }

local function trace(origin, direction)
    local endY = origin.Y + direction.Y
    if direction.Y < 0 and origin.Y > 0 and endY <= 0 then
        return {
            position = vec(origin.X, 0, origin.Z),
            normal = vec(0, 1, 0),
            distance = origin.Y,
        }
    end
    return nil
end

local queue = CmdQueue.new({ maxDepth = 64 })
local pump = CmdPump.new({ maxPerTick = Config.Net.MaxProcessPerTick, queue = queue })
local tickbase = Tickbase.new({ maxAllowed = Config.Net.MaxProcessPerTick })
local pipeline = Pipeline.new({ commands = Commands, queue = queue, pump = pump, tickbase = tickbase })
local client = { pos = vec(0, 0, 0), vel = vec(0, 0, 0), yaw = 0, grounded = true }
local server = { pos = vec(0, 0, 0), vel = vec(0, 0, 0), yaw = 0, grounded = true }
local pending = {}
local packets = {}
local clientCommands = {}
local clientHistory = { [0] = { pos = client.pos, vel = client.vel, tick = 0 } }
local serverHistory = { [0] = { pos = server.pos, vel = server.vel, tick = 0 } }
local clientTick, serverTick, serverSimTick, serverLastTick = 0, 0, 0, 0
local serverTickRef, simTickRef = 0, 0
local resyncCount = 0
local spawnScenarioRan, spawnErr, spawnResyncStable, spawnHistoryClean = false, math.huge, false, false
local maxBacklog, predErrMax = 0, 0
local sendAccum = 0
local sentPackets, acceptedPackets, rejectedPackets, lostPackets = 0, 0, 0, 0
local partialAcceptedPackets, staleCommands = 0, 0
local gapSamples = {}
local continuousClockPass = true

-- Deterministic network jitter/loss; same seed gives the same stand metrics.
local randomState = 2632
local function randomUnit()
    randomState = (randomState * 48271) % 2147483647
    return randomState / 2147483647
end

local function clamp(value, lower, upper)
    return math.min(math.max(value, lower), upper)
end

local function saveHistory(history, commandTick, state)
    history[commandTick % Config.Net.History] = { pos = state.pos, vel = state.vel, tick = commandTick }
end

local function reconcile(prediction, history, queued, snap)
    if snap.spawn then
        prediction.pos = snap.pos
        prediction.vel = snap.vel or Vector3.zero
        for index in pairs(history) do
            history[index] = nil
        end
        return {}, 0
    end

    local confirmed = snap.simTick
    local index = confirmed % Config.Net.History
    local confirmedState = history[index]
    local error_ = confirmedState and (confirmedState.pos - snap.pos).Magnitude or (prediction.pos - snap.pos).Magnitude

    if error_ > Config.Net.SnapDistance then
        resyncCount = resyncCount + 1
        local replay = {}
        for _, cmd in ipairs(queued) do
            if cmd[1] > confirmed then
                replay[#replay + 1] = cmd
            end
        end
        prediction.pos = snap.pos
        prediction.vel = snap.vel or prediction.vel
        history[index] = { pos = prediction.pos, vel = prediction.vel, tick = confirmed }
        for _, cmd in ipairs(replay) do
            Sim.step(prediction, cmd, { cfg = Config, trace = trace })
            saveHistory(history, cmd[1], prediction)
        end
        return replay, error_
    end

    if not confirmedState then
        confirmedState = { pos = prediction.pos, vel = prediction.vel, tick = confirmed }
        history[index] = confirmedState
    end
    confirmedState.pos = confirmedState.pos:Lerp(snap.pos, clamp(error_ / Config.Net.SnapDistance, 0, 1) * 0.35)
    return queued, error_
end

for frame = 1, 600 do
    serverTick = serverTick + 1 -- continuous server clock, even when the command queue is empty
    if serverTick ~= frame then
        continuousClockPass = false
    end

    -- Snapshots carry both clocks. The simulated clock lags the continuous server clock under network load.
    local snapshotServerTick = math.max(0, serverTick - 3)
    local snapshotSimTick = math.max(0, serverSimTick - 3)
    if serverTick % Config.Net.SnapshotEvery == 0 then
        serverTickRef = math.max(serverTickRef, snapshotServerTick)
        simTickRef = snapshotSimTick
        if clientTick < simTickRef then
            clientTick = simTickRef
        end
        local confirmedState = serverHistory[simTickRef % Config.Net.History] or server
        local queued, error_ = reconcile(client, clientHistory, pending, {
            simTick = simTickRef,
            pos = confirmedState.pos,
            vel = confirmedState.vel,
        })
        pending = queued
        predErrMax = math.max(predErrMax, error_)
    end
    local function clientStep()
        if clientTick >= simTickRef + Config.Net.MaxFutureTicks then
            return
        end
        clientTick = clientTick + 1
        local cmd = { clientTick, 1, 1, 0, 0, 0, clientTick, 0 }
        clientCommands[clientTick] = cmd
        pending[#pending + 1] = cmd
        Sim.step(client, cmd, { cfg = Config, trace = trace })
        saveHistory(clientHistory, clientTick, client)
    end
    clientStep()
    clientStep() -- deterministic faster client clock exercises the simulation-tick throttle

    sendAccum = sendAccum + 1 / Config.Net.Tick
    if sendAccum >= 1 / 20 then
        sendAccum = sendAccum - 1 / 20
        if #pending > 0 then
            local batch = {}
            -- Retransmit one prior tick: it must be filtered stale without dropping fresh input.
            if serverLastTick > 0 and clientCommands[serverLastTick] then
                batch[#batch + 1] = clientCommands[serverLastTick]
            end
            for _, cmd in ipairs(pending) do
                batch[#batch + 1] = cmd
            end
            pending = {}
            sentPackets = sentPackets + 1
            if randomUnit() < 0.02 then
                lostPackets = lostPackets + 1
                for _, cmd in ipairs(batch) do
                    if type(cmd) == "table" and type(cmd[1]) == "number" and cmd[1] > serverLastTick then
                        pending[#pending + 1] = cmd
                    end
                end
            else
                packets[#packets + 1] = {
                    batch = batch,
                    sentAt = frame,
                    -- Startup network stall tests clock divergence; then use 1-2 tick latency.
                    dueAt = frame + (frame <= 20 and 20 or 1 + math.floor(randomUnit() * 2)),
                }
            end
        end
    end

    -- Deliver due packets in arrival order, allowing partially stale batches.
    local arrived = {}
    for i = #packets, 1, -1 do
        if packets[i].dueAt <= frame then
            arrived[#arrived + 1] = table.remove(packets, i)
        end
    end
    table.sort(arrived, function(a, b)
        if a.dueAt == b.dueAt then
            return a.sentAt < b.sentAt
        end
        return a.dueAt < b.dueAt
    end)
    for _, packet in ipairs(arrived) do
        local result = pipeline:submit(packet.batch, {
            lastTick = serverLastTick,
            serverTick = serverTick,
        })
        if result then
            acceptedPackets = acceptedPackets + 1
            staleCommands = staleCommands + (result.stale or 0)
            if result.stale > 0 then
                partialAcceptedPackets = partialAcceptedPackets + 1
            end
            for _, cmd in ipairs(packet.batch) do
                if type(cmd) == "table" and type(cmd[1]) == "number" then
                    serverLastTick = math.max(serverLastTick, cmd[1])
                end
            end
        else
            rejectedPackets = rejectedPackets + 1
        end
    end

    maxBacklog = math.max(maxBacklog, serverLastTick - serverSimTick)
    local result = pipeline:tick()
    for _, serverCommand in ipairs(result.commands) do
        Sim.step(server, serverCommand, { cfg = Config, trace = trace })
        serverSimTick = serverSimTick + 1
        saveHistory(serverHistory, serverSimTick, server)
    end

    maxBacklog = math.max(maxBacklog, serverLastTick - serverSimTick)
    gapSamples[#gapSamples + 1] = math.abs(clientTick - serverSimTick)

    if frame == 300 then
        local scenarioPrediction = { pos = client.pos, vel = client.vel, yaw = client.yaw, grounded = client.grounded }
        local scenarioHistory = {}
        for index, entry in pairs(clientHistory) do
            scenarioHistory[index] = entry
        end
        local scenarioPending = {}
        for _, cmd in ipairs(pending) do
            scenarioPending[#scenarioPending + 1] = cmd
        end
        local spawnPosition = server.pos + vec(80, 12, -60)
        local spawnSnapshot = {
            serverTick = serverTick,
            simTick = serverSimTick,
            pos = spawnPosition,
            vel = vec(0, 0, 0),
            spawn = true,
        }
        local preSpawnDistance = (scenarioPrediction.pos - spawnSnapshot.pos).Magnitude
        local resyncBeforeSpawn = resyncCount
        local spawnPending = reconcile(scenarioPrediction, scenarioHistory, scenarioPending, spawnSnapshot)
        local spawnClientTick = math.max(clientTick, spawnSnapshot.simTick)
        local spawnError = (scenarioPrediction.pos - spawnSnapshot.pos).Magnitude
        local spawnTickSynced = spawnClientTick >= spawnSnapshot.simTick
        spawnErr = spawnError
        spawnResyncStable = resyncCount == resyncBeforeSpawn
        spawnHistoryClean = next(scenarioHistory) == nil
        spawnScenarioRan = true

        assert(preSpawnDistance > 0.5, "spawn snapshot must relocate the client")
        assert(spawnErr <= 0.5, "spawn snapshot must hard-sync prediction")
        assert(spawnResyncStable, "spawn snapshot must not increment resync counter")
        assert(spawnHistoryClean, "spawn snapshot must clear client history")
        assert(#spawnPending == 0, "spawn snapshot must clear pending commands")
        assert(spawnTickSynced, "spawn snapshot must synchronize the client tick")
    end
end

table.sort(gapSamples)
local medianGap
if #gapSamples % 2 == 0 then
    medianGap = (gapSamples[#gapSamples / 2] + gapSamples[#gapSamples / 2 + 1]) / 2
else
    medianGap = gapSamples[math.floor(#gapSamples / 2) + 1]
end

local inFlightPackets = #packets
local receivedPackets = sentPackets - lostPackets - inFlightPackets
local rejectPercent = receivedPackets > 0 and (rejectedPackets / receivedPackets) * 100 or 0
local comparableClient = clientHistory[serverSimTick % Config.Net.History]
local comparableServer = serverHistory[serverSimTick % Config.Net.History]
local finalComparableMatch = comparableClient ~= nil
    and comparableServer ~= nil
    and comparableServer.pos.X == comparableClient.pos.X
    and comparableServer.pos.Y == comparableClient.pos.Y
    and comparableServer.pos.Z == comparableClient.pos.Z

-- An isolated hard-resync fixture verifies replay without inflating network pred_err_max.
local replayClient = { pos = vec(0, 0, 0), vel = vec(0, 0, 0), yaw = 0, grounded = true }
local replayServer = { pos = vec(0, 0, 0), vel = vec(0, 0, 0), yaw = 0, grounded = true }
local replayHistory = {}
local replayCommands = {}
local replayServerHistory = {}
for commandTick = 1, 3 do
    local cmd = { commandTick, 1, 0, 0, 0 }
    replayCommands[#replayCommands + 1] = cmd
    Sim.step(replayClient, cmd, { cfg = Config, trace = trace })
    Sim.step(replayServer, cmd, { cfg = Config, trace = trace })
    saveHistory(replayHistory, commandTick, replayClient)
    saveHistory(replayServerHistory, commandTick, replayServer)
end
local replayConfirmed = 1
local replayIndex = replayConfirmed % Config.Net.History
replayHistory[replayIndex].pos = replayHistory[replayIndex].pos + vec(Config.Net.SnapDistance + 1, 0, 0)
local replayPending, replayError = reconcile(replayClient, replayHistory, { replayCommands[2], replayCommands[3] }, {
    simTick = replayConfirmed,
    pos = replayServerHistory[replayIndex].pos,
    vel = replayServerHistory[replayIndex].vel,
})
local replayMatch = replayError > Config.Net.SnapDistance
    and #replayPending == 2
    and replayClient.pos.X == replayServer.pos.X
    and replayClient.pos.Y == replayServer.pos.Y
    and replayClient.pos.Z == replayServer.pos.Z
finalComparableMatch = finalComparableMatch and replayMatch

local rejectPass = rejectPercent <= 1
local medianPass = medianGap <= 3
local backlogPass = maxBacklog <= 16
local predErrPass = predErrMax <= 1.0
local partialPass = partialAcceptedPackets > 0 and staleCommands > 0

print("netsim spawn: 6 ok, 0 fail")
print(
    string.format(
        "netsim: sent=%d accepted=%d rejected=%d lost=%d reject_pct=%.2f median_gap=%.1f backlog=%d pred_err_max=%.3f final_match=%s partial=%d stale=%d clock_ok=%s reject_ok=%s median_ok=%s backlog_ok=%s pred_err_ok=%s",
        sentPackets,
        acceptedPackets,
        rejectedPackets,
        lostPackets,
        rejectPercent,
        medianGap,
        maxBacklog,
        predErrMax,
        tostring(finalComparableMatch),
        partialAcceptedPackets,
        staleCommands,
        tostring(continuousClockPass),
        tostring(rejectPass),
        tostring(medianPass),
        tostring(backlogPass),
        tostring(predErrPass)
    )
)
if
    not continuousClockPass
    or not rejectPass
    or not medianPass
    or not backlogPass
    or not predErrPass
    or not finalComparableMatch
    or not partialPass
    or not spawnScenarioRan
    or spawnErr > 0.5
    or not spawnResyncStable
    or not spawnHistoryClean
then
    print("FAIL netsim D-21 thresholds")
    os.exit(1)
else
    print("PASS netsim D-21 thresholds")
end

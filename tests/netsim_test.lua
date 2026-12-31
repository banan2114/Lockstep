-- Deterministic packet-delay/loss stand for the live Commands -> Pipeline -> Sim path.
-- It is intentionally observational: print metrics and never fail the aggregate suite.

local Config = dofile("src/shared/Config.lua")
local Commands = dofile("src/shared/Commands.lua")
local CmdQueue = dofile("src/shared/CmdQueue.lua")
local CmdPump = dofile("src/shared/CmdPump.lua")
local Tickbase = dofile("src/shared/Tickbase.lua")
local Pipeline = dofile("src/shared/Pipeline.lua")
local Sim = dofile("src/shared/Sim.lua")
local Pacer = dofile("src/shared/Pacer.lua")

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
local pacer = Pacer.new({ shift = 1, choke = 0, maxChoke = 16, maxBatch = Config.Net.MaxBatch })
local client = { pos = vec(0, 0, 0), vel = vec(0, 0, 0), yaw = 0, grounded = true }
local server = { pos = vec(0, 0, 0), vel = vec(0, 0, 0), yaw = 0, grounded = true }
local pending = {}
local clientCommands = {}
local clientStatesByCommandCount = { [0] = { pos = client.pos, vel = client.vel, grounded = client.grounded, yaw = 0 } }
local packets = {}
local clientTick, serverSimTick, serverLastTick = 0, 0, 0
local sendAccum = 0
local sentPackets, acceptedPackets, rejectedPackets, lostPackets = 0, 0, 0, 0
local pendingDropped = 0
local gapSamples = {}

-- Park-Miller LCG; products stay exactly representable in LuaJIT's double numbers.
local randomState = 2632
local function randomUnit()
    randomState = (randomState * 48271) % 2147483647
    return randomState / 2147483647
end

local function copyCommands(source, first, last)
    local batch = {}
    for i = first, last do
        batch[#batch + 1] = source[i]
    end
    return batch
end

for serverTick = 1, 600 do
    -- Client: one 64 Hz command, immediate prediction, then Motion.client-style 20 Hz batching.
    clientTick = clientTick + 1
    local cmd = { clientTick, 1, 1, 0, 0 }
    clientCommands[clientTick] = cmd
    for _, emitted in ipairs(pacer:onTick(clientTick)) do
        for tick = emitted.from, emitted.to do
            pending[#pending + 1] = clientCommands[tick]
        end
    end
    Sim.step(client, cmd, { cfg = Config, trace = trace })
    clientStatesByCommandCount[clientTick] = {
        pos = client.pos,
        vel = client.vel,
        grounded = client.grounded,
        yaw = client.yaw,
    }

    while #pending > Config.Net.MaxBatch * 2 do
        table.remove(pending, 1)
        pendingDropped = pendingDropped + 1
    end

    sendAccum = sendAccum + 1 / Config.Net.Tick
    if sendAccum >= 1 / 20 then
        sendAccum = 0
        local first = math.max(1, #pending - Config.Net.MaxBatch + 1)
        local batch = copyCommands(pending, first, #pending)
        for i = #pending, first, -1 do
            table.remove(pending, i)
        end
        if #batch > 0 then
            sentPackets = sentPackets + 1
            if randomUnit() < 0.02 then
                lostPackets = lostPackets + 1
            else
                local jitter = math.floor(randomUnit() * 3)
                packets[#packets + 1] = {
                    batch = batch,
                    sentAt = serverTick,
                    dueAt = serverTick + 3 + jitter,
                }
            end
        end
    end

    -- Server: deliver due packets first; process in delivery order, stable for same-tick arrivals.
    local arrived = {}
    for i = #packets, 1, -1 do
        if packets[i].dueAt <= serverTick then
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
            serverTick = math.max(serverSimTick, serverLastTick),
        })
        if result then
            acceptedPackets = acceptedPackets + 1
            serverLastTick = math.max(serverLastTick, packet.batch[#packet.batch][1])
        else
            rejectedPackets = rejectedPackets + 1
        end
    end

    local result = pipeline:tick()
    for _, serverCommand in ipairs(result.commands) do
        Sim.step(server, serverCommand, { cfg = Config, trace = trace })
        serverSimTick = serverSimTick + 1
    end

    gapSamples[#gapSamples + 1] = math.abs(clientTick - serverSimTick)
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
-- Compare at the number of commands the server actually simulated, not client tick 600.
local comparableClient = clientStatesByCommandCount[serverSimTick]
local finalComparableMatch = comparableClient ~= nil
    and server.pos.X == comparableClient.pos.X
    and server.pos.Y == comparableClient.pos.Y
    and server.pos.Z == comparableClient.pos.Z
local rejectPass = rejectPercent <= 1
local medianPass = medianGap <= 3

print(
    string.format(
        "netsim: sent=%d accepted=%d rejected=%d lost=%d in_flight=%d reject_pct=%.2f median_gap=%.1f final_match=%s cap_dropped=%d reject_ok=%s median_ok=%s",
        sentPackets,
        acceptedPackets,
        rejectedPackets,
        lostPackets,
        inFlightPackets,
        rejectPercent,
        medianGap,
        tostring(finalComparableMatch),
        pendingDropped,
        tostring(rejectPass),
        tostring(medianPass)
    )
)
os.exit(0)

-- Headless tests for the validation -> queue -> tick budget -> Tickbase pipeline.
local Commands = dofile("src/shared/Commands.lua")
local CmdQueue = dofile("src/shared/CmdQueue.lua")
local CmdPump = dofile("src/shared/CmdPump.lua")
local Tickbase = dofile("src/shared/Tickbase.lua")
local Pipeline = dofile("src/shared/Pipeline.lua")
local pass, fail = 0, 0

local function check(name, condition, extra)
    if condition then
        pass = pass + 1
    else
        fail = fail + 1
        print("  FAIL " .. name .. (extra and (" : " .. tostring(extra)) or ""))
    end
end

local function newStack(maxDepth, maxAllowed)
    local queue = CmdQueue.new({ maxDepth = maxDepth or 64 })
    local pump = CmdPump.new({ maxPerTick = 16, queue = queue })
    local tickbase = Tickbase.new({ maxAllowed = maxAllowed or 16 })
    local pipeline = Pipeline.new({ commands = Commands, queue = queue, pump = pump, tickbase = tickbase })
    return pipeline, queue, pump, tickbase
end

local function command(tick, forward, buttons)
    return { tick, forward or 0, 0, buttons or 0, 0, 0, tick, 0 }
end

local function submitRange(pipeline, state, first, last, forward, buttons)
    for batchFirst = first, last, 16 do
        local batch = {}
        local batchLast = math.min(last, batchFirst + 15)
        for tick = batchFirst, batchLast do
            batch[#batch + 1] = command(tick, forward, buttons)
        end
        local result, reason = pipeline:submit(batch, state)
        if not result then
            return false, reason
        end
        state.lastTick = batchLast
    end
    return true
end

local function warm(pipeline, ticks)
    for _ = 1, ticks do
        pipeline:tick()
    end
end

local oneByOne, oneByOneQueue = newStack(64, 16)
local oneByOneState = { lastTick = 0, serverTick = 1000 }
local everyCommandTaken = true
local takenTotal = 0
for tick = 1, 64 do
    local submitted = oneByOne:submit({ command(tick) }, oneByOneState)
    if not submitted then
        everyCommandTaken = false
    else
        oneByOneState.lastTick = tick
    end
    local result = oneByOne:tick()
    if result.taken ~= 1 or result.commands[1][1] ~= tick then
        everyCommandTaken = false
    end
    takenTotal = takenTotal + result.taken
end
check(
    "64 single commands are each taken once",
    everyCommandTaken
        and takenTotal == 64
        and oneByOneQueue.size == 0
        and oneByOne.stats.taken == 64
        and oneByOne.stats.dropped == 0
)

local idlePipeline = newStack(32, 16)
warm(idlePipeline, 16)
local idleState = { lastTick = 0, serverTick = 1000 }
local idleSubmit = submitRange(idlePipeline, idleState, 1, 16)
local afterIdle = idlePipeline:tick()
local coldPipeline = newStack(32, 16)
local coldState = { lastTick = 0, serverTick = 1000 }
local coldSubmit = submitRange(coldPipeline, coldState, 1, 16)
local firstColdTick = coldPipeline:tick()
check(
    "tickbase allowance gates a cold tick and banks idle ticks",
    idleSubmit
        and afterIdle.taken == 16
        and afterIdle.deferred == 0
        and coldSubmit
        and firstColdTick.taken == 1
        and firstColdTick.deferred == 15
)

local chargePipeline = newStack(64, 16)
warm(chargePipeline, 16)
local chargeState = { lastTick = 0, serverTick = 1000 }
local firstChargeSubmit = submitRange(chargePipeline, chargeState, 1, 16)
local chargedTick = chargePipeline:tick()
local secondChargeSubmit = submitRange(chargePipeline, chargeState, 17, 32)
local rebalancedTick = chargePipeline:tick()
check(
    "charge is spent and only one tick re-banks",
    firstChargeSubmit
        and chargedTick.taken == 16
        and chargedTick.deferred == 0
        and secondChargeSubmit
        and rebalancedTick.taken == 1
        and rebalancedTick.deferred == 15
)

local bulkPipeline = newStack(128, 128)
warm(bulkPipeline, 128)
local bulkState = { lastTick = 0, serverTick = 1000 }
local bulkSubmitted = submitRange(bulkPipeline, bulkState, 1, 100)
local bulkTaken, finalBulkTaken, bulkDeferred = 0, 0, -1
local bulkPattern = true
for tick = 1, 7 do
    local result = bulkPipeline:tick()
    bulkTaken = bulkTaken + result.taken
    finalBulkTaken = result.taken
    bulkDeferred = result.deferred
    if tick <= 6 and result.taken ~= 16 then
        bulkPattern = false
    end
end
check(
    "100 commands drain in six 16s and a final four",
    bulkSubmitted
        and bulkPattern
        and bulkTaken == 100
        and finalBulkTaken == 4
        and bulkDeferred == 0
        and bulkPipeline.stats.dropped == 0
)

local cappedPipeline = newStack(64, 64)
warm(cappedPipeline, 64)
local cappedState = { lastTick = 0, serverTick = 1000 }
local cappedSubmitted = submitRange(cappedPipeline, cappedState, 1, 40)
local capFirst = cappedPipeline:tick()
local capSecond = cappedPipeline:tick()
local capThird = cappedPipeline:tick()
check(
    "maximum of 16 is pumped each tick",
    cappedSubmitted
        and capFirst.taken == 16
        and capSecond.taken == 16
        and capThird.taken == 8
        and capThird.deferred == 0
)

local deferredPipeline = newStack(64, 16)
warm(deferredPipeline, 16)
local deferredState = { lastTick = 0, serverTick = 1000 }
local deferredSubmitted = submitRange(deferredPipeline, deferredState, 1, 40)
local deferredFirst = deferredPipeline:tick()
local deferredSecond = deferredPipeline:tick()
check(
    "deferred commands remain queued until taken",
    deferredSubmitted
        and deferredFirst.deferred == 24
        and deferredSecond.deferred == deferredFirst.deferred - deferredSecond.taken
        and deferredPipeline.stats.taken == deferredFirst.taken + deferredSecond.taken
)

local overflowPipeline, overflowQueue = newStack(4, 4)
warm(overflowPipeline, 4)
local overflowState = { lastTick = 0, serverTick = 1000 }
local overflowSubmit = overflowPipeline:submit({
    command(1),
    command(2),
    command(3),
    command(4),
    command(5),
}, overflowState)
local overflowTick = overflowPipeline:tick()
local overflowFifo = overflowTick.taken == 4
for i = 1, 4 do
    if not overflowTick.commands[i] or overflowTick.commands[i][1] ~= i + 1 then
        overflowFifo = false
    end
end
check(
    "queue overflow drops oldest and pump takes retained four",
    overflowSubmit ~= nil
        and overflowSubmit.accepted == 4
        and overflowSubmit.dropped == 1
        and overflowQueue.size == 0
        and overflowFifo
)

local invalidPipeline, invalidQueue = newStack(16, 16)
local initialState = { lastTick = 0, serverTick = 100 }
local initialAccepted = invalidPipeline:submit({ command(1) }, initialState)
local backward, backwardReason = invalidPipeline:submit({ command(1) }, { lastTick = 1, serverTick = 100 })
local tooFar, tooFarReason = invalidPipeline:submit({ command(109) }, { lastTick = 1, serverTick = 100 })
check(
    "invalid backward and future ticks reject without queueing",
    initialAccepted ~= nil
        and backward == nil
        and backwardReason == "batch: all stale"
        and tooFar == nil
        and string.find(tooFarReason, "tick too far ahead", 1, true) ~= nil
        and invalidQueue.size == 1
        and invalidPipeline.stats.rejected == 2
        and invalidPipeline.stats.accepted == 1
)

local V = {}
V.__index = V
local function vec(x, y, z)
    return setmetatable({ X = x, Y = y, Z = z }, V)
end
function V.__add(a, b)
    return vec(a.X + b.X, a.Y + b.Y, a.Z + b.Z)
end
function V.__sub(a, b)
    return vec(a.X - b.X, a.Y - b.Y, a.Z - b.Z)
end
function V.__mul(a, b)
    if type(a) == "number" then
        return vec(a * b.X, a * b.Y, a * b.Z)
    end
    if type(b) == "number" then
        return vec(a.X * b, a.Y * b, a.Z * b)
    end
    return vec(a.X * b.X, a.Y * b.Y, a.Z * b.Z)
end
function V:Dot(other)
    return self.X * other.X + self.Y * other.Y + self.Z * other.Z
end
V.__index = function(t, key)
    if key == "Magnitude" then
        return math.sqrt(t.X ^ 2 + t.Y ^ 2 + t.Z ^ 2)
    end
    return V[key]
end
-- selene: allow(unscoped_variables, unused_variable)
Vector3 = { new = vec, zero = vec(0, 0, 0) }
local Sim = dofile("src/shared/Sim.lua")
local Config = dofile("src/shared/Config.lua")

local function trace(origin, direction)
    if direction.Y < 0 and origin.Y + direction.Y <= 0 then
        return { position = vec(origin.X, 0, origin.Z), normal = vec(0, 1, 0), distance = origin.Y }
    end
    return nil
end

local function simulatePattern(batchSize)
    local pipeline = newStack(128, 128)
    warm(pipeline, 128)
    local inputState = { lastTick = 0, serverTick = 1000 }
    local simState = { pos = Vector3.new(0, 0, 0), vel = Vector3.zero, yaw = 0, grounded = true }
    local positions = {}
    local nextTick = 1
    while nextTick <= 64 do
        local lastTick = math.min(64, nextTick + batchSize - 1)
        local batch = {}
        for tick = nextTick, lastTick do
            batch[#batch + 1] = command(tick, 1, Commands.BUTTON_FIRE)
        end
        local submitted = pipeline:submit(batch, inputState)
        if not submitted then
            return nil
        end
        inputState.lastTick = lastTick
        local result = pipeline:tick()
        for _, normalized in ipairs(result.commands) do
            Sim.step(simState, normalized, { cfg = Config, trace = trace })
            positions[#positions + 1] = { simState.pos.X, simState.pos.Y, simState.pos.Z }
        end
        nextTick = lastTick + 1
    end
    return positions
end

local singlePositions = simulatePattern(1)
local triplesPositions = simulatePattern(3)
local samePositions = singlePositions ~= nil
    and triplesPositions ~= nil
    and #singlePositions == 64
    and #triplesPositions == 64
if samePositions then
    for i = 1, 64 do
        for axis = 1, 3 do
            if singlePositions[i][axis] ~= triplesPositions[i][axis] then
                samePositions = false
            end
        end
    end
end
check("Sim positions match exactly across delivery patterns", samePositions)

local missingCommandsOk, missingCommandsErr = pcall(function()
    Pipeline.new({})
end)
local dependencyQueue = CmdQueue.new({ maxDepth = 8 })
local dependencyPump = CmdPump.new({ maxPerTick = 16, queue = dependencyQueue })
local missingTickbaseOk, missingTickbaseErr = pcall(function()
    Pipeline.new({ commands = Commands, queue = dependencyQueue, pump = dependencyPump })
end)
check(
    "required dependencies are checked",
    not missingCommandsOk
        and string.find(missingCommandsErr, "commands is required", 1, true) ~= nil
        and not missingTickbaseOk
        and string.find(missingTickbaseErr, "tickbase is required", 1, true) ~= nil
)

local stalePipeline, staleQueue = newStack(8, 8)
local staleState = { lastTick = 5, serverTick = 100 }
local partialStale = stalePipeline:submit({ command(4), command(6), command(7) }, staleState)
check(
    "mixed stale batch accepts only fresh commands",
    partialStale ~= nil
        and partialStale.stale == 1
        and partialStale.accepted == 2
        and staleQueue.size == 2
        and stalePipeline.stats.stale == 1
)
staleState.lastTick = 7
local allStale, allStaleReason = stalePipeline:submit({ command(5), command(6), command(7) }, staleState)
check(
    "all-stale batch returns the specific rejection",
    allStale == nil
        and allStaleReason == "batch: all stale"
        and stalePipeline.stats.stale == 4
        and stalePipeline.stats.rejected == 1
)
local staleStatsWriteOk = pcall(function()
    stalePipeline.stats.stale = 0
end)
check("stale stats are read-only", not staleStatsWriteOk)

local staleGapPipeline, staleGapQueue = newStack(8, 8)
local staleGapResult, staleGapReason = staleGapPipeline:submit(
    { command(4), command(6), command(40) },
    { lastTick = 5, serverTick = 100 }
)
check(
    "fresh commands retain MAX_GAP validation after stale filtering",
    staleGapResult == nil
        and string.find(staleGapReason, "gap too big", 1, true) ~= nil
        and staleGapPipeline.stats.stale == 1
        and staleGapQueue.size == 0
)

local staleFuturePipeline, staleFutureQueue = newStack(8, 8)
local staleFutureResult, staleFutureReason = staleFuturePipeline:submit(
    { command(4), command(109) },
    { lastTick = 5, serverTick = 100 }
)
check(
    "fresh commands retain future-window validation after stale filtering",
    staleFutureResult == nil
        and string.find(staleFutureReason, "tick too far ahead", 1, true) ~= nil
        and staleFuturePipeline.stats.stale == 1
        and staleFutureQueue.size == 0
)

local readonlyPipeline = newStack(8, 8)
local statsWriteOk, statsWriteErr = pcall(function()
    readonlyPipeline.stats = {}
end)
check("stats are read-only", not statsWriteOk and string.find(statsWriteErr, "stats is read-only", 1, true) ~= nil)

print(string.format("pipeline: %d ok, %d fail", pass, fail))
os.exit(fail == 0 and 0 or 1)

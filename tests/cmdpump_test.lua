-- Tests for per-tick command pumping; plain Lua only.
local CmdQueue = dofile("src/shared/CmdQueue.lua")
local CmdPump = dofile("src/shared/CmdPump.lua")
local pass, fail = 0, 0

local function check(name, condition, extra)
    if condition then
        pass = pass + 1
    else
        fail = fail + 1
        print("  FAIL " .. name .. (extra and (" : " .. tostring(extra)) or ""))
    end
end

local function makeCommands(count, first)
    local commands = {}
    for i = 1, count do
        commands[i] = { (first or 0) + i }
    end
    return commands
end

local function newPump(maxPerTick, maxDepth)
    local queue = CmdQueue.new({ maxDepth = maxDepth or 128 })
    return CmdPump.new({ maxPerTick = maxPerTick or 16, queue = queue }), queue
end

local firstPump = newPump(16, 64)
local firstBatch = makeCommands(40)
firstPump:onBatch(firstBatch)
local firstTick = firstPump:onTick(100)
local firstSixteen = #firstTick.commands == 16
for i = 1, 16 do
    if not firstTick.commands[i] or firstTick.commands[i][1] ~= i then
        firstSixteen = false
    end
end
check(
    "maxPerTick caps a large allowance and keeps FIFO",
    firstTick.taken == 16 and firstTick.deferred == 24 and firstSixteen
)

local zeroPump, zeroQueue = newPump(16, 16)
local zeroBatch = makeCommands(5)
zeroPump:onBatch(zeroBatch)
local zeroTick = zeroPump:onTick(0)
local afterZero = zeroPump:onTick(1)
check(
    "zero allowance preserves queue and next tick gets first command",
    zeroTick.taken == 0
        and zeroTick.deferred == 5
        and #zeroTick.commands == 0
        and zeroQueue.size == 4
        and afterZero.taken == 1
        and afterZero.commands[1] == zeroBatch[1]
)

local allowancePump = newPump(16, 16)
allowancePump:onBatch(makeCommands(10))
local allowanceTick = allowancePump:onTick(3)
check("allowance caps taken commands", allowanceTick.taken == 3 and allowanceTick.deferred == 7)

local fifoPump = newPump(16, 16)
fifoPump:onBatch(makeCommands(10))
local fifoFirst = fifoPump:onTick(4)
local fifoSecond = fifoPump:onTick(4)
local fifoOk = fifoFirst.taken == 4 and fifoSecond.taken == 4
for i = 1, 4 do
    if fifoFirst.commands[i][1] ~= i or fifoSecond.commands[i][1] ~= i + 4 then
        fifoOk = false
    end
end
check("FIFO is preserved between ticks", fifoOk)

local hundredPump = newPump(16, 128)
hundredPump:onBatch(makeCommands(100))
local totalTaken = 0
local lastTaken = 0
local finalDeferred = -1
for _ = 1, 7 do
    local result = hundredPump:onTick(100)
    totalTaken = totalTaken + result.taken
    lastTaken = result.taken
    finalDeferred = result.deferred
end
check("100 commands drain in seven capped ticks", totalTaken == 100 and lastTaken == 4 and finalDeferred == 0)

local overflowPump, overflowQueue = newPump(16, 4)
local overflowBatch = makeCommands(5)
local overflowResult = overflowPump:onBatch(overflowBatch)
local retained = overflowQueue:drain(4)
local retainedLastFour = #retained == 4
for i = 1, 4 do
    if retained[i][1] ~= i + 1 then
        retainedLastFour = false
    end
end
check(
    "overflow reports four accepted and one dropped, retaining newest",
    overflowResult.accepted == 4 and overflowResult.dropped == 1 and retainedLastFour
)

local statsPump = newPump(2, 3)
local firstStatsPush = statsPump:onBatch(makeCommands(2))
local secondStatsPush = statsPump:onBatch(makeCommands(2, 2))
statsPump:onTick(2)
local stats = statsPump.stats
check(
    "stats accumulate accepted, dropped, and taken",
    firstStatsPush.accepted == 2
        and secondStatsPush.accepted == 1
        and secondStatsPush.dropped == 1
        and stats.accepted == 3
        and stats.dropped == 1
        and stats.taken == 2
)

local zeroPerTickOk, zeroPerTickErr = pcall(function()
    CmdPump.new({ maxPerTick = 0 })
end)
local fractionalPerTickOk, fractionalPerTickErr = pcall(function()
    CmdPump.new({ maxPerTick = 1.5 })
end)
check(
    "maxPerTick rejects zero and fractions",
    not zeroPerTickOk
        and string.find(zeroPerTickErr, "maxPerTick must be an integer >= 1", 1, true) ~= nil
        and not fractionalPerTickOk
        and string.find(fractionalPerTickErr, "maxPerTick must be an integer >= 1", 1, true) ~= nil
)

local missingQueueOk, missingQueueErr = pcall(function()
    CmdPump.new({})
end)
local invalidQueueOk, invalidQueueErr = pcall(function()
    CmdPump.new({ maxPerTick = 16, queue = {} })
end)
check(
    "queue is required and must implement push and drain",
    not missingQueueOk
        and string.find(missingQueueErr, "queue must be a CmdQueue instance", 1, true) ~= nil
        and not invalidQueueOk
        and string.find(invalidQueueErr, "queue must be a CmdQueue instance", 1, true) ~= nil
)

local badAllowancePump = newPump(16, 4)
local negativeAllowanceOk, negativeAllowanceErr = pcall(function()
    badAllowancePump:onTick(-1)
end)
local fractionalAllowanceOk, fractionalAllowanceErr = pcall(function()
    badAllowancePump:onTick(1.5)
end)
check(
    "allowance rejects negative and fractional values",
    not negativeAllowanceOk
        and string.find(negativeAllowanceErr, "allowance must be an integer >= 0", 1, true) ~= nil
        and not fractionalAllowanceOk
        and string.find(fractionalAllowanceErr, "allowance must be an integer >= 0", 1, true) ~= nil
)

local readonlyPump = newPump(16, 4)
local statsWriteOk, statsWriteErr = pcall(function()
    readonlyPump.stats = {}
end)
check(
    "stats property is read-only",
    not statsWriteOk and string.find(statsWriteErr, "stats is read-only", 1, true) ~= nil
)
local counterWriteOk, counterWriteErr = pcall(function()
    readonlyPump.stats.taken = 100
end)
check(
    "stats counters are read-only",
    not counterWriteOk and string.find(counterWriteErr, "stats is read-only", 1, true) ~= nil
)

print(string.format("cmdpump: %d ok, %d fail", pass, fail))
os.exit(fail == 0 and 0 or 1)

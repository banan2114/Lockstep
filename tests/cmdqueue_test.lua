-- Tests for the deterministic bounded command queue; plain Lua only.
local CmdQueue = dofile("src/shared/CmdQueue.lua")
local pass, fail = 0, 0

local function check(name, condition, extra)
    if condition then
        pass = pass + 1
    else
        fail = fail + 1
        print("  FAIL " .. name .. (extra and (" : " .. tostring(extra)) or ""))
    end
end

local function command(id)
    return { id }
end

local a, b, c, d = command("a"), command("b"), command("c"), command("d")
local fifo = CmdQueue.new({ maxDepth = 8 })
fifo:push({ a, b })
fifo:push({ c, d })
local fifoOut = fifo:drain(4)
check("FIFO across two batches", fifoOut[1] == a and fifoOut[2] == b and fifoOut[3] == c and fifoOut[4] == d)

local emptyPush = CmdQueue.new({ maxDepth = 4 })
emptyPush:push({ a })
local sizeBeforeEmptyPush = emptyPush.size
local emptyResult = emptyPush:push({})
check(
    "empty push accepts and drops nothing",
    emptyResult.accepted == 0 and emptyResult.dropped == 0 and emptyPush.size == sizeBeforeEmptyPush
)

local limited = CmdQueue.new({ maxDepth = 8 })
local five = { command(1), command(2), command(3), command(4), command(5) }
limited:push(five)
local firstTwo = limited:drain(2)
check(
    "drain limit returns only two of five",
    #firstTwo == 2 and firstTwo[1] == five[1] and firstTwo[2] == five[2] and limited.size == 3
)
local beforeZero = limited.size
local zeroOut = limited:drain(0)
check("drain zero is empty and keeps size", #zeroOut == 0 and limited.size == beforeZero)

local short = CmdQueue.new({ maxDepth = 8 })
local three = { command(6), command(7), command(8) }
short:push(three)
local allThree = short:drain(10)
check(
    "drain above size returns everything",
    #allThree == 3 and allThree[1] == three[1] and allThree[3] == three[3] and short.size == 0
)

local bounded = CmdQueue.new({ maxDepth = 3 })
local firstPush = bounded:push({ a, b })
local overflowPush = bounded:push({ c, d })
local retained = bounded:drain(3)
check(
    "overflow drops oldest and keeps last pair",
    firstPush.accepted == 2
        and firstPush.dropped == 0
        and overflowPush.accepted == 1
        and overflowPush.dropped == 1
        and retained[1] == b
        and retained[2] == c
        and retained[3] == d
        and bounded.size == 0
        and bounded.dropped == 1
)
check(
    "push result accounts for each input command",
    firstPush.accepted + firstPush.dropped == 2 and overflowPush.accepted + overflowPush.dropped == 2
)

local cumulative = CmdQueue.new({ maxDepth = 2 })
local dropOne = cumulative:push({ command(1), command(2), command(3) })
local dropTwo = cumulative:push({ command(4) })
check(
    "dropped count accumulates across overflows",
    dropOne.dropped == 1 and dropTwo.dropped == 1 and cumulative.dropped == 2
)

local badDepthOk, badDepthErr = pcall(function()
    CmdQueue.new({ maxDepth = 0 })
end)
check(
    "maxDepth zero rejected with required message",
    not badDepthOk and string.find(badDepthErr, "maxDepth must be an integer >= 1", 1, true) ~= nil
)

local invalidLimit = CmdQueue.new({ maxDepth = 2 })
local limitOk, limitErr = pcall(function()
    invalidLimit:drain(1.5)
end)
check(
    "fractional limit rejected with required message",
    not limitOk and string.find(limitErr, "limit must be an integer >= 0", 1, true) ~= nil
)
local negativeOk = pcall(function()
    invalidLimit:drain(-1)
end)
check("negative limit rejected", not negativeOk)

local readOnly = CmdQueue.new({ maxDepth = 2 })
local sizeWriteOk, sizeWriteErr = pcall(function()
    readOnly.size = 3
end)
check(
    "size is read-only",
    not sizeWriteOk and string.find(sizeWriteErr, "size is read-only", 1, true) ~= nil and readOnly.size == 0
)
local droppedWriteOk, droppedWriteErr = pcall(function()
    readOnly.dropped = 3
end)
check(
    "dropped is read-only",
    not droppedWriteOk
        and string.find(droppedWriteErr, "dropped is read-only", 1, true) ~= nil
        and readOnly.dropped == 0
)

print(string.format("cmdqueue: %d ok, %d fail", pass, fail))
os.exit(fail == 0 and 0 or 1)

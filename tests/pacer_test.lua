-- Tests for command packet pacing; runs as plain Lua without Roblox APIs.

local Pacer = dofile("src/shared/Pacer.lua")
local pass, fail = 0, 0

local function check(name, condition, extra)
    if condition then
        pass = pass + 1
    else
        fail = fail + 1
        print("  FAIL " .. name .. (extra and (" : " .. tostring(extra)) or ""))
    end
end

local function appendPackets(target, source)
    for i = 1, #source do
        target[#target + 1] = source[i]
    end
end

local function hasExactCoverage(packets, totalTicks, expectedShift)
    local nextTick = 1
    for i = 1, #packets do
        local packet = packets[i]
        if packet.count ~= expectedShift or packet.from ~= nextTick then
            return false
        end
        if packet.to - packet.from + 1 ~= packet.count then
            return false
        end
        nextTick = packet.to + 1
    end
    return nextTick == totalTicks + 1
end

local function packetsEqual(left, right)
    if #left ~= #right then
        return false
    end
    for i = 1, #left do
        if left[i].from ~= right[i].from or left[i].to ~= right[i].to or left[i].count ~= right[i].count then
            return false
        end
    end
    return true
end

-- choke=0: shift-sized packets are emitted as soon as they are complete.
local zeroChoke = Pacer.new({ shift = 2, choke = 0, maxChoke = 16, maxBatch = 16 })
local zeroPackets = {}
for tick = 1, 64 do
    appendPackets(zeroPackets, zeroChoke:onTick(tick))
end
check("choke 0 packet count", #zeroPackets == 32, #zeroPackets)
local zeroCountsAreTwo = true
for i = 1, #zeroPackets do
    if zeroPackets[i].count ~= 2 then
        zeroCountsAreTwo = false
    end
end
check("choke 0 packets contain two commands", zeroCountsAreTwo)
check("choke 0 covers ticks 1..64 exactly", hasExactCoverage(zeroPackets, 64, 2))

-- choke=16: packets are released only at the four 16-tick flush boundaries.
local choked = Pacer.new({ shift = 2, choke = 16, maxChoke = 16, maxBatch = 16 })
local chokedPackets = {}
local flushSizes = {}
local flushEnds = {}
local emittedBeforeBoundary = false
for tick = 1, 64 do
    local packets = choked:onTick(tick)
    if tick % 16 == 0 then
        flushSizes[#flushSizes + 1] = #packets
        flushEnds[#flushEnds + 1] = tick
    elseif #packets > 0 then
        emittedBeforeBoundary = true
    end
    appendPackets(chokedPackets, packets)
end
local expectedEnds = { 16, 32, 48, 64 }
local boundariesMatch = #flushEnds == #expectedEnds
for i = 1, #expectedEnds do
    if flushEnds[i] ~= expectedEnds[i] or flushSizes[i] ~= 8 then
        boundariesMatch = false
    end
end
check("four flushes close at 16, 32, 48, and 64", boundariesMatch and not emittedBeforeBoundary)
check("choke 16 has 32 packets", #chokedPackets == 32, #chokedPackets)
local totalCount = 0
local packetsStayInWindow = true
for i = 1, #chokedPackets do
    local packet = chokedPackets[i]
    totalCount = totalCount + packet.count
    if math.floor((packet.from - 1) / 16) ~= math.floor((packet.to - 1) / 16) then
        packetsStayInWindow = false
    end
end
check("choke 16 packet count sums to 64", totalCount == 64, totalCount)
check("choke 16 covers ticks 1..64 exactly", hasExactCoverage(chokedPackets, 64, 2))
check("no packet crosses a flush window", packetsStayInWindow)

-- Clamping at maxChoke must preserve the exact packet sequence.
local clamped = Pacer.new({ shift = 2, choke = 100, maxChoke = 16, maxBatch = 16 })
local clampedPackets = {}
for tick = 1, 64 do
    appendPackets(clampedPackets, clamped:onTick(tick))
end
check("choke above max is reported as clamped", clamped.chokeClamped)
check("clamped packets equal choke 16 packets", packetsEqual(clampedPackets, chokedPackets))

-- shift=1 sends each command as a packet when choke is zero.
local singleShift = Pacer.new({ shift = 1, choke = 0, maxChoke = 16, maxBatch = 16 })
local singlePackets = {}
for tick = 1, 64 do
    appendPackets(singlePackets, singleShift:onTick(tick))
end
check("shift 1 packet count", #singlePackets == 64, #singlePackets)
local singleCountsAreOne = true
for i = 1, #singlePackets do
    if singlePackets[i].count ~= 1 then
        singleCountsAreOne = false
    end
end
check("shift 1 packets contain one command", singleCountsAreOne)
check("shift 1 covers ticks 1..64 exactly", hasExactCoverage(singlePackets, 64, 1))

-- A partial chunk is sent as the final packet of its own choke window.
local tailPacer = Pacer.new({ shift = 3, choke = 16, maxChoke = 16, maxBatch = 16 })
local tailPackets = {}
for tick = 1, 64 do
    appendPackets(tailPackets, tailPacer:onTick(tick))
end
local tailCount = 0
local tailWindows = {}
local fullChunksPerWindow = {}
local tailTotal = 0
local nextTailTick = 1
local tailsStayInWindow = true
local chunksHaveExpectedSizes = true
for i = 1, #tailPackets do
    local packet = tailPackets[i]
    tailTotal = tailTotal + packet.count
    local window = math.floor((packet.from - 1) / 16) + 1
    if packet.count < 3 then
        tailCount = tailCount + 1
        tailWindows[window] = (tailWindows[window] or 0) + 1
        if packet.count ~= 1 or packet.to ~= window * 16 then
            chunksHaveExpectedSizes = false
        end
    else
        fullChunksPerWindow[window] = (fullChunksPerWindow[window] or 0) + 1
        if packet.count ~= 3 then
            chunksHaveExpectedSizes = false
        end
    end
    if packet.from ~= nextTailTick or packet.to - packet.from + 1 ~= packet.count then
        tailsStayInWindow = false
    end
    if math.floor((packet.from - 1) / 16) ~= math.floor((packet.to - 1) / 16) then
        tailsStayInWindow = false
    end
    nextTailTick = packet.to + 1
end
local oneTailPerFlush = tailCount == 4
local fiveFullChunksPerFlush = #tailPackets == 24
for window = 1, 4 do
    if tailWindows[window] ~= 1 then
        oneTailPerFlush = false
    end
    if fullChunksPerWindow[window] ~= 5 then
        fiveFullChunksPerFlush = false
    end
end
check("shift 3 sends all 64 commands including tails", tailTotal == 64, tailTotal)
check("shift 3 sends one tail per flush", oneTailPerFlush, tailCount)
check("shift 3 emits five full chunks and one tail per flush", fiveFullChunksPerFlush and chunksHaveExpectedSizes)
check("shift 3 packets cover ticks without cross-window mixing", tailsStayInWindow and nextTailTick == 65)

local tooLargeShift, tooLargeShiftError = pcall(function()
    Pacer.new({ shift = 20, choke = 16, maxChoke = 16, maxBatch = 16 })
end)
check(
    "shift above maxBatch is rejected",
    not tooLargeShift and string.find(tostring(tooLargeShiftError), "maxBatch", 1, true) ~= nil
)

local invalidTickRejected = not pcall(function()
    Pacer.new({ shift = 1, choke = 0, maxChoke = 16, maxBatch = 16 }):onTick(1.5)
end)
check("non-integer tick is rejected", invalidTickRejected)
local skippedTickRejected = not pcall(function()
    Pacer.new({ shift = 1, choke = 0, maxChoke = 16, maxBatch = 16 }):onTick(2)
end)
check("non-consecutive tick is rejected", skippedTickRejected)

print(string.format("pacer: %d ok, %d fail", pass, fail))
os.exit(fail == 0 and 0 or 1)

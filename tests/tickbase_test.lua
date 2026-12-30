-- Tests for the deterministic command-processing allowance; plain Lua only.

local Tickbase = dofile("src/shared/Tickbase.lua")
local pass, fail = 0, 0

local function check(name, condition, extra)
    if condition then
        pass = pass + 1
    else
        fail = fail + 1
        print("  FAIL " .. name .. (extra and (" : " .. tostring(extra)) or ""))
    end
end

local idle64 = Tickbase.new({ maxAllowed = 16 })
for _ = 1, 64 do
    idle64:onServerTick()
end
check("64 idle ticks clamp allowed to 16", idle64.allowed == 16, idle64.allowed)

local normal = Tickbase.new({ maxAllowed = 16 })
local normalNeverAboveOne = true
for _ = 1, 64 do
    normal:onServerTick()
    if normal.allowed > 1 then
        normalNeverAboveOne = false
    end
    normal:simulate(1)
    if normal.allowed > 1 then
        normalNeverAboveOne = false
    end
end
check("normal tick-by-tick processing never exceeds one allowed", normalNeverAboveOne)
check("normal tick-by-tick processing returns allowed to zero", normal.allowed == 0, normal.allowed)

local idle16 = Tickbase.new({ maxAllowed = 16 })
for _ = 1, 16 do
    idle16:onServerTick()
end
local burst16 = idle16:simulate(16)
check("16 idle ticks simulate 16 commands", burst16.simulated == 16, burst16.simulated)
check("16 idle ticks defer no commands", burst16.deferred == 0, burst16.deferred)
check("allowed is zero after simulating the full burst", idle16.allowed == 0, idle16.allowed)

local idle5 = Tickbase.new({ maxAllowed = 16 })
for _ = 1, 5 do
    idle5:onServerTick()
end
local burst10 = idle5:simulate(10)
check("five allowed ticks simulate five commands", burst10.simulated == 5, burst10.simulated)
check("remaining five commands are deferred", burst10.deferred == 5, burst10.deferred)
check("allowed is zero after the partial burst", idle5.allowed == 0, idle5.allowed)

local empty = Tickbase.new({ maxAllowed = 16 })
local noBudget = empty:simulate(1)
check("zero allowed simulates no commands", noBudget.simulated == 0, noBudget.simulated)
check("zero allowed defers the requested command", noBudget.deferred == 1, noBudget.deferred)

local idle200 = Tickbase.new({ maxAllowed = 16 })
local stayedCapped = true
for _ = 1, 200 do
    idle200:onServerTick()
    if idle200.allowed > 16 then
        stayedCapped = false
    end
end
check("200 idle ticks remain clamped at 16", idle200.allowed == 16 and stayedCapped, idle200.allowed)

local zeroMaxRejected = not pcall(function()
    Tickbase.new({ maxAllowed = 0 })
end)
check("maxAllowed 0 is rejected", zeroMaxRejected)
local fractionalMaxRejected = not pcall(function()
    Tickbase.new({ maxAllowed = 2.5 })
end)
check("fractional maxAllowed is rejected", fractionalMaxRejected)

local readOnly = Tickbase.new({ maxAllowed = 16 })
local allowedWriteRejected = not pcall(function()
    readOnly.allowed = 3
end)
check("allowed is read-only", allowedWriteRejected and readOnly.allowed == 0)

print(string.format("tickbase: %d ok, %d fail", pass, fail))
os.exit(fail == 0 and 0 or 1)

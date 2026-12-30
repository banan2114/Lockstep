-- Deterministic command packet pacing. This module is plain Lua and has no Roblox dependencies.

local Pacer = {}
local Config

-- selene: allow(unscoped_variables)
local runningScript = script
if runningScript ~= nil then
    Config = require(runningScript.Parent.Config)
else
    -- selene: allow(unscoped_variables)
    Config = dofile("src/shared/Config.lua")
end

local function isInteger(value)
    return type(value) == "number" and value == math.floor(value)
end

local function requireInteger(value, name, minimum)
    assert(isInteger(value) and value >= minimum, name .. " must be an integer >= " .. minimum)
end

function Pacer.new(options)
    assert(type(options) == "table", "options must be a table")
    requireInteger(options.shift, "shift", 1)
    assert(
        options.shift <= Config.Net.MaxBatch,
        "shift must be <= Config.Net.MaxBatch (" .. Config.Net.MaxBatch .. ")"
    )
    requireInteger(options.choke, "choke", 0)
    requireInteger(options.maxChoke, "maxChoke", 0)

    local shift = options.shift
    local choke = options.choke
    local maxChoke = options.maxChoke
    local chokeClamped = choke > maxChoke
    if chokeClamped then
        choke = maxChoke
    end

    local pacer = { chokeClamped = chokeClamped }
    local nextTick = 1
    local immediateBuffer = {}
    local windowBuffer = {}

    function pacer:onTick(tick)
        assert(isInteger(tick), "tick must be an integer")
        assert(tick == nextTick, "ticks must be consecutive starting at 1")
        nextTick = nextTick + 1

        local packets = {}
        if choke == 0 then
            immediateBuffer[#immediateBuffer + 1] = tick
            while #immediateBuffer >= shift do
                packets[#packets + 1] = {
                    from = immediateBuffer[1],
                    to = immediateBuffer[shift],
                    count = shift,
                }
                for _ = 1, shift do
                    table.remove(immediateBuffer, 1)
                end
            end
            return packets
        end

        windowBuffer[#windowBuffer + 1] = tick
        if tick % choke ~= 0 then
            return packets
        end

        local completeCount = math.floor(#windowBuffer / shift) * shift
        for first = 1, completeCount, shift do
            packets[#packets + 1] = {
                from = windowBuffer[first],
                to = windowBuffer[first + shift - 1],
                count = shift,
            }
        end

        local remainderCount = #windowBuffer - completeCount
        if remainderCount > 0 then
            -- Send the short tail with this flush, never combining it with another window.
            packets[#packets + 1] = {
                from = windowBuffer[completeCount + 1],
                to = windowBuffer[#windowBuffer],
                count = remainderCount,
            }
        end
        windowBuffer = {}

        return packets
    end

    return pacer
end

return Pacer

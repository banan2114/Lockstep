-- Per-tick command budget for a bounded input queue; plain Lua only.

local CmdPump = {}

local function isInteger(value)
    return type(value) == "number" and value == math.floor(value)
end

function CmdPump.new(options)
    local maxPerTick = type(options) == "table" and options.maxPerTick or nil
    local queue = type(options) == "table" and options.queue or nil

    if maxPerTick ~= nil then
        assert(isInteger(maxPerTick) and maxPerTick >= 1, "maxPerTick must be an integer >= 1")
    end
    assert(
        type(queue) == "table" and type(queue.push) == "function" and type(queue.drain) == "function",
        "queue must be a CmdQueue instance"
    )
    assert(isInteger(maxPerTick) and maxPerTick >= 1, "maxPerTick must be an integer >= 1")

    local stats = { accepted = 0, dropped = 0, taken = 0 }
    local methods = {}
    local readOnlyStats = setmetatable({}, {
        __index = function(_, key)
            return stats[key]
        end,
        __newindex = function()
            error("stats is read-only", 2)
        end,
    })

    function methods.onBatch(_, cmds)
        local result = queue:push(cmds)
        stats.accepted = stats.accepted + result.accepted
        stats.dropped = stats.dropped + result.dropped
        return result
    end

    function methods.onTick(_, allowance)
        assert(isInteger(allowance) and allowance >= 0, "allowance must be an integer >= 0")
        local count = math.min(maxPerTick, allowance, queue.size)
        local commands = queue:drain(count)
        stats.taken = stats.taken + count
        return { taken = count, deferred = queue.size, commands = commands }
    end

    return setmetatable({}, {
        __index = function(_, key)
            if key == "stats" then
                return readOnlyStats
            end
            return methods[key]
        end,
        __newindex = function(_, key)
            if key == "stats" then
                error("stats is read-only", 2)
            end
            error(key .. " is read-only", 2)
        end,
    })
end

return CmdPump

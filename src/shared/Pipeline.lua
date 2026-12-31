-- Validates, queues, and budgets normalized commands; plain Lua only.

local Pipeline = {}

function Pipeline.new(options)
    local commands = type(options) == "table" and options.commands or nil
    local queue = type(options) == "table" and options.queue or nil
    local pump = type(options) == "table" and options.pump or nil
    local tickbase = type(options) == "table" and options.tickbase or nil

    assert(
        type(commands) == "table" and type(commands.validate) == "function" and type(commands.limits) == "function",
        "commands is required"
    )
    assert(
        type(queue) == "table" and type(queue.push) == "function" and type(queue.drain) == "function",
        "queue is required"
    )
    assert(
        type(pump) == "table" and type(pump.onBatch) == "function" and type(pump.onTick) == "function",
        "pump is required"
    )
    assert(
        type(tickbase) == "table"
            and type(tickbase.onServerTick) == "function"
            and type(tickbase.simulate) == "function",
        "tickbase is required"
    )

    local stats = { accepted = 0, dropped = 0, taken = 0, rejected = 0, stale = 0 }
    local methods = {}
    local readOnlyStats = setmetatable({}, {
        __index = function(_, key)
            return stats[key]
        end,
        __newindex = function()
            error("stats is read-only", 2)
        end,
    })

    function methods.submit(_, batch, state)
        local filtered = batch
        local stale = 0
        if type(batch) == "table" then
            filtered = {}
            local lastTick = type(state) == "table" and state.lastTick or 0
            for _, cmd in ipairs(batch) do
                if type(cmd) == "table" and type(cmd[1]) == "number" and cmd[1] <= lastTick then
                    stale = stale + 1
                else
                    filtered[#filtered + 1] = cmd
                end
            end
        end
        stats.stale = stats.stale + stale

        if stale > 0 and #filtered == 0 then
            stats.rejected = stats.rejected + 1
            return nil, "batch: all stale"
        end

        local clean, reason = commands.validate(filtered, state)
        if not clean then
            stats.rejected = stats.rejected + 1
            return nil, reason
        end

        local result = pump:onBatch(clean)
        stats.accepted = stats.accepted + result.accepted
        stats.dropped = stats.dropped + result.dropped
        result.stale = stale
        return result
    end

    methods["tick"] = function()
        tickbase:onServerTick()
        local result = pump:onTick(tickbase.allowed)
        tickbase:simulate(result.taken)
        stats.taken = stats.taken + result.taken
        return {
            commands = result.commands,
            taken = result.taken,
            deferred = result.deferred,
        }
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

return Pipeline

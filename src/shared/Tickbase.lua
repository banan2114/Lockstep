-- Deterministic server-tick allowance for command simulation; plain Lua only.

local Tickbase = {}

local function isInteger(value)
    return type(value) == "number" and value == math.floor(value)
end

function Tickbase.new(options)
    assert(type(options) == "table", "options must be a table")
    assert(isInteger(options.maxAllowed) and options.maxAllowed >= 1, "maxAllowed must be an integer >= 1")

    local maxAllowed = options.maxAllowed
    local allowed = 0
    local methods = {}

    function methods.onServerTick()
        if allowed < maxAllowed then
            allowed = allowed + 1
        end
    end

    function methods.simulate(_, wanted)
        assert(isInteger(wanted) and wanted >= 0, "wanted must be an integer >= 0")

        local simulated = math.min(wanted, allowed)
        allowed = allowed - simulated
        return {
            simulated = simulated,
            deferred = wanted - simulated,
        }
    end

    return setmetatable({}, {
        __index = function(_, key)
            if key == "allowed" then
                return allowed
            end
            return methods[key]
        end,
        __newindex = function(_, key)
            error(key .. " is read-only", 2)
        end,
    })
end

return Tickbase

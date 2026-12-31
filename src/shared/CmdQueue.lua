-- Bounded FIFO for normalized input commands; plain Lua only.

local CmdQueue = {}

local function isInteger(value)
    return type(value) == "number" and value == math.floor(value)
end

function CmdQueue.new(options)
    local maxDepth = type(options) == "table" and options.maxDepth or nil
    assert(isInteger(maxDepth) and maxDepth >= 1, "maxDepth must be an integer >= 1")

    local items = {}
    local size = 0
    local dropped = 0
    local methods = {}

    function methods.push(_, cmds)
        local accepted = #cmds
        local combined = {}
        for i = 1, size do
            combined[i] = items[i]
        end
        for i = 1, accepted do
            combined[size + i] = cmds[i]
        end

        local nextSize = math.min(size + accepted, maxDepth)
        local droppedNow = size + accepted - nextSize
        local nextItems = {}
        for i = droppedNow + 1, size + accepted do
            nextItems[#nextItems + 1] = combined[i]
        end

        items = nextItems
        size = nextSize
        dropped = dropped + droppedNow
        return { accepted = accepted - droppedNow, dropped = droppedNow }
    end

    function methods.drain(_, limit)
        assert(isInteger(limit) and limit >= 0, "limit must be an integer >= 0")
        local count = math.min(limit, size)
        local out = {}
        for i = 1, count do
            out[i] = items[i]
        end
        if count > 0 then
            local remaining = {}
            for i = count + 1, size do
                remaining[#remaining + 1] = items[i]
            end
            items = remaining
            size = size - count
        end
        return out
    end

    return setmetatable({}, {
        __index = function(_, key)
            if key == "size" then
                return size
            end
            if key == "dropped" then
                return dropped
            end
            return methods[key]
        end,
        __newindex = function(_, key)
            error(key .. " is read-only", 2)
        end,
    })
end

return CmdQueue

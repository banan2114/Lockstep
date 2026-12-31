-- Интерполяция снапшотов мира, не зависит от Roblox API и тестируется в Lua.
local Interp = {}

function Interp.new(capacity)
    return { capacity = capacity or 8, items = {} }
end

function Interp.push(buffer, snapshot)
    local items = buffer.items
    local tick = snapshot.simTick
    for i = #items, 1, -1 do
        if items[i].simTick == tick then
            items[i] = snapshot
            return
        end
    end
    items[#items + 1] = snapshot
    table.sort(items, function(a, b)
        return a.simTick < b.simTick
    end)
    while #items > buffer.capacity do
        table.remove(items, 1)
    end
end

function Interp.renderTick(latestSimTick, interpTicks, maxUnlagTicks)
    return math.max(latestSimTick - interpTicks, latestSimTick - maxUnlagTicks)
end

local function lerp(a, b, alpha)
    return a + (b - a) * alpha
end

function Interp.shortestYaw(a, b, alpha)
    local delta = (b - a + 180) % 360 - 180
    return (a + delta * alpha) % 360
end

function Interp.blend(a, b, alpha)
    alpha = math.max(0, math.min(1, alpha))
    local alive = b.alive
    if alpha < 0.5 then
        alive = a.alive
    end
    return {
        x = lerp(a.x, b.x, alpha),
        y = lerp(a.y, b.y, alpha),
        z = lerp(a.z, b.z, alpha),
        yaw = Interp.shortestYaw(a.yaw or 0, b.yaw or 0, alpha),
        alive = alive,
    }
end

function Interp.sample(buffer, id, tick)
    local items = buffer.items
    if #items == 0 then
        return nil
    end
    local before, after
    for _, snapshot in ipairs(items) do
        for _, entity in ipairs(snapshot.entities or {}) do
            if entity.id == id then
                if snapshot.simTick <= tick then
                    before = { tick = snapshot.simTick, entity = entity }
                end
                if snapshot.simTick >= tick and not after then
                    after = { tick = snapshot.simTick, entity = entity }
                end
                break
            end
        end
    end
    if #items == 1 then
        local only = items[1]
        for _, entity in ipairs(only.entities or {}) do
            if entity.id == id then
                return entity
            end
        end
        return nil
    end
    if not before then
        before = after
    end
    if not after then
        after = before
    end
    if not before or not after then
        return nil
    end
    if before.tick == after.tick then
        return before.entity
    end
    local alpha = (tick - before.tick) / (after.tick - before.tick)
    local result = Interp.blend(before.entity, after.entity, alpha)
    result.id = id
    return result
end

return Interp

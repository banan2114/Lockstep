-- Pure-Lua lag compensation helpers. Positions may be Roblox Vector3 values or plain tables.
local LagComp = {}

local EPSILON = 1e-9

local function coordinates(value)
    return value.X or value.x or value[1], value.Y or value.y or value[2], value.Z or value.z or value[3]
end

local function makePositionLike(template, x, y, z)
    if type(template) == "table" then
        if template.X ~= nil or template.Y ~= nil or template.Z ~= nil then
            return { X = x, Y = y, Z = z }
        end
        if template[1] ~= nil then
            return { x, y, z }
        end
        return { x = x, y = y, z = z }
    end
    if Vector3 and Vector3.new then
        return Vector3.new(x, y, z)
    end
    return nil
end

local function interpolatePosition(a, b, alpha)
    if type(a) ~= "table" then
        return a + (b - a) * alpha
    end
    local ax, ay, az = coordinates(a)
    local bx, by, bz = coordinates(b)
    return makePositionLike(a, ax + (bx - ax) * alpha, ay + (by - ay) * alpha, az + (bz - az) * alpha)
end

local function offsetPosition(position, offsetY)
    local x, y, z = coordinates(position)
    return makePositionLike(position, x, y + offsetY, z)
end

local function angleDelta(a, b)
    return (b - a + 180) % 360 - 180
end

function LagComp.new(capacity)
    assert(type(capacity) == "number" and capacity == math.floor(capacity) and capacity >= 1, "capacity must be >= 1")

    local tracks = {}
    local methods = {}

    function methods:record(id, tick, pos, yaw, alive)
        assert(id ~= nil, "id is required")
        assert(type(tick) == "number", "tick must be a number")
        local track = tracks[id]
        if not track then
            track = {}
            tracks[id] = track
        end

        local low, high = 1, #track
        while low <= high do
            local mid = math.floor((low + high) / 2)
            if track[mid].tick == tick then
                track[mid] = { tick = tick, pos = pos, yaw = yaw or 0, alive = alive ~= false }
                return
            elseif track[mid].tick < tick then
                low = mid + 1
            else
                high = mid - 1
            end
        end
        table.insert(track, low, { tick = tick, pos = pos, yaw = yaw or 0, alive = alive ~= false })
        while #track > capacity do
            table.remove(track, 1)
        end
    end

    function methods:sampleAt(id, tick)
        local track = tracks[id]
        if not track or #track == 0 then
            return nil
        end
        if tick < track[1].tick or tick > track[#track].tick then
            return nil
        end

        local low, high = 1, #track
        while low <= high do
            local mid = math.floor((low + high) / 2)
            local sample = track[mid]
            if sample.tick == tick then
                return { tick = sample.tick, pos = sample.pos, yaw = sample.yaw, alive = sample.alive }
            elseif sample.tick < tick then
                low = mid + 1
            else
                high = mid - 1
            end
        end

        local before, after = track[high], track[low]
        if not before or not after then
            return nil
        end
        local alpha = (tick - before.tick) / (after.tick - before.tick)
        local yaw = before.yaw + angleDelta(before.yaw, after.yaw) * alpha
        return {
            tick = tick,
            pos = interpolatePosition(before.pos, after.pos, alpha),
            yaw = yaw,
            alive = before.alive and after.alive,
        }
    end

    function methods:drop(id)
        tracks[id] = nil
    end

    function methods:ids()
        local ids = {}
        for id in pairs(tracks) do
            ids[#ids + 1] = id
        end
        return ids
    end

    function methods:oldest()
        local oldestTick
        for _, track in pairs(tracks) do
            if #track > 0 and (oldestTick == nil or track[1].tick < oldestTick) then
                oldestTick = track[1].tick
            end
        end
        return oldestTick
    end

    return setmetatable({}, {
        __index = methods,
        __newindex = function(_, key)
            error(key .. " is read-only", 2)
        end,
    })
end

function LagComp.clampTick(tick, now, maxTicks)
    local oldest = now - maxTicks
    if tick < oldest then
        return oldest
    elseif tick > now then
        return now
    end
    return tick
end

function LagComp.clampViewTick(viewTick, shotTick, maxUnlagTicks)
    local rawView = viewTick == nil and shotTick or viewTick
    local oldestAllowed = shotTick - maxUnlagTicks
    if rawView < oldestAllowed then
        return oldestAllowed, 1
    elseif rawView > shotTick then
        return shotTick, 1
    end
    return rawView, 0
end

function LagComp.rayBox(origin, direction, maxDistance, center, yaw, halfX, halfY, halfZ)
    local ox, oy, oz = coordinates(origin)
    local dx, dy, dz = coordinates(direction)
    local cx, cy, cz = coordinates(center)
    local radians = math.rad(yaw or 0)
    local cosine, sine = math.cos(radians), math.sin(radians)

    local relativeX, relativeY, relativeZ = ox - cx, oy - cy, oz - cz
    local localOriginX = cosine * relativeX + sine * relativeZ
    local localOriginZ = -sine * relativeX + cosine * relativeZ
    local localDirectionX = cosine * dx + sine * dz
    local localDirectionZ = -sine * dx + cosine * dz

    local tMin, tMax = 0, maxDistance
    local axes = {
        { localOriginX, localDirectionX, halfX },
        { relativeY, dy, halfY },
        { localOriginZ, localDirectionZ, halfZ },
    }
    for _, axis in ipairs(axes) do
        local originValue, directionValue, halfExtent = axis[1], axis[2], axis[3]
        if math.abs(directionValue) <= EPSILON then
            if originValue < -halfExtent or originValue > halfExtent then
                return nil
            end
        else
            local first = (-halfExtent - originValue) / directionValue
            local second = (halfExtent - originValue) / directionValue
            if first > second then
                first, second = second, first
            end
            if first > tMin then
                tMin = first
            end
            if second < tMax then
                tMax = second
            end
            if tMin > tMax then
                return nil
            end
        end
    end
    if tMax < 0 then
        return nil
    end
    return tMin
end

local function extents(halfExtents)
    local x = halfExtents.x or halfExtents.X or halfExtents[1]
    local y = halfExtents.y or halfExtents.Y or halfExtents[2]
    local z = halfExtents.z or halfExtents.Z or halfExtents[3]
    return x, y, z
end

local function pointOnRay(origin, direction, distance)
    if type(origin) ~= "table" then
        return origin + direction * distance
    end
    local ox, oy, oz = coordinates(origin)
    local dx, dy, dz = coordinates(direction)
    return makePositionLike(origin, ox + dx * distance, oy + dy * distance, oz + dz * distance)
end

function LagComp.resolve(history, shooterId, rewindTick, origin, direction, options)
    local opts = options or {}
    local confirmedTick = rewindTick
    local oldest = history:oldest()
    if oldest ~= nil and confirmedTick < oldest then
        return { targetId = nil, tick = confirmedTick, dist = nil, rejected = true }
    end

    local halfX, halfY, halfZ = extents(opts.halfExtents or { 0, 0, 0 })
    local headHalf = opts.headHalf or 0.8
    local range = opts.range or math.huge
    local bestTarget, bestDistance, bestHitbox

    for _, targetId in ipairs(history:ids()) do
        if targetId ~= shooterId then
            local sample = history:sampleAt(targetId, confirmedTick)
            if sample and sample.alive ~= false then
                local hitbox
                local distance
                if opts.intersect then
                    hitbox = opts.intersect(sample, origin, direction, range)
                    distance = hitbox and hitbox.distance or nil
                else
                    local bodyCenter = offsetPosition(sample.pos, halfY)
                    local bodyDistance =
                        LagComp.rayBox(origin, direction, range, bodyCenter, sample.yaw, halfX, halfY, halfZ)
                    local headCenter = offsetPosition(sample.pos, opts.headOffset or 0)
                    local headDistance =
                        LagComp.rayBox(origin, direction, range, headCenter, sample.yaw, headHalf, headHalf, headHalf)
                    distance = bodyDistance
                    if headDistance ~= nil and (distance == nil or headDistance < distance) then
                        distance = headDistance
                    end
                end
                if distance ~= nil and distance <= range and (bestDistance == nil or distance < bestDistance) then
                    local blocked = opts.los and opts.los(origin, pointOnRay(origin, direction, distance), shooterId)
                    if blocked ~= true then
                        bestTarget, bestDistance, bestHitbox = targetId, distance, hitbox
                    end
                end
            end
        end
    end

    return {
        targetId = bestTarget,
        tick = confirmedTick,
        dist = bestDistance,
        zone = bestHitbox and bestHitbox.zone or nil,
        armored = bestHitbox and bestHitbox.armored or false,
        rejected = false,
    }
end

return LagComp

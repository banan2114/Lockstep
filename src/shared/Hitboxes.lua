-- Зональные пересечения и серверный расчёт урона/бронеплиты.
local Hitboxes = {}

local MODULUS = 4294967296
local LCG_MULTIPLIER = 1664525
local LCG_INCREMENT = 1013904223

local function coordinates(value)
    return value.X or value.x or value[1], value.Y or value.y or value[2], value.Z or value.z or value[3]
end

local function offsetPosition(position, offset, yaw)
    local x, y, z = coordinates(position)
    local radians = math.rad(yaw or 0)
    local cosine, sine = math.cos(radians), math.sin(radians)
    local worldX = cosine * offset[1] - sine * offset[3]
    local worldZ = sine * offset[1] + cosine * offset[3]
    if type(position) == "table" then
        if position.X ~= nil or position.Y ~= nil or position.Z ~= nil then
            return { X = x + worldX, Y = y + offset[2], Z = z + worldZ }
        end
        return { x = x + worldX, y = y + offset[2], z = z + worldZ }
    end
    return position + Vector3.new(worldX, offset[2], worldZ)
end

function Hitboxes.intersect(origin, direction, sample, definitions, range, rayBox)
    local bestHit
    for index, definition in ipairs(definitions) do
        local distance = rayBox(
            origin,
            direction,
            range,
            offsetPosition(sample.pos, definition.Center, sample.yaw),
            sample.yaw,
            definition.Half[1],
            definition.Half[2],
            definition.Half[3]
        )
        if distance ~= nil and (not bestHit or distance < bestHit.distance) then
            bestHit = {
                zone = definition.Zone,
                distance = distance,
                armored = definition.Armored == true,
                hitboxIndex = index,
            }
        end
    end
    return bestHit
end

function Hitboxes.roll(seed)
    seed = math.floor(seed or 0) % MODULUS
    local nextSeed = (seed * LCG_MULTIPLIER + LCG_INCREMENT) % MODULUS
    return nextSeed % 100 + 1
end

local function falloffMultiplier(distance, falloff)
    if distance <= falloff.StartDistance then
        return 1
    end
    local span = falloff.EndDistance - falloff.StartDistance
    if span <= 0 or distance >= falloff.EndDistance then
        return falloff.MinMultiplier
    end
    local progress = (distance - falloff.StartDistance) / span
    return 1 - progress * (1 - falloff.MinMultiplier)
end

function Hitboxes.applyDamage(hit, seed, baseDamage, armorDurability, armorConfig, weaponConfig)
    local zoneMultiplier = weaponConfig.ZoneMultipliers[hit.zone] or 1
    if hit.zone == "Head" then
        zoneMultiplier = weaponConfig.HeadMultiplier
    end
    local falloff = falloffMultiplier(hit.distance, weaponConfig.Falloff)
    local damage = baseDamage * zoneMultiplier * falloff
    local durability = math.max(0, armorDurability or 0)
    local armorRoll
    local absorbed = 0

    if hit.armored and durability > 0 then
        armorRoll = Hitboxes.roll(seed)
        if armorRoll <= armorConfig.PlateChancePercent then
            absorbed = math.min(damage * armorConfig.AbsorbFraction, durability)
            damage = damage - absorbed
            durability = durability - absorbed
        end
    end

    return {
        damage = damage,
        durability = durability,
        armor = absorbed > 0 and "plate" or "none",
        armorRoll = armorRoll,
        absorbed = absorbed,
        falloff = falloff,
        multiplier = zoneMultiplier,
    }
end

return Hitboxes

local Config = dofile("src/shared/Config.lua")
local Hitboxes = dofile("src/shared/Hitboxes.lua")
local LagComp = dofile("src/shared/LagComp.lua")
local pass, fail = 0, 0

local function check(name, condition)
    if condition then
        pass = pass + 1
    else
        fail = fail + 1
        print("  FAIL " .. name)
    end
end

local definitions = Config.Combat.Hitboxes
local sample = { pos = { x = 0, y = 0, z = 0 }, yaw = 0, alive = true }
local rayDirection = { x = 0, y = 0, z = -1 }

local function zoneAt(x, y)
    local hit = Hitboxes.intersect(
        { x = x, y = y, z = 10 },
        rayDirection,
        sample,
        definitions,
        Config.Combat.Range,
        LagComp.rayBox
    )
    return hit and hit.zone or nil, hit
end

local requiredZones =
    { Head = false, Neck = false, Thorax = false, Stomach = false, Pelvis = false, Arm = false, Legs = false }
for _, definition in ipairs(definitions) do
    requiredZones[definition.Zone] = true
end
check(
    "all requested hitbox zones are configured",
    requiredZones.Head
        and requiredZones.Neck
        and requiredZones.Thorax
        and requiredZones.Stomach
        and requiredZones.Pelvis
        and requiredZones.Arm
        and requiredZones.Legs
)
check("head ray resolves Head", zoneAt(0, 4.6) == "Head")
check("neck ray resolves Neck", zoneAt(0, 3.5) == "Neck")
check("chest ray resolves Thorax", zoneAt(0, 2.75) == "Thorax")
check("abdomen ray resolves Stomach", zoneAt(0, 1.7) == "Stomach")
check("pelvis ray resolves Pelvis", zoneAt(0, 1.1) == "Pelvis")
check("arm ray resolves Arm", zoneAt(-1.05, 2.65) == "Arm")
check("leg ray resolves Legs", zoneAt(-0.42, 0.4) == "Legs")
local _, rotatedArm = zoneAt(-1.05, 2.65)
local rotatedSample = { pos = sample.pos, yaw = 90, alive = true }
local rotatedHit = Hitboxes.intersect(
    { x = 0, y = 2.65, z = 11.05 },
    rayDirection,
    rotatedSample,
    definitions,
    Config.Combat.Range,
    LagComp.rayBox
)
check("hitbox orientation follows historical yaw", rotatedHit ~= nil and rotatedHit.zone == "Arm")
check("arm hitbox remains a distinct configured part", rotatedArm ~= nil and rotatedArm.zone == "Arm")
check("ray outside all hitboxes misses", zoneAt(5, 2.75) == nil)
local history = LagComp.new(8)
history:record("shooter", 10, { x = -50, y = 0, z = 0 }, 0, true)
history:record("target", 10, sample.pos, sample.yaw, true)
local resolved = LagComp.resolve(history, "shooter", 10, { x = 0, y = 2.75, z = 10 }, rayDirection, {
    range = Config.Combat.Range,
    intersect = function(hitSample, origin, direction, range)
        return Hitboxes.intersect(origin, direction, hitSample, definitions, range, LagComp.rayBox)
    end,
})
check("lag compensation returns detailed zone hit", resolved.targetId == "target" and resolved.zone == "Thorax")
local _, expectedChestHit = zoneAt(0, 2.75)
check(
    "lag compensation zone uses nearest hit distance",
    resolved.dist ~= nil and expectedChestHit ~= nil and resolved.dist == expectedChestHit.distance
)

local _, headHit = zoneAt(0, 4.6)
local headDamage = Hitboxes.applyDamage(headHit, 1, Config.Weapon.Damage, 0, Config.Armor, Config.Weapon)
check("head zone uses configured head multiplier", headDamage.multiplier == Config.Weapon.HeadMultiplier)
local _, chestHit = zoneAt(0, 2.75)
local plateA =
    Hitboxes.applyDamage(chestHit, 1, Config.Weapon.Damage, Config.Armor.PlateDurability, Config.Armor, Config.Weapon)
local plateB =
    Hitboxes.applyDamage(chestHit, 1, Config.Weapon.Damage, Config.Armor.PlateDurability, Config.Armor, Config.Weapon)
check(
    "plate zone consumes configured durability on a successful roll",
    chestHit.armored and plateA.armor == "plate" and plateA.durability < Config.Armor.PlateDurability
)
check(
    "armor roll is deterministic for a command seed",
    plateA.armorRoll == plateB.armorRoll and plateA.durability == plateB.durability and plateA.damage == plateB.damage
)
local failedRoll =
    Hitboxes.applyDamage(chestHit, 2, Config.Weapon.Damage, Config.Armor.PlateDurability, Config.Armor, Config.Weapon)
check(
    "different command seed can miss the plate roll",
    failedRoll.armor == "none" and failedRoll.durability == Config.Armor.PlateDurability
)
local _, legHit = zoneAt(-0.42, 0.4)
local unarmored =
    Hitboxes.applyDamage(legHit, 1, Config.Weapon.Damage, Config.Armor.PlateDurability, Config.Armor, Config.Weapon)
check(
    "plate does not absorb damage outside its zones",
    not legHit.armored and unarmored.armor == "none" and unarmored.durability == Config.Armor.PlateDurability
)
check(
    "armor durability cannot go below zero",
    Hitboxes.applyDamage(chestHit, 1, Config.Weapon.Damage, 0, Config.Armor, Config.Weapon).durability == 0
)

local nearHit = { zone = "Thorax", distance = Config.Weapon.Falloff.StartDistance, armored = false }
local farHit = { zone = "Thorax", distance = Config.Weapon.Falloff.EndDistance, armored = false }
local nearDamage = Hitboxes.applyDamage(nearHit, 8, Config.Weapon.Damage, 0, Config.Armor, Config.Weapon)
local farDamage = Hitboxes.applyDamage(farHit, 8, Config.Weapon.Damage, 0, Config.Armor, Config.Weapon)
check("distance falloff lowers damage at range", farDamage.damage < nearDamage.damage)
check("falloff reaches configured minimum", farDamage.falloff == Config.Weapon.Falloff.MinMultiplier)
local beyondHit = { zone = "Thorax", distance = Config.Weapon.Falloff.EndDistance * 2, armored = false }
local beyondDamage = Hitboxes.applyDamage(beyondHit, 8, Config.Weapon.Damage, 0, Config.Armor, Config.Weapon)
check("falloff is clamped at minimum beyond end range", beyondDamage.falloff == Config.Weapon.Falloff.MinMultiplier)
check(
    "deterministic armor roll stays in configured percentage domain",
    Hitboxes.roll(0) >= 1 and Hitboxes.roll(0) <= 100
)

print(string.format("hitbox: %d ok, %d fail", pass, fail))
os.exit(fail == 0 and 0 or 1)

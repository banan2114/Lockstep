local Config = dofile("src/shared/Config.lua")
local Weapon = dofile("src/shared/Weapon.lua")
local pass, fail = 0, 0
local function check(name, condition)
    if condition then
        pass = pass + 1
    else
        fail = fail + 1
        print("  FAIL " .. name)
    end
end

local config = { MagSize = 30, Reserve = 90, ReloadTicks = 160, FireCooldownTicks = 8, Damage = 25, HeadMultiplier = 4 }
local weapon = Weapon.new(config)
check("starts with configured ammo", weapon.magazine == 30 and weapon.reserve == 90)
check("fire consumes one round", Weapon.fire(weapon, 1, config) and weapon.magazine == 29)
check("fire cooldown is tick-based", not Weapon.fire(weapon, 8, config) and Weapon.fire(weapon, 9, config))
weapon.magazine = 1
check("last round starts auto reload", Weapon.fire(weapon, 20, config) and weapon.reloadCompleteTick == 180)
check("cannot fire while auto-reloading", not Weapon.fire(weapon, 21, config))
Weapon.advance(weapon, 179, config)
check("auto reload waits full tick duration", weapon.magazine == 0 and weapon.reloadCompleteTick == 180)
Weapon.advance(weapon, 180, config)
check("auto reload transfers reserve on due tick", weapon.magazine == 30 and weapon.reserve == 60)
weapon.magazine = 10
check("manual reload starts", Weapon.beginReload(weapon, 200, config) and weapon.reloadCompleteTick == 360)
check("duplicate reload is rejected", not Weapon.beginReload(weapon, 201, config))
Weapon.advance(weapon, 360, config)
check("manual reload fills only missing rounds", weapon.magazine == 30 and weapon.reserve == 40)
weapon.magazine = 0
weapon.reserve = 0
check(
    "empty weapon without reserve cannot reload or fire",
    not Weapon.beginReload(weapon, 400, config) and not Weapon.fire(weapon, 400, config)
)
check(
    "head multiplier applies to configured base damage",
    Weapon.damage(true, config) == 100 and Weapon.damage(false, config) == 25
)
Weapon.reset(weapon, config, true)
check(
    "respawn reset restores loadout",
    weapon.magazine == 30 and weapon.reserve == 90 and weapon.reloadCompleteTick == nil
)

print(string.format("weapon: %d ok, %d fail", pass, fail))
os.exit(fail == 0 and 0 or 1)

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

local config = Config.Weapon
local weapon = Weapon.new(config)
check(
    "starts with configured ammo",
    weapon.magazine == Config.Weapon.MagSize and weapon.reserve == Config.Weapon.Reserve
)
check("fire consumes one round", Weapon.fire(weapon, 1, config) and weapon.magazine == Config.Weapon.MagSize - 1)
local cooldownReadyTick = 1 + Config.Weapon.FireCooldownTicks
check(
    "fire cooldown is tick-based",
    not Weapon.fire(weapon, cooldownReadyTick - 1, config) and Weapon.fire(weapon, cooldownReadyTick, config)
)
weapon.magazine = 1
local autoReloadTick = 20
local autoReloadCompleteTick = autoReloadTick + Config.Weapon.ReloadTicks
check(
    "last round starts auto reload",
    Weapon.fire(weapon, autoReloadTick, config) and weapon.reloadCompleteTick == autoReloadCompleteTick
)
check("cannot fire while auto-reloading", not Weapon.fire(weapon, autoReloadTick + 1, config))
Weapon.advance(weapon, autoReloadCompleteTick - 1, config)
check(
    "auto reload waits full tick duration",
    weapon.magazine == 0 and weapon.reloadCompleteTick == autoReloadCompleteTick
)
Weapon.advance(weapon, autoReloadCompleteTick, config)
check(
    "auto reload transfers reserve on due tick",
    weapon.magazine == Config.Weapon.MagSize and weapon.reserve == Config.Weapon.Reserve - Config.Weapon.MagSize
)
weapon.magazine = 10
local manualReloadTick = 200
local manualReloadCompleteTick = manualReloadTick + Config.Weapon.ReloadTicks
check(
    "manual reload starts",
    Weapon.beginReload(weapon, manualReloadTick, config) and weapon.reloadCompleteTick == manualReloadCompleteTick
)
check("duplicate reload is rejected", not Weapon.beginReload(weapon, manualReloadTick + 1, config))
Weapon.advance(weapon, manualReloadCompleteTick, config)
check(
    "manual reload fills only missing rounds",
    weapon.magazine == Config.Weapon.MagSize
        and weapon.reserve == Config.Weapon.Reserve - Config.Weapon.MagSize - (Config.Weapon.MagSize - 10)
)
weapon.magazine = 0
weapon.reserve = 0
check(
    "empty weapon without reserve cannot reload or fire",
    not Weapon.beginReload(weapon, 400, config) and not Weapon.fire(weapon, 400, config)
)
check(
    "head multiplier applies to configured base damage",
    Weapon.damage(true, config) == Config.Weapon.Damage * Config.Weapon.HeadMultiplier
        and Weapon.damage(false, config) == Config.Weapon.Damage
)
Weapon.reset(weapon, config, true)
check(
    "respawn reset restores loadout",
    weapon.magazine == Config.Weapon.MagSize
        and weapon.reserve == Config.Weapon.Reserve
        and weapon.reloadCompleteTick == nil
)

print(string.format("weapon: %d ok, %d fail", pass, fail))
os.exit(fail == 0 and 0 or 1)

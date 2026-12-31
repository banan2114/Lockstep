-- Тик-логика магазина, перезарядки и урона.
local Weapon = {}

function Weapon.new(config)
    return {
        magazine = config.MagSize,
        reserve = config.Reserve,
        reloadStartTick = nil,
        reloadCompleteTick = nil,
        nextFireTick = 0,
        lastShotTick = nil,
        recoilPitch = 0,
        recoilYaw = 0,
        lastSpreadTick = nil,
    }
end

function Weapon.reset(weapon, config, loaded)
    weapon.magazine = loaded and config.MagSize or 0
    weapon.reserve = loaded and config.Reserve or 0
    weapon.reloadStartTick = nil
    weapon.reloadCompleteTick = nil
    weapon.nextFireTick = 0
    weapon.lastShotTick = nil
    weapon.recoilPitch = 0
    weapon.recoilYaw = 0
    weapon.lastSpreadTick = nil
end

function Weapon.beginReload(weapon, tick, config)
    if weapon.reloadCompleteTick or weapon.magazine >= config.MagSize or weapon.reserve <= 0 then
        return false
    end
    weapon.reloadStartTick = tick
    weapon.reloadCompleteTick = tick + config.ReloadTicks
    return true
end

function Weapon.advance(weapon, tick, config)
    if weapon.reloadCompleteTick and tick >= weapon.reloadCompleteTick then
        local needed = config.MagSize - weapon.magazine
        local moved = math.min(needed, weapon.reserve)
        weapon.magazine = weapon.magazine + moved
        weapon.reserve = weapon.reserve - moved
        weapon.reloadStartTick = nil
        weapon.reloadCompleteTick = nil
    end
    if weapon.magazine == 0 and weapon.reserve > 0 and not weapon.reloadCompleteTick then
        Weapon.beginReload(weapon, tick, config)
    end
end

function Weapon.fire(weapon, tick, config)
    Weapon.advance(weapon, tick, config)
    if weapon.reloadCompleteTick or tick < weapon.nextFireTick or weapon.magazine <= 0 then
        return false
    end
    weapon.magazine = weapon.magazine - 1
    weapon.nextFireTick = tick + config.FireCooldownTicks
    weapon.lastShotTick = tick
    if weapon.magazine == 0 then
        Weapon.beginReload(weapon, tick, config)
    end
    return true
end

function Weapon.damage(isHeadshot, config)
    return config.Damage * (isHeadshot and config.HeadMultiplier or 1)
end

return Weapon

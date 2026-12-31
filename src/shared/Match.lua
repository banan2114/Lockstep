-- Чистая логика здоровья, счёта и тик-таймера респавна.
local Match = {}

local function resetWeapon(state, config, loaded)
    local weapon = state.weapon
    if not weapon then
        return
    end
    local settings = config.Weapon or {}
    weapon.magazine = loaded and (settings.MagSize or 0) or 0
    weapon.reserve = loaded and (settings.Reserve or 0) or 0
    weapon.reloadCompleteTick = nil
    weapon.reloadStartTick = nil
    weapon.nextFireTick = 0
    weapon.lastShotTick = nil
    weapon.recoilPitch = 0
    weapon.recoilYaw = 0
    weapon.lastSpreadTick = nil
end

function Match.new(config)
    local weapon = { magazine = 0, reserve = 0, nextFireTick = 0, recoilPitch = 0, recoilYaw = 0 }
    local state = {
        health = config.Match.Health,
        alive = true,
        kills = 0,
        deaths = 0,
        respawnAtTick = nil,
        spawnPending = false,
        weapon = weapon,
    }
    resetWeapon(state, config, true)
    return state
end

function Match.resetWeapon(state, config, loaded)
    resetWeapon(state, config, loaded == true)
end

function Match.damage(state, amount, tick, config)
    if not state.alive or type(amount) ~= "number" or amount <= 0 then
        return false
    end
    state.health = math.max(0, state.health - amount)
    if state.health > 0 then
        return false
    end
    state.health = 0
    state.alive = false
    state.deaths = state.deaths + 1
    state.respawnAtTick = tick + config.Match.RespawnTicks
    Match.resetWeapon(state, config, false)
    return true
end

function Match.awardKill(state)
    state.kills = state.kills + 1
    return state.kills
end

function Match.respawn(state, tick, config)
    if state.alive or state.respawnAtTick == nil or tick < state.respawnAtTick then
        return false
    end
    state.health = config.Match.Health
    state.alive = true
    state.respawnAtTick = nil
    state.spawnPending = true
    Match.resetWeapon(state, config, true)
    return true
end

return Match

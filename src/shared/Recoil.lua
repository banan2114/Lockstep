-- Отдача отдельно от spread; все изменения идут только на фиксированных тиках.
local Recoil = {}
local MODULUS = 4294967296
local LCG_MULTIPLIER = 1664525
local LCG_INCREMENT = 1013904223

function Recoil.newState()
    return { pitch = 0, yaw = 0, lastShotTick = nil, lastUpdateTick = nil }
end

function Recoil.reset(state, tick)
    state.pitch = 0
    state.yaw = 0
    state.lastShotTick = nil
    state.lastUpdateTick = tick
    return state
end

local function recoverAxis(value, recovery)
    if value > 0 then
        return math.max(0, value - recovery)
    elseif value < 0 then
        return math.min(0, value + recovery)
    end
    return 0
end

function Recoil.advance(state, tick, config, tickRate)
    if state.lastUpdateTick ~= nil then
        local elapsedTicks = math.max(0, tick - state.lastUpdateTick)
        if state.lastShotTick and tick - state.lastShotTick >= config.RecoilResetTicks then
            state.pitch = 0
            state.yaw = 0
        else
            local recovery = config.RecoilRecovery * elapsedTicks / tickRate
            state.pitch = recoverAxis(state.pitch, recovery)
            state.yaw = recoverAxis(state.yaw, recovery)
        end
    end
    state.lastUpdateTick = tick
    return state
end

function Recoil.fire(state, seed, tick, config)
    state.pitch = math.min(config.RecoilMaxPitch, state.pitch + config.RecoilPitch)
    seed = math.floor(seed or 0) % MODULUS
    local nextSeed = (seed * LCG_MULTIPLIER + LCG_INCREMENT) % MODULUS
    local yawSign = nextSeed % 2 == 0 and -1 or 1
    state.yaw = math.max(-config.RecoilMaxYaw, math.min(config.RecoilMaxYaw, state.yaw + config.RecoilYaw * yawSign))
    state.lastShotTick = tick
    state.lastUpdateTick = tick
    return state
end

return Recoil

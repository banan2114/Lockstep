-- Детерминированный LCG-разброс и серийная отдача, общий для клиента и сервера.
local Spread = {}
local MODULUS = 4294967296
local LCG_MULTIPLIER = 1664525
local LCG_INCREMENT = 1013904223
local GAUSSIAN_SCALE = math.sqrt(6)

local function nextUnit(seed)
    local nextSeed = (seed * LCG_MULTIPLIER + LCG_INCREMENT) % MODULUS
    return nextSeed, nextSeed / MODULUS
end

local function gaussian(seed)
    local first
    seed, first = nextUnit(seed)
    local second
    seed, second = nextUnit(seed)
    return seed, (first + second - 1) * GAUSSIAN_SCALE
end

local function clamp(value, limit)
    return math.max(-limit, math.min(limit, value))
end

function Spread.newState()
    return { recoilPitch = 0, recoilYaw = 0, lastSpreadTick = nil }
end

function Spread.reset(state)
    state.recoilPitch = 0
    state.recoilYaw = 0
    state.lastSpreadTick = nil
end

function Spread.calculate(seed, movement, settings, state, tick)
    state = state or Spread.newState()
    movement = movement or {}
    if state.lastSpreadTick and tick - state.lastSpreadTick >= 8 then
        Spread.reset(state)
    end

    local spreadDegrees = settings.SpreadDegrees.Stand
    if movement.ducked then
        spreadDegrees = settings.SpreadDegrees.Duck
    elseif movement.moving then
        spreadDegrees = settings.SpreadDegrees.Move
    end

    seed = math.floor(seed or 0) % MODULUS
    local spreadPitch
    seed, spreadPitch = gaussian(seed)
    local spreadYaw
    seed, spreadYaw = gaussian(seed)
    spreadPitch = clamp(spreadPitch * spreadDegrees, spreadDegrees * 2)
    spreadYaw = clamp(spreadYaw * spreadDegrees, spreadDegrees * 2)

    local recoilPitch = state.recoilPitch or 0
    local recoilYaw = state.recoilYaw or 0
    local yawDirection = spreadYaw < 0 and -1 or 1
    if spreadYaw == 0 then
        yawDirection = seed % 2 == 0 and -1 or 1
    end

    state.recoilPitch = recoilPitch + settings.RecoilPitch
    state.recoilYaw = recoilYaw + settings.RecoilYaw * yawDirection
    state.lastSpreadTick = tick

    return {
        pitch = spreadPitch + recoilPitch,
        yaw = spreadYaw + recoilYaw,
        spreadPitch = spreadPitch,
        spreadYaw = spreadYaw,
        spreadDegrees = spreadDegrees,
        pellets = settings.StandPellets,
    }
end

return Spread

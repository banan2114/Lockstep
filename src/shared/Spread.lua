-- Детерминированный LCG-разброс; не содержит и не изменяет состояние отдачи.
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
    return (first + second - 1) * GAUSSIAN_SCALE, seed
end

function Spread.movementState(movement)
    if movement and movement.ducked then
        return "duck"
    elseif movement and movement.moving then
        return "move"
    end
    return "stand"
end

function Spread.movementStateFromVelocity(velocity, ducked)
    local horizontalSpeed = math.sqrt(velocity.X * velocity.X + velocity.Z * velocity.Z)
    if ducked then
        return "duck", horizontalSpeed
    elseif horizontalSpeed > 0 then
        return "move", horizontalSpeed
    end
    return "stand", horizontalSpeed
end

function Spread.movementFromVelocity(velocity, ducked)
    local state, horizontalSpeed = Spread.movementStateFromVelocity(velocity, ducked)
    return { moving = state == "move", ducked = state == "duck", state = state }, horizontalSpeed
end

function Spread.calculate(seed, movement, settings, tick)
    movement = movement or {}
    local state = movement.state or Spread.movementState(movement)
    local spreadDegrees = settings.SpreadDegrees.Stand
    if state == "duck" then
        spreadDegrees = settings.SpreadDegrees.Duck
    elseif state == "move" then
        spreadDegrees = settings.SpreadDegrees.Move
    end

    seed = math.floor(seed or 0) % MODULUS
    local randomSeed = seed
    local spreadPitch, nextSeed = gaussian(seed)
    local spreadYaw = gaussian(nextSeed)
    spreadPitch = spreadPitch * spreadDegrees
    spreadYaw = spreadYaw * spreadDegrees

    local magnitude = math.sqrt(spreadPitch * spreadPitch + spreadYaw * spreadYaw)
    if magnitude > spreadDegrees then
        local scale = spreadDegrees / magnitude
        spreadPitch = spreadPitch * scale
        spreadYaw = spreadYaw * scale
        magnitude = spreadDegrees
    end

    return {
        pitch = spreadPitch,
        yaw = spreadYaw,
        spreadPitch = spreadPitch,
        spreadYaw = spreadYaw,
        magnitude = magnitude,
        spreadDegrees = spreadDegrees,
        pellets = settings.StandPellets,
        seed = randomSeed,
        tick = tick,
        state = state,
    }
end

return Spread

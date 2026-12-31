-- Deterministic viewmodel animation math; all time inputs are simulation ticks.
local Viewmodel = {}

function Viewmodel.idleSway(tick, tickRate, periodSeconds, amplitudeDegrees)
    local cycleTicks = tickRate * periodSeconds
    return math.sin(tick * (2 * math.pi / cycleTicks)) * amplitudeDegrees
end

function Viewmodel.bob(speed, elapsedSeconds, speedPerCycle, amplitude)
    if speed <= 0 then
        return 0
    end
    local frequency = speed / speedPerCycle
    return math.sin(elapsedSeconds * frequency * 2 * math.pi) * amplitude
end

function Viewmodel.recoil(tick, shotTick, config)
    if not shotTick then
        return 0, 0
    end
    local age = tick - shotTick
    if age < 0 or age >= config.RecoilKickTicks + config.RecoilReturnTicks then
        return 0, 0
    end
    local strength
    if age <= config.RecoilKickTicks then
        strength = age / config.RecoilKickTicks
    else
        strength = 1 - (age - config.RecoilKickTicks) / config.RecoilReturnTicks
    end
    return config.RecoilBack * strength, config.RecoilKickDegrees * strength
end

function Viewmodel.reload(tick, reloadStartTick, ammo, config)
    local emptySlide = ammo <= 0 and config.EmptySlideBack or 0
    if not reloadStartTick then
        return {
            active = false,
            magazineY = 0,
            magazineVisible = true,
            replacementY = 0,
            replacementVisible = false,
            slideZ = emptySlide,
        }
    end

    local age = tick - reloadStartTick
    if age < 0 or age >= config.ReloadTicks then
        return {
            active = false,
            magazineY = 0,
            magazineVisible = true,
            replacementY = 0,
            replacementVisible = false,
            slideZ = emptySlide,
        }
    end

    local result = {
        active = true,
        magazineY = 0,
        magazineVisible = false,
        replacementY = -config.EmptyMagazineOffset,
        replacementVisible = false,
        slideZ = emptySlide,
    }
    if age < config.ReloadDropTicks then
        result.magazineVisible = true
        result.magazineY = -config.EmptyMagazineOffset * age / config.ReloadDropTicks
    elseif age >= config.ReloadInsertStartTick and age < config.ReloadInsertEndTick then
        result.replacementVisible = true
        local progress = (age - config.ReloadInsertStartTick)
            / (config.ReloadInsertEndTick - config.ReloadInsertStartTick)
        result.replacementY = -config.EmptyMagazineOffset * (1 - progress)
    elseif age >= config.ReloadRackStartTick and age < config.ReloadRackStartTick + config.ReloadRackTicks then
        local rackAge = age - config.ReloadRackStartTick
        local halfRack = config.ReloadRackTicks / 2
        local progress = rackAge <= halfRack and rackAge / halfRack or 1 - (rackAge - halfRack) / halfRack
        result.replacementVisible = true
        result.replacementY = 0
        result.slideZ = config.ReloadSlideDistance * progress
    elseif age >= config.ReloadInsertEndTick then
        result.replacementVisible = true
        result.replacementY = 0
    end
    return result
end

function Viewmodel.clampScale(value, config)
    return math.max(config.ViewmodelScaleMin, math.min(config.ViewmodelScaleMax, value))
end

return Viewmodel

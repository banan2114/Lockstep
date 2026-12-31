-- Общее преобразование углов камеры/команды в единое направление луча.
local View = {}

function View.clampPitch(pitch, settings)
    return math.max(settings.PitchMin, math.min(settings.PitchMax, pitch))
end

function View.direction(yawDegrees, pitchDegrees)
    local yaw = math.rad(yawDegrees)
    local pitch = math.rad(pitchDegrees)
    local cosinePitch = math.cos(pitch)
    return {
        x = -math.sin(yaw) * cosinePitch,
        y = math.sin(pitch),
        z = -math.cos(yaw) * cosinePitch,
    }
end

return View

-- Детерминированная симуляция движения. Один и тот же код гоняют сервер и клиент:
-- сервер как истину, клиент как предсказание. Любая ветка, завязанная на время/рандом,
-- здесь запрещена — иначе предсказание и истина разъедутся.

local Sim = {}

local EPS = 1e-4

local function accelerate(vel, wishX, wishZ, wishSpeed, accel, dt)
    local current = vel.X * wishX + vel.Z * wishZ
    local add = wishSpeed - current
    if add <= 0 then
        return vel
    end
    local accelSpeed = accel * dt * wishSpeed
    if accelSpeed > add then
        accelSpeed = add
    end
    return Vector3.new(vel.X + accelSpeed * wishX, vel.Y, vel.Z + accelSpeed * wishZ)
end

-- ctx: { trace(origin, dir) -> {position, normal, distance} | nil, cfg = Config }
-- state: { pos, vel, yaw, grounded }  (мутируется на месте)
function Sim.step(state, cmd, ctx)
    local cfg = ctx.cfg.Move
    local dt = 1 / ctx.cfg.Net.Tick

    local fwd = cmd[2] or 0
    local str = cmd[3] or 0
    local buttons = cmd[4] or 0
    if cmd[5] then
        state.yaw = math.rad(cmd[5])
    end

    -- соглашение Roblox: yaw 0 -> взгляд в -Z
    local cy, sy = math.cos(state.yaw), math.sin(state.yaw)
    local fx, fz = -sy, -cy -- forward
    local rx, rz = cy, -sy -- right = forward x up
    local wishX = fx * fwd + rx * str
    local wishZ = fz * fwd + rz * str
    local len = math.sqrt(wishX * wishX + wishZ * wishZ)
    if len > 1 then
        wishX, wishZ = wishX / len, wishZ / len
    elseif len < EPS then
        wishX, wishZ = 0, 0
    end

    local ducked = (buttons % 4) >= 2 -- бит DUCK
    state.ducked = ducked
    local speed = cfg.RunSpeed * (ducked and cfg.DuckScale or 1)

    if state.grounded then
        -- трение
        local sp = math.sqrt(state.vel.X * state.vel.X + state.vel.Z * state.vel.Z)
        if sp > EPS then
            local drop = sp * cfg.Friction * dt
            local scale = (sp - drop) / sp
            if scale < 0 then
                scale = 0
            end
            state.vel = Vector3.new(state.vel.X * scale, state.vel.Y, state.vel.Z * scale)
        end
        state.vel = accelerate(state.vel, wishX, wishZ, speed, cfg.WalkAccel, dt)
        state.vel = Vector3.new(state.vel.X, state.vel.Y - cfg.Gravity * dt, state.vel.Z)
        if (buttons % 2) == 1 then
            state.vel = Vector3.new(state.vel.X, cfg.JumpVelocity, state.vel.Z)
            state.grounded = false
        end
    else
        -- воздух: прибавка ограничена, иначе surf превращается в телепорт
        local before = Vector3.new(state.vel.X, 0, state.vel.Z)
        local after = accelerate(state.vel, wishX, wishZ, speed, cfg.AirAccel, dt)
        local dx, dz = after.X - before.X, after.Z - before.Z
        local d = math.sqrt(dx * dx + dz * dz)
        if d > cfg.AirSpeedCap * dt then
            local k = (cfg.AirSpeedCap * dt) / d
            after = Vector3.new(before.X + dx * k, after.Y, before.Z + dz * k)
        end
        state.vel = Vector3.new(after.X, after.Y - cfg.Gravity * dt, after.Z)
    end

    local delta = state.vel * dt

    -- горизонталь отдельно от вертикали: иначе пол «съедает» шаг вперёд
    local flat = Vector3.new(delta.X, 0, delta.Z)
    local wall = ctx.trace(state.pos, flat)
    if wall and wall.normal.Y <= cfg.MaxSlopeCos then
        local into = state.vel:Dot(wall.normal)
        if into < 0 then
            state.vel = state.vel - wall.normal * into
        end
        flat = wall.normal * 0.001
    end

    state.pos = state.pos + flat
    state.pos = Vector3.new(state.pos.X, state.pos.Y + delta.Y, state.pos.Z)

    -- вертикаль: пол ищем вниз, включая допуск на ступеньку
    local up = cfg.StepUp
    local probe = math.max(cfg.StepDown, -delta.Y + cfg.StepDown)
    local ground = ctx.trace(state.pos + Vector3.new(0, up, 0), Vector3.new(0, -(probe + up), 0))
    if ground and ground.normal.Y >= cfg.MaxSlopeCos and delta.Y <= 0 then
        state.pos = ground.position + Vector3.new(0, 0.001, 0)
        if state.vel.Y < 0 then
            state.vel = Vector3.new(state.vel.X, 0, state.vel.Z)
        end
        state.grounded = true
    elseif delta.Y <= 0 then
        state.grounded = false
    end

    return state
end

return Sim

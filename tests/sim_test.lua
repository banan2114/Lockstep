-- Прогон симуляции движения без Roblox: Vector3-заглушка + плоский пол.
-- Проверяем не «красиво ли», а три вещи: разгон упирается в RunSpeed,
-- прыжок возвращает на землю, и воздушный прирост не превышает AirSpeedCap.

local V = {}
V.__index = V
local function vec(x, y, z)
    return setmetatable({ X = x, Y = y, Z = z }, V)
end
V.zero = vec(0, 0, 0)
function V.__add(a, b)
    return vec(a.X + b.X, a.Y + b.Y, a.Z + b.Z)
end
function V.__sub(a, b)
    return vec(a.X - b.X, a.Y - b.Y, a.Z - b.Z)
end
function V.__mul(a, b)
    if type(a) == "number" then
        return vec(a * b.X, a * b.Y, a * b.Z)
    end
    if type(b) == "number" then
        return vec(a.X * b, a.Y * b, a.Z * b)
    end
    return vec(a.X * b.X, a.Y * b.Y, a.Z * b.Z)
end
function V:Dot(o)
    return self.X * o.X + self.Y * o.Y + self.Z * o.Z
end
V.__index = function(t, k)
    if k == "Magnitude" then
        return math.sqrt(t.X ^ 2 + t.Y ^ 2 + t.Z ^ 2)
    end
    return V[k]
end
-- selene: allow(unscoped_variables, unused_variable)
Vector3 = { new = vec, zero = V.zero } -- глобал нужен: его читает Sim.lua

local Config = dofile("src/shared/Config.lua")
local Sim = dofile("src/shared/Sim.lua")
local pass, fail = 0, 0
local function check(name, cond, extra)
    if cond then
        pass = pass + 1
    else
        fail = fail + 1
        print("  FAIL " .. name .. (extra and (" : " .. tostring(extra)) or ""))
    end
end

-- плоский пол на y=0
local function trace(origin, dir)
    local endY = origin.Y + dir.Y
    if dir.Y < 0 and endY <= 0 then
        return { position = vec(origin.X, 0, origin.Z), normal = vec(0, 1, 0), distance = origin.Y }
    end
    return nil
end

local cfg = Config
local st = { pos = vec(0, 0, 0), vel = vec(0, 0, 0), yaw = 0, grounded = true }

-- Одна секунда вперёд (yaw 0 -> -Z)
for i = 1, 64 do
    Sim.step(st, { i, 1, 0, 0, 0 }, { cfg = cfg, trace = trace })
end
local speed = (vec(st.vel.X, 0, st.vel.Z)).Magnitude
check("run speed ~ RunSpeed", math.abs(speed - Config.Move.RunSpeed) < 2, speed)
check("one second displacement <= 23 studs", math.abs(st.pos.Z) <= 23, st.pos.Z)
check("moved forward -Z", st.pos.Z < -10, st.pos.Z)

local duck = { pos = vec(0, 0, 0), vel = vec(0, 0, 0), yaw = 0, grounded = true }
for i = 1, 128 do
    Sim.step(duck, { i, 1, 0, 2, 0 }, { cfg = cfg, trace = trace })
end
check("duck state tracked", duck.ducked == true)
check("duck speed scaled", (vec(duck.vel.X, 0, duck.vel.Z)).Magnitude <= Config.Move.RunSpeed * 0.4 + 1)

-- прыжок
local before = st.pos.Y
Sim.step(st, { 129, 0, 0, 1, 0 }, { cfg = cfg, trace = trace })
check("jumped", st.pos.Y > before)
local jumpHeight = st.pos.Y - before
for i = 130, 200 do
    Sim.step(st, { i, 0, 0, 0, 0 }, { cfg = cfg, trace = trace })
    jumpHeight = math.max(jumpHeight, st.pos.Y - before)
end
check("jump height <= 5 studs", jumpHeight <= 5, jumpHeight)
check("landed back", st.grounded and math.abs(st.pos.Y) < 0.01, st.pos.Y)

-- воздух: разгон не больше AirSpeedCap за тик
local air = { pos = vec(0, 50, 0), vel = vec(0, 0, 0), yaw = 0, grounded = false }
for i = 1, 64 do
    Sim.step(air, { i, 1, 0, 0, 0 }, {
        cfg = cfg,
        trace = function()
            return nil
        end,
    })
end
local airSpeed = (vec(air.vel.X, 0, air.vel.Z)).Magnitude
check("air cap holds", airSpeed <= Config.Move.AirSpeedCap + 1e-3, airSpeed)

-- клиент не может разогнаться, стоя на месте (нулевой ввод)
local idle = { pos = vec(0, 0, 0), vel = vec(200, 0, 0), yaw = 0, grounded = true }
for i = 1, 128 do
    Sim.step(idle, { i, 0, 0, 0, 0 }, { cfg = cfg, trace = trace })
end
check("friction stops idle", (vec(idle.vel.X, 0, idle.vel.Z)).Magnitude < 1)

local floorY = 0
local function robloxTrace(origin, dir)
    local endY = origin.Y + dir.Y
    if dir.Y < 0 and origin.Y > floorY and endY <= floorY then
        return { position = vec(origin.X, floorY, origin.Z), normal = vec(0, 1, 0), distance = origin.Y - floorY }
    end
    return nil
end
check("floor ray starting inside geometry misses", robloxTrace(vec(0, -0.01, 0), vec(0, -1, 0)) == nil)
check("floor ray from above that crosses hits", robloxTrace(vec(0, 0.5, 0), vec(0, -1, 0)) ~= nil)

local surface = { pos = vec(0, 1, 0), vel = vec(0, -52, 0), yaw = 0, grounded = false }
for i = 1, 5 do
    Sim.step(surface, { i, 0, 0, 0, 0 }, { cfg = Config, trace = robloxTrace })
    if surface.grounded then
        break
    end
end
check(
    "feet on surface ground within five steps",
    surface.grounded and surface.pos.Y >= 0 and surface.pos.Y < 0.01,
    surface.pos.Y
)

local falling = { pos = vec(0, 50, 0), vel = vec(0, 0, 0), yaw = 0, grounded = false }
for i = 1, 100 do
    Sim.step(falling, { i, 0, 0, 0, 0 }, { cfg = Config, trace = robloxTrace })
    if falling.grounded then
        break
    end
end
check(
    "fall from height lands on floor",
    falling.grounded and falling.pos.Y >= 0 and falling.pos.Y < 0.01,
    falling.pos.Y
)

local stableGround = { pos = vec(0, 0, 0), vel = vec(0, 0, 0), yaw = 0, grounded = true }
for i = 1, 10 do
    Sim.step(stableGround, { i, 0, 0, 0, 0 }, { cfg = Config, trace = robloxTrace })
end
check(
    "standing grounded does not drift down",
    stableGround.grounded and stableGround.pos.Y >= 0 and stableGround.pos.Y < 0.01
)

print(string.format("sim: %d ok, %d fail", pass, fail))
os.exit(fail == 0 and 0 or 1)

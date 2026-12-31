local Interp = dofile("src/shared/Interp.lua")
local pass, fail = 0, 0
local function check(name, condition)
    if condition then
        pass = pass + 1
    else
        fail = fail + 1
        print("  FAIL " .. name)
    end
end
local function snapshot(tick, x, yaw, id)
    return {
        simTick = tick,
        entities = { { id = id, x = x, y = 0, z = 0, yaw = yaw, alive = true } },
    }
end

local id = "player"
local a, b = { x = 0, y = 0, z = 0, yaw = 0, alive = true }, { x = 10, y = 4, z = -2, yaw = 90, alive = true }
check("alpha zero", Interp.blend(a, b, 0).x == 0 and Interp.blend(a, b, 0).yaw == 0)
check("alpha half", Interp.blend(a, b, 0.5).x == 5 and Interp.blend(a, b, 0.5).y == 2)
check("alpha one", Interp.blend(a, b, 1).x == 10 and Interp.blend(a, b, 1).yaw == 90)
check("alpha clamps at one", Interp.blend(a, b, 2).x == 10)
local yaw = Interp.shortestYaw(350, 10, 0.5)
check("shortest yaw through zero", math.abs(yaw) < 1e-6 or math.abs(yaw - 360) < 1e-6)

local interpolation = Interp.new(8)
Interp.push(interpolation, snapshot(0, 0, 350, id))
Interp.push(interpolation, snapshot(2, 10, 10, id))
check("sample alpha zero", Interp.sample(interpolation, id, 0).x == 0)
check("sample alpha half", Interp.sample(interpolation, id, 1).x == 5)
check("sample alpha one", Interp.sample(interpolation, id, 2).x == 10)

local single = Interp.new(8)
Interp.push(single, snapshot(12, 7, 25, id))
local only = Interp.sample(single, id, 4)
check("single snapshot returned directly", only and only.x == 7 and only.yaw == 25)

local buffer = Interp.new(8)
for tick = 1, 12 do
    Interp.push(buffer, snapshot(tick, tick, 0, id))
end
check("ring buffer caps at eight", #buffer.items == 8 and buffer.items[1].simTick == 5)
check("overflow sampling safe", Interp.sample(buffer, id, 8).x == 8)
check("no extrapolation beyond latest", Interp.sample(buffer, id, 99).x == 12)
check("render tick clamps to unlag window", Interp.renderTick(30, 20, 13) == 17)
check("normal render tick uses interpolation delay", Interp.renderTick(30, 4, 13) == 26)

print(string.format("interp: %d ok, %d fail", pass, fail))
os.exit(fail == 0 and 0 or 1)

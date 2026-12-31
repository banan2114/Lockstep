local Config = dofile("src/shared/Config.lua")
local Audio = dofile("src/shared/Audio.lua")
local pass, fail = 0, 0
local function check(name, condition)
    if condition then
        pass = pass + 1
    else
        fail = fail + 1
        print("  FAIL " .. name)
    end
end
local sounds = Config.Audio
local steps = {}
check(
    "moving grounded player steps immediately",
    Audio.stepDue(steps, 0, true, 5, sounds.StepTicks, sounds.StepSpeedThreshold)
)
check("no repeat before 22 ticks", not Audio.stepDue(steps, 21, true, 5, sounds.StepTicks, sounds.StepSpeedThreshold))
check(
    "moving grounded step repeats on tick 22",
    Audio.stepDue(steps, 22, true, 5, sounds.StepTicks, sounds.StepSpeedThreshold)
)
local still = {}
check(
    "standing still produces no footsteps",
    not Audio.stepDue(still, 0, true, 0, sounds.StepTicks, sounds.StepSpeedThreshold)
)
check(
    "airborne movement produces no footsteps",
    not Audio.stepDue(still, 22, false, 5, sounds.StepTicks, sounds.StepSpeedThreshold)
)
check("shot pitch is read from config", Audio.pitch(sounds.Shot) == 2.4)
check("hitmark pitch is read from config", Audio.pitch(sounds.Hitmark) == 1.6)
check("all sound IDs are local Roblox assets", Audio.hasOnlyLocalAssets(sounds))
local pool = Audio.newPool({ Shot = sounds.Shot }, 2)
local first = Audio.acquire(pool, "Shot")
local second = Audio.acquire(pool, "Shot")
local countBefore = #pool.slots.Shot
check("pool capacity is bounded", first ~= nil and second ~= nil and Audio.acquire(pool, "Shot") == nil)
check("release reuses pooled sound slot", Audio.release(first) and Audio.acquire(pool, "Shot") == first)
check("pool size does not grow during playback", #pool.slots.Shot == countBefore)
check(
    "volume multiplies master and user setting",
    math.abs(Audio.volume(sounds.Footstep, sounds.MasterVolume, 0.5) - 0.14) < 1e-9
)
print(string.format("audio: %d ok, %d fail", pass, fail))
os.exit(fail == 0 and 0 or 1)

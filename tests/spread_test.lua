local Config = dofile("src/shared/Config.lua")
local Spread = dofile("src/shared/Spread.lua")
local pass, fail = 0, 0
local function check(name, condition)
    if condition then
        pass = pass + 1
    else
        fail = fail + 1
        print("  FAIL " .. name)
    end
end
local settings = Config.Weapon.Spread

local serverState = Spread.newState()
local clientState = Spread.newState()
local serverOffset = Spread.calculate(123456789, { moving = false }, settings, serverState, 10)
local clientOffset = Spread.calculate(123456789, { moving = false }, settings, clientState, 10)
check("same seed matches client and server pitch", serverOffset.pitch == clientOffset.pitch)
check("same seed matches client and server yaw", serverOffset.yaw == clientOffset.yaw)

local other = Spread.calculate(123456790, { moving = false }, settings, Spread.newState(), 10)
check(
    "different seed changes spread",
    other.spreadPitch ~= serverOffset.spreadPitch or other.spreadYaw ~= serverOffset.spreadYaw
)
local standing = Spread.calculate(77, { moving = false }, settings, Spread.newState(), 1)
local moving = Spread.calculate(77, { moving = true }, settings, Spread.newState(), 1)
local ducked = Spread.calculate(77, { moving = true, ducked = true }, settings, Spread.newState(), 1)
check("moving spread amplitude exceeds standing", moving.spreadDegrees > standing.spreadDegrees)
check("duck spread takes precedence over movement", ducked.spreadDegrees == settings.SpreadDegrees.Duck)
check("standing spread uses configured value", standing.spreadDegrees == settings.SpreadDegrees.Stand)
check("moving pitch bounded by twice spread", math.abs(moving.spreadPitch) <= settings.SpreadDegrees.Move * 2)
check("moving yaw bounded by twice spread", math.abs(moving.spreadYaw) <= settings.SpreadDegrees.Move * 2)
check("duck pitch bounded by twice spread", math.abs(ducked.spreadPitch) <= settings.SpreadDegrees.Duck * 2)
check("duck yaw bounded by twice spread", math.abs(ducked.spreadYaw) <= settings.SpreadDegrees.Duck * 2)
check("configured pellet count returned", standing.pellets == 1)

local series = Spread.newState()
Spread.calculate(99, { moving = false }, settings, series, 100)
check("recoil accumulates in a firing series", series.recoilPitch == settings.RecoilPitch)
local sevenTickGap = Spread.calculate(99, { moving = false }, settings, series, 107)
check("series remains during fewer than eight idle ticks", sevenTickGap.pitch ~= sevenTickGap.spreadPitch)
local eightTickGap = Spread.calculate(99, { moving = false }, settings, series, 115)
check(
    "series resets after eight idle ticks",
    eightTickGap.pitch == eightTickGap.spreadPitch and series.recoilPitch == settings.RecoilPitch
)
Spread.reset(series)
check(
    "explicit reset clears series state",
    series.recoilPitch == 0 and series.recoilYaw == 0 and series.lastSpreadTick == nil
)

print(string.format("spread: %d ok, %d fail", pass, fail))
os.exit(fail == 0 and 0 or 1)

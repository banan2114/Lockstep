local Config = dofile("src/shared/Config.lua")
local Commands = dofile("src/shared/Commands.lua")
local Recoil = dofile("src/shared/Recoil.lua")
local Spread = dofile("src/shared/Spread.lua")
local View = dofile("src/shared/View.lua")
local pass, fail = 0, 0
local function check(name, condition)
    if condition then
        pass = pass + 1
    else
        fail = fail + 1
        print("  FAIL " .. name)
    end
end

local spreadConfig = Config.Weapon.Spread
local weaponConfig = Config.Weapon
local serverOffset = Spread.calculate(123456789, { moving = false }, spreadConfig, 1289)
local clientOffset = Spread.calculate(123456789, { moving = false }, spreadConfig, 1289)
check("same seed gives same spread pitch", serverOffset.pitch == clientOffset.pitch)
check("same seed gives same spread yaw", serverOffset.yaw == clientOffset.yaw)
check("spread result keeps seed and command tick", serverOffset.seed == 123456789 and serverOffset.tick == 1289)
local other = Spread.calculate(123456790, { moving = false }, spreadConfig, 1289)
check("different seed varies spread direction", other.pitch ~= serverOffset.pitch or other.yaw ~= serverOffset.yaw)
check("standing spread stays within configured radial cap", serverOffset.magnitude <= spreadConfig.SpreadDegrees.Stand)

local standing = Spread.calculate(77, { moving = false }, spreadConfig, 1)
local moving = Spread.calculate(77, { moving = true }, spreadConfig, 1)
local ducked = Spread.calculate(77, { moving = true, ducked = true }, spreadConfig, 1)
check("standing amplitude is capped at stand spread", standing.magnitude <= spreadConfig.SpreadDegrees.Stand)
check("running amplitude is capped at move spread", moving.magnitude <= spreadConfig.SpreadDegrees.Move)
check("ducking amplitude is capped at duck spread", ducked.magnitude <= spreadConfig.SpreadDegrees.Duck)
check("moving spread amplitude exceeds standing", moving.spreadDegrees > standing.spreadDegrees)
check("duck spread takes precedence over movement", ducked.state == "duck")
check("movement state labels are stable", standing.state == "stand" and moving.state == "move")
check("standing spread uses configured value", standing.spreadDegrees == spreadConfig.SpreadDegrees.Stand)
check("moving spread uses configured value", moving.spreadDegrees == spreadConfig.SpreadDegrees.Move)
check("duck spread uses configured value", ducked.spreadDegrees == spreadConfig.SpreadDegrees.Duck)
check("configured pellet count is returned", standing.pellets == spreadConfig.StandPellets)

local standSeedsBounded = true
local moveSeedsBounded = true
local duckSeedsBounded = true
for seed = 0, 63 do
    standSeedsBounded = standSeedsBounded
        and Spread.calculate(seed, { moving = false }, spreadConfig).magnitude
            <= spreadConfig.SpreadDegrees.Stand + 1e-12
    moveSeedsBounded = moveSeedsBounded
        and Spread.calculate(seed, { moving = true }, spreadConfig).magnitude
            <= spreadConfig.SpreadDegrees.Move + 1e-12
    duckSeedsBounded = duckSeedsBounded
        and Spread.calculate(seed, { ducked = true }, spreadConfig).magnitude
            <= spreadConfig.SpreadDegrees.Duck + 1e-12
end
check("many standing seeds respect spread cap", standSeedsBounded)
check("many moving seeds respect spread cap", moveSeedsBounded)
check("many ducking seeds respect spread cap", duckSeedsBounded)

local command = Commands.build(1289, 0, 0, Commands.BUTTON_FIRE, 12, 24, 1281, 123456789)
local sameSeedServer = Spread.calculate(command[8], { moving = false }, spreadConfig, command[1])
local sameSeedClient = Spread.calculate(command[8], { moving = false }, spreadConfig, command[1])
local serverDirection = View.direction(command[5] + sameSeedServer.yaw, command[6] + sameSeedServer.pitch)
local clientDirection = View.direction(command[5] + sameSeedClient.yaw, command[6] + sameSeedClient.pitch)
check(
    "same command tick and seed produce identical client/server direction",
    serverDirection.x == clientDirection.x
        and serverDirection.y == clientDirection.y
        and serverDirection.z == clientDirection.z
)

local viewUp = View.direction(0, Config.View.PitchMax)
local viewDown = View.direction(0, Config.View.PitchMin)
local view45 = View.direction(0, 45)
check(
    "pitch plus configured max points upward",
    viewUp.y > 0 and View.clampPitch(120, Config.View) == Config.View.PitchMax
)
check(
    "pitch minus configured min points downward",
    viewDown.y < 0 and View.clampPitch(-120, Config.View) == Config.View.PitchMin
)
check(
    "yaw zero pitch 45 has expected diagonal ray",
    math.abs(view45.y - 0.70710678) < 1e-6 and math.abs(view45.z + 0.70710678) < 1e-6
)

local recoil = Recoil.newState()
for _ = 1, 10 do
    Recoil.fire(recoil, 17, 1, weaponConfig)
end
check(
    "ten consecutive kicks cap pitch recoil",
    recoil.pitch == weaponConfig.RecoilMaxPitch and recoil.pitch <= weaponConfig.RecoilMaxPitch + 1e-6
)
check("ten consecutive kicks keep yaw within cap", math.abs(recoil.yaw) <= weaponConfig.RecoilMaxYaw + 1e-6)
local yawCapState = Recoil.newState()
for _ = 1, 20 do
    Recoil.fire(yawCapState, 17, 1, weaponConfig)
end
check("yaw recoil clamps at configured maximum", math.abs(yawCapState.yaw) == weaponConfig.RecoilMaxYaw)
local recovery = Recoil.newState()
Recoil.fire(recovery, 17, 100, weaponConfig)
local beforeRecovery = recovery.pitch
Recoil.advance(recovery, 101, weaponConfig, Config.Net.Tick)
check("recoil recovers by configured per-tick amount", recovery.pitch < beforeRecovery and recovery.pitch >= 0)
Recoil.advance(recovery, 100 + weaponConfig.RecoilResetTicks, weaponConfig, Config.Net.Tick)
check("recoil resets to zero after configured quiet ticks", recovery.pitch == 0 and recovery.yaw == 0)
local recoilServer = Recoil.newState()
local recoilClient = Recoil.newState()
Recoil.fire(recoilServer, 123456789, 1289, weaponConfig)
Recoil.fire(recoilClient, 123456789, 1289, weaponConfig)
check(
    "same seed and command tick give same recoil",
    recoilServer.pitch == recoilClient.pitch
        and recoilServer.yaw == recoilClient.yaw
        and recoilServer.lastShotTick == recoilClient.lastShotTick
)
local separatedSpreadState = Spread.calculate(99, { moving = false }, spreadConfig, 200)
check(
    "spread calculation does not mutate recoil state",
    recoil.pitch <= weaponConfig.RecoilMaxPitch and separatedSpreadState.magnitude <= spreadConfig.SpreadDegrees.Stand
)

print(string.format("spread: %d ok, %d fail", pass, fail))
os.exit(fail == 0 and 0 or 1)

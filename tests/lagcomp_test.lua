local LagComp = dofile("src/shared/LagComp.lua")
local pass, fail = 0, 0

local function check(name, condition)
    if condition then
        pass = pass + 1
    else
        fail = fail + 1
        print("  FAIL " .. name)
    end
end

local function vec(x, y, z)
    return { x = x, y = y, z = z }
end

local history = LagComp.new(4)
history:record("a", 1, vec(0, 0, 0), 0, true)
history:record("a", 3, vec(4, 2, 0), 90, true)
local middle = history:sampleAt("a", 2)
check("linear position interpolation", middle ~= nil and middle.pos.x == 2 and middle.pos.y == 1)
check("angle interpolation", middle ~= nil and middle.yaw == 45)
local wrapHistory = LagComp.new(4)
wrapHistory:record("wrap", 1, vec(0, 0, 0), 170, true)
wrapHistory:record("wrap", 3, vec(0, 0, 0), -170, true)
local wrapped = wrapHistory:sampleAt("wrap", 2)
check("yaw interpolates across wrap", wrapped ~= nil and math.abs(wrapped.yaw) == 180)
check("no extrapolation before oldest", history:sampleAt("a", 0) == nil)
check("no extrapolation after newest", history:sampleAt("a", 4) == nil)

history:record("a", 2, vec(3, 1, 0), 30, false)
local replaced = history:sampleAt("a", 2)
check("same tick replaces sample", replaced ~= nil and replaced.pos.x == 3 and replaced.alive == false)
history:record("a", 5, vec(5, 0, 0), 0, true)
history:record("a", 6, vec(6, 0, 0), 0, true)
check("capacity evicts oldest", history:sampleAt("a", 1) == nil and history:sampleAt("a", 2) ~= nil)
check("oldest tick", history:oldest() == 2)
history:drop("a")
check("drop removes track", history:sampleAt("a", 2) == nil and history:oldest() == nil)

check("clamp old rewind", LagComp.clampTick(1, 20, 10) == 10)
check("clamp future tick", LagComp.clampTick(25, 20, 10) == 20)
check("keep in-range tick", LagComp.clampTick(15, 20, 10) == 15)

local hit = LagComp.rayBox(vec(0, 0, 0), vec(0, 0, -1), 20, vec(0, 0, -5), 0, 1, 1, 1)
check("ray hits axis aligned box", hit ~= nil and math.abs(hit - 4) < 1e-6)
check("ray misses box", LagComp.rayBox(vec(0, 0, 0), vec(0, 0, -1), 20, vec(5, 0, -5), 0, 1, 1, 1) == nil)
check("parallel ray outside slab", LagComp.rayBox(vec(2, 0, 0), vec(0, 0, -1), 20, vec(0, 0, -5), 0, 1, 1, 1) == nil)
check("ray starts inside box", LagComp.rayBox(vec(0, 0, -5), vec(1, 0, 0), 20, vec(0, 0, -5), 0, 1, 1, 1) == 0)
check("ray respects range", LagComp.rayBox(vec(0, 0, 0), vec(0, 0, -1), 3, vec(0, 0, -5), 0, 1, 1, 1) == nil)
local rotatedHit = LagComp.rayBox(vec(0, 0, 0), vec(0, 0, -1), 20, vec(0, 0, -5), 90, 2, 1, 0.5)
check("oriented box slab hit", rotatedHit ~= nil)
local rotatedMiss = LagComp.rayBox(vec(1.5, 0, 0), vec(0, 0, -1), 20, vec(0, 0, -5), 90, 2, 1, 0.5)
check("oriented box rotates side extents", rotatedMiss == nil)

local combat = LagComp.new(16)
combat:record("shooter", 10, vec(0, 0, 0), 0, true)
combat:record("far", 10, vec(0, 0, -12), 0, true)
combat:record("near", 10, vec(0, 0, -7), 0, true)
combat:record("dead", 10, vec(0, 0, -4), 0, false)
combat:record("shooter", 2, vec(0, 0, 0), 0, true)
combat:record("far", 2, vec(0, 0, -12), 0, true)
combat:record("near", 2, vec(0, 0, -7), 0, true)
combat:record("dead", 2, vec(0, 0, -4), 0, false)
local options = {
    maxTicks = 8,
    range = 30,
    halfExtents = { 1, 3, 1 },
    headOffset = 4.5,
    headHalf = 0.8,
}
local result = LagComp.resolve(combat, "shooter", 10, 10, vec(0, 3, 0), vec(0, 0, -1), options)
check("nearest live target wins", result.targetId == "near" and result.tick == 10)
local blocked = LagComp.resolve(combat, "shooter", 10, 10, vec(0, 3, 0), vec(0, 0, -1), {
    maxTicks = 8,
    range = 30,
    halfExtents = { 1, 3, 1 },
    headOffset = 4.5,
    headHalf = 0.8,
    los = function()
        return true
    end,
})
check("LOS wall rejects hit", blocked.targetId == nil)
local clear = LagComp.resolve(combat, "shooter", 40, 10, vec(0, 3, 0), vec(0, 0, -1), options)
check("future shot clamps to now", clear.tick == 10 and clear.targetId == "near")
local rewound = LagComp.resolve(combat, "shooter", -50, 10, vec(0, 3, 0), vec(0, 0, -1), options)
check("old shot clamps to rewind floor", rewound.tick == 2)
local outside = LagComp.resolve(combat, "shooter", 10, 10, vec(0, 3, 0), vec(0, 0, -1), {
    maxTicks = 8,
    range = 2,
    halfExtents = { 1, 3, 1 },
    headOffset = 4.5,
    headHalf = 0.8,
})
check("resolve respects weapon range", outside.targetId == nil)

local movingHistory = LagComp.new(64)
local shotTick = 100
movingHistory:record("shooter", shotTick, vec(0, 0, 0), 0, true)
movingHistory:record("target", shotTick, vec(0, 0, -10), 0, true)
movingHistory:record("shooter", shotTick + 40, vec(100, 0, 0), 0, true)
movingHistory:record("target", shotTick + 40, vec(0, 0, -10), 0, true)
local ownAtShot = movingHistory:sampleAt("shooter", shotTick)
local historicalOrigin = vec(ownAtShot.pos.x, ownAtShot.pos.y + 4.5, ownAtShot.pos.z)
local rewindOptions = {
    maxTicks = 192,
    range = 30,
    halfExtents = { 1, 3, 1 },
    headOffset = 4.5,
    headHalf = 0.8,
}
local historicalShot =
    LagComp.resolve(movingHistory, "shooter", shotTick, shotTick + 40, historicalOrigin, vec(0, 0, -1), rewindOptions)
local currentOriginShot =
    LagComp.resolve(movingHistory, "shooter", shotTick, shotTick + 40, vec(100, 4.5, 0), vec(0, 0, -1), rewindOptions)
check("shooter origin rewinds and hits", historicalShot.targetId == "target" and historicalShot.tick == shotTick)
check("current shooter origin misses historical target", currentOriginShot.targetId == nil)

local expiredHistory = LagComp.new(4)
for tick = shotTick + 37, shotTick + 40 do
    expiredHistory:record("shooter", tick, vec(100, 0, 0), 0, true)
    expiredHistory:record("target", tick, vec(0, 0, -10), 0, true)
end
local expiredOwn = expiredHistory:sampleAt("shooter", shotTick)
local expiredResolve =
    LagComp.resolve(expiredHistory, "shooter", shotTick, shotTick + 40, vec(100, 4.5, 0), vec(0, 0, -1), rewindOptions)
check("missing shooter history rejects rewind", expiredOwn == nil and expiredResolve.rejected == true)

local commandHistory = LagComp.new(8)
for tick = 100, 102 do
    commandHistory:record("player", tick, vec(tick, 0, 0), 0, true)
end
check("clamp preserves command tick", LagComp.clampTick(101, 101, 192) == 101)
local commandSample = commandHistory:sampleAt("player", 101)
check(
    "command history samples exact tick",
    commandSample ~= nil and commandSample.tick == 101 and commandSample.pos.x == 101
)
local olderShot = LagComp.resolve(commandHistory, "player", 50, 50, vec(0, 0, 0), vec(0, 0, -1), {
    maxTicks = 192,
})
check("shot older than command ring is rejected", olderShot ~= nil and olderShot.rejected == true)

print(string.format("lagcomp: %d ok, %d fail", pass, fail))
os.exit(fail == 0 and 0 or 1)

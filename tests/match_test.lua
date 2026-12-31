local Config = dofile("src/shared/Config.lua")
local Match = dofile("src/shared/Match.lua")
local pass, fail = 0, 0
local function check(name, condition)
    if condition then
        pass = pass + 1
    else
        fail = fail + 1
        print("  FAIL " .. name)
    end
end

local config = {
    Match = { Health = 100, RespawnTicks = 96, ScoreLimit = 25 },
    Weapon = { MagSize = 30, Reserve = 90 },
}
local victim = Match.new(config)
local killer = Match.new(config)
check("starts alive at configured health", victim.alive and victim.health == 100)
check("starts with zero deaths and kills", victim.deaths == 0 and victim.kills == 0)
check("nonlethal damage reduces health", not Match.damage(victim, 40, 10, config) and victim.health == 60)
check("lethal damage changes alive to dead", Match.damage(victim, 80, 20, config) and not victim.alive)
check("health clamps to zero", victim.health == 0)
check("death increments only once", victim.deaths == 1 and not Match.damage(victim, 10, 21, config))
check("respawn scheduled from death tick", victim.respawnAtTick == 116)
check("death empties current weapon", victim.weapon.magazine == 0 and victim.weapon.reserve == 0)
check("not respawned before due tick", not Match.respawn(victim, 115, config) and not victim.alive)
check("respawn succeeds at due tick", Match.respawn(victim, 116, config) and victim.alive)
check("respawn restores health and clears timer", victim.health == 100 and victim.respawnAtTick == nil)
check(
    "respawn sets spawn flag and reloads weapon",
    victim.spawnPending and victim.weapon.magazine == 30 and victim.weapon.reserve == 90
)
check("kill score increments", Match.awardKill(killer) == 1 and killer.kills == 1)
check("score limit remains configured", Config.Match.ScoreLimit == 25)

print(string.format("match: %d ok, %d fail", pass, fail))
os.exit(fail == 0 and 0 or 1)

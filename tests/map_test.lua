local Config = dofile("src/shared/Config.lua")
local pass, fail = 0, 0
local function check(name, condition)
    if condition then
        pass = pass + 1
    else
        fail = fail + 1
        print("  FAIL " .. name)
    end
end
local map = Config.Map
check("arena enabled", map.Enabled == true)
check("half size config", map.HalfSize == 200)
check("floor is 400 square", map.Floor.Size[1] == 400 and map.Floor.Size[3] == 400)
check("floor top at zero", map.Floor.Position[2] + map.Floor.Size[2] / 2 == 0)
check("four walls", #map.Walls == 4)
check("walls height configured", map.Walls[1].Size[2] == 40 and map.Walls[4].Size[2] == 40)
check("eight configured cover boxes", #map.Covers[1].Positions + #map.Covers[2].Positions == 8)
check(
    "large cover dimensions",
    map.Covers[1].Size[1] == 20 and map.Covers[1].Size[2] == 10 and map.Covers[1].Size[3] == 20
)
check(
    "small cover dimensions",
    map.Covers[2].Size[1] == 30 and map.Covers[2].Size[2] == 8 and map.Covers[2].Size[3] == 6
)
check("large covers symmetric", map.Covers[1].Positions[1][1] == -map.Covers[1].Positions[2][1])
check("small covers symmetric", map.Covers[2].Positions[1][1] == -map.Covers[2].Positions[2][1])
check(
    "opposite team spawn points",
    #map.SpawnPoints == 2 and map.SpawnPoints[1].Team == 1 and map.SpawnPoints[2].Team == 2
)
check(
    "four one-stud stairs configured",
    #map.Stairs.Positions == 4 and map.Stairs.Positions[4][2] - map.Stairs.Positions[3][2] == 1
)

local file = assert(io.open("src/server/Map.lua", "r"))
local source = file:read("*a")
file:close()
local onlyTupleIndices = true
for literal in source:gmatch("%f[%d]%d+") do
    local value = tonumber(literal)
    if value > 3 then
        onlyTupleIndices = false
    end
end
check("map geometry has no numeric literals outside tuple indices", onlyTupleIndices)

print(string.format("map: %d ok, %d fail", pass, fail))
os.exit(fail == 0 and 0 or 1)

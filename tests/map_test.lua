local Config = dofile("src/shared/Config.lua")
local map = Config.Map
local pass, fail = 0, 0
local function check(name, condition)
    if condition then
        pass = pass + 1
    else
        fail = fail + 1
        print("  FAIL " .. name)
    end
end
local byName = {}
for _, item in ipairs(map.Parts) do
    byName[item.Name] = item
end
check("arena enabled", map.Enabled == true)
check("arena floor is 260 square", map.Floor.Size[1] == 260 and map.Floor.Size[3] == 260)
check("floor top is zero", map.Floor.Position[2] + map.Floor.Size[2] / 2 == 0)
check("at least 60 configured arena parts", #map.Parts + #map.SpawnPoints >= 60)
local allDimensionsConfigured = true
for _, item in ipairs(map.Parts) do
    allDimensionsConfigured = allDimensionsConfigured
        and #item.Size == 3
        and #item.Position == 3
        and item.Material ~= nil
        and item.Color ~= nil
end
check("all arena geometry has config dimensions and material", allDimensionsConfigured)
check(
    "central building roof has configured 60 by 60 footprint",
    byName.BuildingRoof.Size[1] == 60 and byName.BuildingRoof.Size[3] == 60
)
check(
    "building has four passage lintels",
    byName.NorthPassageLintel ~= nil
        and byName.SouthPassageLintel ~= nil
        and byName.WestPassageLintel ~= nil
        and byName.EastPassageLintel ~= nil
)
local ramps, accents, barrels, pillars, crates = 0, 0, 0, 0, 0
for _, item in ipairs(map.Parts) do
    if string.sub(item.Name, 1, 4) == "Ramp" and item.Shape == "WedgePart" then
        ramps = ramps + 1
    elseif string.sub(item.Name, 1, 10) == "RampAccent" then
        accents = accents + 1
    elseif string.sub(item.Name, 1, 6) == "Barrel" then
        barrels = barrels + 1
        check("barrel uses metal", item.Material == "Metal")
    elseif string.sub(item.Name, 1, 6) == "Pillar" then
        pillars = pillars + 1
    elseif string.sub(item.Name, 1, 10) == "CoverCrate" then
        crates = crates + 1
    end
end
check("four concrete ramps", ramps == 4)
check("eight neon ramp edge accents", accents == 8)
check("six metal barrels", barrels == 6)
check("four columns", pillars == 4)
check("eight configured cover crates", crates == 8)
check(
    "two catwalk decks and four rails",
    byName.CatwalkWestDeck ~= nil
        and byName.CatwalkEastDeck ~= nil
        and byName.CatwalkWestRailFront ~= nil
        and byName.CatwalkWestRailBack ~= nil
        and byName.CatwalkEastRailFront ~= nil
        and byName.CatwalkEastRailBack ~= nil
)
check(
    "two opposite colored team spawns",
    #map.SpawnPoints == 2
        and map.SpawnPoints[1].Team ~= map.SpawnPoints[2].Team
        and map.SpawnPoints[1].Color[1] > map.SpawnPoints[1].Color[3]
        and map.SpawnPoints[2].Color[3] > map.SpawnPoints[2].Color[1]
)
check("configured atmosphere", map.Lighting.Atmosphere.Density == 0.3)
check(
    "configured bloom and color grade",
    map.Lighting.Bloom.Intensity == 0.6 and map.Lighting.ColorCorrection.Contrast == 0.15
)
local projectFile = assert(io.open("default.project.json", "r"))
local projectSource = projectFile:read("*a")
projectFile:close()
check(
    "Future lighting is configured in Rojo, not in runtime Lua",
    projectSource:find('"Technology": "Future"', 1, true) ~= nil
)

local mapBuilder = dofile("src/server/Map.lua")
local technologyWrites = 0
local technologyProbeAttempted = false
local mockLighting = setmetatable({
    FindFirstChildOfClass = function(self)
        -- Simulate the engine rejecting a legacy runtime Technology assignment.
        if not technologyProbeAttempted then
            technologyProbeAttempted = true
            self.Technology = "Future"
        end
        return nil
    end,
}, {
    __newindex = function(target, key, value)
        if key == "Technology" then
            technologyWrites = technologyWrites + 1
            error("Technology is read-only")
        end
        rawset(target, key, value)
    end,
})
local function mockInstance(className)
    local object = { ClassName = className }
    function object:SetAttribute(name, value)
        self[name] = value
    end
    function object:Destroy()
        self.destroyed = true
    end
    return object
end
local frameMeta
frameMeta = {
    __mul = function()
        return setmetatable({}, frameMeta)
    end,
}
local mockRuntime
mockRuntime = {
    Instance = { new = mockInstance },
    Vector3 = {
        new = function(x, y, z)
            return { x = x, y = y, z = z }
        end,
    },
    Color3 = {
        new = function(r, g, b)
            return { r = r, g = g, b = b }
        end,
    },
    CFrame = {
        new = function()
            return setmetatable({}, frameMeta)
        end,
        Angles = function()
            return setmetatable({}, frameMeta)
        end,
    },
    PhysicalProperties = {
        new = function()
            return {}
        end,
    },
    Enum = {
        Material = setmetatable({}, {
            __index = function(_, name)
                return name
            end,
        }),
        PartType = { Cylinder = "Cylinder" },
    },
    workspace = {
        FindFirstChild = function()
            return nil
        end,
    },
    game = {
        GetService = function(_, name)
            assert(name == "Lighting")
            return mockLighting
        end,
    },
    print = function(line)
        mockRuntime.log = line
    end,
}
local mockedResult = mapBuilder.create(Config, mockRuntime)
check("Map.create builds arena despite failing Lighting assignment", mockedResult.parts >= 60)
check("Map.create logs lighting_ok=false and the error", mockRuntime.log:find("lighting_ok=false", 1, true) ~= nil)
check("Technology write failure is isolated by the lighting pcall", technologyWrites == 1)

local file = assert(io.open("src/server/Map.lua", "r"))
local source = file:read("*a")
file:close()
local onlyTupleIndices = true
for literal in source:gmatch("%f[%d]%d+") do
    if tonumber(literal) > 3 then
        onlyTupleIndices = false
    end
end
check("map builder has no hard-coded geometry literals", onlyTupleIndices)
check(
    "map builder prints status and actual part count",
    source:find("[ls][server][map] parts=%d lighting_ok=%s err=%s", 1, true) ~= nil
)
check("runtime map source contains no Technology property access", source:find(".Technology", 1, true) == nil)
print(string.format("map: %d ok, %d fail", pass, fail))
os.exit(fail == 0 and 0 or 1)

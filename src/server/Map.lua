-- Серверная сборка арены из чисел Config.Map; внешние ассеты не используются.
local Map = {}

local function vector(values)
    return Vector3.new(values[1], values[2], values[3])
end

local function makePart(parent, name, size, position, material)
    local part = Instance.new("Part")
    part.Name = name
    part.Size = vector(size)
    part.Position = vector(position)
    part.Anchored = true
    part.CanCollide = true
    part.Material = material
    part.Parent = parent
    return part
end

function Map.create(config)
    if not config.Map.Enabled then
        return { folder = nil, spawnPoints = {} }
    end
    local existing = workspace:FindFirstChild("Arena")
    if existing then
        existing:Destroy()
    end

    local arena = Instance.new("Folder")
    arena.Name = "Arena"
    arena.Parent = workspace

    local layout = config.Map
    makePart(arena, "Floor", layout.Floor.Size, layout.Floor.Position, Enum.Material.Concrete)

    local wallNames = { "NorthWall", "SouthWall", "WestWall", "EastWall" }
    for index, wall in ipairs(layout.Walls) do
        makePart(arena, wallNames[index], wall.Size, wall.Position, Enum.Material.Concrete)
    end

    local coverIndex = 0
    for _, coverSet in ipairs(layout.Covers) do
        for _, position in ipairs(coverSet.Positions) do
            coverIndex = coverIndex + 1
            makePart(arena, "Cover" .. coverIndex, coverSet.Size, position, Enum.Material.Concrete)
        end
    end

    local spawnPoints = {}
    for index, spawn in ipairs(layout.SpawnPoints) do
        local point = makePart(arena, "SpawnPoint" .. index, layout.SpawnSize, spawn.Position, Enum.Material.Neon)
        point.Transparency = 1
        point.CanCollide = false
        point:SetAttribute("Team", spawn.Team)
        spawnPoints[#spawnPoints + 1] = point
    end

    for index, position in ipairs(layout.Stairs.Positions) do
        makePart(arena, "Stair" .. index, layout.Stairs.Size, position, Enum.Material.Concrete)
    end

    Map.folder = arena
    Map.spawnPoints = spawnPoints
    return { folder = arena, spawnPoints = spawnPoints }
end

return Map

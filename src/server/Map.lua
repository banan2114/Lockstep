-- Server-built arena; all dimensions and transforms are supplied by Config.Map.
local Map = {}

local function vector(values)
    return Vector3.new(values[1], values[2], values[3])
end

local function color(values)
    return Color3.new(values[1], values[2], values[3])
end

local function makePart(parent, definition, layout)
    local className = definition.Shape == "WedgePart" and "WedgePart" or "Part"
    local part = Instance.new(className)
    part.Name = definition.Name
    part.Size = vector(definition.Size)
    part.CFrame = CFrame.new(vector(definition.Position))
        * CFrame.Angles(
            math.rad(definition.Orientation[1]),
            math.rad(definition.Orientation[2]),
            math.rad(definition.Orientation[3])
        )
    part.Anchored = true
    part.CanCollide = true
    part.CanQuery = true
    part.CanTouch = false
    part.Material = Enum.Material[definition.Material]
    part.Color = color(definition.Color)
    part.CustomPhysicalProperties = PhysicalProperties.new(
        layout.Physics.Density,
        layout.FloorFriction,
        layout.Physics.Elasticity,
        layout.Physics.FrictionWeight,
        layout.Physics.ElasticityWeight
    )
    if definition.Shape == "Cylinder" then
        part.Shape = Enum.PartType.Cylinder
    end
    part.Parent = parent
    return part
end

local function setLighting(layout)
    local lighting = game:GetService("Lighting")
    lighting.Technology = Enum.Technology[layout.Technology]
    lighting.ClockTime = layout.ClockTime
    lighting.Ambient = color(layout.Ambient)
    lighting.OutdoorAmbient = color(layout.OutdoorAmbient)

    local atmosphere = lighting:FindFirstChildOfClass("Atmosphere") or Instance.new("Atmosphere")
    atmosphere.Density = layout.Atmosphere.Density
    atmosphere.Haze = layout.Atmosphere.Haze
    atmosphere.Glare = layout.Atmosphere.Glare
    atmosphere.Color = color(layout.Atmosphere.Color)
    atmosphere.Parent = lighting

    local bloom = lighting:FindFirstChildOfClass("BloomEffect") or Instance.new("BloomEffect")
    bloom.Intensity = layout.Bloom.Intensity
    bloom.Threshold = layout.Bloom.Threshold
    bloom.Size = layout.Bloom.Size
    bloom.Parent = lighting

    local correction = lighting:FindFirstChildOfClass("ColorCorrectionEffect") or Instance.new("ColorCorrectionEffect")
    correction.Contrast = layout.ColorCorrection.Contrast
    correction.Saturation = layout.ColorCorrection.Saturation
    correction.TintColor = color(layout.ColorCorrection.TintColor)
    correction.Parent = lighting
end

function Map.create(config)
    if not config.Map.Enabled then
        Map.spawnPoints = {}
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
    for _, definition in ipairs(layout.Parts) do
        makePart(arena, definition, layout)
    end

    local spawnPoints = {}
    for index, spawn in ipairs(layout.SpawnPoints) do
        local marker = Instance.new("Part")
        marker.Name = "TeamSpawn" .. index
        marker.Size = vector(layout.SpawnSize)
        marker.Position = vector(spawn.Position)
        marker.Anchored = true
        marker.CanCollide = false
        marker.CanQuery = false
        marker.CanTouch = false
        marker.Transparency = layout.SpawnTransparency
        marker.Material = Enum.Material.Neon
        marker.Color = color(spawn.Color)
        marker:SetAttribute("Team", spawn.Team)
        marker.Parent = arena
        spawnPoints[#spawnPoints + 1] = marker
    end

    setLighting(layout.Lighting)
    Map.folder = arena
    Map.spawnPoints = spawnPoints
    local partCount = #layout.Parts + #spawnPoints
    print(string.format("[ls][server][map] built parts=%d", partCount))
    return { folder = arena, spawnPoints = spawnPoints, parts = partCount }
end

return Map

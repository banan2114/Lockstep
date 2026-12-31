-- Server-built arena; dimensions and transforms are supplied by Config.Map.
local Map = {}

local function vector(values, runtime)
    return runtime.Vector3.new(values[1], values[2], values[3])
end

local function color(values, runtime)
    return runtime.Color3.new(values[1], values[2], values[3])
end

local function makePart(parent, definition, layout, runtime)
    local className = definition.Shape == "WedgePart" and "WedgePart" or "Part"
    local part = runtime.Instance.new(className)
    part.Name = definition.Name
    part.Size = vector(definition.Size, runtime)
    part.CFrame = runtime.CFrame.new(vector(definition.Position, runtime))
        * runtime.CFrame.Angles(
            math.rad(definition.Orientation[1]),
            math.rad(definition.Orientation[2]),
            math.rad(definition.Orientation[3])
        )
    part.Anchored = true
    part.CanCollide = true
    part.CanQuery = true
    part.CanTouch = false
    part.Material = runtime.Enum.Material[definition.Material]
    part.Color = color(definition.Color, runtime)
    part.CustomPhysicalProperties = runtime.PhysicalProperties.new(
        layout.Physics.Density,
        layout.FloorFriction,
        layout.Physics.Elasticity,
        layout.Physics.FrictionWeight,
        layout.Physics.ElasticityWeight
    )
    if definition.Shape == "Cylinder" then
        part.Shape = runtime.Enum.PartType.Cylinder
    end
    part.Parent = parent
    return part
end

local function setLighting(layout, runtime)
    local ok, lighting = pcall(function()
        return runtime.game:GetService("Lighting")
    end)
    if not ok then
        return false, tostring(lighting)
    end

    local errors = {}
    local function attempt(label, callback)
        local stepOk, err = pcall(callback)
        if not stepOk then
            errors[#errors + 1] = label .. ": " .. tostring(err)
        end
        return stepOk
    end

    attempt("lighting", function()
        lighting.ClockTime = layout.ClockTime
        lighting.Ambient = color(layout.Ambient, runtime)
        lighting.OutdoorAmbient = color(layout.OutdoorAmbient, runtime)
    end)
    attempt("atmosphere", function()
        local atmosphere = lighting:FindFirstChildOfClass("Atmosphere") or runtime.Instance.new("Atmosphere")
        atmosphere.Density = layout.Atmosphere.Density
        atmosphere.Haze = layout.Atmosphere.Haze
        atmosphere.Glare = layout.Atmosphere.Glare
        atmosphere.Color = color(layout.Atmosphere.Color, runtime)
        atmosphere.Parent = lighting
    end)
    attempt("bloom", function()
        local bloom = lighting:FindFirstChildOfClass("BloomEffect") or runtime.Instance.new("BloomEffect")
        bloom.Intensity = layout.Bloom.Intensity
        bloom.Threshold = layout.Bloom.Threshold
        bloom.Size = layout.Bloom.Size
        bloom.Parent = lighting
    end)
    attempt("color-correction", function()
        local correction = lighting:FindFirstChildOfClass("ColorCorrectionEffect")
            or runtime.Instance.new("ColorCorrectionEffect")
        correction.Contrast = layout.ColorCorrection.Contrast
        correction.Saturation = layout.ColorCorrection.Saturation
        correction.TintColor = color(layout.ColorCorrection.TintColor, runtime)
        correction.Parent = lighting
    end)
    return #errors == 0, table.concat(errors, " | ")
end

function Map.create(config, testRuntime)
    local runtime = testRuntime or {}
    local result = { folder = nil, spawnPoints = {}, parts = 0, lightingOk = false, err = "" }
    local errors = {}
    local buildOk, buildError = pcall(function()
        runtime.Instance = runtime.Instance or Instance
        runtime.Vector3 = runtime.Vector3 or Vector3
        runtime.Color3 = runtime.Color3 or Color3
        runtime.CFrame = runtime.CFrame or CFrame
        runtime.PhysicalProperties = runtime.PhysicalProperties or PhysicalProperties
        runtime.Enum = runtime.Enum or Enum
        runtime.workspace = runtime.workspace or workspace
        runtime.game = runtime.game or game
        runtime.print = runtime.print or print
        if not config.Map.Enabled then
            return
        end

        local existing = runtime.workspace:FindFirstChild("Arena")
        if existing then
            existing:Destroy()
        end

        local arena = runtime.Instance.new("Folder")
        arena.Name = "Arena"
        arena.Parent = runtime.workspace
        result.folder = arena
        Map.folder = arena

        local layout = config.Map
        for _, definition in ipairs(layout.Parts) do
            makePart(arena, definition, layout, runtime)
            result.parts = result.parts + 1
        end

        for index, spawn in ipairs(layout.SpawnPoints) do
            local marker = runtime.Instance.new("Part")
            marker.Name = "TeamSpawn" .. index
            marker.Size = vector(layout.SpawnSize, runtime)
            marker.Position = vector(spawn.Position, runtime)
            marker.Anchored = true
            marker.CanCollide = false
            marker.CanQuery = false
            marker.CanTouch = false
            marker.Transparency = layout.SpawnTransparency
            marker.Material = runtime.Enum.Material.Neon
            marker.Color = color(spawn.Color, runtime)
            marker:SetAttribute("Team", spawn.Team)
            marker.Parent = arena
            result.spawnPoints[#result.spawnPoints + 1] = marker
            result.parts = result.parts + 1
        end
        Map.spawnPoints = result.spawnPoints

        local lightingOk, lightingError = setLighting(layout.Lighting, runtime)
        result.lightingOk = lightingOk
        if not lightingOk then
            errors[#errors + 1] = lightingError
        end
    end)

    if not buildOk then
        errors[#errors + 1] = tostring(buildError)
    end
    if #errors > 0 then
        result.err = table.concat(errors, " | ")
    end
    Map.folder = result.folder
    Map.spawnPoints = result.spawnPoints
    pcall(function()
        local logger = runtime.print
        if type(logger) ~= "function" then
            logger = print
        end
        logger(
            string.format(
                "[ls][server][map] parts=%d lighting_ok=%s err=%s",
                result.parts,
                tostring(result.lightingOk),
                result.err
            )
        )
    end)
    return result
end

return Map

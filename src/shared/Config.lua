-- Единая точка тюнинга. Всё, что влияет на ощущение игры, живёт здесь.
-- Никаких магических чисел по файлам: если число про геймплей — оно тут.

local Config = {}

Config.Net = {
    Tick = 64, -- Гц. 64 = как в CS/Quake, 1/64 = 0.015625 с
    Window = 96, -- на сколько тиков вперёд сервер верит клиенту
    MaxFutureTicks = 8, -- потолок клиентских тиков впереди серверных часов
    MaxBatch = 16, -- команд в одном пакете
    Shift = 2, -- команд в одном сетевом пакете
    Choke = 16, -- тиков между отправками пакетов
    MaxChoke = 16, -- серверный кап удержания команд
    MaxProcessPerTick = 16, -- максимум команд, симулируемых за серверный тик
    History = 192, -- ring buffer тиков на игрока (3 секунды)
    SnapshotEvery = 2, -- снапшот позиции каждые N тиков
    SnapDistance = 6, -- если расхождение больше — клиент жёстко встаёт на сервер
    Quant = 32767, -- i16-квантование оси движения (как в Counterstrafe)
    Debug = true, -- выводить диагностику в Output
    LogEvery = 64, -- тиков между строками лога
}

Config.Move = {
    RunSpeed = 22, -- studs/с
    WalkAccel = 10, -- экспонента разгона на земле
    Friction = 5.4, -- экспонента трения на земле
    AirAccel = 0.9, -- воздушный контроль (surf-агрессия)
    AirSpeedCap = 5, -- лимит воздушной прибавки за тик
    JumpVelocity = 40,
    Gravity = 196.2,
    StepDown = 1.0, -- насколько сглаживаем ступеньки по земле
    StepUp = 1.0, -- на сколько пробуем подняться, прежде чем искать пол
    DuckScale = 0.4,
    DuckEyeHeight = 3.0,
    MaxSlopeCos = 0.7, -- cos угла проходимого склона
}

Config.Combat = {
    Range = 300,
    HitHalfX = 1.5,
    HitHalfY = 3,
    HitHalfZ = 1.5,
    HeadOffset = 4.5,
    EyeHeight = 4.5,
    HeadHalf = 0.8,
    Damage = 25,
    FireCooldownTicks = 8,
    Hitboxes = {
        { Zone = "Head", Center = { 0, 4.5, 0 }, Half = { 0.8, 0.8, 0.8 }, Armored = false },
        { Zone = "Neck", Center = { 0, 3.72, 0 }, Half = { 0.42, 0.34, 0.44 }, Armored = false },
        { Zone = "Thorax", Center = { 0, 2.72, 0 }, Half = { 0.82, 0.72, 0.55 }, Armored = true },
        { Zone = "Stomach", Center = { 0, 1.88, 0 }, Half = { 0.68, 0.48, 0.52 }, Armored = true },
        { Zone = "Pelvis", Center = { 0, 1.12, 0 }, Half = { 0.7, 0.35, 0.52 }, Armored = false },
        { Zone = "Arm", Center = { -0.98, 2.65, 0 }, Half = { 0.28, 0.68, 0.34 }, Armored = false },
        { Zone = "Arm", Center = { 0.98, 2.65, 0 }, Half = { 0.28, 0.68, 0.34 }, Armored = false },
        { Zone = "Legs", Center = { -0.42, 0.48, 0 }, Half = { 0.34, 0.48, 0.38 }, Armored = false },
        { Zone = "Legs", Center = { 0.42, 0.48, 0 }, Half = { 0.34, 0.48, 0.38 }, Armored = false },
    },
    MaxUnlagTicks = 13,
    MaxRewindTicks = 192,
}

Config.Weapon = {
    MagSize = 30,
    Reserve = 90,
    ReloadTicks = 160,
    FireCooldownTicks = 8,
    Damage = 25,
    HeadMultiplier = 4,
    ZoneMultipliers = { Head = 4, Neck = 1.5, Thorax = 1.15, Stomach = 1, Pelvis = 0.9, Arm = 0.75, Legs = 0.65 },
    Falloff = { StartDistance = 75, EndDistance = 300, MinMultiplier = 0.45 },
    RecoilPitch = 0.8,
    RecoilYaw = 0.25,
    RecoilMaxPitch = 6.0,
    RecoilMaxYaw = 3.0,
    RecoilRecovery = 12.0,
    RecoilResetTicks = 32,
    Spread = {
        StandPellets = 1,
        SpreadDegrees = { Stand = 0.6, Move = 2.4, Duck = 0.3 },
    },
}

Config.Armor = {
    PlateDurability = 100,
    PlateChancePercent = 70,
    AbsorbFraction = 0.7,
}

Config.View = {
    InterpTicks = 4,
    BodyMaxDist = 500,
    Fov = 90,
    FovSlider = false,
    Sens = 1.0,
    PitchMin = -89,
    PitchMax = 89,
    DebugSpread = true,
    CrosshairSize = 6,
    CrosshairGap = 4,
    CrosshairThickness = 2,
    CrosshairColor = { 1, 1, 1 },
    ViewmodelOn = true,
    ViewmodelScale = 1.0,
    ViewmodelScaleMin = 0.85,
    ViewmodelScaleMax = 1.0,
    ViewmodelOffset = { 0.55, -0.45, -1.35 },
    ScreenShake = 1.0,
    BloodEnabled = false,
    IdleSwayDegrees = 0.6,
    IdleSwayPeriodSeconds = 2.5,
    BobAmplitude = 0.08,
    BobSpeedPerCycle = 4,
    RecoilBack = 0.28,
    RecoilKickDegrees = 3.5,
    RecoilKickTicks = 4,
    RecoilReturnTicks = 8,
    ReloadTicks = 160,
    ReloadDropTicks = 23,
    ReloadInsertStartTick = 23,
    ReloadInsertEndTick = 60,
    ReloadRackStartTick = 100,
    ReloadRackTicks = 12,
    ReloadSlideDistance = 0.18,
    EmptySlideBack = 0.18,
    EmptyMagazineOffset = 0.35,
    CasingLifetime = 1,
    CasingEjectSpeed = 8,
    CasingUpSpeed = 4,
    CasingSize = { 0.08, 0.08, 0.16 },
}

Config.Audio = {
    MasterVolume = 0.8,
    SettingsAttribute = "AudioVolume",
    AudioVolume = 1,
    CarrierSize = { 0.1, 0.1, 0.1 },
    StepTicks = 22,
    StepSpeedThreshold = 0.1,
    PoolSize = 4,
    RollOffMode = "Inverse",
    MaxDistance = 250,
    MaxLifetime = 5,
    Footstep = { id = "rbxasset://sounds/action_footsteps_plastic.mp3", vol = 0.35, pitch = 1.1 },
    Jump = { id = "rbxasset://sounds/action_jump.mp3", vol = 0.4 },
    Land = { id = "rbxasset://sounds/action_jump_land.mp3", vol = 0.45 },
    Death = { id = "rbxasset://sounds/uuhhh.mp3", vol = 0.6 },
    Bodyfall = { id = "rbxasset://sounds/impact_bodyfall.mp3", vol = 0.5 },
    Click = { id = "rbxasset://sounds/clickfast.mp3", vol = 0.25 },
    Hitmark = { id = "rbxasset://sounds/electronicpingshort.mp3", vol = 0.5, pitch = 1.6 },
    Shot = { id = "rbxasset://sounds/impact_explosion_03.mp3", vol = 0.5, pitch = 2.4 },
}

local function mapPart(name, size, position, material, color, shape, orientation)
    return {
        Name = name,
        Size = size,
        Position = position,
        Material = material,
        Color = color,
        Shape = shape,
        Orientation = orientation or { 0, 0, 0 },
    }
end

local concrete = { 0.25, 0.27, 0.29 }
local crateGray = { 0.34, 0.36, 0.38 }
local mapParts = {
    mapPart("Floor", { 260, 1, 260 }, { 0, -0.5, 0 }, "Concrete", { 0.22, 0.24, 0.25 }),
    mapPart("NorthBoundary", { 260, 36, 4 }, { 0, 18, -128 }, "Concrete", concrete),
    mapPart("SouthBoundary", { 260, 36, 4 }, { 0, 18, 128 }, "Concrete", concrete),
    mapPart("WestBoundary", { 4, 36, 260 }, { -128, 18, 0 }, "Concrete", concrete),
    mapPart("EastBoundary", { 4, 36, 260 }, { 128, 18, 0 }, "Concrete", concrete),
    mapPart("BuildingNorthLeft", { 24, 16, 4 }, { -18, 8, -28 }, "Concrete", concrete),
    mapPart("BuildingNorthRight", { 24, 16, 4 }, { 18, 8, -28 }, "Concrete", concrete),
    mapPart("BuildingSouthLeft", { 24, 16, 4 }, { -18, 8, 28 }, "Concrete", concrete),
    mapPart("BuildingSouthRight", { 24, 16, 4 }, { 18, 8, 28 }, "Concrete", concrete),
    mapPart("BuildingWestFront", { 4, 16, 24 }, { -28, 8, -18 }, "Concrete", concrete),
    mapPart("BuildingWestBack", { 4, 16, 24 }, { -28, 8, 18 }, "Concrete", concrete),
    mapPart("BuildingEastFront", { 4, 16, 24 }, { 28, 8, -18 }, "Concrete", concrete),
    mapPart("BuildingEastBack", { 4, 16, 24 }, { 28, 8, 18 }, "Concrete", concrete),
    mapPart("NorthPassageLintel", { 12, 6, 4 }, { 0, 13, -28 }, "Concrete", concrete),
    mapPart("SouthPassageLintel", { 12, 6, 4 }, { 0, 13, 28 }, "Concrete", concrete),
    mapPart("WestPassageLintel", { 4, 6, 12 }, { -28, 13, 0 }, "Concrete", concrete),
    mapPart("EastPassageLintel", { 4, 6, 12 }, { 28, 13, 0 }, "Concrete", concrete),
    mapPart("BuildingRoof", { 60, 2, 60 }, { 0, 17, 0 }, "Concrete", { 0.19, 0.21, 0.23 }),
    mapPart("Stair01", { 8, 1, 5 }, { 0, 0.5, 44 }, "Concrete", concrete),
    mapPart("Stair02", { 8, 2.75, 5 }, { 0, 1.375, 39 }, "Concrete", concrete),
    mapPart("Stair03", { 8, 4.5, 5 }, { 0, 2.25, 34 }, "Concrete", concrete),
    mapPart("Stair04", { 8, 6.25, 5 }, { 0, 3.125, 29 }, "Concrete", concrete),
    mapPart("Stair05", { 8, 8, 5 }, { 0, 4, 24 }, "Concrete", concrete),
    mapPart("Stair06", { 8, 9.75, 5 }, { 0, 4.875, 19 }, "Concrete", concrete),
    mapPart("Stair07", { 8, 11.5, 5 }, { 0, 5.75, 14 }, "Concrete", concrete),
    mapPart("Stair08", { 8, 13.25, 5 }, { 0, 6.625, 9 }, "Concrete", concrete),
    mapPart(
        "RampNorthWest",
        { 24, 8, 38 },
        { -72, 4, -72 },
        "Concrete",
        { 0.29, 0.3, 0.31 },
        "WedgePart",
        { -12, 0, 0 }
    ),
    mapPart(
        "RampNorthEast",
        { 24, 8, 38 },
        { 72, 4, -72 },
        "Concrete",
        { 0.29, 0.3, 0.31 },
        "WedgePart",
        { 12, 180, 0 }
    ),
    mapPart("RampSouthWest", { 24, 8, 38 }, { -72, 4, 72 }, "Concrete", { 0.29, 0.3, 0.31 }, "WedgePart", { 12, 0, 0 }),
    mapPart(
        "RampSouthEast",
        { 24, 8, 38 },
        { 72, 4, 72 },
        "Concrete",
        { 0.29, 0.3, 0.31 },
        "WedgePart",
        { -12, 180, 0 }
    ),
    mapPart("RampAccent01", { 0.35, 0.12, 38 }, { -84, 0.15, -72 }, "Neon", { 0.42, 0.12, 0.035 }),
    mapPart("RampAccent02", { 0.35, 0.12, 38 }, { -60, 0.15, -72 }, "Neon", { 0.42, 0.12, 0.035 }),
    mapPart("RampAccent03", { 0.35, 0.12, 38 }, { 60, 0.15, -72 }, "Neon", { 0.42, 0.12, 0.035 }),
    mapPart("RampAccent04", { 0.35, 0.12, 38 }, { 84, 0.15, -72 }, "Neon", { 0.42, 0.12, 0.035 }),
    mapPart("RampAccent05", { 0.35, 0.12, 38 }, { -84, 0.15, 72 }, "Neon", { 0.42, 0.12, 0.035 }),
    mapPart("RampAccent06", { 0.35, 0.12, 38 }, { -60, 0.15, 72 }, "Neon", { 0.42, 0.12, 0.035 }),
    mapPart("RampAccent07", { 0.35, 0.12, 38 }, { 60, 0.15, 72 }, "Neon", { 0.42, 0.12, 0.035 }),
    mapPart("RampAccent08", { 0.35, 0.12, 38 }, { 84, 0.15, 72 }, "Neon", { 0.42, 0.12, 0.035 }),
    mapPart("CoverCrate08A", { 8, 8, 8 }, { -94, 4, -28 }, "Concrete", crateGray),
    mapPart("CoverCrate08B", { 8, 8, 8 }, { 94, 4, 28 }, "Concrete", crateGray),
    mapPart("CoverCrate12A", { 8, 12, 8 }, { 36, 6, -88 }, "Concrete", crateGray),
    mapPart("CoverCrate12B", { 8, 12, 8 }, { -36, 6, 88 }, "Concrete", crateGray),
    mapPart("CoverCrate16A", { 10, 16, 10 }, { -104, 8, 74 }, "Concrete", crateGray),
    mapPart("CoverCrate16B", { 10, 16, 10 }, { 104, 8, -74 }, "Concrete", crateGray),
    mapPart("CoverCrate08C", { 12, 8, 6 }, { 42, 4, 42 }, "Concrete", crateGray),
    mapPart("CoverCrate12C", { 12, 12, 6 }, { -42, 6, -42 }, "Concrete", crateGray),
    mapPart("CatwalkWestDeck", { 8, 1, 180 }, { -112, 14, 0 }, "Metal", { 0.24, 0.26, 0.28 }),
    mapPart("CatwalkEastDeck", { 8, 1, 180 }, { 112, 14, 0 }, "Metal", { 0.24, 0.26, 0.28 }),
    mapPart("CatwalkWestRailFront", { 1, 3, 180 }, { -116, 16, 0 }, "Metal", { 0.32, 0.34, 0.36 }),
    mapPart("CatwalkWestRailBack", { 1, 3, 180 }, { -108, 16, 0 }, "Metal", { 0.32, 0.34, 0.36 }),
    mapPart("CatwalkEastRailFront", { 1, 3, 180 }, { 108, 16, 0 }, "Metal", { 0.32, 0.34, 0.36 }),
    mapPart("CatwalkEastRailBack", { 1, 3, 180 }, { 116, 16, 0 }, "Metal", { 0.32, 0.34, 0.36 }),
    mapPart("Barrel01", { 4, 6, 4 }, { -90, 3, 0 }, "Metal", { 0.3, 0.31, 0.32 }, "Cylinder", { 0, 0, 90 }),
    mapPart("Barrel02", { 4, 6, 4 }, { 90, 3, 0 }, "Metal", { 0.3, 0.31, 0.32 }, "Cylinder", { 0, 0, 90 }),
    mapPart("Barrel03", { 4, 6, 4 }, { 0, 3, -92 }, "Metal", { 0.3, 0.31, 0.32 }, "Cylinder", { 0, 0, 90 }),
    mapPart("Barrel04", { 4, 6, 4 }, { 0, 3, 92 }, "Metal", { 0.3, 0.31, 0.32 }, "Cylinder", { 0, 0, 90 }),
    mapPart("Barrel05", { 4, 6, 4 }, { -72, 3, 54 }, "Metal", { 0.3, 0.31, 0.32 }, "Cylinder", { 0, 0, 90 }),
    mapPart("Barrel06", { 4, 6, 4 }, { 72, 3, -54 }, "Metal", { 0.3, 0.31, 0.32 }, "Cylinder", { 0, 0, 90 }),
    mapPart("Pillar01", { 6, 20, 6 }, { -48, 10, -48 }, "Concrete", concrete),
    mapPart("Pillar02", { 6, 20, 6 }, { 48, 10, -48 }, "Concrete", concrete),
    mapPart("Pillar03", { 6, 20, 6 }, { -48, 10, 48 }, "Concrete", concrete),
    mapPart("Pillar04", { 6, 20, 6 }, { 48, 10, 48 }, "Concrete", concrete),
}

Config.Map = {
    Enabled = true,
    HalfSize = 130,
    Floor = { Size = { 260, 1, 260 }, Position = { 0, -0.5, 0 } },
    Parts = mapParts,
    FloorFriction = 0.05,
    Physics = { Density = 1, Elasticity = 0, FrictionWeight = 1, ElasticityWeight = 1 },
    SpawnSize = { 8, 1, 8 },
    FallbackFloorSize = { 200, 2, 200 },
    FallbackFloorPosition = { 0, -1, 0 },
    FallbackSpawnPosition = { 0, 3, 0 },
    SpawnTransparency = 0.2,
    SpawnPoints = {
        { Team = 1, Position = { -112, 0.5, -112 }, Color = { 0.8, 0.12, 0.12 } },
        { Team = 2, Position = { 112, 0.5, 112 }, Color = { 0.12, 0.25, 0.85 } },
    },
    Lighting = {
        ClockTime = 16.5,
        Ambient = { 0.12, 0.12, 0.15 },
        OutdoorAmbient = { 0.2, 0.2, 0.24 },
        Atmosphere = { Density = 0.3, Haze = 1.2, Glare = 0.1, Color = { 0.75, 0.72, 0.68 } },
        Bloom = { Intensity = 0.6, Threshold = 1.2, Size = 24 },
        ColorCorrection = { Contrast = 0.15, Saturation = 0.1, TintColor = { 1, 0.91, 0.82 } },
    },
}

Config.Match = {
    RoundTime = 115,
    FreezeTime = 5,
    MaxPlayers = 10,
    Health = 100,
    RespawnTicks = 96,
    ScoreLimit = 25,
}

return Config

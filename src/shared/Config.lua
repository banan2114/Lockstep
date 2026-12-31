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
    Sens = 1.0,
    PitchMin = -89,
    PitchMax = 89,
    DebugSpread = true,
    CrosshairSize = 6,
    CrosshairGap = 4,
    CrosshairThickness = 2,
    CrosshairColor = { 1, 1, 1 },
    ViewmodelOn = true,
}

Config.Map = {
    Enabled = true,
    HalfSize = 200,
    Floor = { Size = { 400, 1, 400 }, Position = { 0, -0.5, 0 } },
    Walls = {
        { Size = { 400, 40, 4 }, Position = { 0, 20, -198 } },
        { Size = { 400, 40, 4 }, Position = { 0, 20, 198 } },
        { Size = { 4, 40, 400 }, Position = { -198, 20, 0 } },
        { Size = { 4, 40, 400 }, Position = { 198, 20, 0 } },
    },
    Covers = {
        {
            Size = { 20, 10, 20 },
            Positions = {
                { -100, 5, -100 },
                { 100, 5, -100 },
                { -100, 5, 100 },
                { 100, 5, 100 },
            },
        },
        {
            Size = { 30, 8, 6 },
            Positions = {
                { -60, 4, 0 },
                { 60, 4, 0 },
                { 0, 4, -60 },
                { 0, 4, 60 },
            },
        },
    },
    SpawnSize = { 6, 1, 6 },
    SpawnPoints = {
        { Team = 1, Position = { -170, 0.5, -170 } },
        { Team = 2, Position = { 170, 0.5, 170 } },
    },
    Stairs = {
        Size = { 6, 1, 5 },
        Positions = {
            { -90, 0.5, 0 },
            { -84, 1.5, 0 },
            { -78, 2.5, 0 },
            { -72, 3.5, 0 },
        },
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

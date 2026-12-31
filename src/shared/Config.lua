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
    MaxUnlagTicks = 13,
    MaxRewindTicks = 192,
}

Config.View = {
    InterpTicks = 4,
    BodyMaxDist = 500,
    Fov = 90,
    Sens = 1.0,
    CrosshairSize = 6,
    CrosshairGap = 4,
    CrosshairThickness = 2,
    CrosshairColor = { 1, 1, 1 },
    ViewmodelOn = true,
    Recoil = 0.8,
}

Config.Match = {
    RoundTime = 115,
    FreezeTime = 5,
    MaxPlayers = 10,
}

return Config

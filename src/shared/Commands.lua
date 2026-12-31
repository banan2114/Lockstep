-- Протокол ввода. Клиент присылает только намерение, никогда — позицию.
-- Команда: { tick, qfwd, qside, buttons, yaw, pitch, viewTick, random_seed }
--   qfwd/qside квантованы в [-1,1], углы хранятся в градусах с шагом 0.01
-- buttons: битовая маска 1=jump 2=duck 4=fire 8=alt
-- Файл намеренно на чистом Lua 5.1: его можно гонять в тестах без Roblox.

local Commands = {}

Commands.BUTTON_JUMP = 1
Commands.BUTTON_DUCK = 2
Commands.BUTTON_FIRE = 4
Commands.BUTTON_ALT = 8
Commands.BUTTON_RELOAD = 16

local TICK = 64
local WINDOW = 8
local MAX_BATCH = 16
local HISTORY = 192
local QUANT = 32767
local MAX_GAP = 32 -- сколько тиков клиент может отстать, прежде чем его догоняют принудительно

function Commands.quantize(v)
    if type(v) ~= "number" or v ~= v then
        return 0
    end -- nil / NaN -> 0
    if v > 1 then
        v = 1
    elseif v < -1 then
        v = -1
    end
    local q = math.floor(v * QUANT + 0.5) / QUANT
    if q == 0 then
        return 0
    end -- убираем -0
    return q
end

local YAW_MIN, YAW_MAX = -180, 180
local PITCH_MIN, PITCH_MAX = -89, 89
local ANGLE_QUANT = 100
local MAX_RANDOM_SEED = 4294967295

local function validRandomSeed(seed)
    return type(seed) == "number" and seed == math.floor(seed) and seed >= 0 and seed <= MAX_RANDOM_SEED
end

local function quantizeAngle(value, minimum, maximum)
    if type(value) ~= "number" or value ~= value then
        return nil
    end
    if value < minimum then
        value = minimum
    elseif value > maximum then
        value = maximum
    end
    return math.floor(value * ANGLE_QUANT + 0.5) / ANGLE_QUANT
end

function Commands.build(tick, qfwd, qside, buttons, yaw, pitch, viewTick, randomSeed)
    return {
        tick,
        Commands.quantize(qfwd),
        Commands.quantize(qside),
        buttons or 0,
        quantizeAngle(yaw or 0, YAW_MIN, YAW_MAX) or 0,
        quantizeAngle(pitch or 0, PITCH_MIN, PITCH_MAX) or 0,
        viewTick,
        validRandomSeed(randomSeed) and randomSeed or 0,
    }
end

local function validViewTick(viewTick, tick)
    return viewTick == nil
        or (
            type(tick) == "number"
            and tick == math.floor(tick)
            and type(viewTick) == "number"
            and viewTick == viewTick
            and viewTick == math.floor(viewTick)
            and viewTick >= 0
            and viewTick <= tick
        )
end

function Commands.parse(command)
    if type(command) ~= "table" then
        return nil, "cmd: not a table"
    end
    local tick, viewTick = command[1], command[7]
    if not validViewTick(viewTick, tick) then
        return nil, "cmd: bad viewTick"
    end
    local randomSeed = command[8]
    if not validRandomSeed(randomSeed) then
        return nil, "cmd: bad random_seed"
    end
    return {
        tick = tick,
        qfwd = command[2],
        qside = command[3],
        buttons = command[4],
        yaw = command[5] or 0,
        pitch = command[6] or 0,
        viewTick = viewTick,
        random_seed = randomSeed,
    }
end

-- Возвращает нормализованный батч или nil + причина отказа.
-- state = { lastTick = <последний принятый тик>, serverTick = <текущий тик сервера> }
function Commands.validate(batch, state)
    if type(batch) ~= "table" then
        return nil, "batch: not a table"
    end
    local n = #batch
    if n < 1 then
        return nil, "batch: empty"
    end
    if n > MAX_BATCH then
        return nil, "batch: too big (" .. n .. ")"
    end

    local last = state.lastTick or 0
    local serverTick = state.serverTick or 0
    local out = {}
    local budget = 0

    for i = 1, n do
        local c = batch[i]
        if type(c) ~= "table" then
            return nil, "cmd[" .. i .. "]: not a table"
        end

        local t = c[1]
        if type(t) ~= "number" or t ~= math.floor(t) then
            return nil, "cmd[" .. i .. "]: tick not integer"
        end
        local viewTick = c[7]
        if not validViewTick(viewTick, t) then
            return nil, "cmd[" .. i .. "]: bad viewTick"
        end
        local randomSeed = c[8]
        if not validRandomSeed(randomSeed) then
            return nil, "cmd[" .. i .. "]: bad random_seed"
        end
        if t <= last then
            return nil, "cmd[" .. i .. "]: tick " .. t .. " <= " .. last
        end
        if t > serverTick + WINDOW then
            return nil, "cmd[" .. i .. "]: tick too far ahead"
        end
        if i > 1 and t - last > MAX_GAP then
            return nil, "cmd[" .. i .. "]: gap too big"
        end

        local mx = Commands.quantize(c[2])
        local my = Commands.quantize(c[3])
        local buttons = c[4]
        local yaw = quantizeAngle(c[5] or 0, YAW_MIN, YAW_MAX)
        if yaw == nil then
            return nil, "cmd[" .. i .. "]: bad yaw"
        end
        local pitch = quantizeAngle(c[6] or 0, PITCH_MIN, PITCH_MAX)
        if pitch == nil then
            return nil, "cmd[" .. i .. "]: bad pitch"
        end
        if type(buttons) ~= "number" or buttons ~= math.floor(buttons) or buttons < 0 or buttons > 31 then
            return nil, "cmd[" .. i .. "]: bad buttons"
        end
        if t - last > 0 then
            -- бюджет пути ограничивает модуль движения одной единицей на команду
            local mag = math.sqrt(mx * mx + my * my)
            if mag > 1 then
                mag = 1
            end
            budget = budget + mag
            if budget > n * 1.05 + 0.001 then
                return nil, "cmd[" .. i .. "]: move budget exceeded"
            end
        end

        last = t
        out[i] = { t, mx, my, buttons, yaw, pitch, viewTick, randomSeed }
    end

    return out
end

function Commands.limits()
    return {
        TICK = TICK,
        WINDOW = WINDOW,
        MAX_BATCH = MAX_BATCH,
        HISTORY = HISTORY,
        MAX_GAP = MAX_GAP,
        YAW_MIN = YAW_MIN,
        YAW_MAX = YAW_MAX,
        PITCH_MIN = PITCH_MIN,
        PITCH_MAX = PITCH_MAX,
        ANGLE_QUANT = ANGLE_QUANT,
        FIELDS = 8,
        MAX_RANDOM_SEED = MAX_RANDOM_SEED,
    }
end

return Commands

-- Протокол ввода. Клиент присылает только намерение, никогда — позицию.
-- Команда: { tick, forward, strafe, buttons, yaw }
--   forward/strafe квантованы в [-1,1], yaw в градусах с шагом 0.01 (как i16 в Counterstrafe)
-- buttons: битовая маска 1=jump 2=duck 4=fire 8=alt
-- Файл намеренно на чистом Lua 5.1: его можно гонять в тестах без Roblox.

local Commands = {}

Commands.BUTTON_JUMP = 1
Commands.BUTTON_DUCK = 2
Commands.BUTTON_FIRE = 4
Commands.BUTTON_ALT = 8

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
        local yaw = c[5]
        if yaw == nil then
            yaw = 0
        end
        if type(yaw) ~= "number" or yaw ~= yaw then
            return nil, "cmd[" .. i .. "]: bad yaw"
        end
        yaw = math.floor(yaw * 100 + 0.5) / 100
        if yaw > 180 then
            yaw = 180
        elseif yaw < -180 then
            yaw = -180
        end
        if type(buttons) ~= "number" or buttons ~= math.floor(buttons) or buttons < 0 or buttons > 15 then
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
        out[i] = { t, mx, my, buttons, yaw }
    end

    return out
end

function Commands.limits()
    return { TICK = TICK, WINDOW = WINDOW, MAX_BATCH = MAX_BATCH, HISTORY = HISTORY, MAX_GAP = MAX_GAP }
end

return Commands

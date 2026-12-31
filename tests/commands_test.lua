-- Чистый Lua-тест валидатора ввода. Никакого Roblox: гоняется lupa/LuaJIT.
local Commands = dofile("src/shared/Commands.lua")
local pass, fail = 0, 0

local function check(name, cond)
    if cond then
        pass = pass + 1
    else
        fail = fail + 1
        print("  FAIL " .. name)
    end
end

local S = function(last, server)
    return { lastTick = last or 0, serverTick = server or 100 }
end

-- валидный батч
local ok = Commands.validate({ { 1, 1, 0, 0 }, { 2, 0, -1, 1 }, { 3, 0.5, 0.5, 2 } }, S(0))
check("valid batch", ok ~= nil and #ok == 3)

-- не таблица / пусто / слишком много
check("not a table", Commands.validate("x", S()) == nil)
check("empty", Commands.validate({}, S()) == nil)
local big = {}
for i = 1, 20 do
    big[i] = { i, 0, 0, 0 }
end
check("too big", Commands.validate(big, S()) == nil)

-- тик назад / не целый / далеко вперёд
check("tick back", Commands.validate({ { 5, 0, 0, 0 } }, S(5)) == nil)
check("tick float", Commands.validate({ { 1.5, 0, 0, 0 } }, S(0)) == nil)
check("tick ahead", Commands.validate({ { 500, 0, 0, 0 } }, S(0, 100)) == nil)
local atWindow = Commands.validate({ { 108, 0, 0, 0 } }, S(100, 100))
check("tick at window limit", atWindow ~= nil)
local beyondWindow, beyondReason = Commands.validate({ { 109, 0, 0, 0 } }, S(100, 100))
check(
    "tick beyond window limit",
    beyondWindow == nil and string.find(beyondReason, "tick too far ahead", 1, true) ~= nil
)

-- Полная осевая скорость в разных тиках допустима; два ввода в один тик отклоняются.
check("speed hack", Commands.validate({ { 1, 1, 0, 0 }, { 2, 1, 0, 0 }, { 3, 1, 0, 0 } }, S(0)) ~= nil)
check("speed hack duplicate tick rejected", Commands.validate({ { 1, 1, 0, 0 }, { 1, 1, 0, 0 } }, S(0)) == nil)
local huge = { { 1, 1, 0, 0 }, { 2, 1, 0, 0 }, { 3, 1, 0, 0 }, { 4, 1, 0, 0 } }
check("budget ok", Commands.validate(huge, S(0)) ~= nil)

local diagonal10 = {}
for i = 1, 10 do
    diagonal10[i] = { i, 1, 1, 0 }
end
check("10 диагонали", Commands.validate(diagonal10, S(0, 1000)) ~= nil)

-- Protocol batches remain capped at 16; validate 64 commands over consecutive batches.
local diagonal64 = {}
for i = 1, 64 do
    diagonal64[i] = { i, 1, 1, 0 }
end
local state64 = S(0, 1000)
local accepted64 = 0
for first = 1, 64, 16 do
    local batch = {}
    for i = first, first + 15 do
        batch[#batch + 1] = diagonal64[i]
    end
    local clean = Commands.validate(batch, state64)
    if not clean then
        break
    end
    accepted64 = accepted64 + #clean
    state64.lastTick = batch[#batch][1]
end
check("64 диагонали", accepted64 == 64)

local diagonalGaps = {}
for i = 1, 10 do
    diagonalGaps[i] = { i * 2, 1, 1, 0 }
end
check("10 диагонали с пропусками тиков", Commands.validate(diagonalGaps, S(0, 1000)) ~= nil)
-- NaN-ось не должна проскочить
local nan = Commands.validate({ { 1, 0 / 0, 0, 0 } }, S(0))
check("nan axis neutralized", nan ~= nil and nan[1][2] == 0)

-- кнопки: только 0..15
check("bad buttons", Commands.validate({ { 1, 0, 0, 99 } }, S()) == nil)
check("nan buttons", Commands.validate({ { 1, 0, 0, 0 / 0 } }, S()) == nil)

-- квантование
check("quant clamp", Commands.quantize(5) == 1 and Commands.quantize(-5) == -1)
check("quant -0", Commands.quantize(-0.0000001) == 0)

print(string.format("commands: %d ok, %d fail", pass, fail))
os.exit(fail == 0 and 0 or 1)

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

-- клиент не может двигаться быстрее одной единицы за тик
check("speed hack", Commands.validate({ { 1, 1, 0, 0 }, { 2, 1, 0, 0 }, { 3, 1, 0, 0 } }, S(0)) ~= nil)
local huge = { { 1, 1, 0, 0 }, { 2, 1, 0, 0 }, { 3, 1, 0, 0 }, { 4, 1, 0, 0 } }
check("budget ok", Commands.validate(huge, S(0)) ~= nil)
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

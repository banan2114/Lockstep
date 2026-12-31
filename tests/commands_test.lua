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

-- Кнопки используют пятибитную маску, включая ручную перезарядку.
check("reload button bit", Commands.BUTTON_RELOAD == 16)
check("all button bits including reload roundtrip", Commands.validate({ { 1, 0, 0, 31 } }, S()) ~= nil)
check("buttons reject 32", Commands.validate({ { 1, 0, 0, 32 } }, S()) == nil)
check("buttons reject negative", Commands.validate({ { 1, 0, 0, -1 } }, S()) == nil)
check("nan buttons", Commands.validate({ { 1, 0, 0, 0 / 0 } }, S()) == nil)

-- квантование
check("quant clamp", Commands.quantize(5) == 1 and Commands.quantize(-5) == -1)
check("quant -0", Commands.quantize(-0.0000001) == 0)

local pitchValues = { -89, -45, 0, 45, 89 }
for _, pitch in ipairs(pitchValues) do
    local parsed = Commands.parse(Commands.build(1, 0, 0, 0, 12.345, pitch))
    check("pitch roundtrip " .. tostring(pitch), parsed ~= nil and math.abs(parsed.pitch - pitch) <= 1)
end
local pitchLimits = Commands.limits()
local pitchClamped = Commands.validate({ { 1, 0, 0, 0, 0, 120 } }, S(0))
check(
    "pitch range is exposed and clamped",
    pitchLimits.PITCH_MIN == -89 and pitchLimits.PITCH_MAX == 89 and pitchClamped ~= nil and pitchClamped[1][6] == 89
)
check("parsed fields include pitch", Commands.parse({ 1, 0, 0, 0, 0, -30 }).pitch == -30)

local sevenFieldCommand = Commands.build(10, 0.5, -0.25, 5, 45.12, -10.34, 8)
local sevenFieldParsed = Commands.parse(sevenFieldCommand)
check(
    "7-field command roundtrip",
    sevenFieldParsed ~= nil
        and sevenFieldParsed.tick == 10
        and math.abs(sevenFieldParsed.qfwd - sevenFieldCommand[2]) < 1e-9
        and math.abs(sevenFieldParsed.qside - sevenFieldCommand[3]) < 1e-9
        and sevenFieldParsed.buttons == 5
        and sevenFieldParsed.yaw == 45.12
        and sevenFieldParsed.pitch == -10.34
        and sevenFieldParsed.viewTick == 8
)
check("viewTick lower bound accepted", Commands.parse({ 10, 0, 0, 0, 0, 0, 0 }).viewTick == 0)
check("viewTick tick bound accepted", Commands.parse({ 10, 0, 0, 0, 0, 0, 10 }).viewTick == 10)
check("negative viewTick rejected", Commands.parse({ 10, 0, 0, 0, 0, 0, -1 }) == nil)
check("fractional viewTick rejected", Commands.parse({ 10, 0, 0, 0, 0, 0, 1.5 }) == nil)
check("viewTick after shot rejected", Commands.parse({ 10, 0, 0, 0, 0, 0, 11 }) == nil)
check("validation rejects viewTick after shot", Commands.validate({ { 10, 0, 0, 0, 0, 0, 11 } }, S(0, 10)) == nil)
local legacyParsed = Commands.parse({ 10, 0, 0, 0, 0, 0 })
local legacyValidated = Commands.validate({ { 10, 0, 0, 0, 0, 0 } }, S(0, 10))
check("legacy command omits viewTick compatibly", legacyParsed ~= nil and legacyParsed.viewTick == nil)
check("legacy normalized command omits viewTick", legacyValidated ~= nil and legacyValidated[1][7] == nil)

print(string.format("commands: %d ok, %d fail", pass, fail))
os.exit(fail == 0 and 0 or 1)

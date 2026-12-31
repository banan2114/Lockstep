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

local rawValidate = Commands.validate
local rawParse = Commands.parse
local function withSeed(command)
    local copy = {}
    for index, value in ipairs(command) do
        copy[index] = value
    end
    if copy[8] == nil then
        copy[8] = 0
    end
    return copy
end
local function compatValidate(batch, state)
    if type(batch) ~= "table" then
        return rawValidate(batch, state)
    end
    local copy = {}
    for index, command in ipairs(batch) do
        copy[index] = type(command) == "table" and withSeed(command) or command
    end
    return rawValidate(copy, state)
end
local function compatParse(command)
    return rawParse(withSeed(command))
end

-- валидный батч
local ok = compatValidate({ { 1, 1, 0, 0 }, { 2, 0, -1, 1 }, { 3, 0.5, 0.5, 2 } }, S(0))
check("valid batch", ok ~= nil and #ok == 3)

-- не таблица / пусто / слишком много
check("not a table", compatValidate("x", S()) == nil)
check("empty", compatValidate({}, S()) == nil)
local big = {}
for i = 1, 20 do
    big[i] = { i, 0, 0, 0 }
end
check("too big", compatValidate(big, S()) == nil)

-- тик назад / не целый / далеко вперёд
check("tick back", compatValidate({ { 5, 0, 0, 0 } }, S(5)) == nil)
check("tick float", compatValidate({ { 1.5, 0, 0, 0 } }, S(0)) == nil)
check("tick ahead", compatValidate({ { 500, 0, 0, 0 } }, S(0, 100)) == nil)
local atWindow = compatValidate({ { 108, 0, 0, 0 } }, S(100, 100))
check("tick at window limit", atWindow ~= nil)
local beyondWindow, beyondReason = compatValidate({ { 109, 0, 0, 0 } }, S(100, 100))
check(
    "tick beyond window limit",
    beyondWindow == nil and string.find(beyondReason, "tick too far ahead", 1, true) ~= nil
)

-- Полная осевая скорость в разных тиках допустима; два ввода в один тик отклоняются.
check("speed hack", compatValidate({ { 1, 1, 0, 0 }, { 2, 1, 0, 0 }, { 3, 1, 0, 0 } }, S(0)) ~= nil)
check("speed hack duplicate tick rejected", compatValidate({ { 1, 1, 0, 0 }, { 1, 1, 0, 0 } }, S(0)) == nil)
local huge = { { 1, 1, 0, 0 }, { 2, 1, 0, 0 }, { 3, 1, 0, 0 }, { 4, 1, 0, 0 } }
check("budget ok", compatValidate(huge, S(0)) ~= nil)

local diagonal10 = {}
for i = 1, 10 do
    diagonal10[i] = { i, 1, 1, 0 }
end
check("10 диагонали", compatValidate(diagonal10, S(0, 1000)) ~= nil)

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
    local clean = compatValidate(batch, state64)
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
check("10 диагонали с пропусками тиков", compatValidate(diagonalGaps, S(0, 1000)) ~= nil)
-- NaN-ось не должна проскочить
local nan = compatValidate({ { 1, 0 / 0, 0, 0 } }, S(0))
check("nan axis neutralized", nan ~= nil and nan[1][2] == 0)

-- Кнопки используют пятибитную маску, включая ручную перезарядку.
check("reload button bit", Commands.BUTTON_RELOAD == 16)
local allButtonBits = Commands.build(1, 0, 0, 31, 0, 0, 0, 0)
check(
    "all button bits including reload roundtrip",
    rawParse(allButtonBits).buttons == 31 and compatValidate({ allButtonBits }, S()) ~= nil
)
check("buttons reject 32", compatValidate({ { 1, 0, 0, 32 } }, S()) == nil)
check("buttons reject negative", compatValidate({ { 1, 0, 0, -1 } }, S()) == nil)
check("nan buttons", compatValidate({ { 1, 0, 0, 0 / 0 } }, S()) == nil)

-- квантование
check("quant clamp", Commands.quantize(5) == 1 and Commands.quantize(-5) == -1)
check("quant -0", Commands.quantize(-0.0000001) == 0)

local pitchValues = { -89, -45, 0, 45, 89 }
for _, pitch in ipairs(pitchValues) do
    local parsed = compatParse(Commands.build(1, 0, 0, 0, 12.345, pitch))
    check("pitch roundtrip " .. tostring(pitch), parsed ~= nil and math.abs(parsed.pitch - pitch) <= 1)
end
local pitchLimits = Commands.limits()
local pitchClamped = compatValidate({ { 1, 0, 0, 0, 0, 120 } }, S(0))
check(
    "pitch range is exposed and clamped",
    pitchLimits.PITCH_MIN == -89 and pitchLimits.PITCH_MAX == 89 and pitchClamped ~= nil and pitchClamped[1][6] == 89
)
check("parsed fields include pitch", compatParse({ 1, 0, 0, 0, 0, -30 }).pitch == -30)

local eightFieldCommand = Commands.build(10, 0.5, -0.25, 5, 45.12, -10.34, 8, 123456789)
local eightFieldParsed = rawParse(eightFieldCommand)
check(
    "8-field command roundtrip",
    eightFieldParsed ~= nil
        and eightFieldParsed.tick == 10
        and math.abs(eightFieldParsed.qfwd - eightFieldCommand[2]) < 1e-9
        and math.abs(eightFieldParsed.qside - eightFieldCommand[3]) < 1e-9
        and eightFieldParsed.buttons == 5
        and eightFieldParsed.yaw == 45.12
        and eightFieldParsed.pitch == -10.34
        and eightFieldParsed.viewTick == 8
        and eightFieldParsed.random_seed == 123456789
        and Commands.limits().FIELDS == 8
)
local zeroSeedCommand = Commands.build(9, 0, 0, 0, 0, 0, 0, 0)
local maxSeedCommand = Commands.build(10, 0, 0, 0, 0, 0, 0, 4294967295)
check("random_seed zero accepted", rawParse(zeroSeedCommand).random_seed == 0)
check("random_seed u32 maximum roundtrip", rawParse(maxSeedCommand).random_seed == 4294967295)
check("random_seed max accepted by validator", rawValidate({ maxSeedCommand }, S(0, 10)) ~= nil)
check("missing random_seed rejected by parse", rawParse({ 10, 0, 0, 0, 0, 0, 0 }) == nil)
check("missing random_seed rejected by validator", rawValidate({ { 10, 0, 0, 0, 0, 0, 0 } }, S(0, 10)) == nil)
check("negative random_seed rejected", rawValidate({ { 10, 0, 0, 0, 0, 0, 0, -1 } }, S(0, 10)) == nil)
check("fractional random_seed rejected", rawValidate({ { 10, 0, 0, 0, 0, 0, 0, 1.5 } }, S(0, 10)) == nil)
check("random_seed beyond u32 rejected", rawValidate({ { 10, 0, 0, 0, 0, 0, 0, 4294967296 } }, S(0, 10)) == nil)

check("viewTick lower bound accepted", compatParse({ 10, 0, 0, 0, 0, 0, 0 }).viewTick == 0)
check("viewTick tick bound accepted", compatParse({ 10, 0, 0, 0, 0, 0, 10 }).viewTick == 10)
check("negative viewTick rejected", compatParse({ 10, 0, 0, 0, 0, 0, -1 }) == nil)
check("fractional viewTick rejected", compatParse({ 10, 0, 0, 0, 0, 0, 1.5 }) == nil)
check("viewTick after shot rejected", compatParse({ 10, 0, 0, 0, 0, 0, 11 }) == nil)
check("validation rejects viewTick after shot", compatValidate({ { 10, 0, 0, 0, 0, 0, 11 } }, S(0, 10)) == nil)
local legacyParsed = rawParse({ 10, 0, 0, 0, 0, 0, 0 })
local legacyValidated = rawValidate({ { 10, 0, 0, 0, 0, 0, 0 } }, S(0, 10))
check("command without random_seed rejected by parse", legacyParsed == nil)
check("command without random_seed rejected by validate", legacyValidated == nil)

print(string.format("commands: %d ok, %d fail", pass, fail))
os.exit(fail == 0 and 0 or 1)

-- Шлюз отрисовки тел. Идея целиком снята с Counterstrafe: настоящие риги игроков
-- помечены атрибутом Parked и НИКОГДА не являются тем, что видит игрок.
-- Видимое тело — локальная копия, которую рендерер держит вне Workspace
-- (в Counterstrafe — внутри workspace.CurrentCamera) и гасит в -5000 по Y, когда тело не видно.
--
-- Клиенту доступ только через эти четыре функции. Если рендерер не зарегистрирован
-- или тело скрыто — drawn() == nil, и всё, что строится на нём (подсветка, аим-ассист,
-- индикаторы), само собой выключается. Один шлюз вместо десяти проверок по коду.

local Bodies = {}

local renderer = nil -- выставляет клиентский модуль рендера тел

function Bodies.setRenderer(fn)
    renderer = fn
end

function Bodies.isParked(character)
    if not character then
        return false
    end
    local ok, value = pcall(function()
        return character:GetAttribute("Parked")
    end)
    return ok and value == true
end

-- Модель, которую реально видно (или nil).
function Bodies.drawn(character)
    if not renderer or not character then
        return nil
    end
    return renderer(character)
end

function Bodies.model(character)
    return Bodies.drawn(character)
end

-- Где тело нарисовано в мире. Для запаркованного рига это НЕ его CFrame.
function Bodies.where(character)
    local model = Bodies.drawn(character)
    if not model then
        return nil
    end
    local root = model:FindFirstChild("HumanoidRootPart")
    if not root then
        return nil
    end
    return root.CFrame
end

-- Перевод точки из пространства рига в пространство нарисованного тела.
-- Нужен, потому что риг лежит на «парковке», а стреляют и целятся по видимому телу.
function Bodies.project(character, point)
    local root = character and character:FindFirstChild("HumanoidRootPart")
    if not root then
        return nil
    end
    if not Bodies.isParked(character) then
        return point
    end
    local drawnCF = Bodies.where(character)
    if not drawnCF then
        return nil
    end
    return (drawnCF * root.CFrame:Inverse()) * point
end

return Bodies

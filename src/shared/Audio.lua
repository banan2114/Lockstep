-- Shared audio catalog helpers and bounded Sound-object pool bookkeeping.
local Audio = {}

function Audio.newPool(definitions, capacity, factory)
    local pool = { slots = {}, capacity = capacity }
    for name, definition in pairs(definitions) do
        if type(definition) == "table" and definition.id then
            local slots = {}
            pool.slots[name] = slots
            for index = 1, capacity do
                local slot = factory and factory(name, definition, index) or {}
                slot.name = name
                slot.definition = definition
                slot.busy = false
                slots[index] = slot
            end
        end
    end
    return pool
end

function Audio.acquire(pool, name)
    local slots = pool.slots[name]
    if not slots then
        return nil
    end
    for _, slot in ipairs(slots) do
        if not slot.busy then
            slot.busy = true
            return slot
        end
    end
    return nil
end

function Audio.release(slot)
    if not slot then
        return false
    end
    local wasBusy = slot.busy
    slot.busy = false
    return wasBusy
end

function Audio.stepDue(state, tick, grounded, speed, strideTicks, speedThreshold)
    if not grounded or speed <= speedThreshold then
        return false
    end
    if state.nextStepTick and tick < state.nextStepTick then
        return false
    end
    state.nextStepTick = tick + strideTicks
    return true
end

function Audio.pitch(definition)
    return definition.pitch or 1
end

function Audio.volume(definition, masterVolume, settingVolume)
    return definition.vol * masterVolume * math.max(0, math.min(1, settingVolume))
end

function Audio.hasOnlyLocalAssets(definitions)
    for _, definition in pairs(definitions) do
        if
            type(definition) == "table"
            and definition.id
            and (type(definition.id) ~= "string" or string.sub(definition.id, 1, 11) ~= "rbxasset://")
        then
            return false
        end
    end
    return true
end

return Audio

local SaveController = {}
SaveController.__index = SaveController

local function failure(message)
    return { ok = false, error = message }
end

function SaveController.new(store, capture, restore)
    assert(store and capture and restore, "save controller requires storage and session seams")
    return setmetatable({ store = store, capture = capture, restore = restore }, SaveController)
end

function SaveController:execute(operation, slot)
    if operation ~= "save" and operation ~= "load" then
        return failure("save operation must be save or load")
    end
    if operation == "save" then
        local captured = self.capture()
        if not captured.ok then
            return captured
        end
        return self.store:save(slot, captured.snapshot)
    end
    local rollback = self.capture()
    if not rollback.ok then
        return rollback
    end
    local loaded = self.store:load(slot)
    if not loaded.ok then
        return loaded
    end
    local restored = self.restore(loaded.snapshot)
    if restored.ok then
        return loaded
    end
    local rolled_back = self.restore(rollback.snapshot)
    if not rolled_back.ok then
        return failure(restored.error .. "; rollback failed: " .. rolled_back.error)
    end
    return failure(restored.error)
end

return SaveController

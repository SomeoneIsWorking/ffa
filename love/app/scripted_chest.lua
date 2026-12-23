-- The chests a room script puts down. Actor types 12, 13 and 14 carry open scripts $0B, $0F and $13,
-- which are wOpenChestScript1..3: a script names what each one runs ($C9-$CB, 00:390E-$392F), and the
-- script it runs turns the chest it was opened from into an empty one ($AF, 00:2CE7).
local ScriptedChest = {}

ScriptedChest.SLOT_OF_SCRIPT = { [0x0B] = 1, [0x0F] = 2, [0x13] = 3 }
ScriptedChest.EMPTY_SFX = 0x0F

function ScriptedChest.set(app, slot, script_index)
    app.chest_scripts[slot] = script_index
    return { ok = true, slot = slot, script_index = script_index }
end

-- The script an object's own index stands for. The slots are not cleared between rooms, but a chest whose
-- slot no script ever set has nothing to run.
function ScriptedChest.resolve(app, script_index)
    local slot = ScriptedChest.SLOT_OF_SCRIPT[script_index]
    if not slot then return script_index end
    return app.chest_scripts[slot]
end

-- $AF on wNPCDroppingChest, the object whose touch started the script.
function ScriptedChest.empty(app)
    local object_id = app.touched_object_id
    if not object_id then return { ok = false, error = "$AF ChangeIntoEmptyChest with no touched chest" } end
    local lifecycle = app.room_npc_lifecycle
    local source = lifecycle:source_actor(object_id)
    if source then
        local released = lifecycle:release_source_actor(object_id)
        if not released.ok then return released end
        local retired = app.npc_runtime:retire_defeated_source(object_id)
        if not retired.ok then return retired end
    end
    local replaced = source and lifecycle:add_empty_chest(source.position) or lifecycle:replace_dynamic_chest(object_id)
    if not replaced.ok then return replaced end
    app.touched_object_id = nil
    return app.audio_session:sound_effect(ScriptedChest.EMPTY_SFX)
end

return ScriptedChest

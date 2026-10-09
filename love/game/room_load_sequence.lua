-- Room-script $F3/$F4: one bank01 jump-table step per guest call, indexed by wScriptOpCounter.
-- loadMapInstantSequence 01:414C and loadMapWithShutterEffectSequence 01:4130 share every step but the
-- shutter. `shutter` is the presentation owner (love/game/room_story_visual_effects.lua), `place` the
-- host's final setup, and `sound_effect` the playback owner's request boundary.
local Sequence = {}
Sequence.__index = Sequence
Sequence.SHUTTER_CLOSE_SFX = 0x24 -- prepareShutterEffect 01:41C3
Sequence.SHUTTER_OPEN_SFX = 0x23 -- loadMapWithShutterFinalSetup 01:43E2

-- `vram` is advanceScriptOpWhenVRAMCopiesDone 01:4477. The port has no tile-copy or background-render
-- queue, so it is always drained and the step takes its one-call minimum.
-- `draw` is drawRoomFromMap 01:4387; its loadMap writes are applied with the final setup, where the host
-- composes the whole load, because no owner reads them on the calls in between.
Sequence.STEPS = {
    load_room_instant = { "count", "vram", "draw", "vram", "final_setup", "end" },
    load_room = { "shutter_prepare", "vram", "shutter_close", "draw", "vram", "final_setup",
        "shutter_open", "end" },
}

local function failure(message)
    return { ok = false, error = message }
end

function Sequence.new(shutter, place, sound_effect)
    if not shutter or type(shutter.start_shutter_close) ~= "function"
        or type(shutter.start_shutter_open) ~= "function" or type(shutter.tick) ~= "function"
        or type(place) ~= "function" or type(sound_effect) ~= "function" then
        return nil, "room load sequence requires a shutter owner, a placement and a sound-effect boundary"
    end
    return setmetatable({ shutter = shutter, place = place, sound_effect = sound_effect, command = nil,
        steps = nil, step = nil, calls = 0, placed = nil }, Sequence)
end

function Sequence:start(command)
    if self.command then return failure("a room load is already running") end
    local steps = type(command) == "table" and Sequence.STEPS[command.op]
    if not steps then return failure("room load sequence received an unknown operation") end
    self.command, self.steps, self.step, self.calls, self.placed = command, steps, 1, 0, nil
    return self:_call()
end

function Sequence:tick()
    if not self.command then return failure("no room load is running") end
    return self:_call()
end

function Sequence:_advance()
    self.step = self.step + 1
    return { ok = true, complete = false, step = self.steps[self.step - 1], calls = self.calls }
end

-- One guest call of the current step.
function Sequence:_call()
    self.calls = self.calls + 1
    local name = self.steps[self.step]
    if name == "count" or name == "vram" or name == "draw" then return self:_advance() end
    if name == "shutter_prepare" then
        local started = self.shutter:start_shutter_close()
        if not started.ok then return started end
        local played = self.sound_effect(Sequence.SHUTTER_CLOSE_SFX)
        if played and played.ok == false then return played end
        return self:_advance()
    end
    if name == "shutter_close" or name == "shutter_open" then
        local moved = self.shutter:tick()
        if not moved.ok then return moved end
        if moved.complete then return self:_advance() end
        return { ok = true, complete = false, step = name, calls = self.calls }
    end
    if name == "final_setup" then
        local placed = self.place(self.command)
        if not placed.ok then return placed end
        self.placed = placed
        if self.command.op == "load_room" then
            local opened = self.shutter:start_shutter_open()
            if not opened.ok then return opened end
            local played = self.sound_effect(Sequence.SHUTTER_OPEN_SFX)
            if played and played.ok == false then return played end
        end
        return self:_advance()
    end
    -- LoadMapEnd 01:448C clears wScriptOpCounter, so the handler fetches the next instruction.
    local result = { ok = true, complete = true, step = name, calls = self.calls, placed = self.placed }
    self.command, self.steps, self.step = nil, nil, nil
    return result
end

return Sequence

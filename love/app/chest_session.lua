-- A death chest's open script (NPC data +$14, runScriptByIndex from the touch love/app/object_touch.lua
-- finds) on the chest script runner, and the message and empty-chest conversion it waits on.
local Runner = require("love.game.npc_chest_script_runner")

local ChestSession = {}
ChestSession.__index = ChestSession

local function failure(message)
    return { ok = false, error = message }
end

function ChestSession.new(lifecycle, world, player, message, runner)
    if not lifecycle or type(lifecycle.replace_dynamic_chest) ~= "function"
        or not world or type(world.source_pixel_position) ~= "function"
        or not player or type(player.position) ~= "table"
        or not message or type(message.tick) ~= "function"
        or not runner or type(runner.tick) ~= "function" then
        return nil, "chest session requires room, world, player, message, and script owners"
    end
    return setmetatable({ lifecycle = lifecycle, world = world, player = player,
        message = message, runner = runner, active_object_id = nil }, ChestSession)
end

function ChestSession:is_active()
    return self.runner:is_active()
end

-- `object_id` is wNPCDroppingChest, the object the conversion replaces.
function ChestSession:start(object_id, script_index)
    if self.runner:is_active() then return failure("chest script is already running") end
    local started = self.runner:start(script_index)
    if not started.ok then return started end
    self.active_object_id = object_id
    return { ok = true, started = true }
end

function ChestSession:tick(held_buttons)
    if not self.runner:is_active() then return { ok = true, blocks_gameplay = false } end
    if self.message:is_active() then
        local message_tick = self.message:tick(held_buttons)
        if not message_tick.ok then return message_tick end
        if message_tick.answer then
            local answered = self.runner.effects:execute({ op = "yes_no_answer", answer = message_tick.answer })
            if not answered.ok then return answered end
        end
        if message_tick.acknowledged then
            local acknowledged = self.runner:acknowledge_message()
            if not acknowledged.ok then return acknowledged end
        end
        return { ok = true, blocks_gameplay = true }
    end
    local step = self.runner:tick()
    if not step.ok then return step end
    if step.state == Runner.WAITING_MESSAGE then
        local source = self.world:source_pixel_position(self.player.position)
        if not source then return failure("chest message player has no source projection") end
        local began = self.message:begin(step.pending.bytes, source.y)
        if not began.ok then return began end
    elseif step.state == Runner.WAITING_CONVERSION then
        if self.active_object_id == nil then return failure("chest conversion has no active source object") end
        local replaced = self.lifecycle:replace_dynamic_chest(self.active_object_id)
        if not replaced.ok then return replaced end
        local confirmed = self.runner:confirm_chest_conversion()
        if not confirmed.ok then return confirmed end
    end
    if not self.runner:is_active() then self.active_object_id = nil end
    return { ok = true, blocks_gameplay = true, state = step.state }
end

return ChestSession

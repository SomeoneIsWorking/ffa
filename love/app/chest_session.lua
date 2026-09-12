local Collision = require("love.game.room_object_collision")
local Touch = require("love.game.player_script_touch")
local Coordinates = require("love.game.room_spawn_coordinates")
local Runner = require("love.game.npc_chest_script_runner")

local ChestSession = {}
ChestSession.__index = ChestSession

local function failure(message)
    return { ok = false, error = message }
end

function ChestSession.new(lifecycle, world, player, message, runner)
    if not lifecycle or type(lifecycle.collision_targets) ~= "function"
        or type(lifecycle.replace_dynamic_chest) ~= "function"
        or not world or type(world.source_pixel_position) ~= "function"
        or type(world.room_position) ~= "function" or type(world.floor_at) ~= "function"
        or not player or type(player.apply_script_touch) ~= "function"
        or not message or type(message.tick) ~= "function"
        or not runner or type(runner.tick) ~= "function" then
        return nil, "chest session requires room, world, player, message, and script owners"
    end
    return setmetatable({ lifecycle = lifecycle, world = world, player = player,
        message = message, runner = runner, active_object_id = nil }, ChestSession)
end

function ChestSession:try_touch()
    if self.runner:is_active() then return { ok = true, touched = false } end
    local collision = Collision.first_overlap(4, self.player.position,
        self.lifecycle:collision_targets())
    if not collision.ok then return collision end
    if not collision.overlaps then return { ok = true, touched = false } end
    local target = collision.target
    if type(target.collision_flags) ~= "number"
        or math.floor(target.collision_flags / 16) ~= 8 then
        return { ok = true, touched = false }
    end
    local script_index = target.open_script_index
    if type(script_index) ~= "number" or script_index < 0 then
        return { ok = true, touched = false }
    end
    local player_source = self.world:source_pixel_position(self.player.position)
    local target_source = self.world:source_pixel_position(target.position)
    if not player_source or not target_source then
        return failure("script-on-touch source projection failed")
    end
    local touch = Touch.resolve(player_source, target_source, target.direction)
    if not touch.ok then return touch end
    local room = self.world:room_position(self.player.position)
    local authored = Coordinates.runtime_pixels_to_authored(room, touch.player_source)
    if not authored.ok then return authored end
    local position = authored.position_xz
    position.y = self.world:floor_at(position)
    if not self.player:apply_script_touch(position, touch.player_direction) then
        return failure("script-on-touch player update failed")
    end
    local started = self.runner:start(script_index)
    if not started.ok then return started end
    self.active_object_id = target.object_id
    return { ok = true, touched = true, object_id = target.object_id, touch = touch }
end

function ChestSession:tick(held_buttons)
    if not self.runner:is_active() then return { ok = true, blocks_gameplay = false } end
    if self.message:is_active() then
        local message_tick = self.message:tick(held_buttons)
        if not message_tick.ok then return message_tick end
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

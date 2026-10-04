local Runner = require("love.game.room_story_runner")

local Session = {}
Session.__index = Session
Session.TRIGGER_COLLISION_FLAGS = 0xC9

local function failure(message)
    return { ok = false, error = message }
end

function Session.new(world, player, message, runner)
    if not world or type(world.source_pixel_position) ~= "function"
        or not player or type(player.position) ~= "table"
        or not message or type(message.begin) ~= "function"
        or not runner or type(runner.start) ~= "function" then
        return nil, "room story session requires world, player, message, and runner owners"
    end
    return setmetatable({ world = world, player = player, message = message, runner = runner }, Session)
end

function Session:start(source, player_facing)
    local started = self.runner:start(source, {
        collision_flags = Session.TRIGGER_COLLISION_FLAGS, player_facing = player_facing,
    })
    if not started.ok then return started end
    return { ok = true, started = true, blocks_gameplay = true, state = started.state }
end

function Session:tick(held_buttons)
    if not self.runner:is_active() then
        return { ok = true, blocks_gameplay = false, state = self.runner.state }
    end
    -- bank03 moveObjectsDuringScript ($4B4F) drains wObjectsMovingDuringScript every frame, while the
    -- script runs or waits, so the NPC movement a script asked for keeps moving behind a message box.
    local pumped = self.runner:pump()
    if pumped and pumped.ok == false then return pumped end
    if self.message:is_active() then
        local message_tick = self.message:tick(held_buttons)
        if not message_tick.ok then return message_tick end
        if message_tick.acknowledged then
            local acknowledged = self.runner:acknowledge_message()
            if not acknowledged.ok then return acknowledged end
        end
        return { ok = true, blocks_gameplay = true, state = self.runner.state }
    end
    local step = self.runner:tick()
    if not step.ok then return step end
    if step.state == Runner.WAITING_MESSAGE then
        local source_position = self.world:source_pixel_position(self.player.position)
        if not source_position then return failure("room story message has no source projection") end
        local began = self.message:begin(step.pending.bytes, source_position.y)
        if not began.ok then return began end
    end
    return { ok = true, blocks_gameplay = true, state = step.state }
end

function Session:is_active()
    return self.runner:is_active()
end

return Session

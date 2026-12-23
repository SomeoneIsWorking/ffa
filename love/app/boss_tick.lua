-- One gameplay tick of the live boss (love/app/boss_fight.lua): its moves, the script it starts, what it
-- leaves when it is gone, and its body against the player's.
local BossFight = require("love.app.boss_fight")
local BossRuntime = require("love.game.boss_runtime")
local PlayerContact = require("love.app.player_contact")
local RoomFlow = require("love.app.room_flow")
local Scripts = require("love.assets.room_scripts")

local BossTick = {}

-- checkNpcsForCollisions' broad phase, both axes.
BossTick.TOUCH_PIXELS = 16

-- runScriptByIndex 00:31AD drops the script while another runs.
local function start_script(app, request)
    if RoomFlow.script_running(app) then return end
    local story, story_error = Scripts.story_for_index(app.rom_bytes, request.index)
    assert(story, story_error)
    local started = RoomFlow.start_story(app, app.room_session.current, story,
        { player_facing = request.direction, collision_flags = BossRuntime.SCRIPT_COLLISION_FLAGS })
    assert(started.ok, started.error)
end

-- bossCollisionHandling's .player 04:445E: a struck boss does not hurt.
local function touch_player(app, runtime)
    if runtime.iframes > 0 or not PlayerContact.vulnerable(app) then return end
    local player, reach = app.simulation.position, BossTick.TOUCH_PIXELS / 16
    for _, part in ipairs(runtime.parts) do
        if part.active and math.abs(part.position.x - player.x) < reach
            and math.abs(part.position.z - player.z) < reach then
            PlayerContact.touch(app, part.stats.touch_damage, part.stats.touch_status_effect, part.position,
                part.direction)
            return
        end
    end
end

function BossTick.run(app)
    local fight = app.boss_fight
    if not fight then return end
    fight.runtime:tick()
    local request = fight.script
    fight.script = nil
    if request then start_script(app, request) end
    if fight.runtime.gone then
        local rewards = fight.runtime.rewards
        assert(app.progression:add_experience(rewards.experience).ok)
        assert(app.progression:add_money(rewards.money).ok)
        BossFight.clear(app)
        return
    end
    BossFight.place(app)
    touch_player(app, fight.runtime)
end

return BossTick

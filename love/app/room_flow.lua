-- The session's area and story orchestration: activating the area under the player (its exit story,
-- install and entry story), starting a story in an area's context, advancing the running story and the
-- area's chest script, and the all-enemies-defeated check.
local Follower = require("love.app.follower")
local RoomArea = require("love.app.room_area")
local RoomStoryBootstrap = require("love.app.room_story_bootstrap")
local Simulation = require("love.game.simulation")

local RoomFlow = {}

function RoomFlow.start_story(app, current, area_story, trigger)
    local story = RoomStoryBootstrap.start(app, current, area_story, Simulation.FACING_INDEX, trigger)
    if not story.ok then return story end
    app.room_story_session, app.room_story_events = story.session, story.events
    app.room_story_visual_effects = story.visual_effects
    return story
end

-- wNextRoomOverride on an ordinary crossing: a maze's exit script sends the way out to another room of the
-- map, where the player comes in at the edge it crossed.
local function redirect(app)
    local target, from = app.next_room, app.room_session.active_room
    local crossed = app.world:room_position(app.simulation.position)
    if not target or not from or not crossed or (crossed.x == from.x and crossed.z == from.z) then
        return { ok = true }
    end
    local position = app.simulation:surface():position_from_source(target, app.world:source_pixel_position(app.simulation.position))
    if not position then
        return { ok = false, error = string.format("the way out leads to room (%d,%d), which has no floor there",
            target.x, target.z) }
    end
    app.simulation.position, app.next_room = position, nil
    return { ok = true }
end

function RoomFlow.activate(app, force)
    if not app.room_session then return { ok = true, changed = false } end
    if not force then
        local redirected = redirect(app)
        if not redirected.ok then return redirected end
    end
    local activated = app.room_session:activate(app.simulation.position, force)
    if activated.ok and activated.exit_story then
        local exit = RoomFlow.start_story(app, activated.current, activated.exit_story)
        if not exit.ok then return exit end
    end
    if not activated.ok or not activated.changed then return activated end
    local current = activated.current
    local installed = RoomArea.install(app, current)
    if not installed.ok then return installed end
    Follower.enter_room(app)
    app.room_story_session, app.room_story_events = nil, nil
    if current.entry_story then
        local story = RoomFlow.start_story(app, current, current.entry_story)
        if not story.ok then return story end
    end
    return activated
end

function RoomFlow.script_running(app)
    return app.room_session.runner:is_active()
        or app.room_story_session ~= nil and app.room_story_session:is_active()
end

function RoomFlow.check_all_enemies_defeated(app)
    if not app.room_session then return end
    local opening = app.chest_session ~= nil and app.chest_session:is_active()
    local checked = app.room_session:check_all_enemies_defeated(opening or RoomFlow.script_running(app),
        app.boss_fight ~= nil)
    assert(checked.ok, checked.error)
    if checked.story then
        local started = RoomFlow.start_story(app, app.room_session.current, checked.story)
        assert(started.ok, started.error)
    end
end

-- Returns whether the story blocks gameplay this tick.
function RoomFlow.advance_story(app)
    if not app.room_story_session then return false end
    local result = app.room_story_session:tick(app.input.held_buttons)
    assert(result.ok, result.error)
    -- The exit script has finished, so the area the player crossed into loads now.
    if not app.room_story_session:is_active() and app.room_session:is_departing() then
        local activated = RoomFlow.activate(app, false)
        assert(activated.ok, activated.error)
    end
    return result.blocks_gameplay
end

function RoomFlow.advance_chest(app)
    if not app.chest_session then return false end
    local result = app.chest_session:tick(app.input.held_buttons)
    assert(result.ok, result.error)
    return result.blocks_gameplay
end

return RoomFlow

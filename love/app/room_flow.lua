-- The session's area and story orchestration: activating the area under the player (its exit story,
-- install and entry story), starting a story in an area's context, advancing the running story and the
-- area's chest script, and the all-enemies-defeated check.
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

function RoomFlow.activate(app, force)
    if not app.room_session then return { ok = true, changed = false } end
    local activated = app.room_session:activate(app.simulation.position, force)
    if activated.ok and activated.exit_story then
        local exit = RoomFlow.start_story(app, activated.current, activated.exit_story)
        if not exit.ok then return exit end
    end
    if not activated.ok or not activated.changed then return activated end
    local current = activated.current
    local installed = RoomArea.install(app, current)
    if not installed.ok then return installed end
    app.room_story_session, app.room_story_events, app.room_story_visual_effects = nil, nil, nil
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
    local checked = app.room_session:check_all_enemies_defeated(RoomFlow.script_running(app))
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

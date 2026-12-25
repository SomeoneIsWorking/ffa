-- The per-tick ladder of windows and scripts that own the tick before gameplay: the room story, the
-- chest script, the message window, the player menu (and the save/load it executes), the level-up
-- window and the status window. Gameplay runs only on a tick none of them holds.
local Follower = require("love.app.follower")
local Input = require("love.input")
local LevelUp = require("love.game.level_up")
local MapOverview = require("love.app.map_overview")
local PlayerCombat = require("love.game.player_combat")
local PlayerStatusFlow = require("love.app.player_status_flow")
local RoomFlow = require("love.app.room_flow")

local ModalLadder = {}

function ModalLadder.advance_message(app)
    if not app.message_controller:is_active() then return false end
    local result = app.message_controller:tick(app.input.held_buttons)
    assert(result.ok, result.error)
    return true
end

-- The menu opens from play alone (.start_button of wMainGameState 0), so no button a script waits for opens it.
function ModalLadder.advance_player_menu(app, frame, story_active)
    if not app.player_menu:is_open() then
        local menu_pressed = math.floor(frame.newly_pressed_buttons / Input.MENU) % 2 == 1
        if menu_pressed and not story_active and not app.status_infliction:is_active() and not app.attack_runtime:is_active() then
            app.player_menu:handle(frame.newly_pressed_buttons)
            return true
        end
        return false
    end
    local action = app.player_menu:handle(frame.newly_pressed_buttons)
    if action and action.kind == "options" then app:toggle_options() end
    if action and action.kind == "execute" then
        local result = app.save_controller:execute(action.operation, action.slot)
        if result.ok then
            local verb = action.operation == "save" and "Saved" or "Loaded"
            app.player_menu:set_message(string.format("%s slot %d", verb, action.slot))
        else
            app.player_menu:set_message(result.error)
        end
    end
    if action and (action.kind == "ask" or action.kind == "map") then
        local owner = action.kind == "ask" and Follower or MapOverview
        local story, story_error = owner.story(app)
        assert(story, story_error)
        local started = RoomFlow.start_story(app, app.room_session.current, story)
        assert(started.ok, started.error)
    end
    return true
end

-- The weapon and magic wheels open where the menu does, and stand as long as their button is held.
function ModalLadder.advance_quick_wheel(app, frame, story_active)
    local wheel = app.quick_wheel
    if not wheel:is_open() then
        if story_active or app.status_infliction:is_active() or app.attack_runtime:is_active() then return false end
        return wheel:show(app.inventory, frame.newly_pressed_buttons)
    end
    local result = wheel:handle(app.input.held_buttons, frame.newly_pressed_buttons)
    assert(result.ok, result.error)
    return true
end

function ModalLadder.advance_level_up(app, frame)
    if not app.level_up then return false end
    -- The window would hide a boss flying to pieces.
    if app.blow_effects and app.blow_effects:scattering() and not app.level_up:is_active() then return false end
    local result = app.level_up:handle(frame.newly_pressed_buttons, app.player_stats.values,
        app.player_vitals, app.player_mana, app.player_effects.stat_buff,
        function() return PlayerCombat.refresh(app.player_combat, app.player_stats.values) end)
    assert(result.ok, result.error)
    if result.changed or result.started or result.completed or result.stats_applied then
        app.last_level_up = result
    end
    -- openLevelUpStatusScreen 02:4EF7: the song comes back with the page after the fanfare.
    if not result.started and app.level_up:is_past_fanfare() and app.audio_session
        and app.audio_session.jingle == LevelUp.FANFARE_MUSIC_REQUEST then
        assert(app.audio_session:resume_song())
    end
    return result.blocks_gameplay == true
end

-- Returns whether any rung holds this tick. An open menu, the level-up and the status rungs are not gated on the story.
function ModalLadder.advance(app, frame)
    local session = app.room_story_session
    local begun = session and session ~= app.last_story_session
    local story_active = RoomFlow.advance_story(app)
    app.last_story_session = session
    local chest_active = not story_active and RoomFlow.advance_chest(app)
    local message_active = not story_active and not chest_active and ModalLadder.advance_message(app)
    local menu_active = not chest_active and not message_active and ModalLadder.advance_player_menu(app, frame, story_active)
    menu_active = menu_active or not chest_active and not message_active and ModalLadder.advance_quick_wheel(app, frame, story_active)
    local level_up_active = not chest_active and not message_active and not menu_active
        and ModalLadder.advance_level_up(app, frame)
    local status_active = not chest_active and not message_active and not menu_active and not level_up_active
        and PlayerStatusFlow.advance_window(app, app.input.held_buttons)
    -- A shut door runs its script again and again while the hero leans on it, each time for one tick: a button pressed on such a
    -- tick is not lost (issue 0233).
    if begun and story_active and not menu_active and not level_up_active and not status_active and not session:is_active() then
        app.input:give_back(frame)
    end
    return story_active or chest_active or message_active or menu_active or level_up_active or status_active
end

return ModalLadder

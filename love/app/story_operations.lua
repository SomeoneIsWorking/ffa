-- The room-script operations the live session performs: the player's facing, place, pose and speed, the
-- open-chest scripts, scrolls and the rest of love/assets/room_story_opcodes.lua's host table. One is
-- made for each running script (love/app/room_story_bootstrap.lua); what outlives a script lives on App.
--
-- `execute` answers `retry` for a guest handler that returned without fetching (the same opcode runs
-- again next frame) and `complete = false` for one that counts frames; `tick` then drives it.
local BossFight = require("love.app.boss_fight")
local ChestScripts = require("love.app.scripted_chest")
local Follower = require("love.app.follower")
local JumpHandler = require("love.game.npc_object_jump_handler")
local MapOverview = require("love.app.map_overview")
local NameEntry = require("love.game.name_entry")
local Overview = require("love.assets.overview")
local PlayerAttack = require("love.app.player_attack")
local PlayerForm = require("love.game.player_form")
local PlayerPlacement = require("love.app.player_placement")
local StoryScroll = require("love.app.story_scroll")
local PlayerStep = require("love.game.room_story_player_step")

local StoryOperations = {}
StoryOperations.__index = StoryOperations

-- scriptOpCodeCheckIfCanOpenMap 00:0D5F: the flag that answers.
StoryOperations.CAN_OPEN_MAP_FLAG = 0x7F
-- playerJumpInit 00:0D51 holds the first phase one frame and every later one eight (00:0D47).
StoryOperations.JUMP_PHASE_FRAMES = 8

local DONE = { ok = true }
local JUMP_DIRECTIONS = { east = 1, west = 2, north = 4, south = 8 }

local function failure(message)
    return { ok = false, error = message }
end

-- `rebind(current)` binds the script's owners to the room a scroll or a follower change leaves it in.
function StoryOperations.new(app, visual_effects, rebind)
    return setmetatable({ app = app, visual_effects = visual_effects,
        scroll = StoryScroll.new(app, rebind), rebind = rebind, active = nil }, StoryOperations)
end

local HANDLERS = {}

for _, facing in ipairs({ "right", "left", "up", "down" }) do
    local compass = ({ right = "east", left = "west", up = "north", down = "south" })[facing]
    HANDLERS["player_face_" .. facing] = function(self)
        self.app.simulation:face(compass)
        return DONE
    end
end

function HANDLERS:player_step_backward()
    local step, step_error = PlayerStep.new(self.app.simulation, self.app.world)
    if not step then return failure(step_error) end
    local started = step:start(true)
    if not started.ok then return started end
    self.active = step
    return started
end

-- setPlayerSpeed 00:0153 and 00:015E.
function HANDLERS:set_fast_movement()
    self.app.simulation.speed = 2
    return DONE
end

function HANDLERS:clear_fast_movement()
    self.app.simulation.speed = 1
    return DONE
end

function HANDLERS:player_set_position(command)
    local app, room = self.app, self.app.room_session.active_room
    -- Offstage nobody is drawn or walks, so there is no place to change.
    if not room then return DONE end
    local source = PlayerPlacement.source_of_tile(command.x, command.y)
    local position, out_of_view = PlayerPlacement.locate(app.world, room, source)
    if not position then
        return failure(string.format("player set-position (%d,%d) has no authored floor in room (%d,%d)",
            source.x, source.y, room.x, room.z))
    end
    app.simulation:place(position)
    app.simulation.out_of_view = out_of_view
    return DONE
end

local Jump = {}
Jump.__index = Jump

-- scriptOpCodePlayerJump 00:0D1B: objectJumpHandler one phase at a time. The base profile moves the player
-- over the floor; the hop itself is height, which the guest can only draw as a smaller Y.
function Jump:tick()
    self.frames = self.frames - 1
    if self.frames > 0 then return { ok = true, complete = false } end
    local simulation = self.simulation
    local result = JumpHandler.dispatch(self.action, self.phase, JUMP_DIRECTIONS[simulation.facing],
        simulation.position, self.floor_query)
    if not result.ok then return result end
    if result.complete then
        simulation.lift = nil
        return { ok = true, complete = true }
    end
    simulation.position = result.position
    self.phase, self.frames = result.action_result, StoryOperations.JUMP_PHASE_FRAMES
    return { ok = true, complete = false }
end

function HANDLERS:player_jump(command)
    if not JumpHandler.is_action(command.operand) then
        return failure(string.format("$8B PlayerJump argument $%02x is outside objectJumpHandler", command.operand))
    end
    local Walkability = require("love.world.walkability")
    self.active = setmetatable({ simulation = self.app.simulation, action = command.operand, phase = 0, frames = 1,
        floor_query = Walkability.step_query(self.app.world, self.app.prop_collision) }, Jump)
    return self.active:tick()
end

function HANDLERS:wait_movement()
    local movement = self.movement
    return { ok = true, retry = movement ~= nil and movement:has_moving_objects() }
end

-- setPlayerNormalSprite 01:50F9 and the four poses that keep the walking form.
local function pose(name)
    return function(self)
        self.app.simulation.script_pose = name
        return DONE
    end
end
HANDLERS.player_hurt_sprite, HANDLERS.player_laydown_sprite = pose("hurt"), pose("down")
HANDLERS.player_in_minecart = pose("minecart")

function HANDLERS:player_normal_sprite()
    local simulation = self.app.simulation
    simulation.script_pose = nil
    local formed = simulation:set_form(PlayerForm.NORMAL)
    if not formed.ok then return formed end
    if not formed.changed and self.app.room_session.active_room then
        local snapped = simulation:snap_to_grid()
        if not snapped.ok then return snapped end
    end
    simulation.speed = 1
    Follower.show(self.app)
    return DONE
end

function HANDLERS:give_follower(command)
    return Follower.give(self.app, command.operand)
end

-- setPlayerOnChocoboat 01:5176, like the other mounts 01:5136 and 01:5156.
function HANDLERS:player_on_chocoboat()
    return self:mount(PlayerForm.CHOCOBOAT)
end

function StoryOperations:mount(form)
    local formed = self.app.simulation:set_form(form)
    if formed.ok then
        self.app.player_hurt:clear()
        self.app.simulation.hurt_pose, self.app.simulation.hurt_hidden = nil, false
        Follower.hide(self.app)
    end
    return formed
end

function HANDLERS:check_can_open_map()
    local map = self.app.room_session.location.map
    return self.app.progression:set_script_flag(StoryOperations.CAN_OPEN_MAP_FLAG,
        not Overview.WITHOUT[map])
end

-- The map screen, 00:11E5, 00:0DBC and 00:11F8.
function HANDLERS:open_map()
    local started
    self.active, started = MapOverview.open(self.app, self.visual_effects)
    return started
end

function HANDLERS:close_map()
    local started
    self.active, started = MapOverview.close(self.app, self.visual_effects)
    return started
end

function HANDLERS:wait_map_close()
    self.active = MapOverview.wait(self.app)
    return { ok = true, complete = false }
end

-- playerAttackDestroy 00:2F7F.
function HANDLERS:clear_player_attack()
    PlayerAttack.stop(self.app)
    return DONE
end

for slot = 1, 3 do
    HANDLERS["chest_script_" .. slot] = function(self, command)
        return ChestScripts.set(self.app, slot, command.script_index)
    end
end

function HANDLERS:change_into_empty_chest()
    return ChestScripts.empty(self.app)
end

-- subtractXP 00:3A14: never below zero.
function HANDLERS:take_xp(command)
    return self.app.progression:take_experience(command.operand)
end

function HANDLERS:take_equipped_item()
    local consumed = self.app.inventory:consume_equipped_item()
    -- 00:3B77 with nothing equipped only clears the empty slot again.
    return consumed.ok and consumed or DONE
end

-- wWindowFlags bit 1.
function HANDLERS:text_speed_lock()
    self.app.message_controller.speed_locked = true
    return DONE
end

function HANDLERS:text_speed_unlock()
    self.app.message_controller.speed_locked = false
    return DONE
end

function HANDLERS:letterbox_effect()
    self.visual_effects.letterbox = true
    return DONE
end

function HANDLERS:normal_effect()
    self.visual_effects.letterbox = false
    return DONE
end

-- setDarkGraphicEffect 00:01F4 is the Dark status's own palette and flag, and wScriptDarknessEffect
-- keeps it on past a cure (conditionallySetDarkGraphicEffect 00:116E).
function HANDLERS:dark_effect()
    return self.app.player_status:set_script_darkness(true)
end

function HANDLERS:clear_dark_effect()
    return self.app.player_status:set_script_darkness(false)
end

function HANDLERS:fade_to_white()
    local started = self.visual_effects:start_fade_to_white()
    if started.ok then self.active = self.visual_effects end
    return started
end

function HANDLERS:spawn_boss(command)
    -- Offstage there is no ground to fight on; the script goes on as if the boss were not met.
    if not self.app.room_session.active_room then return DONE end
    return BossFight.spawn(self.app, command.operand)
end

-- scriptOpCodeStartNameEntry 00:39C7: the script waits on the naming screen.
function HANDLERS:name_entry()
    local app = self.app
    local entry, entry_error = NameEntry.new(app.rom_bytes, app.input.held_buttons,
        function(request) assert(app.audio_session:sound_effect(request)) end,
        function(hero, heroine)
            app.message_controller:set_names(hero, heroine)
            app.name_entry = nil
        end)
    if not entry then return failure(entry_error) end
    app.name_entry = entry
    self.active = { tick = function() return entry:tick(app.input.held_buttons) end }
    return { ok = true, complete = false }
end

-- FullReset: the session ends once this tick is over (love/app.lua), and the title screen opens.
function HANDLERS:reset_game()
    self.app.reset_requested = true
    return { ok = true, retry = true }
end

for operation in pairs(StoryScroll.DIRECTIONS) do
    HANDLERS[operation] = function(self)
        local started = self.scroll:start(operation)
        if started.ok then self.active = self.scroll end
        return started
    end
end

function HANDLERS:set_next_room(command)
    return self.scroll:set_next_room(command.x, command.y)
end

function StoryOperations:execute(command)
    local handler = HANDLERS[command.op]
    if not handler then return failure(string.format("%s is not ported", tostring(command.op))) end
    return handler(self, command)
end

-- Whether an operation runs or refuses; the census test reads it.
function StoryOperations.performs(operation)
    return HANDLERS[operation] ~= nil
end

function StoryOperations:tick()
    if not self.active then return failure("no script operation is running") end
    local result = self.active:tick()
    if not result.ok or result.complete then self.active = nil end
    return result
end

return StoryOperations

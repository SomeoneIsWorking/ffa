-- A companion through the shipping App: $9C puts it in record 0's place, it walks and strikes by itself, it
-- stands with the player on entering a room, it hides under a rider, and the menu's Ask runs its script.
local App = require("love.app")
local Activation = require("love.app.room_story_activation_selftest")
local Follower = require("love.app.follower")
local Playfield = require("love.game.playfield")
local Projectile = require("love.game.npc_projectile")
local RoomArea = require("love.app.room_area")
local RoomFlow = require("love.app.room_flow")
local Scripts = require("love.assets.room_scripts")
local StoryMovement = require("love.app.room_story_movement")
local StoryOperations = require("love.app.story_operations")
local VisualEffects = require("love.game.room_story_visual_effects")

local Selftest = {}
local FRIENDLY_CHOCOBO = 9

local function step(app, count)
    for _ = 1, count or 1 do app:update(App.FIXED_STEP_SECONDS) end
end

local function press(app, key)
    app.input:keypressed(key)
    step(app)
    app.input:keyreleased(key)
    step(app)
end

local function execute(app, command)
    local result = StoryOperations.new(app, VisualEffects.new(), function() return { ok = true } end):execute(command)
    assert(result.ok, result.error)
end

local function together(app, follower)
    return follower.position.x == app.simulation.position.x and follower.position.z == app.simulation.position.z
end

local function assert_given(app)
    local first = app.room_npc_lifecycle.entries[1]
    assert(first.runtime_slot == 0 and not Follower.current(app) and not StoryMovement.follower_present(app.npc_runtime))
    local count, at = #app.targets, first.position
    execute(app, { op = "give_follower", operand = 4 })
    local follower = Follower.current(app)
    assert(follower and follower.actor_id == 4 and follower.runtime_slot == 0 and follower.object_id == 7,
        "a companion takes runtime record 0 and object 7")
    assert(first.active == false and #app.targets == count and #app.npc_runtime.actors == count
        and StoryMovement.follower_present(app.npc_runtime), "it takes the place of the NPC that held them")
    assert(math.abs(follower.position.x - at.x) <= 0.5 and math.abs(follower.position.z - at.z) <= 0.5)
    return follower
end

-- Every kind of companion acts on its own rows of the behaviour table for a while.
local function assert_all_kinds_act(app, home)
    for actor_id = 1, 9 do
        execute(app, { op = "give_follower", operand = actor_id })
        local follower = Follower.current(app)
        local start = home
        follower.position = { x = home.x, y = home.y, z = home.z }
        local moved = false
        for _ = 1, 900 do
            app.player_vitals:fill_to_max(app.player_vitals.max_hp)
            step(app)
            moved = moved or follower.position.x ~= start.x or follower.position.z ~= start.z
        end
        for _, actor in ipairs(app.npc_runtime.actors) do
            assert(not (actor.entry == follower and actor.blocked_on_opaque_action),
                string.format("companion %d stopped: %s", actor_id, tostring(actor.last_result.error)))
        end
        assert(moved, string.format("companion %d never took a step", actor_id))
    end
end

-- Lester's harp ($1B) reaches an enemy beside him, once: the enemy recovers while the shot flies on.
local function assert_strikes(app)
    execute(app, { op = "give_follower", operand = 6 })
    local follower, enemy = Follower.current(app), nil
    for _, target in ipairs(app.targets) do
        if target ~= follower and target.collision_flags >= 0x90 and target.collision_flags < 0xA0 then enemy = target end
    end
    assert(enemy, "the room has an enemy")
    app.projectile_runtime:clear()
    local at = app.simulation.position
    follower.position = { x = at.x, y = at.y, z = at.z }
    enemy.position = { x = at.x + 0.5, y = at.y, z = at.z }
    enemy.stats.physical_defense, enemy.stats.immunity_mask, enemy.has_shield = 4, 0, nil
    enemy.current_hp = 200
    local spawned = app.projectile_runtime:spawn({ projectile_type = follower.stats.projectile_type,
        position = follower.position, direction = 1, owner_object_id = follower.object_id }, at)
    assert(spawned.spawned and Projectile.is_follower_attack(spawned.projectile.definition))
    local ticked = app.projectile_runtime:tick(at, 0, app.targets, false)
    assert(ticked.ok and #ticked.hits == 0, "a companion's shot passes the player by")
    local base = spawned.projectile.definition.power - 4
    local damage = enemy.pending_damage - 0x8000
    assert(damage >= base and damage <= base * 1.25 and enemy.collision_flags < 0x20 and enemy.damage_timer > 0,
        "the enemy takes the shot's own power less its defence, and up to a quarter more")
    assert(spawned.projectile.active, "the shot is not spent")
    app.projectile_runtime:clear()
end

local function assert_enters_with_player(app)
    local follower = Follower.current(app)
    local room = app.room_session.active_room
    app.simulation.position = assert(Activation.floor_in(app.world, room.x, room.z + 1))
    step(app)
    for _ = 1, 4000 do
        if app.room_session.active_room.z == room.z + 1 and not RoomFlow.script_running(app) then break end
        if app.message_controller:is_active() then press(app, "z") else step(app) end
    end
    assert(app.room_session.active_room.z == room.z + 1, "the player is in the next room")
    assert(Follower.current(app) == follower and app.targets[1] == follower, "the companion came along")
    assert(math.abs(follower.position.x - app.simulation.position.x) < 2
        and math.abs(follower.position.z - app.simulation.position.z) < 2, "and stands with the player")
    -- Coming in on the seam between two joined rooms, it stands inside the new one, or it would walk back out.
    local at = app.simulation.position
    local column = room.x * 10
    while not app.world:cell_walkable(column, (room.z + 1) * 8 + 1) do column = column + 1 end
    app.simulation.position = { x = column + 0.5, y = at.y, z = (room.z + 1) * 8 }
    Follower.enter_room(app)
    assert(follower.position.z == (room.z + 1) * 8 + Playfield.MIN_Y / 16, "a companion comes in as far as FFA's room change does")
    app.simulation.position = at
    local census = app.room_session.census.living
    assert(census < #app.room_npc_lifecycle:runtime_records() or census == 0, "a companion is no enemy")
end

local function assert_rides(app)
    execute(app, { op = "give_follower", operand = FRIENDLY_CHOCOBO })
    local follower = Follower.current(app)
    execute(app, { op = "player_on_chocoboat" })
    assert(follower.out_of_view and follower.current_hp == 0, "the ridden companion is out of sight")
    step(app, 30)
    assert(follower.out_of_view)
    execute(app, { op = "player_normal_sprite" })
    assert(not follower.out_of_view and follower.current_hp == Follower.SHOWN_HP and together(app, follower),
        "dismounting puts it beside the player")
end

local function ask(app)
    press(app, "m")
    assert(app.player_menu:is_open())
    press(app, "left")
    local menu = app.player_menu
    for _ = 1, #menu:entries() do
        if menu:entries()[menu.cursor].operation ~= "ask" then press(app, "down") end
    end
    assert(menu:entries()[menu.cursor].operation == "ask")
    press(app, "z")
    assert(not app.player_menu:is_open(), "Ask closes the menu")
    for _ = 1, 200 do
        if app.message_controller.text ~= "" then break end
        step(app)
    end
    local text = app.message_controller.text
    for _ = 1, 4000 do
        if not RoomFlow.script_running(app) and not app.message_controller:is_active() then break end
        press(app, "z")
    end
    return text
end

local function assert_script_runs_again(app)
    local lifecycle = app.room_npc_lifecycle
    local before = {}
    for _, entry in ipairs(lifecycle.entries) do before[entry] = true end
    local ran = app.room_session:run_room_script(app.simulation.position)
    assert(ran.ok, ran.error)
    assert(ran.current.lifecycle == lifecycle and ran.current.actors == lifecycle.entries,
        "$EC joins the NPCs already in the room")
    local actors = {}
    for _, actor in ipairs(app.npc_runtime.actors) do actors[actor.entry] = actor end
    assert(RoomArea.install(app, ran.current).ok)
    for _, actor in ipairs(app.npc_runtime.actors) do
        assert(not before[actor.entry] or actors[actor.entry] == actor, "who was there goes on with what it was doing")
    end
    for entry in pairs(before) do assert(entry.active ~= false) end
    assert(#lifecycle.entries >= 1 and #lifecycle.entries <= 8)
end

function Selftest.run(filesystem, rom)
    local app = Activation.new_session(filesystem, rom)
    Activation.finish_story(app)
    assert(ask(app) == "", "Ask with nobody along runs the empty script $0020")
    local home = assert_given(app).position
    assert_strikes(app)
    assert_all_kinds_act(app, home)
    assert_script_runs_again(app)
    assert_enters_with_player(app)
    assert_rides(app)
    execute(app, { op = "give_follower", operand = 1 })
    assert(ask(app) ~= "", "the girl answers")
    local gone = app.room_npc_lifecycle:release_source_actor(7)
    assert(gone.ok and not Follower.current(app) and Scripts.story_for_index(rom, Follower.NOBODY_SCRIPT))
    print("companion: nine kinds walk and strike, follow into the next room, hide under a rider and answer Ask")
    return true
end

return Selftest

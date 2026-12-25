-- What the player's attack objects do outside their own table: the chain draws the player on, a tile runs its
-- script, and Ice leaves a snowman where an enemy stood.
local AttackPlacement = require("love.game.attack_record_placement")
local AttackTile = require("love.game.attack_tile")
local Collision = require("love.game.room_object_collision")
local Playfield = require("love.game.playfield")
local RoomTouch = require("love.app.room_touch")
local ScriptedChest = require("love.app.scripted_chest")
local Scripts = require("love.assets.room_scripts")
local Touch = require("love.game.room_touch_trigger")
local Walkability = require("love.world.walkability")

local AttackEffects = {}

AttackEffects.SNOWMAN_ACTOR = 0
-- destroyPushableObject 00:2D13 and spawnSnowman: the flags its script tile is tried with.
AttackEffects.SNOWMAN_FLAGS = 0xA9

local PULLS = { east = { 1, 0 }, west = { -1, 0 }, north = { 0, -1 }, south = { 0, 1 } }

-- attackTileChain 01:5230: 16 px on whatever lies there, then onto the 8 px grid. `post` is the 8 px tile the chain caught. FFA's
-- player is on that grid across the pull already; here it may stand beside it, and is then drawn in line with the post: onto the
-- grid's other line the next record would miss the post and leave the player over the water (issue 0218).
local function pull_player(app, post)
    local simulation, world = app.simulation, app.world
    local room, source = world:room_position(simulation.position), world:source_pixel_position(simulation.position)
    local step = PULLS[simulation.facing]
    local across = step[1] == 0 and "x" or "y"
    if post and source[across] % 8 ~= 0 then source[across] = math.floor(post[across] / 2) * 16 + 8 end
    local snapped = Collision.snap_position_to_nearest_tile_8px({
        x = math.max(0, math.min(159, source.x + step[1] * AttackTile.PULL_PIXELS)),
        y = math.max(0, math.min(127, source.y + step[2] * AttackTile.PULL_PIXELS)) })
    assert(snapped.ok, snapped.error)
    local scale = AttackPlacement.VOXEL_SCALE
    local position = { x = room.x * 10 + snapped.position.x * scale, z = room.z * 8 + snapped.position.y * scale }
    position.y = world:floor_at(position) or simulation.position.y
    app.chain_pull = app.chain_pull or { from = simulation.position, step = step }
    simulation.position = position
    return position
end

-- attackTileRunScript 01:5203.
local function run_script(app, script)
    local index = ScriptedChest.resolve(app, script.index)
    if not index then return end
    local story, story_error = Scripts.story_for_index(app.rom_bytes, index)
    assert(story, story_error)
    RoomTouch.queue(app, story, { player_facing = script.player_facing, collision_flags = script.collision_flags })
end

-- 01:5CFF: what Ice struck goes, with no reward, and a snowman stands on the tile it was nearest to. Nil when the
-- object table has no room for one.
local function freeze(app, target)
    -- The guest would take a part of the one boss Ice can harm out of the object table and leave a fight that
    -- nothing can end. Here Ice only wounds it.
    if target.boss then return nil end
    local lifecycle, world = app.room_npc_lifecycle, app.world
    local room, source = Playfield.room_of(world, target.position), Playfield.source_of(world, target.position)
    local released = lifecycle:release_source_actor(target.object_id)
    assert(released.ok, released.error)
    local retired = app.npc_runtime:retire_defeated_source(target.object_id)
    assert(retired.ok, retired.error)
    if not lifecycle:can_add_source_actor() then return nil end
    local tile = { x = math.floor((source.x - 4) / 8), y = math.floor((source.y - 0x0C) / 8) }
    local position = world:position_from_source(room, { x = (tile.x + 1) * 8, y = (tile.y + 2) * 8 })
        or { x = target.position.x, y = target.position.y, z = target.position.z }
    local created = lifecycle:add_source_actor(app.room_session.npcs, { kind = "source_npc",
        actor_id = AttackEffects.SNOWMAN_ACTOR, position = position, direction = "south", direction_index = 3,
        initial_direction = 8 })
    assert(created.ok, created.error)
    local attached = app.npc_runtime:attach_actor(created.entry)
    assert(attached.ok, attached.error)
    return created.entry
end

-- objectCheckTriggerScriptOrSpikeTile: a snowman made on a switch holds it down at once.
local function weigh_down(app, snowman)
    local world = app.world
    local source = Playfield.source_of(world, snowman.position)
    if not source then return end
    local x, y = math.floor(source.x / 8) - 1, math.floor(source.y / 8) - 1
    RoomTouch.object_probes(app, Playfield.room_of(world, snowman.position), {
        { x = x, y = y, direction = Touch.SOUTH }, { x = x + 1, y = y, direction = Touch.SOUTH },
    }, AttackEffects.SNOWMAN_FLAGS)
end

-- FFA's player stands with its middle on the very edge of a wall or of water; the authored ground ends one pixel before an edge to
-- the east or south, and a chain that pixel too short misses the post of a river (map $00 (8,10)).
local function at_edge(pixel) return pixel % 8 == 7 and pixel + 1 or pixel end

local CHAIN, FIRST_SPELL, REACH = 3, 8, 8
local AHEAD = { east = { 1, 0 }, west = { -1, 0 }, north = { 0, -1 } }

-- FFA's hero is stopped eight pixels before a wall to the side or behind; ours may lean on it, and a blow from there would go past
-- the tile it is meant for (issue 0282). It is reckoned from where FFA has the hero; what is seen does not
-- move. A spell keeps its own start: Ice flies over a tree right before the hero.
local function player_source(app, position)
    local source = app.world:source_pixel_position(position)
    if not source then return nil end
    local kind = app.attack_runtime.attack_animation_frame % 0x10
    if kind == CHAIN then return { x = at_edge(source.x), y = at_edge(source.y) } end
    if kind >= FIRST_SPELL then return { x = source.x, y = source.y } end
    local ahead = AHEAD[app.simulation.facing]
    for pixel = 1, ahead and REACH or 0 do
        local probe = { x = position.x + ahead[1] * pixel / 16, y = position.y, z = position.z + ahead[2] * pixel / 16 }
        if not Walkability.ground_at(app.world, app.prop_collision, probe) then
            local back = REACH - pixel + 1
            return { x = math.max(0, source.x - ahead[1] * back), y = source.y - ahead[2] * back }
        end
    end
    return { x = source.x, y = source.y }
end

function AttackEffects.hooks(app)
    return {
        player_source = function(position) return player_source(app, position) end,
        heal_player = function(amount) assert(app.player_vitals:restore_health(amount).ok) end,
        strike_projectile = function(position, range) return app.projectile_runtime:strike(position, range) end,
        pull_player = function(post) return pull_player(app, post) end,
        run_script = function(script) return run_script(app, script) end,
        freeze = function(target) return freeze(app, target) end,
        weigh_down = function(snowman) return weigh_down(app, snowman) end,
    }
end

return AttackEffects

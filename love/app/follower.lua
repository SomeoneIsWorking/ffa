-- The companion: given by $9C, brought along into every room, out of sight while the player rides it, and
-- asked from the menu. It is an ordinary actor of the room's object table (record 0, class $Dx, see
-- love/game/room_npc_lifecycle.lua); this module is what the player and the scripts do with it.
local DeathChestPosition = require("love.game.death_chest_position")
local Playfield = require("love.game.playfield")
local Scripts = require("love.assets.room_scripts")

local Follower = {}

-- 02:572E: with nobody along, Ask runs script $0020.
Follower.NOBODY_SCRIPT = 0x20
-- showFollower 00:2907 puts $55 in both HP bytes; hideFollower 00:28EC puts 0 there, and a companion with
-- no HP stands at the picture's edge (npcDeathAction .follower 03:4EA0).
Follower.SHOWN_HP = 0x5555

local function failure(message)
    return { ok = false, error = message }
end

function Follower.current(app)
    return app.room_npc_lifecycle and app.room_npc_lifecycle:follower() or nil
end

local function stand_on_player(app, follower)
    local at = app.simulation.position
    follower.position, follower.y = { x = at.x, y = at.y, z = at.z }, at.y
    follower.out_of_view = follower.current_hp == 0 or app.simulation.out_of_view
end

-- initEnemiesCounterAndMoveFolower 03:4C38: on entering a room the companion is where the player is. FFA's room change has
-- by then carried the player to the edge objects stop at (checkPlayfieldBoundaryCollision); here rooms join and the player
-- is on the seam, from where a companion would walk off out of the room.
function Follower.enter_room(app)
    local follower = Follower.current(app)
    if not follower then return end
    stand_on_player(app, follower)
    local world = app.world
    local room, at = world:room_position(follower.position), world:source_pixel_position(follower.position)
    if not room or not at then return end
    local inside = world:position_from_source(room, {
        x = math.max(Playfield.MIN_X, math.min(Playfield.MAX_X, at.x)), y = math.max(Playfield.MIN_Y, math.min(Playfield.MAX_Y - 8, at.y)) })
    if inside and world:cell_walkable(math.floor(inside.x), math.floor(inside.z)) then follower.position, follower.y = inside, inside.y end
end

-- giveFollower 03:43C5: record 0's NPC goes and the companion is made on the tile it stood nearest to.
function Follower.give(app, actor_id)
    local lifecycle = app.room_npc_lifecycle
    -- Offstage there is no floor to stand on; the companion is met again in the next room that is built.
    local replaced
    for _, entry in ipairs(lifecycle.entries) do
        if entry.runtime_slot == 0 and entry.active ~= false then replaced = entry end
    end
    if not replaced and app.room_session.active_room then
        return failure("$9C GiveFollower needs an NPC in runtime record 0 to take the place of")
    end
    local position = app.simulation.position
    if replaced and app.room_session.active_room then
        local nearest = DeathChestPosition.nearest_authored(app.world, replaced.position)
        -- The authored floor can end short of the tile the guest would round to.
        position = nearest.ok and nearest.position or replaced.position
    end
    if replaced then
        local released = lifecycle:release_source_actor(replaced.object_id)
        if not released.ok then return released end
        local retired = app.npc_runtime:retire_defeated_source(replaced.object_id)
        if not retired.ok then return retired end
    end
    local created = lifecycle:add_source_actor(app.room_session.npcs, { kind = "source_npc", actor_id = actor_id,
        position = { x = position.x, y = position.y, z = position.z }, direction = "south", direction_index = 3,
        initial_direction = 8 })
    if not created.ok then return created end
    return app.npc_runtime:attach_actor(created.entry)
end

-- A loaded save's companion, `actor_id` or nobody, in record 0 of the area the load leaves: the room it enters
-- takes it over as any room does (RoomSession:new_lifecycle).
function Follower.rejoin(app, actor_id)
    local current = app.room_session and app.room_session.current
    if not current then return failure("a loaded save has no area to bring its companion from") end
    local lifecycle = current.lifecycle
    for _, entry in ipairs(lifecycle.entries) do
        if entry.active ~= false then
            local released = lifecycle:release_source_actor(entry.object_id)
            if not released.ok then return released end
        end
    end
    if not actor_id then return { ok = true } end
    local at = app.simulation.position
    return lifecycle:add_source_actor(app.room_session.npcs, { kind = "source_npc", actor_id = actor_id,
        position = { x = at.x, y = at.y, z = at.z }, direction = "south", direction_index = 3, initial_direction = 8 })
end

-- hideFollower 00:28D5, when the player mounts it.
function Follower.hide(app)
    local follower = Follower.current(app)
    if follower then follower.current_hp, follower.out_of_view = 0, true end
end

-- showFollower 00:28F0 and the place setPlayerNormalSprite 01:512C gives it.
function Follower.show(app)
    local follower = Follower.current(app)
    if not follower then return end
    follower.current_hp = Follower.SHOWN_HP
    stand_on_player(app, follower)
end

-- The menu's Ask, 02:571F: the companion's own script (getFollowerScript 00:290D), or the empty
-- script $0020.
function Follower.story(app)
    local follower = Follower.current(app)
    local index = follower and follower.definition.script_index or 0
    return Scripts.story_for_index(app.rom_bytes, index ~= 0 and index or Follower.NOBODY_SCRIPT)
end

return Follower

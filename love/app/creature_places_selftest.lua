-- Every creature a room puts at a place of chance has one there: the walkers on the ground, the fish in the water
-- (collision mode 5) and the flyers over both (mode 3). Without one FFA's own search for a place never ends.
local Activation = require("love.app.room_story_activation_selftest")
local Context = require("love.game.room_npc_context")
local Placement = require("love.game.room_spawn_placement")
local Roster = require("love.game.room_npc_roster")
local Water = require("love.world.water")

local Selftest = {}

local SWIMS, FLIES = 5, 3
-- Rooms nobody comes to: a thicket the mountains closed over, and one of $0E that is all wall.
local EMPTY = { ["0:2,2"] = true, ["14:4,7"] = true }
local FAR = { x = -100, y = -100 }

local function places(world, obstruction, definitions, room, actor_id)
    local placement, found = Placement.new(world, obstruction, definitions, room), {}
    for y = 2, 12 do
        for x = 2, 16 do
            local allowed = placement:allow(actor_id, { x = x, y = y }, FAR)
            assert(allowed.ok, allowed.error)
            if allowed.allowed then found[#found + 1] = { x = x, y = y } end
        end
    end
    return found
end

local function assert_swims(entry, room, tile)
    for column = 0, 1 do
        local word = entry.water:word(room.x * 20 + tile.x + column, room.z * 16 + tile.y + 1)
        assert(word and Water.swims(word, tile.y + 1),
            string.format("a fish in %02X(%d,%d) is out of the water", entry.world.map, room.x, room.z))
    end
end

-- 02(0,6): two creatures stand in cages of trees one tile wide, over the plates they are to be frozen on.
local function assert_caged(world)
    local land = world.media[1]
    for _, x in ipairs({ 3.5, 6.5 }) do
        local at = { x = x, y = 0, z = 55 }
        at.y = assert(world:ground_at(at), "the plate is no ground")
        for _, step in ipairs({ -1 / 8, 1 / 8 }) do
            assert(not land:floor_for_step(at, { x = x + step, y = at.y, z = at.z }), "a caged creature walks into the trees")
        end
        assert(land:floor_for_step(at, { x = x, y = at.y, z = at.z - 1 / 8 }), "a caged creature cannot move at all")
    end
end

function Selftest.run(filesystem, rom)
    local app = Activation.new_session(filesystem, rom)
    local session, count = app.room_session, { [SWIMS] = 0, [FLIES] = 0 }
    local definitions, rooms = session.npcs.definitions, 0
    for map, scripts in pairs(session.scripts_by_map) do
        local entry = app.world_maps:entry(map)
        local context = Context.new(scripts, session.spawns, session.progression, session.random)
        for _, record in pairs(scripts.rooms) do
            local room = record.room
            local activation = not record.unused and entry.world:has_room(map, room) and not EMPTY[map .. ":" .. room.x .. "," .. room.z]
                and context:activate(room)
            if activation and activation.ok and activation.active then
                rooms = rooms + 1
                for _, column_index in ipairs(activation.spawn_columns) do
                    local column = session.spawns.rows[activation.table_index + 1][column_index + 1]
                    for _, actor_id in ipairs(column.random_location and column.choices or {}) do
                        local found = places(entry.world, entry.prop_collision, definitions, room, actor_id)
                        assert(#found > 0, string.format("%02X(%d,%d) has no place for its NPC $%02x", map, room.x, room.z, actor_id))
                        local mode = definitions[actor_id].collision_byte % 8
                        if count[mode] then count[mode] = count[mode] + 1 end
                        if mode == SWIMS then
                            for _, tile in ipairs(found) do assert_swims(entry, room, tile) end
                            local source = assert(Roster.source_entry(entry.world, { npc_type = actor_id,
                                position_xz = { x = room.x * 10 + (found[1].x + 1) / 2, z = room.z * 8 + (found[1].y + 2) / 2 } }, definitions[actor_id]))
                            assert(source.position.y == entry.water:floor_at(source.position), "a fish lies as high as its water")
                        end
                    end
                end
            end
        end
    end
    assert(rooms > 200 and count[SWIMS] > 20 and count[FLIES] > 40, "too few rooms were seen")
    assert_caged(app.world_maps:entry(2).world)
    -- The hero rides into a path two tiles wide: no place there is as far off as FFA asks.
    local narrow = session:populate({ x = 10, z = 4 }, { x = 109.875, y = -1, z = 38 })
    assert(narrow.ok, narrow.error)
    print(string.format("creatures: %d rooms have a place for each; %d fish all in the water, %d flyers", rooms, count[SWIMS], count[FLIES]))
    return true
end

return Selftest

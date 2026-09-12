local Npc = require("love.assets.npc")
local NpcRoster = require("love.assets.npc_roster")
local Context = require("love.game.room_npc_context")
local Placement = require("love.game.room_spawn_placement")
local Transaction = require("love.game.room_spawn_transaction")
local CollisionAdapter = require("love.game.npc_collision_adapter")

local RoomRoster = {}

local function failure(message)
    return nil, message
end

function RoomRoster.player_tile(world, player_position)
    local source = world:source_pixel_position(player_position)
    if not source then return failure("room NPC player position has no source projection") end
    local nearest = CollisionAdapter.nearest_tile_8px(source)
    return { x = nearest.x, y = nearest.z }
end

function RoomRoster.from_room(rom, scripts, spawn_table, map_collision, room, player_position, world,
    progression, random, behavior_table)
    local context = Context.new(scripts, spawn_table, progression, random)
    if context.error then return failure(context.error) end
    local activation = context:activate(room)
    if not activation.ok then return failure(activation.error) end
    if not activation.active then
        return { entries = {}, definitions = {}, behavior_table = behavior_table, activation = activation }
    end
    local definitions = {}
    local placement = Placement.new(map_collision, definitions, room)
    local transaction = Transaction.new(spawn_table, random)
    if transaction.error then return failure(transaction.error) end
    local entries = {}
    local player_tile, player_error = RoomRoster.player_tile(world, player_position)
    if not player_tile then return failure(player_error) end
    local result = transaction:execute(activation, player_tile,
        function(actor_id, source_tile, player_tile)
            local definition = definitions[actor_id]
            if not definition then
                local definition_error
                definition, definition_error = Npc.decode_actor_definition(rom, actor_id)
                if not definition then return { ok = false, error = definition_error } end
                definitions[actor_id] = definition
            end
            return placement:allow(actor_id, source_tile, player_tile)
        end,
        function(request)
            local xz = request.position_xz
            local position = { x = xz.x, z = xz.z }
            position.y = world:floor_at(position)
            if position.y == nil then return { ok = false, error = "source NPC has no authored floor" } end
            local source_entry = {
                kind = "source_npc", actor_id = request.npc_type, object_id = 7 + #entries,
                position = { x = position.x, y = position.y, z = position.z }, direction = "south",
                direction_index = 3, initial_direction = 8,
            }
            local entry, entry_error = NpcRoster.entry_from_source(rom, source_entry,
                definitions, random)
            if not entry then return { ok = false, error = entry_error } end
            entries[#entries + 1] = entry
            return { ok = true }
        end)
    if not result.ok then return failure(result.error) end
    return { entries = entries, definitions = definitions, behavior_table = behavior_table,
        activation = activation, requests = result.requests }
end

return RoomRoster

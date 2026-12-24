local NpcAction = require("love.game.npc_action")
local NpcBehavior = require("love.game.npc_behavior")
local Context = require("love.game.room_npc_context")
local Placement = require("love.game.room_spawn_placement")
local Transaction = require("love.game.room_spawn_transaction")
local CollisionAdapter = require("love.game.npc_collision_adapter")
local Walkability = require("love.world.walkability")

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

-- What one spawned actor can select, as the source dispatch families. The NPC_DATA selector bytes
-- name the four npcBehaviorTable rows this actor's bank03 $40a7-$40b5 column choice can reach, and
-- each byte in those rows is one public action, so the families here are exactly what the room's
-- spawn can hand love/game/npc_action. Returns nil plus a message when the entry carries no decoded
-- definition, and reports an unported family by name rather than dropping it, so a roster whose
-- actors can select an action this product refuses is visible instead of silently narrower.
function RoomRoster.selectable_families(entry, behavior_table)
    local definition = type(entry) == "table" and entry.definition or nil
    if not definition or type(definition.behavior_bytes) ~= "string" then
        return failure("room NPC entry carries no decoded NPC_DATA selector bytes")
    end
    local candidates = NpcBehavior.candidate_actions(definition.behavior_bytes, behavior_table)
    if not candidates.ok then
        return failure(candidates.error)
    end
    local families, unported = NpcAction.families_for(candidates.actions), {}
    for _, family in ipairs(families) do
        if not family.owner then
            unported[#unported + 1] = family.name
        end
    end
    local by_name = {}
    for _, family in ipairs(families) do
        by_name[family.name] = family
    end
    return { ok = true, actor_id = entry.actor_id, selector_bytes = definition.behavior_bytes,
        selectors = candidates.selectors, actions = candidates.actions, families = families,
        families_of = by_name, unported_families = unported }
end

-- The level of the ground nearest `position` in its room, or of the water in a room without any. FFA also
-- stands things in walls and over water: what a door hides, a switch, a fish.
local function nearest_level(world, position)
    -- Row 14, under a south door, stands on the room's lower edge.
    local room = world:room_position({ x = position.x, z = position.z - (position.z % 8 == 0 and 0.5 or 0) })
    local nearest, level = math.huge, nil
    for z = room.z * 8 + 0.5, room.z * 8 + 7.5, 0.5 do
        for x = room.x * 10 + 0.5, room.x * 10 + 9.5, 0.5 do
            local apart = math.abs(x - position.x) + math.abs(z - position.z)
            if apart < nearest then
                local floor = world:floor_at({ x = x, z = z })
                if floor then nearest, level = apart, floor end
            end
        end
    end
    local stage = not level and world.stage_at and world:stage_at(position)
    local water = stage and stage:water_at(math.floor(position.x), math.floor(position.z))
    return level or water and water.level
end

-- The source entry one spawn request places: its type at its authored position on the ground, or on what else its
-- `definition` moves over, facing south.
function RoomRoster.source_entry(world, request, definition)
    local position = { x = request.position_xz.x, z = request.position_xz.z }
    local medium = Walkability.medium(world, nil, definition and definition.collision_byte or 0)
    position.y = medium:floor_at(position) or nearest_level(world, position)
    if position.y == nil then return failure("source NPC has no authored floor") end
    return { kind = "source_npc", actor_id = request.npc_type, position = position, direction = "south",
        out_of_view = request.out_of_view, direction_index = 3, initial_direction = 8 }
end

-- `create(source_entry)` puts one spawn in the room's object table (love/game/room_npc_lifecycle.lua) and
-- answers its entry, or `skipped` when the table is full: spawnNPC 03:435B then gives up on it quietly.
function RoomRoster.from_room(npc_assets, scripts, spawn_table, obstruction, room, player_position, world,
    progression, random, behavior_table, create)
    local context = Context.new(scripts, spawn_table, progression, random)
    if context.error then return failure(context.error) end
    local activation = context:activate(room)
    if not activation.ok then return failure(activation.error) end
    if not activation.active then
        return { entries = {}, definitions = {}, behavior_table = behavior_table, activation = activation,
            spawns = context.spawns }
    end
    local definitions = {}
    local placement = Placement.new(world, obstruction, definitions, room)
    local transaction = Transaction.new(spawn_table, random)
    if transaction.error then return failure(transaction.error) end
    local entries = {}
    local player_tile, player_error = RoomRoster.player_tile(world, player_position)
    if not player_tile then return failure(player_error) end
    local result = transaction:execute(activation, player_tile,
        function(actor_id, source_tile, player_tile)
            local definition = definitions[actor_id]
            if not definition then
                definition = npc_assets.definitions[actor_id]
                if not definition then return { ok = false, error = "room spawn type has no decoded NPC asset" } end
                definitions[actor_id] = definition
            end
            return placement:allow(actor_id, source_tile, player_tile)
        end,
        function(request)
            local source_entry, source_error = RoomRoster.source_entry(world, request, definitions[request.npc_type])
            if not source_entry then return { ok = false, error = source_error } end
            local created = create(source_entry)
            if created.ok and not created.skipped then entries[#entries + 1] = created.entry end
            return created
        end)
    if not result.ok then return failure(result.error) end
    return { entries = entries, definitions = definitions, behavior_table = behavior_table,
        activation = activation, requests = result.requests, spawns = context.spawns }
end

return RoomRoster

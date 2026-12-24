local Placement = require("love.game.room_spawn_placement")
local Transaction = require("love.game.room_spawn_transaction")
local Roster = require("love.game.room_npc_roster")

local StorySpawns = {}
StorySpawns.__index = StorySpawns

local function failure(message)
    return { ok = false, error = message }
end

function StorySpawns.new(spawns, npc_assets, lifecycle, obstruction, room, player, world, random, on_types_changed,
    on_spawn)
    if not spawns or type(spawns.activate) ~= "function" or type(spawns.rows) ~= "table"
        or type(spawns.active_table) ~= "number"
        or type(npc_assets) ~= "table" or type(npc_assets.definitions) ~= "table"
        or type(npc_assets.stats) ~= "table"
        or not lifecycle or type(lifecycle.add_source_actor) ~= "function"
        or (obstruction ~= nil and type(obstruction.blocks_step) ~= "function")
        or type(room) ~= "table" or type(player) ~= "table" or type(player.position) ~= "table"
        or not world or type(world.floor_at) ~= "function" or type(world.ground_at) ~= "function"
        or type(random) ~= "table" or type(random.next_byte) ~= "function"
        or type(on_types_changed) ~= "function" or type(on_spawn) ~= "function" then
        return nil, "room story spawns require tables, lifecycle, props, room, player, world, RNG, and callbacks"
    end
    return setmetatable({ spawns = spawns, npc_assets = npc_assets, lifecycle = lifecycle,
        obstruction = obstruction, room = room, player = player, world = world, random = random,
        on_types_changed = on_types_changed, on_spawn = on_spawn }, StorySpawns)
end

function StorySpawns:execute(command)
    if command.op == "set_npc_types" then return self:_set_types(command.table_index) end
    if command.op == "spawn_npc" then return self:_spawn_column(command.column) end
    return failure("room story spawn owner received an unknown operation")
end

function StorySpawns:_set_types(table_index)
    local activation = self.spawns:activate(table_index)
    if not activation.ok then return activation end
    local changed = self.on_types_changed(activation.spawn_types)
    if not changed.ok then return changed end
    return { ok = true, table_index = activation.table_index, spawn_types = activation.spawn_types,
        random_bytes = activation.random_bytes }
end

function StorySpawns:_spawn_column(column)
    if type(column) ~= "number" or column ~= math.floor(column) or column < 0 or column >= 3
        or self.spawns.active_table < 0 or type(self.spawns.active_types) ~= "table" then
        return failure("room story NPC spawn requires an active table and valid column")
    end
    local transaction = Transaction.new({ rows = self.spawns.rows }, self.random)
    if transaction.error then return failure(transaction.error) end
    local player_tile, player_error = Roster.player_tile(self.world, self.player.position)
    if not player_tile then return failure(player_error) end
    local definitions = {}
    local placement = Placement.new(self.world, self.obstruction, definitions, self.room)
    local activation = { room = self.room, table_index = self.spawns.active_table,
        spawn_types = self.spawns.active_types, spawn_columns = { column } }
    local result = transaction:execute(activation, player_tile,
        function(actor_id, source_tile, current_player_tile)
            local definition = definitions[actor_id]
            if not definition then
                definition = self.npc_assets.definitions[actor_id]
                if not definition then return failure("room story spawn type has no decoded NPC asset") end
                definitions[actor_id] = definition
            end
            return placement:allow(actor_id, source_tile, current_player_tile)
        end,
        function(request)
            -- spawnNPC 03:435B gives up quietly when the object table is full.
            if not self.lifecycle:can_add_source_actor() then return { ok = true, skipped = true } end
            local source_entry, source_error = Roster.source_entry(self.world, request, self.npc_assets.definitions[request.npc_type])
            if not source_entry then return failure(source_error) end
            local created = self.lifecycle:add_source_actor(self.npc_assets, source_entry)
            if not created.ok then return created end
            local published = self.on_spawn(created.entry)
            if not published.ok then return published end
            return { ok = true, entry = created.entry }
        end)
    if not result.ok then return result end
    return { ok = true, column = column, requests = result.requests }
end

return StorySpawns

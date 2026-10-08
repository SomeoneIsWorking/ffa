local Scripts = require("love.assets.map00_room_scripts")
local Spawns = require("love.assets.npc_spawn")
local SpawnableAssets = require("love.assets.npc_spawnable_assets")
local Collision = require("love.game.map00_tile_collision")
local Roster = require("love.game.room_npc_roster")
local Lifecycle = require("love.game.room_npc_lifecycle")
local ChestBootstrap = require("love.app.chest_bootstrap")
local SetupRuntime = require("love.game.room_setup_runtime")

local RoomSession = {}
RoomSession.__index = RoomSession

local function failure(message)
    return { ok = false, error = message }
end

function RoomSession.from_rom(rom, collision_data, world, progression, inventory, random, behavior_table,
    audio)
    local scripts, scripts_error = Scripts.decode(rom)
    if not scripts then return nil, scripts_error end
    local spawns, spawns_error = Spawns.decode(rom)
    if not spawns then return nil, spawns_error end
    local npcs, npcs_error = SpawnableAssets.decode(rom, spawns)
    if not npcs then return nil, npcs_error end
    local chest, chest_error = ChestBootstrap.decode(rom, progression, inventory, random, audio)
    if not chest then return nil, chest_error end
    return setmetatable({ collision_data = collision_data, scripts = scripts, spawns = spawns,
        npcs = npcs, chest_assets = chest.assets, runner = chest.runner, world = world,
        progression = progression, random = random, behavior_table = behavior_table,
        active_room = nil, current = nil }, RoomSession)
end

function RoomSession:activate(position, force)
    local room = self.world:room_position(position)
    if not room then return failure("room NPC activation has no authored room") end
    if not force and self.active_room and room.x == self.active_room.x
        and room.z == self.active_room.z then
        return { ok = true, changed = false, room = self.active_room, current = self.current }
    end
    if self.runner:is_active() then return failure("cannot leave a room during an active chest script") end
    local previous_random = { state0 = self.random.state0, state1 = self.random.state1 }
    local collision = Collision.new(self.collision_data, room.x, room.z)
    if collision.error then return failure(collision.error) end
    local roster, roster_error = Roster.from_room(self.npcs, self.scripts, self.spawns,
        collision, room, position, self.world, self.progression, self.random, self.behavior_table)
    if not roster then
        self.random.state0, self.random.state1 = previous_random.state0, previous_random.state1
        return failure(roster_error)
    end
    local lifecycle, lifecycle_error = Lifecycle.new(roster.entries, self.chest_assets,
        self.random, self.world)
    if not lifecycle then
        self.random.state0, self.random.state1 = previous_random.state0, previous_random.state1
        return failure(lifecycle_error)
    end
    local committed = SetupRuntime.commit(roster.activation.flag_writes, self.progression)
    if not committed.ok then
        self.random.state0, self.random.state1 = previous_random.state0, previous_random.state1
        return committed
    end
    self.active_room = room
    local record = self.scripts.rooms[room.z * 16 + room.x + 1]
    self.current = { actors = roster.entries, lifecycle = lifecycle,
        spawn_types = roster.activation.spawn_types,
        spawns = roster.spawns,
        script_index = roster.activation.script_index,
        room = roster.activation.room,
        map_collision = collision,
        unsupported_script = roster.activation.unsupported,
        story_source = record.story_source, story_programs = record.story_programs }
    return { ok = true, changed = true, room = room, current = self.current }
end

return RoomSession

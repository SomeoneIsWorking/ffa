local Scripts = require("love.assets.room_scripts")
local Spawns = require("love.assets.npc_spawn")
local SpawnableAssets = require("love.assets.npc_spawnable_assets")
local Roster = require("love.game.room_npc_roster")
local Lifecycle = require("love.game.room_npc_lifecycle")
local ChestBootstrap = require("love.app.chest_bootstrap")
local SetupRuntime = require("love.game.room_setup_runtime")
local ClearedHistory = require("love.game.room_cleared_history")
local EnemyCensus = require("love.game.room_enemy_census")
local PassiveRespawn = require("love.game.room_passive_respawn")
local Door = require("love.game.room_door")
local MapCollision = require("love.assets.map_collision")
local MapHeader = require("love.assets.map_header")
local TileMutation = require("love.game.room_tile_mutation")

local RoomSession = {}
RoomSession.__index = RoomSession
-- loadRoomMetaTilesRLE 00:242B clears and sets this flag from the cleared-area history.
RoomSession.RECENTLY_CLEARED_FLAG = 7

local function failure(message)
    return { ok = false, error = message }
end

-- `world_maps` is the authored registry (love/world/world_maps.lua); each authored map's room records
-- are decoded here, and the session's location chooses which map's world, props and records are live.
function RoomSession.from_rom(rom, world_maps, progression, inventory, random, behavior_table, audio)
    local scripts = {}
    for _, map in ipairs(world_maps.order) do
        local decoded, scripts_error = Scripts.decode(rom, map)
        if not decoded then return nil, scripts_error end
        scripts[map] = decoded
    end
    local spawns, spawns_error = Spawns.decode(rom)
    if not spawns then return nil, spawns_error end
    local npcs, npcs_error = SpawnableAssets.decode(rom, spawns)
    if not npcs then return nil, npcs_error end
    local followers, followers_error = SpawnableAssets.add_followers(rom, npcs)
    if not followers then return nil, followers_error end
    local chest, chest_error = ChestBootstrap.decode(rom, progression, inventory, random, audio)
    if not chest then return nil, chest_error end
    local session = setmetatable({ world_maps = world_maps, scripts_by_map = scripts, spawns = spawns,
        npcs = npcs, chest_assets = chest.assets, runner = chest.runner,
        progression = progression, random = random, behavior_table = behavior_table,
        history = ClearedHistory.new(), census = EnemyCensus.new(), departing_from = nil,
        active_room = nil, current = nil, location = nil }, RoomSession)
    session:enter_map(world_maps.spawn.map)
    return session
end

-- Makes an authored map the one the session's areas, walkability and room records come from.
function RoomSession:enter_map(map)
    local entry = assert(self.world_maps:entry(map), string.format("map $%02x has no authored world", map))
    self.map, self.world, self.obstruction, self.scripts = map, entry.world, entry.prop_collision,
        self.scripts_by_map[map]
    return entry
end

-- Whether a guest location has an authored world to stand in (issue 0168).
function RoomSession:authors(location)
    return self.world_maps:authors(location)
end

-- The location the session stands in when no authored world holds it, or nil.
function RoomSession:offstage()
    return self.location and self.location.offstage and self.location or nil
end

function RoomSession:activate(position, force)
    local room = self.world:room_position(position)
    if not room then return failure("room NPC activation has no authored room") end
    if not force and self.active_room and room.x == self.active_room.x
        and room.z == self.active_room.z then
        return { ok = true, changed = false, room = self.active_room, current = self.current }
    end
    if self.runner:is_active() then return failure("cannot leave a room during an active chest script") end
    -- roomExitScreenScrollPrep 01:4B34 runs the exit script (N+1) before the next room loads.
    if not force and self.active_room and self.departing_from ~= self.active_room then
        local exit_story = self:record(self.active_room).exit_story
        if Scripts.runs_story(exit_story) then
            self.departing_from = self.active_room
            return { ok = true, changed = false, exit_story = exit_story, current = self.current }
        end
    end
    local previous_random = { state0 = self.random.state0, state1 = self.random.state1 }
    local previous_history = self.history:snapshot()
    local previous_flag = self.progression:get_script_flag(RoomSession.RECENTLY_CLEARED_FLAG)
    if not previous_flag.ok then return previous_flag end
    local function refuse(message)
        self.random.state0, self.random.state1 = previous_random.state0, previous_random.state1
        assert(self.history:restore(previous_history).ok)
        assert(self.progression:set_script_flag(RoomSession.RECENTLY_CLEARED_FLAG, previous_flag.set).ok)
        return failure(message)
    end
    local entered = self:enter_history(self.map, room)
    if not entered.ok then return refuse(entered.error) end
    local populated = self:populate(room, position)
    if not populated.ok then return refuse(populated.error) end
    assert(self.census:prime(populated.records).ok)
    -- A forced activation (New Game, a save load) enters through no door, as loadMap's A = 0 does.
    local installed = self:install_room(room, not force and self.active_room
        and Door.entered_through(self.active_room, room) or 0)
    if not installed.ok then return refuse(installed.error) end
    self.active_room, self.departing_from = room, nil
    self.location = { map = self.map, room = { x = room.x, z = room.z }, offstage = false }
    self.current = populated.current
    return { ok = true, changed = true, room = room, current = self.current }
end

-- removeNpcObjects 00:0375 spares the class-$Dx object, so a companion holds object 7 and record 0 of the
-- next area as well.
function RoomSession:new_lifecycle(world)
    local follower = self.current and self.current.lifecycle:follower()
    return Lifecycle.new({ follower }, self.chest_assets, self.random, world)
end

-- The entry script N from its first byte: its setup prefix (love/game/room_setup_runtime.lua) gives the
-- roster, lifecycle and passive respawn, and the pc its control flow leaves the prefix at picks the
-- entry story. Walking in (runRoomScriptOnRoomEnter 00:2460) and $EC (runRoomScript 00:24D4) both
-- populate an area here. A refusal may have drawn random bytes; the caller restores them.
-- `lifecycle` is the area's live object table when the script runs again inside one.
function RoomSession:populate(room, position, lifecycle)
    if not lifecycle then
        local lifecycle_error
        lifecycle, lifecycle_error = self:new_lifecycle(self.world)
        if not lifecycle then return failure(lifecycle_error) end
    end
    local roster, roster_error = Roster.from_room(self.npcs, self.scripts, self.spawns,
        self.obstruction, room, position, self.world, self.progression, self.random, self.behavior_table,
        function(source_entry)
            if not lifecycle:can_add_source_actor() then return { ok = true, skipped = true } end
            return lifecycle:add_source_actor(self.npcs, source_entry)
        end)
    if not roster then return failure(roster_error) end
    local records, records_error = lifecycle:runtime_records()
    if not records then return failure(records_error) end
    local record = self:record(room)
    local respawn, respawn_error = PassiveRespawn.new(record, roster.requests or {}, roster.entries,
        lifecycle, self.npcs, self.world)
    if not respawn then return failure(respawn_error) end
    local entry = Scripts.entry_story(record, roster.activation.story_entry)
    if not entry.ok then return entry end
    local committed = SetupRuntime.commit(roster.activation.flag_writes, self.progression)
    if not committed.ok then return committed end
    return { ok = true, records = records, current = { actors = lifecycle.entries, lifecycle = lifecycle,
        respawn = respawn, spawn_types = roster.activation.spawn_types, spawns = roster.spawns,
        script_index = roster.activation.script_index, room = roster.activation.room,
        unsupported_script = roster.activation.unsupported, entry_story = entry.story,
        all_enemies_defeated_story = record.all_enemies_defeated_story } }
end

-- $EC runRoomScript 00:24D4 runs the current room's entry script inside the running script. The load
-- before it already entered the cleared history and primed the census, so neither happens again. What it
-- spawns joins the NPCs already there.
function RoomSession:run_room_script(position)
    local offstage = self:offstage()
    if offstage then
        return failure(string.format("$EC RunRoomScript at map $%02X room (%d,%d) has no authored room record",
            offstage.map, offstage.room.x, offstage.room.z))
    end
    if not self.active_room or not self.current then return failure("$EC RunRoomScript has no active area") end
    if self.runner:is_active() then return failure("cannot run a room script during an active chest script") end
    local previous_random = { state0 = self.random.state0, state1 = self.random.state1 }
    local populated = self:populate(self.active_room, position, self.current.lifecycle)
    if not populated.ok then
        self.random.state0, self.random.state1 = previous_random.state0, previous_random.state1
        return populated
    end
    if self.current.respawn then populated.current.respawn:adopt(self.current.respawn) end
    self.current = populated.current
    return { ok = true, current = self.current, story = self.current.entry_story }
end

-- loadMap 00:26DC for the room the player stands in: its tiles redrawn from the ROM for the door it is
-- entered through, FFA's gates closed (love/game/room_tile_mutation.lua), and wDoorStates with the
-- templated room's door bytes and stories; no doors on an RLE map, offstage, or before a room is entered.
function RoomSession:install_room(room, entered)
    self.doors = nil
    if not room then return { ok = true } end
    local entry = self.world_maps:entry(self.map)
    local collision, art = entry.collision, entry.room_art_runtime
    if collision and art then
        local tiles = MapCollision.install_tiles(collision, room.x, room.z, entered)
            or collision.rooms[MapHeader.room_index(collision.header, room.x, room.z)]
        local installed = TileMutation.install_room(art, collision.metatile_attributes, self.world, room, tiles)
        if not installed.ok then return installed end
    end
    local doors = self:record(room) and self:record(room).doors
    self.doors = doors and { bytes = doors.bytes, stories = doors.stories,
        states = Door.initial_states(doors.bytes, entered) } or nil
    for bit = 0, self.doors and 3 or -1 do self:open_far_side(room, bit) end
    return { ok = true }
end

-- The doorway of the next room that this room's door `bit` (0 east, 1 west, 2 north, 3 south) leads into.
function RoomSession:open_far_side(room, bit)
    local step = ({ [0] = { 1, 0 }, { -1, 0 }, { 0, -1 }, { 0, 1 } })[bit]
    TileMutation.open_far_side(self.world, room, MapCollision.door_cells(bit),
        { x = room.x + step[1], z = room.z + step[2] }, MapCollision.door_cells(bit + 1 - bit % 2 * 2))
end

-- openDoor 00:235B and closeDoor 00:22FE's wDoorStates and picture half: open draws picture 0, close
-- the door byte's own picture; the doorway's ground opens and closes with it.
function RoomSession:set_door(direction, open)
    local bit = Door.bit_number(direction)
    if not bit then return failure("door operation names no single direction") end
    -- 00:2302/235F: an RLE map has no doors to draw.
    if not self.doors then return { ok = true, changed = false } end
    local entry = self.world_maps:entry(self.map)
    local collision, art, room = entry.collision, entry.room_art_runtime, self.active_room
    local was_open = math.floor(self.doors.states / direction) % 2 == 1
    self.doors.states = self.doors.states - (was_open and direction or 0) + (open and direction or 0)
    local pair = MapCollision.door_picture(collision, bit, open and 0 or self.doors.bytes[bit + 1])
    local cells = MapCollision.door_cells(bit)
    for index, metatile in ipairs({ pair[2], pair[1] }) do
        local cell = cells[index]
        local changed = art:set_tile(room.x, room.z, cell % 10, math.floor(cell / 10), metatile)
        if not changed.ok then return changed end
    end
    TileMutation.set_doorway(collision.metatile_attributes, self.world, room, cells, { pair[2], pair[1] })
    self:open_far_side(room, bit)
    return { ok = true, changed = true, states = self.doors.states }
end

function RoomSession:record(room)
    return Scripts.record(self.scripts, room)
end

-- $F3/$F4's room half, applied at the final setup: loadMap 00:26DC enters the cleared history
-- (00:242B), drawRoom 01:474E primes the census while the old room's NPCs still exist, then
-- removeNpcObjects 00:0375 destroys them. No entry script runs; $EC runs it. The NPC table selection
-- persists, as wNpcTypes does. A location with no authored world is offstage: it has no room record.
function RoomSession:load(location)
    if type(location) ~= "table" or type(location.map) ~= "number" or type(location.room) ~= "table" then
        return failure("room load requires a guest map and room")
    end
    if self.runner:is_active() then return failure("cannot load a room during an active chest script") end
    local previous = self.current
    if not previous then return failure("room load has no active area to leave") end
    local records, records_error = previous.lifecycle:runtime_records()
    if not records then return failure(records_error) end
    local authored = self:authors(location)
    -- An authored target on another map brings that map's world, props and room records with it.
    local world = authored and self.world_maps:entry(location.map).world or self.world
    local lifecycle, lifecycle_error = self:new_lifecycle(world)
    if not lifecycle then return failure(lifecycle_error) end
    local record = authored and Scripts.record(self.scripts_by_map[location.map], location.room) or nil
    local respawn
    if record then
        local respawn_error
        respawn, respawn_error = PassiveRespawn.new(record, {}, {}, lifecycle, self.npcs, world)
        if not respawn then return failure(respawn_error) end
    end
    local entered = self:enter_history(location.map, location.room)
    if not entered.ok then return entered end
    assert(self.census:prime(records).ok)
    local map_changed = authored and location.map ~= self.map
    if map_changed then self:enter_map(location.map) end
    local room = { x = location.room.x, z = location.room.z }
    self.location = { map = location.map, room = room, offstage = not authored }
    -- A script load enters through no door: loadMap calls loadRoomMetaTilesTemplated with A = 0.
    local installed = self:install_room(authored and room or nil, 0)
    if not installed.ok then return installed end
    self.active_room, self.departing_from = authored and room or nil, nil
    self.current = { actors = lifecycle.entries, lifecycle = lifecycle, respawn = respawn,
        spawn_types = previous.spawn_types, spawns = previous.spawns,
        script_index = record and record.script_index, room = authored and room or nil,
        all_enemies_defeated_story = record and record.all_enemies_defeated_story }
    return { ok = true, changed = true, offstage = not authored, map_changed = map_changed,
        location = self.location, current = self.current }
end

-- loadRoomMetaTilesRLE 00:242B: flag 7 is cleared, then set when the area was cleared recently.
function RoomSession:enter_history(map, room)
    local cleared = self.progression:set_script_flag(RoomSession.RECENTLY_CLEARED_FLAG, false)
    if not cleared.ok then return cleared end
    local entered = self.history:enter(map, ClearedHistory.room_byte(room.x, room.z))
    if not entered.ok or not entered.recently_cleared then return entered end
    return self.progression:set_script_flag(RoomSession.RECENTLY_CLEARED_FLAG, true)
end

-- Commits this tick's source deaths, then refills the dead spawns the player has left behind.
function RoomSession:settle_actors(deaths, npc_runtime, player_position)
    if not self.current then
        return #deaths == 0 and { ok = true, respawned = {} } or failure("source NPC death has no active area")
    end
    for _, death in ipairs(deaths) do
        local committed = self.current.lifecycle:commit_death(death.object_id, death.selection)
        if not committed.ok then return committed end
        local retired = npc_runtime:retire_defeated_source(death.object_id)
        if not retired.ok then return retired end
    end
    -- An offstage area has no spawn points.
    if not self.current.respawn then return { ok = true, respawned = {} } end
    return self.current.respawn:tick(player_position, npc_runtime)
end

function RoomSession:is_departing()
    return self.departing_from ~= nil
end

-- runRoomScriptIfAllEnemiesDefeated 03:4C30, once per frame. runRoomScriptOnAllEnemiesDefeated
-- 00:24A7 marks the area cleared, then runScriptByIndex 00:31AD drops the script while one runs.
function RoomSession:check_all_enemies_defeated(script_running, boss_alive)
    if not self.current then return { ok = true, all_defeated = false } end
    local records, records_error = self.current.lifecycle:runtime_records()
    if not records then return failure(records_error) end
    local checked = self.census:check(records, boss_alive)
    if not checked.ok or not checked.all_defeated then return checked end
    self.history:mark_cleared()
    local story = self.current.all_enemies_defeated_story
    if script_running or not story or not Scripts.runs_story(story) then
        return { ok = true, all_defeated = true, dropped = script_running == true }
    end
    return { ok = true, all_defeated = true, story = story }
end

return RoomSession

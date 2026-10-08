local Scripts = require("love.assets.map00_room_scripts")
local Spawns = require("love.assets.npc_spawn")
local SpawnableAssets = require("love.assets.npc_spawnable_assets")
local Collision = require("love.game.map00_tile_collision")
local Roster = require("love.game.room_npc_roster")
local Lifecycle = require("love.game.room_npc_lifecycle")
local ChestBootstrap = require("love.app.chest_bootstrap")
local SetupRuntime = require("love.game.room_setup_runtime")
local ClearedHistory = require("love.game.room_cleared_history")
local EnemyCensus = require("love.game.room_enemy_census")
local PassiveRespawn = require("love.game.room_passive_respawn")

local RoomSession = {}
RoomSession.__index = RoomSession
-- loadRoomMetaTilesRLE 00:242B clears and sets this flag from the cleared-area history.
RoomSession.RECENTLY_CLEARED_FLAG = 7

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
        history = ClearedHistory.new(), census = EnemyCensus.new(), departing_from = nil,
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
    local entered = self:enter_history(room)
    if not entered.ok then return refuse(entered.error) end
    local collision = Collision.new(self.collision_data, room.x, room.z)
    if collision.error then return refuse(collision.error) end
    local roster, roster_error = Roster.from_room(self.npcs, self.scripts, self.spawns,
        collision, room, position, self.world, self.progression, self.random, self.behavior_table)
    if not roster then return refuse(roster_error) end
    local lifecycle, lifecycle_error = Lifecycle.new(roster.entries, self.chest_assets,
        self.random, self.world)
    if not lifecycle then return refuse(lifecycle_error) end
    local records, records_error = lifecycle:runtime_records()
    if not records then return refuse(records_error) end
    local record = self:record(room)
    local respawn, respawn_error = PassiveRespawn.new(record, roster.requests or {}, roster.entries,
        lifecycle, self.npcs, self.world)
    if not respawn then return refuse(respawn_error) end
    local committed = SetupRuntime.commit(roster.activation.flag_writes, self.progression)
    if not committed.ok then return refuse(committed.error) end
    assert(self.census:prime(records).ok)
    self.active_room, self.departing_from = room, nil
    self.current = { actors = roster.entries, lifecycle = lifecycle, respawn = respawn,
        spawn_types = roster.activation.spawn_types,
        spawns = roster.spawns,
        script_index = roster.activation.script_index,
        room = roster.activation.room,
        map_collision = collision,
        unsupported_script = roster.activation.unsupported,
        story_source = record.story_source, story_programs = record.story_programs,
        all_enemies_defeated_story = record.all_enemies_defeated_story }
    return { ok = true, changed = true, room = room, current = self.current }
end

function RoomSession:record(room)
    return self.scripts.rooms[room.z * 16 + room.x + 1]
end

-- loadRoomMetaTilesRLE 00:242B: flag 7 is cleared, then set when the area was cleared recently.
function RoomSession:enter_history(room)
    local cleared = self.progression:set_script_flag(RoomSession.RECENTLY_CLEARED_FLAG, false)
    if not cleared.ok then return cleared end
    local entered = self.history:enter(Scripts.MAP_NUMBER, ClearedHistory.room_byte(room.x, room.z))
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
    return self.current.respawn:tick(player_position, npc_runtime)
end

function RoomSession:is_departing()
    return self.departing_from ~= nil
end

-- runRoomScriptIfAllEnemiesDefeated 03:4C30, once per frame. runRoomScriptOnAllEnemiesDefeated
-- 00:24A7 marks the area cleared, then runScriptByIndex 00:31AD drops the script while one runs.
function RoomSession:check_all_enemies_defeated(script_running)
    if not self.current then return { ok = true, all_defeated = false } end
    local records, records_error = self.current.lifecycle:runtime_records()
    if not records then return failure(records_error) end
    local checked = self.census:check(records)
    if not checked.ok or not checked.all_defeated then return checked end
    self.history:mark_cleared()
    local story = self.current.all_enemies_defeated_story
    if script_running or not Scripts.runs_story(story) then
        return { ok = true, all_defeated = true, dropped = script_running == true }
    end
    return { ok = true, all_defeated = true, story = story }
end

return RoomSession

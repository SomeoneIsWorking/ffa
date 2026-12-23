-- Diagnostic native leg of the FFA NPC death-reward differential oracle.
--
-- It composes the shipping LÖVE owners under love/game and love/assets -- Npc (ROM
-- definitions/stats), NpcRoster, NpcRuntime, NpcActor, Target, DamageReaction,
-- NpcDeathRewards, DeathChestConversion, DeathChestPosition, DeathChest, RoomNpcLifecycle,
-- RoomObjectSlots, Progression, Random, NpcCollisionAdapter and the authored Terrain -- and only
-- observes them. It never re-implements a reward, drop-roll, chest-selection or placement rule.
--
-- Usage: luajit love/oracle/npc_death_reward.lua --guest <guest.jsonl> --out <native.jsonl>

package.path = "./?.lua;./?/init.lua;" .. package.path

local Npc = require("love.assets.npc")
local NpcRoster = require("love.assets.npc_roster")
local DeathChestAssets = require("love.assets.death_chest_assets")
local CollisionAdapter = require("love.game.npc_collision_adapter")
local DamageReaction = require("love.game.damage_reaction")
local Lifecycle = require("love.game.room_npc_lifecycle")
local NpcRuntime = require("love.game.npc_runtime")
local Progression = require("love.game.progression")
local Random = require("love.game.random")
local Target = require("love.game.target")
local Terrain = require("love.world.terrain")

local SCHEMA = "ffa.npc-death-reward/v1"
local PRODUCER = "love-native-death-reward"
local GUEST_PRODUCER = "sameboy-byte-identical-guest"
local CASE_COUNT = 4
local ROM_PATH = "third_party/FFA-Disassembly/rom.gb"
local TERRAIN_ROOT = "data/diorama/terrain"
local TILE_OFFSET_X, TILE_OFFSET_Y = 1, 2
local ROOM_LIMIT_X, ROOM_LIMIT_Z = 16, 16
local ROOM_WIDTH, ROOM_HEIGHT, PIXELS_PER_TILE, TILE_PIXELS = 10, 8, 16, 8

local ESCAPES = { ['"'] = '\\"', ['\\'] = '\\\\', ['\b'] = '\\b', ['\f'] = '\\f',
    ['\n'] = '\\n', ['\r'] = '\\r', ['\t'] = '\\t' }

local function fail(message)
    io.stderr:write("npc-death-reward oracle FAILED: " .. tostring(message) .. "\n")
    os.exit(1)
end

-- ---------------------------------------------------------------- JSON output

local function json_string(value)
    if type(value) ~= "string" then fail("refusing to write a " .. type(value) .. " JSON string") end
    return '"' .. value:gsub('[%c"\\]', function(char)
        local escape = ESCAPES[char]
        if escape then return escape end
        return string.format("\\u%04x", char:byte())
    end) .. '"'
end

local function json_number(value)
    if type(value) ~= "number" or value ~= math.floor(value) then
        fail("refusing to write a non-integer JSON number")
    end
    return tostring(value)
end

local function json_array(values)
    local parts = {}
    for index, value in ipairs(values) do
        local kind = type(value)
        if kind == "boolean" then
            parts[index] = value and "true" or "false"
        elseif kind == "number" then
            parts[index] = json_number(value)
        else
            fail("refusing to write a " .. kind .. " inside a JSON array")
        end
    end
    return "[" .. table.concat(parts, ",") .. "]"
end

-- Values are emitted as a pre-rendered table so every field keeps the JSON type the retired
-- Godot runner produced; nothing here re-derives a gameplay rule.
local function json_object(fields)
    local parts = {}
    for _, entry in ipairs(fields) do
        local rendered
        if entry[2] == true then rendered = "true"
        elseif entry[2] == false then rendered = "false"
        elseif type(entry[2]) == "number" then rendered = json_number(entry[2])
        elseif type(entry[2]) == "string" then rendered = json_string(entry[2])
        elseif type(entry[2]) == "table" then rendered = json_array(entry[2])
        else fail("refusing to write a " .. type(entry[2]) .. " JSON value for " .. entry[1]) end
        parts[#parts + 1] = json_string(entry[1]) .. ":" .. rendered
    end
    return "{" .. table.concat(parts, ",") .. "}"
end

-- ----------------------------------------------------------------- JSON input

local Decoder = {}
Decoder.__index = Decoder

local DecoderLiterals = { ["true"] = true, ["false"] = false, ["null"] = true }

function Decoder.new(text)
    return setmetatable({ text = text, index = 1 }, Decoder)
end

function Decoder:skip()
    self.index = self.index + #(self.text:match("^[ \t\r\n]*", self.index))
end

function Decoder:expect(char)
    if self.text:sub(self.index, self.index) ~= char then
        error(string.format("expected %q at byte %d", char, self.index), 0)
    end
    self.index = self.index + 1
end

function Decoder:parse_string()
    self:expect('"')
    local parts = {}
    while true do
        local char = self.text:sub(self.index, self.index)
        if char == "" then error("unterminated JSON string", 0) end
        self.index = self.index + 1
        if char == '"' then break end
        if char == "\\" then
            local escape = self.text:sub(self.index, self.index)
            self.index = self.index + 1
            if escape == "u" then
                fail("guest JSON \\u escapes are not supported by this diagnostic reader")
            elseif ESCAPES[escape] then
                parts[#parts + 1] = escape:gsub("\\(%w)", "%1")
            else
                error("unsupported JSON escape", 0)
            end
        else
            parts[#parts + 1] = char
        end
    end
    return table.concat(parts)
end

function Decoder:parse_number()
    local literal = self.text:match("^%-?%d+", self.index)
    if not literal then error("malformed JSON number", 0) end
    self.index = self.index + #literal
    return tonumber(literal)
end

function Decoder:parse_value()
    self:skip()
    local char = self.text:sub(self.index, self.index)
    if char == "{" then return self:parse_object() end
    if char == "[" then return self:parse_array() end
    if char == '"' then return self:parse_string() end
    if char == "" then error("truncated JSON value", 0) end
    if char:match("[%-%d]") then return self:parse_number() end
    local literal = self.text:match("^%a+", self.index)
    if not literal or DecoderLiterals[literal] == nil then
        error("malformed JSON literal", 0)
    end
    self.index = self.index + #literal
    return literal == "true"
end

function Decoder:parse_object()
    self:expect("{")
    local result = {}
    self:skip()
    if self.text:sub(self.index, self.index) == "}" then
        self.index = self.index + 1
        return result
    end
    while true do
        self:skip()
        local key = self:parse_string()
        self:skip()
        self:expect(":")
        result[key] = self:parse_value()
        self:skip()
        local char = self.text:sub(self.index, self.index)
        self.index = self.index + 1
        if char == "}" then break end
        if char ~= "," then error("malformed JSON object", 0) end
    end
    return result
end

function Decoder:parse_array()
    self:expect("[")
    local result = {}
    self:skip()
    if self.text:sub(self.index, self.index) == "]" then
        self.index = self.index + 1
        return result
    end
    while true do
        result[#result + 1] = self:parse_value()
        self:skip()
        local char = self.text:sub(self.index, self.index)
        self.index = self.index + 1
        if char == "]" then break end
        if char ~= "," then error("malformed JSON array", 0) end
    end
    return result
end

function Decoder:decode()
    local value = self:parse_value()
    self:skip()
    if self.index <= #self.text then error("trailing bytes after the JSON value", 0) end
    return value
end

-- ------------------------------------------------------------------- inputs

local function parse_arguments(arguments)
    local options = {}
    local index = 1
    while index <= #arguments do
        local key = arguments[index]
        if (key ~= "--guest" and key ~= "--out") or index + 1 > #arguments then
            fail("usage: --guest <guest.jsonl> --out <native.jsonl>")
        end
        options[key:sub(3)] = arguments[index + 1]
        index = index + 2
    end
    if not options.guest or not options.out then
        fail("usage: --guest <guest.jsonl> --out <native.jsonl>")
    end
    return options
end

local function read_file(path)
    local file = io.open(path, "rb")
    if not file then fail("cannot read " .. path .. "; scanned 0 bytes") end
    local bytes = file:read("*a")
    file:close()
    if not bytes or #bytes == 0 then fail("empty input file " .. path .. "; scanned 0 bytes") end
    return bytes
end

local function load_guest_cases(path)
    local cases, seen, metadata_count = {}, {}, 0
    local text = read_file(path) .. "\n"
    local number = 0
    for line in text:gmatch("([^\n]*)\n") do
        number = number + 1
        if line:find("%S") then
            local ok, record = pcall(function() return Decoder.new(line):decode() end)
            if not ok or type(record) ~= "table" then
                fail(string.format("%s:%d: malformed JSON record (%s)", path, number, tostring(record)))
            end
            if record.record == "metadata" then
                metadata_count = metadata_count + 1
                if record.schema ~= SCHEMA or record.producer ~= GUEST_PRODUCER then
                    fail(path .. ": guest metadata has the wrong schema or producer")
                end
            elseif record.record == "case" then
                if type(record.case_id) ~= "string" or record.case_id == "" or seen[record.case_id] then
                    fail(path .. ": guest trace has a missing or duplicate case ID")
                end
                seen[record.case_id] = true
                cases[#cases + 1] = record
            else
                fail(path .. ": guest trace contains an unknown record")
            end
        end
    end
    if metadata_count ~= 1 or #cases ~= CASE_COUNT then
        fail(string.format("%s carries %d metadata and %d/%d cases", path, metadata_count, #cases, CASE_COUNT))
    end
    return cases
end

-- ------------------------------------------------------------------ files

local function real_filesystem()
    return {
        read = function(_, path)
            local file = assert(io.open(path, "rb"))
            local data = file:read("*a")
            file:close()
            return data
        end,
        list = function(_, path)
            local pipe = assert(io.popen("ls " .. path))
            local names = {}
            for name in pipe:lines() do names[#names + 1] = name end
            pipe:close()
            return names
        end,
        exists = function(_, path)
            local file = io.open(path, "rb")
            if file then file:close(); return true end
            return false
        end,
    }
end

-- ------------------------------------------------------------ authored world

-- The guest fixture kills one source NPC and reports the source tile its chest spawns on. The
-- LÖVE fixture must place that same actor in the authored world, so it scans every room for an
-- authored position whose source projection lands on that tile and has an authored floor. The
-- scan count travels with the failure so a negative result carries its denominator.
local function locate_authored_source_tile(world, tile_x, tile_y)
    local scanned = 0
    local first_pixel_x = TILE_PIXELS * (tile_x + TILE_OFFSET_X)
    local first_pixel_y = TILE_PIXELS * (tile_y + TILE_OFFSET_Y)
    for room_z = 0, ROOM_LIMIT_Z - 1 do
        for room_x = 0, ROOM_LIMIT_X - 1 do
            for pixel_y = first_pixel_y, first_pixel_y + TILE_PIXELS - 1 do
                for pixel_x = first_pixel_x, first_pixel_x + TILE_PIXELS - 1 do
                    scanned = scanned + 1
                    local position = { x = room_x * ROOM_WIDTH + pixel_x / PIXELS_PER_TILE,
                        z = room_z * ROOM_HEIGHT + pixel_y / PIXELS_PER_TILE }
                    local source = world:source_pixel_position(position)
                    if source and world:floor_at(position) ~= nil then
                        local nearest = CollisionAdapter.nearest_tile_8px(source)
                        if nearest.x == tile_x and nearest.z == tile_y then
                            return position, source, scanned
                        end
                    end
                end
            end
        end
    end
    fail(string.format("scanned %d authored positions in %d rooms and found none on source tile $%02x,$%02x",
        scanned, ROOM_LIMIT_X * ROOM_LIMIT_Z, tile_x, tile_y))
end

-- ------------------------------------------------------------------ the case

local function unsigned(value)
    if type(value) ~= "number" or value ~= math.floor(value) or value < 0 or value > 0xFF then
        fail("guest death-reward case carries a non-byte source field")
    end
    return value
end

local function authored_floor(world, position)
    local level = world:floor_at(position)
    if level == nil then fail("authored position has no floor") end
    return level
end

local function require_guest_bytes(test_case, count)
    local values = test_case.spawn_types
    if type(values) ~= "table" or #values ~= count then
        fail(test_case.case_id .. ": guest case has no " .. count .. " room spawn types")
    end
    for _, value in ipairs(values) do unsigned(value) end
    return values
end

local function run_case(context, test_case)
    local actor_id = unsigned(test_case.actor_id)
    local spawn_types = require_guest_bytes(test_case, 3)

    local definition, definition_error = Npc.decode_actor_definition(context.rom, actor_id)
    if not definition then fail(test_case.case_id .. ": " .. tostring(definition_error)) end
    local definition_cache = { [actor_id] = definition }

    -- The guest fixture kills the first allocatable source object ($07) with one point of damage.
    local source_entry = {
        kind = "source_npc", actor_id = actor_id, object_id = 7,
        direction = "south", direction_index = 3, initial_direction = 8,
    }
    local placed = context.fixture_position
    source_entry.position = { x = placed.x, y = authored_floor(context.world, placed), z = placed.z }
    local entry, entry_error = NpcRoster.entry_from_source(context.rom, source_entry, definition_cache)
    if not entry then fail(test_case.case_id .. ": " .. tostring(entry_error)) end
    if entry.definition.chest_script_index ~= test_case.chest_script_index then
        fail(string.format("%s: production chest script index=%d, guest source=%d",
            test_case.case_id, entry.definition.chest_script_index, test_case.chest_script_index))
    end

    -- The LÖVE side arms the same death boundary through the shipping Target and DamageReaction
    -- owners instead of writing damage fields the guest fixture never observes.
    entry.current_hp = 1
    entry.behavior_delay = 1
    if not Target.queue_damage(entry, 1) then
        fail(test_case.case_id .. ": could not queue source damage")
    end
    local reaction = DamageReaction.begin(entry, entry.direction)
    if not reaction.ok then fail(test_case.case_id .. ": " .. reaction.error) end
    for key, value in pairs(reaction.state) do entry[key] = value end
    entry.damage_timer = entry.movement_speed

    local progression = Progression.new(1, test_case.initial_xp, test_case.initial_money)
    if not progression then fail(test_case.case_id .. ": production progression state was refused") end
    local random, random_error = Random.from_rom(context.rom, test_case.initial_state0,
        test_case.initial_state1)
    if not random then fail(test_case.case_id .. ": " .. tostring(random_error)) end

    local lifecycle, lifecycle_error = Lifecycle.new({ entry }, context.chest_assets, random, context.world)
    if not lifecycle then fail(test_case.case_id .. ": " .. tostring(lifecycle_error)) end

    local runtime = NpcRuntime.new({ entry }, context.world, random, context.behavior_table.rows,
        nil, progression, spawn_types)
    local armed = runtime:set_room_spawn_types(spawn_types)
    if not armed.ok then fail(test_case.case_id .. ": " .. armed.error) end

    local tick = runtime:tick(nil, nil)
    if not tick.ok then fail(test_case.case_id .. ": production roster death tick failed") end
    if #tick.chest_selections ~= 1 or tick.chest_selections[1].object_id ~= entry.object_id then
        fail(string.format("%s: scanned %d chest selections and observed none for actor $%02x",
            test_case.case_id, #tick.chest_selections, actor_id))
    end
    local selection = tick.chest_selections[1].selection
    local reward = runtime.last_death_reward
    if not reward or not reward.ok or not reward.eligible then
        fail(string.format("%s: scanned one death and observed no eligible reward for actor $%02x",
            test_case.case_id, actor_id))
    end

    local retired = runtime:retire_defeated_source(entry.object_id)
    if not retired.ok then fail(test_case.case_id .. ": " .. retired.error) end

    local committed = lifecycle:commit_death(entry.object_id, selection)
    if not committed.ok then fail(test_case.case_id .. ": " .. committed.error) end
    if #lifecycle.chests > 1 then
        fail(string.format("%s: production death created %d chests instead of one", test_case.case_id,
            #lifecycle.chests))
    end
    local chest = lifecycle.chests[1]
    local source = context.world:source_pixel_position(entry.position)
    if not source then fail(test_case.case_id .. ": production actor has no source position") end
    local nearest = CollisionAdapter.nearest_tile_8px(source)

    return {
        { "record", "case" }, { "case_id", tostring(test_case.case_id) },
        { "actor_id", reward.actor_id }, { "collision_flags", entry.collision_flags },
        { "base_xp", reward.base_xp }, { "base_gold", reward.base_gold },
        { "chest_script_index", entry.definition.chest_script_index },
        { "initial_state0", test_case.initial_state0 }, { "initial_state1", test_case.initial_state1 },
        { "initial_xp", test_case.initial_xp }, { "initial_money", test_case.initial_money },
        { "spawn_types", spawn_types },
        { "reward_random", { reward.xp_random, reward.gold_random, reward.drop_random } },
        { "xp_award", reward.xp_award }, { "gold_award", reward.gold_award },
        { "xp_gained", reward.xp_gained }, { "gold_gained", reward.gold_gained },
        { "final_xp", progression.experience }, { "final_money", progression.money },
        { "drop_hit", reward.drop_roll_hit },
        { "final_state0", random.state0 }, { "final_state1", random.state1 },
        { "actor_removed", retired.ok },
        { "chest_present", chest ~= nil },
        { "chest_actor_id", chest and chest.actor_id or -1 },
        { "chest_object_id", chest and chest.object_id or -1 },
        { "chest_runtime_slot", chest and chest.runtime_slot or -1 },
        { "chest_collision_flags", chest and chest.collision_flags or -1 },
        { "chest_behavior_delay", chest and chest.spawn_state.behavior_delay or -1 },
        { "chest_hp", chest and chest.spawn_state.current_hp or -1 },
        { "chest_timer_random", chest and chest.spawn_state.delay_roll or -1 },
        { "chest_hp_random", chest and chest.spawn_state.hp_roll or -1 },
        { "open_script_slot", chest and (chest.actor_id - 0x0C) or -1 },
        { "open_script_index", chest and chest.open_script_index or -1 },
        { "spawn_y", chest and nearest.z or -1 }, { "spawn_x", chest and nearest.x or -1 },
    }
end



-- --------------------------------------------------------------------- main

local function main()
    local options = parse_arguments(arg)
    local cases = load_guest_cases(options.guest)
    local rom = read_file(ROM_PATH)
    require("love.assets.npc_motion_tables").load(rom)
    local world = Terrain.from_filesystem(real_filesystem(), TERRAIN_ROOT, 0x00,
        require("love.world.stage").from_filesystem(real_filesystem(), "data/diorama/stages", 0x00))
    local chest_assets, chest_error = DeathChestAssets.decode(rom)
    if not chest_assets then fail(tostring(chest_error)) end
    local behavior_table, behavior_error = Npc.decode_behavior_table(rom)
    if not behavior_table then fail(tostring(behavior_error)) end

    -- The guest fixture's shared statement of where the killed actor stands is the source tile its
    -- chest spawns on; every guest case must agree on it or the fixture no longer describes one NPC.
    local tile_x, tile_y, anchor = nil, nil, nil
    for _, test_case in ipairs(cases) do
        if test_case.spawn_x >= 0 and test_case.spawn_y >= 0 then
            if tile_x == nil then
                tile_x, tile_y, anchor = test_case.spawn_x, test_case.spawn_y, test_case.case_id
            elseif test_case.spawn_x ~= tile_x or test_case.spawn_y ~= tile_y then
                fail(string.format("%s: guest fixture source tile $%02x,$%02x disagrees with %s's $%02x,$%02x",
                    test_case.case_id, test_case.spawn_x, test_case.spawn_y, anchor, tile_x, tile_y))
            end
        end
    end
    if tile_x == nil then
        fail(string.format("scanned %d guest cases and none reported a source spawn tile", #cases))
    end
    local fixture_position, source, scanned =
        locate_authored_source_tile(world, tile_x, tile_y)

    local context = { rom = rom, world = world, chest_assets = chest_assets,
        behavior_table = behavior_table, fixture_position = fixture_position }

    local lines = { json_object({ { "record", "metadata" }, { "schema", SCHEMA },
        { "producer", PRODUCER }, { "declared_cases", #cases } }) }
    for _, test_case in ipairs(cases) do
        lines[#lines + 1] = json_object(run_case(context, test_case))
    end

    local output = assert(io.open(options.out, "wb"))
    output:write(table.concat(lines, "\n"), "\n")
    output:close()
    print(string.format(
        "native death reward oracle: %d/%d reward/drop cases; authored fixture scanned %d positions " ..
        "to source tile $%02x,$%02x (source pixels %d,%d)",
        #cases, CASE_COUNT, scanned, tile_x, tile_y, source.x, source.y))
end

main()
-- Diagnostic native leg of the FFA NPC action differential oracle.
--
-- It composes the shipping LÖVE owners under love/game, love/assets and love/world: NpcRoster
-- (which decodes NPC_DATA/NPC_STATS through Npc), NpcActor, NpcAction and its motion owners,
-- Target and Random. It never re-implements an action, cadence, collision, pose or movement
-- rule; it only forces the guest case's starting bytes and observes the composed result.
--
-- Usage: luajit love/oracle/npc_action.lua --guest <guest.jsonl> --out <native.jsonl>

package.path = "./?.lua;./?/init.lua;" .. package.path

local Npc = require("love.assets.npc")
local NpcActor = require("love.game.npc_actor")
local NpcRoster = require("love.assets.npc_roster")
local Random = require("love.game.random")
local Target = require("love.game.target")
local Terrain = require("love.world.terrain")

local SCHEMA = "ffa.npc-action-oracle/v1"
local PRODUCER = "love-native-actor"
local GUEST_PRODUCER = "sameboy-byte-identical-guest"
local TICK_LIMIT = 1024
local ROM_PATH = "third_party/FFA-Disassembly/rom.gb"
local TERRAIN = {} -- Terrain:source_pixel_position is a stateless authored projection.

local ESCAPES = { ['"'] = '\\"', ['\\'] = '\\\\', ['\b'] = '\\b', ['\f'] = '\\f',
    ['\n'] = '\\n', ['\r'] = '\\r', ['\t'] = '\\t' }
local JSON_TEXT = {}

local function fail(message)
    io.stderr:write("npc-action oracle FAILED: " .. tostring(message) .. "\n")
    os.exit(1)
end

-- ---------------------------------------------------------------- JSON output

local function json_string(value)
    if type(value) ~= "string" then fail("refusing to write a " .. type(value) .. " JSON string") end
    local escaped = value:gsub('[%c"\\]', function(char)
        local escape = ESCAPES[char]
        if escape then return escape end
        return string.format("\\u%04x", char:byte())
    end)
    return '"' .. escaped .. '"'
end

local function json_number(value)
    if type(value) ~= "number" or value ~= math.floor(value) then
        fail("refusing to write a non-integer JSON number: " .. tostring(value))
    end
    return tostring(value)
end

local function raw(text)
    return setmetatable({ text = text }, JSON_TEXT)
end

local function json_value(value)
    local kind = type(value)
    if kind == "boolean" then return value and "true" or "false" end
    if kind == "number" then return json_number(value) end
    if kind == "string" then return json_string(value) end
    if kind == "table" and getmetatable(value) == JSON_TEXT then return value.text end
    fail("refusing to write a " .. kind .. " JSON value")
end

local function json_array(values)
    local parts = {}
    for index, value in ipairs(values) do
        parts[index] = json_value(value)
    end
    return raw("[" .. table.concat(parts, ",") .. "]")
end

local function json_object(pairs_list)
    local parts = {}
    for _, entry in ipairs(pairs_list) do
        parts[#parts + 1] = json_string(entry[1]) .. ":" .. json_value(entry[2])
    end
    return "{" .. table.concat(parts, ",") .. "}"
end

-- ----------------------------------------------------------------- JSON input

local Decoder = {}
Decoder.__index = Decoder

local DECODER_LITERALS = { ["true"] = true, ["false"] = false, ["null"] = true }

function Decoder.new(text)
    return setmetatable({ text = text, index = 1 }, Decoder)
end

function Decoder:skip()
    self.index = self.index + #(self.text:match("^[ \t\r\n]*", self.index))
end

function Decoder:expect(char)
    if self.text:sub(self.index, self.index) ~= char then
        error(string.format("expected %q at byte %d of the record", char, self.index), 0)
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
        if char ~= "\\" then
            parts[#parts + 1] = char
        else
            local escape = self.text:sub(self.index, self.index)
            self.index = self.index + 1
            if escape == "u" then
                fail("guest JSON \\u escapes are not supported by this diagnostic reader")
            elseif ESCAPES[escape] then
                parts[#parts + 1] = escape:gsub("\\(%w)", "%1")
            else
                error("unsupported JSON escape", 0)
            end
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
    if not char:match("%a") then return self:parse_number() end
    local literal = self.text:match("^%a+", self.index)
    if not literal or DECODER_LITERALS[literal] == nil then error("malformed JSON literal", 0) end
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

-- -------------------------------------------------------------------- inputs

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
    if type(bytes) ~= "string" or #bytes == 0 then fail("empty input file " .. path .. "; scanned 0 bytes") end
    return bytes
end

local function load_guest_cases(path)
    local cases, seen, metadata_count, declared, number = {}, {}, 0, -1, 0
    local text = read_file(path) .. "\n"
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
                declared = record.declared_cases
            elseif record.record == "case" then
                if type(record.case_id) ~= "string" or record.case_id == "" or seen[record.case_id] then
                    fail(path .. ": guest trace has a missing or duplicate case ID")
                end
                seen[record.case_id] = true
                cases[#cases + 1] = record
            elseif record.record ~= "tick" then
                fail(path .. ": guest trace has an unknown record type")
            end
        end
    end
    if metadata_count ~= 1 or declared == nil or #cases == 0 or #cases ~= declared then
        fail(string.format("%s: guest trace has %d metadata records and %s/%s declared cases",
            path, metadata_count, tostring(#cases), tostring(declared)))
    end
    return cases, declared
end

local function load_rom()
    local file, open_error = io.open(ROM_PATH, "rb")
    if not file then fail("cannot open " .. ROM_PATH .. ": " .. tostring(open_error)) end
    local bytes = file:read("*a")
    file:close()
    if type(bytes) ~= "string" or #bytes == 0 then fail(ROM_PATH .. " could not be read as bytes") end
    require("love.assets.npc_motion_tables").load(bytes)
    return bytes
end

-- ------------------------------------------------------- observed guest state

-- Both compared runtime bytes are guest stores the shipping owners hold: wNpcRuntimeData+6 comes
-- from the collision preflight the actor applies, and the object's direction byte from the step
-- owner npc_motion emits. Read them from the actor's entry and refuse a missing byte rather than
-- inventing one.
local function entry_byte(actor, field, case_id, owner)
    local value = actor.entry[field]
    if type(value) ~= "number" or value ~= math.floor(value) or value < 0 or value > 0xFF then
        fail(string.format(
            "%s: %s is not an unsigned byte on the actor entry; %s owns it and did not store one",
            case_id, field, owner))
    end
    return value
end

local function runtime_direction_byte(actor, case_id)
    return entry_byte(actor, "runtime_direction_byte", case_id, "love.game.npc_collision_adapter.preflight")
end

local function object_direction_byte(actor, case_id)
    return entry_byte(actor, "object_direction_byte", case_id, "love.game.npc_motion")
end

local function sample(actor, case_id, include_object_direction)
    local source = Terrain.source_pixel_position(TERRAIN, actor.entry.position)
    if not source then
        fail(case_id .. ": native actor position left the authored source-pixel domain")
    end
    -- The guest stores the object coordinate as eight low bytes plus the ninth bit the gridless
    -- move toggles ($5313 hands moveGridlessObject the $8080 vector), and the guest producer reads
    -- both bytes raw. The actor keeps the low bytes in the authored position and the ninth bit in
    -- coordinate_high_bits_toggled, so the observed byte is the two combined.
    local toggle = actor.coordinate_high_bits_toggled
    local function coordinate_byte(value)
        if not toggle then
            return value
        end
        return value < 0x80 and value + 0x80 or value - 0x80
    end
    local fields = {
        { "action", actor.current_action == -1 and 0 or actor.current_action },
        { "phase", actor.action_phase },
        { "behavior_delay", actor.entry.behavior_delay },
        { "movement_speed", actor.entry.movement_speed },
        { "pending_pose_selector", actor.entry.pending_pose_selector },
        { "runtime_06", runtime_direction_byte(actor, case_id) },
        { "action_counter", actor.entry.action_counter },
        { "direction", actor.entry.direction },
        { "collision_flags", actor.entry.collision_flags },
        { "source_x", coordinate_byte(source.x) },
        { "source_y", coordinate_byte(source.y) },
        { "coordinate_high_bits_toggled", actor.coordinate_high_bits_toggled and true or false },
    }
    if include_object_direction then
        fields[#fields + 1] = { "object_direction", object_direction_byte(actor, case_id) }
    end
    local observed = {}
    for _, field in ipairs(fields) do
        observed[field[1]] = field[2]
    end
    return observed, json_object(fields)
end

-- --------------------------------------------------------------- native case

local function build_entry(case, rom, definitions, random, allow_floor)
    local entry, entry_error = NpcRoster.entry_from_source(rom, {
        actor_id = case.npc_type,
        direction_index = 0,
        initial_direction = case.direction,
        position = { x = case.source_x / 16, y = 0, z = case.source_y / 16 },
    }, definitions, random)
    if not entry then fail(case.case_id .. ": " .. tostring(entry_error)) end
    -- Force the guest's isolated record bytes; the roster already decoded the ROM owner.
    entry.behavior_delay = case.initial.behavior_delay
    entry.movement_speed = case.movement_speed
    -- Action $0f is the case that makes the guest's decoded default load-bearing: npcWalkSpeedDefault
    -- ($4ffd-$500c) reads the stat row through runtime +$10 and writes its first byte to runtime +$2.
    -- The native leg therefore keeps the speed the roster decoded from that same row instead of
    -- injecting the guest's recorded byte, and refuses the case when the two decoders disagree.
    if entry.default_movement_speed ~= case.default_movement_speed then
        fail(string.format("%s: the stat row of NPC $%02x decodes walk speed %s, and the guest decoded %s; "
            .. "action $0f cannot be compared against two different speed owners",
            case.case_id, case.npc_type, tostring(entry.default_movement_speed),
            tostring(case.default_movement_speed)))
    end
    entry.object_speed = case.object_speed
    entry.collision_flags = case.collision_flags
    entry.default_collision_flags = case.collision_flags
    entry.pending_pose_selector = case.initial.pending_pose_selector
    entry.action_counter = case.initial.action_counter
    entry.direction = case.direction
    entry.active = true
    entry.damage_timer = 0
    entry.y = entry.position.y
    -- The occupancy query is this leg's stand-in for the guest's checkObjectTileCollisions, so it
    -- counts the consultations the composed owners make of it.
    local occupancy = { calls = 0 }
    local world = {
        floor_for_step = function(_, _, destination)
            occupancy.calls = occupancy.calls + 1
            return allow_floor and destination.y or nil
        end,
        source_pixel_position = Terrain.source_pixel_position,
    }
    return entry, world, occupancy
end

-- The guest reaches checkObjectTileCollisions once per preflight that stayed inside the collision
-- field ($5500-$5510) and, for the two step families, once per occupancy consultation the step
-- owner makes. Both counts come from the composed owners, never from a guess.
local function collision_calls(result, occupancy_calls)
    local preflight = result.collision_preflight
    if preflight == nil then
        return occupancy_calls
    end
    if preflight.reason == "playfield_boundary" then
        return 0
    end
    return 1
end

local function run_case(case, rom, definitions, behavior_table, random, output)
    local include_object_direction = case.action == 0x04 or case.action == 0x05
    local entry, world, occupancy = build_entry(case, rom, definitions, random, case.collision == "allowed")
    local actor = NpcActor.new(entry, world, random, behavior_table, nil)
    actor.current_action = case.action
    actor.action_phase = case.initial.phase
    for tick_index = 0, TICK_LIMIT - 1 do
        local observed, before = sample(actor, case.case_id, include_object_direction)
        occupancy.calls = 0
        local result = actor:tick({ x = 0, y = 0, z = 0 }, 19)
        if type(result) ~= "table" then
            fail(case.case_id .. " tick " .. tick_index .. ": native actor tick returned no result")
        end
        if not result.ok then
            fail(string.format("%s tick %d: %s", case.case_id, tick_index,
                tostring(result.error or result.phase)))
        end
        local _, after = sample(actor, case.case_id, include_object_direction)
        local calls = collision_calls(result, occupancy.calls)
        local preflight_present = observed.phase == 0 and observed.behavior_delay == 1
            and calls > 0
        output:write(json_object({
            { "record", "tick" },
            { "case_id", case.case_id },
            { "tick", tick_index },
            { "collision_calls", calls },
            { "preflight_present", preflight_present and true or false },
            { "before", raw(before) },
            { "after", raw(after) },
        }) .. "\n")
        if actor.current_action == -1 then
            return tick_index + 1
        end
    end
    fail(case.case_id .. ": native action did not complete within " .. TICK_LIMIT .. " behavior ticks")
end

-- ------------------------------------------------------------------- driver

local function main()
    local options = parse_arguments(arg or {})
    local cases, declared = load_guest_cases(options.guest)
    local rom = load_rom()
    local behavior_table, behavior_error = Npc.decode_behavior_table(rom)
    if not behavior_table then fail("FFA behavior table is undecodable: " .. tostring(behavior_error)) end
    local random = Random.from_rom(rom, 0, 0)
    if not random then fail("FFA random table is undecodable from the supplied ROM") end
    local output, open_error = io.open(options.out, "wb")
    if not output then
        fail("cannot write native NPC action trace " .. options.out .. ": " .. tostring(open_error))
    end
    output:write(json_object({
        { "record", "metadata" }, { "schema", SCHEMA }, { "producer", PRODUCER },
        { "declared_cases", #cases },
    }) .. "\n")
    local definitions, ticks = {}, 0
    for _, case in ipairs(cases) do
        ticks = ticks + run_case(case, rom, definitions, behavior_table.rows, random, output)
    end
    output:close()
    print(string.format("native NPC action oracle: %d/%d cases, %d tick transitions",
        #cases, declared, ticks))
end

main()

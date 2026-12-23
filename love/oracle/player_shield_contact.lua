-- Diagnostic native leg of the FFA player shield-contact differential oracle.
--
-- It composes the shipping LÖVE owners under love/ -- Terrain (authored world), Npc and NpcRoster
-- (the real Rabite definition and its roster entry) and NpcMotion through
-- love.game.player_shield_contact_reaction (the post-block reaction) -- and only observes them.
-- It never re-implements the reaction's timers, collision class, push direction, displacement or
-- direction bits, and it never re-implements the push's boundary or authored-floor gate.
--
-- The guest fixture is one in-RAM object pair with the three pushObject gates stubbed, so its
-- blocked cases report a forced playfield-boundary verdict at an arbitrary position. The LÖVE leg
-- therefore builds its own contact in the authored world: the same player direction byte, the same
-- target object speed, and a real authored position where that push is clear (or really on the
-- class-$b0 playfield edge). Every scan reports how many authored positions it looked at.
--
-- Usage: luajit love/oracle/player_shield_contact.lua --guest <guest.jsonl> --out <native.jsonl>

package.path = "./?.lua;./?/init.lua;" .. package.path

local Npc = require("love.assets.npc")
local NpcRoster = require("love.assets.npc_roster")
local Reaction = require("love.game.player_shield_contact_reaction")
local Terrain = require("love.world.terrain")

local SCHEMA = "ffa.player-shield-contact/v1"
local PRODUCER = "love-native-shield-contact"
local GUEST_PRODUCER = "sameboy-byte-identical-guest"
local CASE_COUNT = 8
local ROM_PATH = "third_party/FFA-Disassembly/rom.gb"
local TERRAIN_ROOT = "tests/fixtures/terrain_push_yard"
local RABITE_ACTOR_ID = 0x11
local ROOM_LIMIT_X, ROOM_LIMIT_Z = 16, 16
local ROOM_WIDTH, ROOM_HEIGHT = 10, 8
local CONTACT_PIXELS = 8
local PIXEL_SIZE = 1 / 16

local ESCAPES = { ['"'] = '\\"', ['\\'] = '\\\\', ['\b'] = '\\b', ['\f'] = '\\f',
    ['\n'] = '\\n', ['\r'] = '\\r', ['\t'] = '\\t' }

local function fail(message)
    io.stderr:write("player-shield-contact oracle FAILED: " .. tostring(message) .. "\n")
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

local function json_object(fields)
    local parts = {}
    for _, entry in ipairs(fields) do
        local rendered
        if entry[2] == true then rendered = "true"
        elseif entry[2] == false then rendered = "false"
        elseif type(entry[2]) == "number" then rendered = json_number(entry[2])
        elseif type(entry[2]) == "string" then rendered = json_string(entry[2])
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

local GUEST_BYTE_FIELDS = {
    "direction", "push_object", "push_direction", "player_direction", "player_collision",
    "npc_direction", "npc_collision", "npc_y", "npc_x", "npc_delay", "npc_damage_timer",
    "npc_object_speed", "return_a", "push_calls", "boundary_calls", "tile_collision_calls",
    "object_collision_calls",
}
local GUEST_COUNT_FIELDS = {
    "push_calls", "boundary_calls", "tile_collision_calls", "object_collision_calls",
}
local CASE_DIRECTIONS = { east = 1, west = 2, north = 4, south = 8 }
local CASE_OUTCOMES = { blocked = false, success = true }

local function is_byte(value)
    return type(value) == "number" and value == math.floor(value) and value >= 0 and value <= 0xFF
end

local function parse_case(record, path, number)
    local where = string.format("%s:%d", path, number)
    if record.record ~= "case" or type(record.case_id) ~= "string" then
        fail(where .. ": expected a case record with a case_id")
    end
    local direction_name, outcome = record.case_id:match("^(%a+)%.(%a+)$")
    if not CASE_DIRECTIONS[direction_name] or CASE_OUTCOMES[outcome] == nil then
        fail(record.case_id .. ": guest case ID is not <direction>.<blocked|success>")
    end
    if record.direction ~= CASE_DIRECTIONS[direction_name] then
        fail(record.case_id .. ": guest case ID and direction byte disagree")
    end
    if type(record.push_succeeds) ~= "boolean" or record.push_succeeds ~= CASE_OUTCOMES[outcome] then
        fail(record.case_id .. ": guest case ID and push outcome disagree")
    end
    for _, field in ipairs(GUEST_BYTE_FIELDS) do
        if not is_byte(record[field]) then
            fail(string.format("%s: %s is missing or is not an unsigned byte", record.case_id, field))
        end
    end
    for _, field in ipairs(GUEST_COUNT_FIELDS) do
        if type(record[field]) ~= "number" or record[field] < 0 or record[field] ~= math.floor(record[field]) then
            fail(string.format("%s: %s is not a call denominator", record.case_id, field))
        end
    end
    return {
        case_id = record.case_id, direction = record.direction, push_succeeds = record.push_succeeds,
        object_speed = record.npc_object_speed,
    }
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
                if record.declared_cases ~= CASE_COUNT then
                    fail(string.format("%s: guest declares %s/%d cases", path,
                        tostring(record.declared_cases), CASE_COUNT))
                end
            elseif record.record == "case" then
                local parsed = parse_case(record, path, number)
                if seen[parsed.case_id] then
                    fail(path .. ": guest trace contains duplicate case " .. parsed.case_id)
                end
                seen[parsed.case_id] = true
                cases[#cases + 1] = parsed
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

-- The guest fixture is a pair of in-RAM objects with the three pushObject gates stubbed, so it can
-- force either verdict at one position. The LÖVE leg instead walks a small open yard: one
-- candidate contact per half metatile, with the player standing the guest's contact distance
-- behind the target. A candidate is accepted when the push that the reaction performs is not
-- blocked (or is blocked) exactly as the guest case reports, and a clear push must complete as a
-- forward step so the target's $90 object direction byte is the one the guest recorded. Which gate
-- blocks is reported per case; the reaction is the same either way, and the scan reports how many
-- authored positions it looked at.
-- Half metatiles too, so a push of a few pixels can reach the yard's edge whichever way it goes.
local function candidate_metatiles()
    local offsets = {}
    for metatile_z = 0, ROOM_HEIGHT - 0.5, 0.5 do
        for metatile_x = 0, ROOM_WIDTH - 0.5, 0.5 do
            offsets[#offsets + 1] = { x = metatile_x, z = metatile_z }
        end
    end
    return offsets
end

-- The player stands the guest's contact distance behind the target, on the same authored floor.
local function player_offset(direction)
    if direction == 1 then return { x = -CONTACT_PIXELS, y = 0 } end
    if direction == 2 then return { x = CONTACT_PIXELS, y = 0 } end
    if direction == 4 then return { x = 0, y = CONTACT_PIXELS } end
    return { x = 0, y = -CONTACT_PIXELS }
end

local function reaction_of(world, entry, player_direction)
    return Reaction.apply({
        player = { direction = player_direction },
        target = entry,
        floor_query = function(from, destination) return world:floor_for_step(from, destination) end,
    })
end

local function fixture_entry(rom, definitions, position, level, player_direction)
    local reversed = player_direction == 1 and 2 or player_direction == 2 and 1
        or player_direction == 4 and 8 or 4
    local index = ({ [1] = 0, [2] = 1, [4] = 2, [8] = 3 })[reversed]
    local source_entry = {
        kind = "source_npc", actor_id = RABITE_ACTOR_ID, object_id = 7,
        position = { x = position.x, y = level, z = position.z },
        direction = "south", direction_index = index, initial_direction = reversed,
    }
    local entry, entry_error = NpcRoster.entry_from_source(rom, source_entry, definitions)
    if not entry then fail("production Rabite roster entry: " .. tostring(entry_error)) end
    return entry
end

local function locate_fixture(world, rom, definitions, test_case, object_speed)
    local direction = test_case.direction
    local behind = player_offset(direction)
    local offsets = candidate_metatiles()
    local scanned, contacts = 0, 0
    for room_z = 0, ROOM_LIMIT_Z - 1 do
        for room_x = 0, ROOM_LIMIT_X - 1 do
            for _, offset in ipairs(offsets) do
                scanned = scanned + 1
                local position = {
                    x = room_x * ROOM_WIDTH + offset.x,
                    z = room_z * ROOM_HEIGHT + offset.z,
                }
                local level = world:floor_at(position)
                if level ~= nil then
                    local player = { x = position.x + behind.x * PIXEL_SIZE, z = position.z + behind.y * PIXEL_SIZE }
                    if world:floor_at(player) ~= nil then
                        contacts = contacts + 1
                        local entry = fixture_entry(rom, definitions, position, level, direction)
                        entry.object_speed = object_speed
                        local source = world:source_pixel_position(position)
                        if not source then fail("authored fixture position has no source projection") end
                        entry.source = source
                        local reaction = reaction_of(world, entry, direction)
                        if not reaction.ok then fail(test_case.case_id .. ": " .. reaction.error) end
                        local wanted = test_case.push_succeeds
                        if reaction.push.moved == wanted and (not wanted or reaction.push.movement == "forward")
                            and reaction.push.direction == (direction + 0x80) then
                            local player_source = world:source_pixel_position(player)
                            if not player_source then fail("authored player position has no source projection") end
                            return {
                                entry = entry, reaction = reaction, scanned = scanned, contacts = contacts,
                                position = position, source = source, player_source = player_source,
                            }
                        end
                    end
                end
            end
        end
    end
    fail(string.format("%s: scanned %d authored positions (%d with both floors) and found no contact whose push is %s",
        test_case.case_id, scanned, contacts, test_case.push_succeeds and "clear" or "boundary blocked"))
end

-- ----------------------------------------------------------------- the case

local function run_case(context, test_case)
    local fixture = locate_fixture(context.world, context.rom, context.definitions, test_case,
        test_case.object_speed)
    local reacted = fixture.reaction
    local moved = reacted.push.moved
    local displacement = 0
    if moved then
        displacement = math.abs(reacted.target.source.x - fixture.source.x)
            + math.abs(reacted.target.source.y - fixture.source.y)
    end
    return {
        { "record", "case" }, { "case_id", test_case.case_id },
        { "direction", test_case.direction },
        { "push_object", reacted.push.object_id },
        { "push_direction", reacted.push.direction },
        { "push_succeeds", moved },
        { "push_movement", reacted.push.movement },
        { "player_direction", reacted.player.direction },
        { "npc_direction", reacted.target.direction },
        { "npc_collision", reacted.target.collision_flags },
        { "npc_delay", reacted.target.behavior_delay },
        { "npc_damage_timer", reacted.target.damage_timer },
        { "npc_object_speed", test_case.object_speed },
        { "npc_displacement", displacement },
        { "npc_source_x", reacted.target.source.x },
        { "npc_source_y", reacted.target.source.y },
        { "player_source_x", fixture.player_source.x },
        { "player_source_y", fixture.player_source.y },
        { "positions_scanned", fixture.scanned },
    }
end

-- --------------------------------------------------------------------- main

local function main()
    local options = parse_arguments(arg)
    local cases = load_guest_cases(options.guest)
    local rom = read_file(ROM_PATH)
    local world = Terrain.from_filesystem(real_filesystem(), TERRAIN_ROOT, 0x00)
    local definition, definition_error = Npc.decode_actor_definition(rom, RABITE_ACTOR_ID)
    if not definition then fail(tostring(definition_error)) end
    local context = { rom = rom, world = world, definitions = { [RABITE_ACTOR_ID] = definition } }

    local lines = { json_object({ { "record", "metadata" }, { "schema", SCHEMA },
        { "producer", PRODUCER }, { "declared_cases", #cases } }) }
    local scanned_total = 0
    for _, test_case in ipairs(cases) do
        local fields = run_case(context, test_case)
        for _, field in ipairs(fields) do
            if field[1] == "positions_scanned" then scanned_total = scanned_total + field[2] end
        end
        lines[#lines + 1] = json_object(fields)
    end

    local output = assert(io.open(options.out, "wb"))
    output:write(table.concat(lines, "\n"), "\n")
    output:close()
    print(string.format("native player shield contact: %d/%d cases; %d authored positions scanned",
        #cases, CASE_COUNT, scanned_total))
end

main()

-- Diagnostic native leg of the FFA spell-effect differential oracle.
--
-- It composes the shipping LÖVE owners -- love/game/player_effects.lua, which in turn composes
-- SpellEffects, Inventory, PlayerVitals, PlayerMana, PlayerStatus, WillCharge, NpcStatusEffects and
-- the shared Random owner over the decoded item/spell/equipment tables -- and only observes them. It
-- never re-derives a mana cost, a Will factor, a heal amount or a status mask.
--
-- The guest producer drives bank 02 `doSpellOrItemEffect` with a declared input matrix and reports
-- what the ROM wrote. This leg replays that same matrix through `cast_equipped_spell`, the entry
-- point the shipping session's V key uses, so the compared numbers are the owners' and not a
-- formula's. A refusal is reported as `cast_accepted = false` plus the owner's own message.
--
-- Usage: luajit love/oracle/spell_effect.lua --guest <guest.jsonl> --out <native.jsonl>

package.path = "./?.lua;./?/init.lua;" .. package.path

local Inventory = require("love.game.inventory")
local ItemTables = require("love.assets.item_tables")
local PlayerEffects = require("love.game.player_effects")
local PlayerMana = require("love.game.player_mana")
local PlayerStats = require("love.game.player_stats")
local PlayerStatus = require("love.game.player_status")
local PlayerVitals = require("love.game.player_vitals")
local Random = require("love.game.random")
local RomSource = require("love.assets.rom_source")
local WillCharge = require("love.game.will_charge")

local SCHEMA = "ffa.spell-effect/v1"
local GUEST_PRODUCER = "sameboy-byte-identical-guest"
local PRODUCER = "love-native-spell-effect"
local ROM_PATH = "third_party/FFA-Disassembly/rom.gb"

local ESCAPES = { ['"'] = '\\"', ['\\'] = '\\\\', ['\b'] = '\\b', ['\f'] = '\\f',
    ['\n'] = '\\n', ['\r'] = '\\r', ['\t'] = '\\t' }

local function fail(message)
    io.stderr:write("spell-effect oracle FAILED: " .. tostring(message) .. "\n")
    os.exit(1)
end

-- ---------------------------------------------------------------- JSON input

local Decoder = {}
Decoder.__index = Decoder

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
        if char == '"' then return table.concat(parts) end
        if char == "\\" then
            local escape = self.text:sub(self.index, self.index)
            local simple = ESCAPES[escape] and string.gsub(escape, "\\(%w)", "%1")
            self.index = self.index + 1
            if simple then
                parts[#parts + 1] = simple
            elseif escape == "u" then
                local hex = self.text:sub(self.index, self.index + 3)
                if not hex:match("^%x%x%x%x$") then error("malformed JSON \\u escape", 0) end
                self.index = self.index + 4
                parts[#parts + 1] = utf8.char(tonumber(hex, 16))
            else
                error("unsupported JSON escape \\" .. escape, 0)
            end
        else
            parts[#parts + 1] = char
        end
    end
end

function Decoder:parse_number()
    local token = self.text:match("^-?%d+", self.index)
    if not token then error("expected a JSON number at byte " .. self.index, 0) end
    self.index = self.index + #token
    return tonumber(token)
end

function Decoder:parse_value()
    self:skip()
    local char = self.text:sub(self.index, self.index)
    if char == '"' then return self:parse_string() end
    if char == "{" then return self:parse_object() end
    if char == "[" then return self:parse_array() end
    if self.text:sub(self.index, self.index + 3) == "true" then
        self.index = self.index + 4
        return true
    end
    if self.text:sub(self.index, self.index + 4) == "false" then
        self.index = self.index + 5
        return false
    end
    if self.text:sub(self.index, self.index + 3) == "null" then
        self.index = self.index + 4
        return nil
    end
    return self:parse_number()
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
        if result[key] ~= nil then
            error("duplicate JSON key " .. key, 0)
        end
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

-- The decoded record is a ROM substring; the differential compares it byte for byte, so it is
-- presented as the same integer array the guest producer writes.
local function byte_array(bytes)
    local values = {}
    for index = 1, #bytes do
        values[index] = bytes:byte(index)
    end
    return values
end

local function json_array(values)
    local parts = {}
    for index, value in ipairs(values) do
        parts[index] = json_number(value)
    end
    return "[" .. table.concat(parts, ",") .. "]"
end

local function json_object(fields)
    local parts = {}
    for _, entry in ipairs(fields) do
        local rendered
        if entry[3] == "array" then
            rendered = json_array(entry[2])
        elseif entry[3] == "object" then
            rendered = json_object(entry[2])
        elseif type(entry[2]) == "number" then
            rendered = json_number(entry[2])
        elseif type(entry[2]) == "boolean" then
            rendered = entry[2] and "true" or "false"
        elseif type(entry[2]) == "string" then
            rendered = json_string(entry[2])
        else
            fail("refusing to write a " .. type(entry[2]) .. " JSON value for " .. entry[1])
        end
        parts[#parts + 1] = json_string(entry[1]) .. ":" .. rendered
    end
    return "{" .. table.concat(parts, ",") .. "}"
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

local function read_trace(path)
    local cases, rom_sha1 = {}, nil
    local seen_metadata = false
    for line in read_file(path):gmatch("[^\n]+") do
        if line:find("%S") then
            local ok, record = pcall(function() return Decoder.new(line):decode() end)
            if not ok or type(record) ~= "table" then
                fail(string.format("%s: malformed guest spell trace (%s)", path, tostring(record)))
            end
            if not seen_metadata then
                if record.schema ~= SCHEMA or record.producer ~= GUEST_PRODUCER then
                    fail(path .. ": guest metadata has the wrong schema or producer")
                end
                rom_sha1 = record.rom_sha1
                seen_metadata = true
            elseif type(record.case_id) ~= "string" then
                fail(path .. ": guest record is neither metadata nor a named case")
            elseif cases[record.case_id] then
                fail(path .. ": guest duplicates case " .. record.case_id)
            else
                cases[record.case_id] = record
            end
        end
    end
    if not seen_metadata then fail(path .. ": no guest metadata record") end
    if next(cases) == nil then fail(path .. ": guest trace declares no cases") end
    return cases, rom_sha1
end

-- --------------------------------------------------------------- native leg

-- One case, one fresh set of owners, built from the decoded tables of the same ROM the guest ran.
local function run_case(record, rom)
    local tables, tables_error = ItemTables.decode_tables(rom)
    if not tables then fail(tostring(tables_error)) end
    local spell = tables.spells[record.spell_id]
    if not spell then
        fail(string.format("%s: spell $%02x is not in the decoded spell table", record.case_id,
            record.spell_id))
    end
    local vitals = assert(PlayerVitals.new(record.initial_hp, record.max_hp))
    local mana = assert(PlayerMana.new(record.initial_mana, record.max_mana))
    local status = PlayerStatus.new()
    local will = assert(WillCharge.new(record.initial_will_charge, record.initial_will_subpoint))
    local stats = assert(PlayerStats.new({ stamina = 2, power = 2, wisdom = record.wisdom, will = 2 }))
    local random = assert(Random.from_rom(rom, record.initial_rng_state0, record.initial_rng_state1))
    local inventory = assert(Inventory.new({ [1] = {} }, { [record.spell_id] = {} }, { [1] = {} }))
    assert(inventory:give_magic(record.spell_id).added)
    assert(inventory:equip_magic(record.spell_id) == true)
    if record.initial_status_flags ~= 0 then
        assert(status:inflict(record.initial_status_flags).ok)
    end
    local effects = PlayerEffects.new(inventory, tables.items, tables.spells, vitals, mana, status,
        random, will, stats, function() return { ok = true } end)

    local cast = effects:cast_equipped_spell({})
    if cast.ok == nil then fail(record.case_id .. ": cast returned no verdict") end
    return {
        cast_accepted = cast.ok,
        cast_error = cast.error or "",
        final_hp = vitals.current_hp,
        final_mana = mana.current_mana,
        final_will_charge = will.charge,
        final_will_subpoint = will.subpoint,
        final_status_flags = status.flags,
        final_rng_state0 = random.state0,
        final_rng_state1 = random.state1,
        spell_record_bytes = byte_array(spell.record_bytes),
    }
end

local function main()
    local options = parse_arguments(arg)
    local guest, rom_sha1 = read_trace(options.guest)
    -- scripts/build-rom.sh has just proved this checkout byte-identical to the ROM the guest ran.
    if rom_sha1 ~= RomSource.BASE_ROM_SHA1 then
        fail(string.format("guest ran ROM %s, not the byte-identical image %s", tostring(rom_sha1),
            RomSource.BASE_ROM_SHA1))
    end
    local rom = read_file(ROM_PATH)
    if #rom ~= RomSource.BASE_ROM_SIZE then
        fail(string.format("%s has %d bytes; the FFA base image is %d", ROM_PATH, #rom,
            RomSource.BASE_ROM_SIZE))
    end

    local names = {}
    for case_id in pairs(guest) do
        names[#names + 1] = case_id
    end
    table.sort(names)

    local stream = assert(io.open(options.out, "wb"))
    stream:write(json_object({
        { "record", "metadata" }, { "schema", SCHEMA }, { "producer", PRODUCER },
        { "rom_sha1", rom_sha1 }, { "declared_cases", #names },
    }), "\n")
    for _, case_id in ipairs(names) do
        local record = guest[case_id]
        local observed = run_case(record, rom)
        stream:write(json_object({
            { "record", "case" }, { "case_id", case_id },
            { "spell_id", record.spell_id }, { "cast_register_c", record.cast_register_c },
            { "initial_hp", record.initial_hp }, { "max_hp", record.max_hp },
            { "initial_mana", record.initial_mana }, { "max_mana", record.max_mana },
            { "wisdom", record.wisdom },
            { "initial_will_charge", record.initial_will_charge },
            { "initial_will_subpoint", record.initial_will_subpoint },
            { "initial_status_flags", record.initial_status_flags },
            { "initial_rng_state0", record.initial_rng_state0 },
            { "initial_rng_state1", record.initial_rng_state1 },
            { "final_hp", observed.final_hp }, { "final_mana", observed.final_mana },
            { "final_will_charge", observed.final_will_charge },
            { "final_will_subpoint", observed.final_will_subpoint },
            { "final_status_flags", observed.final_status_flags },
            { "final_rng_state0", observed.final_rng_state0 },
            { "final_rng_state1", observed.final_rng_state1 },
            { "spell_record_bytes", observed.spell_record_bytes, "array" },
            { "cast_accepted", observed.cast_accepted },
            { "cast_error", observed.cast_error },
        }), "\n")
    end
    stream:close()
    print(string.format("native spell effects: %d cases composed through PlayerEffects", #names))
end

main()
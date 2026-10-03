-- Diagnostic native leg of the FFA new-game-state differential oracle.
--
-- It composes the shipping LÖVE owners -- love/game/new_game_state.lua, which in turn composes
-- Inventory, Progression, PlayerVitals, PlayerMana, PlayerStats, WillCharge, PlayerStatus, LevelUp,
-- PlayerCombat and the decoded item/spell/equipment/XP tables -- and only observes them. It never
-- re-implements a cleared range, an equipped power, an AP/DP recompute or a startup scalar.
--
-- The guest producer reports one new game observed through bank02 `initStartingStatsAndTimers`, so
-- this leg writes one new-game projection in the same shape. The title-screen RNG seeding is
-- authored policy and is deliberately absent from both legs.
--
-- Usage: luajit love/oracle/new_game_state.lua --guest <guest.json> --out <native.json>

package.path = "./?.lua;./?/init.lua;" .. package.path

local NewGameState = require("love.game.new_game_state")
local ProgressionAssets = require("love.assets.progression")
local RomSource = require("love.assets.rom_source")

local SCHEMA = "ffa.new-game-state/v2"
local GUEST_PRODUCER = "sameboy-byte-identical-guest"
local PRODUCER = "love-native-new-game-state"
local ROM_PATH = "third_party/FFA-Disassembly/rom.gb"

local ESCAPES = { ['"'] = '\\"', ['\\'] = '\\\\', ['\b'] = '\\b', ['\f'] = '\\f',
    ['\n'] = '\\n', ['\r'] = '\\r', ['\t'] = '\\t' }

local function fail(message)
    io.stderr:write("new-game-state oracle FAILED: " .. tostring(message) .. "\n")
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
        parts[index] = json_number(value)
    end
    return "[" .. table.concat(parts, ",") .. "]"
end

-- Entries are pre-rendered so each field keeps the JSON type the guest producer emitted for it.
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
        elseif type(entry[2]) == "string" then
            rendered = json_string(entry[2])
        else
            fail("refusing to write a " .. type(entry[2]) .. " JSON value for " .. entry[1])
        end
        parts[#parts + 1] = json_string(entry[1]) .. ":" .. rendered
    end
    return "{" .. table.concat(parts, ",") .. "}"
end

-- ----------------------------------------------------------------- JSON input

-- Only what the guest producer writes: objects of string keys, arrays of integers, strings and
-- numbers. Anything else is a malformed trace and stops the leg.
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
    local result, count = {}, 0
    self:skip()
    if self.text:sub(self.index, self.index) == "}" then
        self.index = self.index + 1
        return result
    end
    while true do
        self:skip()
        local key = self:parse_string()
        if result[key] ~= nil then
            error("duplicate JSON key " .. json_string(key), 0)
        end
        self:skip()
        self:expect(":")
        result[key] = self:parse_value()
        count = count + 1
        self:skip()
        local char = self.text:sub(self.index, self.index)
        self.index = self.index + 1
        if char == "}" then break end
        if char ~= "," then error("malformed JSON object", 0) end
    end
    return result, count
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
            fail("usage: --guest <guest.json> --out <native.json>")
        end
        options[key:sub(3)] = arguments[index + 1]
        index = index + 2
    end
    if not options.guest or not options.out then
        fail("usage: --guest <guest.json> --out <native.json>")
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

-- scripts/build-rom.sh has just proved this build byte-identical to the ROM the guest ran, so the
-- guest's digest is the checked-in identity the LÖVE assets validate against.
local function load_guest(path)
    local ok, record = pcall(function() return Decoder.new(read_file(path)):decode() end)
    if not ok or type(record) ~= "table" then
        fail(string.format("%s: malformed guest new-game trace (%s)", path, tostring(record)))
    end
    if record.schema ~= SCHEMA or record.producer ~= GUEST_PRODUCER then
        fail(path .. ": guest metadata has the wrong schema or producer")
    end
    if record.rom_sha1 ~= RomSource.BASE_ROM_SHA1 then
        fail(string.format("%s: guest ran ROM %s, not the byte-identical image %s",
            path, tostring(record.rom_sha1), RomSource.BASE_ROM_SHA1))
    end
    return record
end

-- --------------------------------------------------------------------- main

local function main()
    local options = parse_arguments(arg)
    local guest = load_guest(options.guest)
    local rom = read_file(ROM_PATH)
    if #rom ~= RomSource.BASE_ROM_SIZE then
        fail(string.format("%s has %d bytes; the FFA base image is %d", ROM_PATH, #rom,
            RomSource.BASE_ROM_SIZE))
    end
    local progression_tables, progression_error = ProgressionAssets.decode(rom)
    if not progression_tables then fail(tostring(progression_error)) end
    local state, state_error = NewGameState.from_rom(rom, progression_tables)
    if not state then fail(tostring(state_error)) end

    local document = json_object({
        { "schema", SCHEMA },
        { "producer", PRODUCER },
        -- The digest the guest leg measured; this leg refuses to run against any other image.
        { "rom_sha1", guest.rom_sha1 },
        { "inventory", { { "item_amounts", state.inventory.item_amounts, "array" },
            { "known_magic", state.inventory.known_magic, "array" },
            { "equipment_powers", state.inventory.equipment_powers, "array" },
            { "items", state.inventory.items, "array" },
            { "magic", state.inventory.magic, "array" },
            { "equipment", state.inventory.equipment, "array" } }, "object" },
        { "script_flags", state.script_flags, "array" },
        { "equipped_raw", state.equipped_raw, "array" },
        { "equipped_powers_raw", state.equipped_powers_raw, "array" },
        { "vitals", { { "current_hp", state.vitals.current_hp },
            { "max_hp", state.vitals.max_hp },
            { "current_mana", state.vitals.current_mana },
            { "max_mana", state.vitals.max_mana } }, "object" },
        { "stats", { { "stamina", state.stats.stamina }, { "power", state.stats.power },
            { "wisdom", state.stats.wisdom }, { "will", state.stats.will } }, "object" },
        { "progression", { { "level", state.progression.level },
            { "experience", state.progression.experience },
            { "next_experience", state.progression.next_experience },
            { "money", state.progression.money } }, "object" },
        { "status", state.status },
        { "will_charge", state.will_charge },
        { "total_ap", state.total_ap },
        { "total_dp", state.total_dp },
    })
    local output = assert(io.open(options.out, "wb"))
    output:write(document, "\n")
    output:close()
    local bounded = 0
    for _, field in ipairs({ state.inventory.item_amounts, state.inventory.known_magic,
        state.inventory.equipment_powers, state.inventory.items, state.inventory.magic,
        state.inventory.equipment, state.equipped_raw, state.equipped_powers_raw }) do
        bounded = bounded + #field
    end
    print(string.format("native new game state: %d bounded bytes, %d script-flag bytes, "
        .. "AP %d / DP %d", bounded, #state.script_flags, state.total_ap, state.total_dp))
end

main()
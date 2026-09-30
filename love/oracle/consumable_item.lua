-- Diagnostic native leg of the FFA consumable-item differential oracle.
--
-- It composes the shipping LÖVE owners under love/game and love/assets: ItemTables,
-- Inventory, PlayerEffects, ItemEffects (through PlayerEffects), StatBuff (through
-- PlayerEffects), PlayerStats, PlayerVitals, PlayerMana, PlayerStatus, WillCharge and
-- Random. It never re-implements a Will fill, a stat-buff bonus, a timer duration, a save
-- projection or a consumption rule; it only observes them and reports the decoded item record.
--
-- Usage: luajit love/oracle/consumable_item.lua --guest <guest.jsonl> --out <native.jsonl>

package.path = "./?.lua;./?/init.lua;" .. package.path

local Inventory = require("love.game.inventory")
local ItemTables = require("love.assets.item_tables")
local PlayerEffects = require("love.game.player_effects")
local PlayerMana = require("love.game.player_mana")
local PlayerStats = require("love.game.player_stats")
local PlayerStatus = require("love.game.player_status")
local PlayerVitals = require("love.game.player_vitals")
local Random = require("love.game.random")
local WillCharge = require("love.game.will_charge")

local SCHEMA = "ffa.consumable-item-effect/v1"
local PRODUCER = "love-native-consumable-item"
local GUEST_PRODUCER = "sameboy-byte-identical-guest"
local CASE_COUNT = 8
local ROM_PATH = "third_party/FFA-Disassembly/rom.gb"
local STAT_NAMES = { "stamina", "power", "wisdom", "will" }

local ESCAPES = { ['"'] = '\\"', ['\\'] = '\\\\', ['\b'] = '\\b', ['\f'] = '\\f',
    ['\n'] = '\\n', ['\r'] = '\\r', ['\t'] = '\\t' }
local JSON_TEXT = {}

local function fail(message)
    io.stderr:write("consumable-item oracle FAILED: " .. tostring(message) .. "\n")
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
        fail("refusing to write a non-integer JSON number")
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

local function json_bytes(bytes)
    local values = {}
    for index = 1, #bytes do values[index] = bytes:byte(index) end
    return json_array(values)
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
    local cases, seen, metadata_count, number = {}, {}, 0, 0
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
        fail(string.format("%s: guest trace has %d metadata and %d/%d cases",
            path, metadata_count, #cases, CASE_COUNT))
    end
    return cases
end

local function load_rom()
    local file, open_error = io.open(ROM_PATH, "rb")
    if not file then fail("cannot open " .. ROM_PATH .. ": " .. tostring(open_error)) end
    local bytes = file:read("*a")
    file:close()
    if type(bytes) ~= "string" or #bytes == 0 then fail(ROM_PATH .. " could not be read as bytes") end
    return bytes
end

-- ------------------------------------------------------------ guest case input

local function guest_byte(case, field)
    local value = case[field]
    if type(value) ~= "number" or value ~= math.floor(value) or value < 0 or value > 0xFF then
        fail(string.format("%s: guest case field %s is not an unsigned byte", tostring(case.case_id), field))
    end
    return value
end

local function guest_stats(case)
    local values = case.initial_stats
    if type(values) ~= "table" or #values ~= #STAT_NAMES then
        fail(string.format("%s: guest stat-buff case needs four initial stats; scanned %s",
            tostring(case.case_id), type(values) == "table" and #values or 0))
    end
    local stats = {}
    for index, name in ipairs(STAT_NAMES) do
        local value = values[index]
        if type(value) ~= "number" or value ~= math.floor(value) or value < 0 or value > 0x63 then
            fail(string.format("%s: guest stat %s is outside the native stat bounds",
                tostring(case.case_id), name))
        end
        stats[name] = value
    end
    return stats
end

local function stats_array(stats)
    local values = {}
    for index, name in ipairs(STAT_NAMES) do values[index] = stats[name] end
    return values
end

local function require_ok(result, message)
    if type(result) ~= "table" or not result.ok then
        fail(message .. ": " .. (type(result) == "table" and tostring(result.error) or tostring(result)))
    end
    return result
end

local function require_object(value, message)
    if value == nil then fail(message) end
    return value
end

-- ------------------------------------------------------------- native context

local function create_context(case, item_id, charge, subpoint, tables, rom, stats)
    if not tables.items[item_id] then
        fail(string.format("%s: decoded item table has no ID $%02x", tostring(case.case_id), item_id))
    end
    local inventory = require_object(Inventory.new(tables.items, tables.spells, tables.equipment),
        case.case_id .. ": inventory tables are unusable")
    local given = require_ok(inventory:give_item(item_id), case.case_id .. ": give_item failed")
    if not given.added or not inventory:equip_item(item_id) then
        fail(string.format("%s: could not equip decoded item $%02x", case.case_id, item_id))
    end
    local will = WillCharge.new(charge, subpoint)
    local player_stats = require_object(PlayerStats.new(stats),
        case.case_id .. ": player stats are invalid")
    local effects = PlayerEffects.new(inventory, tables.items, tables.spells,
        require_object(PlayerVitals.new(1, 1), case.case_id .. ": player vitals are invalid"),
        require_object(PlayerMana.new(0, 0), case.case_id .. ": player mana is invalid"),
        PlayerStatus.new(),
        require_object(Random.from_rom(rom, 0, 0), case.case_id .. ": FFA random table is unavailable"),
        will, player_stats, function() return { ok = true } end)
    return { inventory = inventory, will = will, effects = effects, stats = player_stats }
end

-- ------------------------------------------------------------ observed cases

local function run_will_case(case, tables, rom)
    local context = create_context(case, guest_byte(case, "item_id"), guest_byte(case, "initial_charge"),
        guest_byte(case, "initial_subpoint"), tables, rom, nil)
    local effect = context.effects:use_equipped_item()
    local effect_ok = type(effect) == "table" and effect.ok == true
    local will_filled = effect_ok and effect.will_filled == true
    local definition = tables.items[guest_byte(case, "item_id")]
    return json_object({
        { "record", "case" },
        { "case_id", tostring(case.case_id) },
        { "effect_kind", tostring(case.effect_kind) },
        { "item_id", guest_byte(case, "item_id") },
        { "initial_charge", guest_byte(case, "initial_charge") },
        { "initial_subpoint", guest_byte(case, "initial_subpoint") },
        { "effect_ok", effect_ok },
        { "will_filled", will_filled },
        { "final_charge", context.will.charge },
        { "final_subpoint", context.will.subpoint },
        { "item_record_bytes", json_bytes(definition.record_bytes) },
        { "native_item_consumed", context.inventory.equipped_item_id == Inventory.EMPTY_ID },
    })
end

local function run_stat_buff_case(case, tables, rom)
    local initial = guest_stats(case)
    local item_id = guest_byte(case, "item_id")
    local context = create_context(case, item_id, guest_byte(case, "initial_charge"), 0, tables, rom, initial)
    local effect = require_ok(context.effects:use_equipped_item(), case.case_id .. ": primary stat-buff effect failed")
    local boosted = context.stats:snapshot()
    local active_remaining = context.effects.stat_buff.remaining_ticks
    local timer_active = context.effects.stat_buff.active
    local primary_consumed = context.inventory.equipped_item_id == Inventory.EMPTY_ID
    local save_projection = require_ok(context.effects.stat_buff:stats_for_save(context.stats.values),
        case.case_id .. ": stat-buff save projection failed")

    local replacement_id = guest_byte(case, "replacement_item_id")
    local given = require_ok(context.inventory:give_item(replacement_id),
        case.case_id .. ": give_item failed for the replacement")
    if not given.added or not context.inventory:equip_item(replacement_id) then
        fail(string.format("%s: could not equip replacement item $%02x", case.case_id, replacement_id))
    end
    local before_replacement = stats_array(context.stats:snapshot())
    local replacement = require_ok(context.effects:use_equipped_item(),
        case.case_id .. ": replacement stat-buff effect failed")
    local after_replacement = stats_array(context.stats:snapshot())
    local replacement_unchanged = true
    for index = 1, #before_replacement do
        if after_replacement[index] ~= before_replacement[index] then replacement_unchanged = false end
    end
    if context.effects.stat_buff.remaining_ticks ~= active_remaining
        or context.effects.stat_buff.active ~= timer_active then
        replacement_unchanged = false
    end
    local replacement_consumed = context.inventory.equipped_item_id == Inventory.EMPTY_ID

    require_ok(context.effects.stat_buff:clear(context.stats.values), case.case_id .. ": stat-buff clear failed")
    local definition = tables.items[item_id]
    return json_object({
        { "record", "case" },
        { "case_id", tostring(case.case_id) },
        { "effect_kind", "stat_buff" },
        { "item_id", item_id },
        { "initial_charge", guest_byte(case, "initial_charge") },
        { "initial_stats", json_array(stats_array(initial)) },
        { "effect_ok", effect.ok == true },
        { "buff_applied", effect.buff_applied == true },
        { "boosted_stats", json_array(stats_array(boosted)) },
        { "remaining_ticks", active_remaining },
        { "timer_active", timer_active },
        { "saved_stats", json_array(stats_array(save_projection.stats)) },
        { "replacement_item_id", replacement_id },
        { "replacement_buff_applied", replacement.buff_applied == true },
        { "replacement_state_unchanged", replacement_unchanged },
        { "cleared_stats", json_array(stats_array(context.stats:snapshot())) },
        { "cleared_timer_active", context.effects.stat_buff.active },
        { "item_record_bytes", json_bytes(definition.record_bytes) },
        { "native_item_consumed", primary_consumed },
        { "native_replacement_consumed", replacement_consumed },
    })
end

local function run_case(case, tables, rom)
    if case.effect_kind == "stat_buff" then return run_stat_buff_case(case, tables, rom) end
    return run_will_case(case, tables, rom)
end

local function main()
    local options = parse_arguments(arg or {})
    local cases = load_guest_cases(options.guest)
    local rom = load_rom()
    local tables, tables_error = ItemTables.decode_tables(rom)
    if not tables then fail("item/spell/equipment tables are undecodable: " .. tostring(tables_error)) end
    local output, open_error = io.open(options.out, "wb")
    if not output then
        fail("cannot write native consumable trace " .. options.out .. ": " .. tostring(open_error))
    end
    output:write(json_object({
        { "record", "metadata" }, { "schema", SCHEMA }, { "producer", PRODUCER },
        { "declared_cases", #cases },
    }) .. "\n")
    for _, case in ipairs(cases) do
        output:write(run_case(case, tables, rom) .. "\n")
    end
    output:close()
    print(string.format("native consumable oracle: %d/%d effect cases", #cases, CASE_COUNT))
end

main()

-- Diagnostic native leg of the FFA NPC status-effect differential oracle.
--
-- It composes the shipping LÖVE gameplay owners under love/game and love/assets:
-- ItemTables, Inventory, PlayerEffects, PlayerStats, PlayerVitals, PlayerStatus,
-- PlayerMana, WillCharge, Random, Target and NpcStatusEffects. It never re-implements
-- a status, action-gate, duration or item-consumption rule; it only observes them.
--
-- Usage: luajit love/oracle/npc_status_effect.lua --guest <guest.jsonl> --out <native.jsonl>

package.path = "./?.lua;./?/init.lua;" .. package.path

local Inventory = require("love.game.inventory")
local ItemTables = require("love.assets.item_tables")
local PlayerEffects = require("love.game.player_effects")
local PlayerMana = require("love.game.player_mana")
local PlayerStats = require("love.game.player_stats")
local PlayerStatus = require("love.game.player_status")
local PlayerVitals = require("love.game.player_vitals")
local Random = require("love.game.random")
local Target = require("love.game.target")
local WillCharge = require("love.game.will_charge")

local SCHEMA = "ffa.npc-status-effect/v1"
local PRODUCER = "love-native-npc-status"
local GUEST_PRODUCER = "sameboy-byte-identical-guest"
local CASE_COUNT = 4
local ACTIONS = { 1, 2, 3, 4, 0xFF }
local INITIAL_STATUS = 0x20
local TARGET_COUNT = 8
local ROM_PATH = "third_party/FFA-Disassembly/rom.gb"

local ESCAPES = { ['"'] = '\\"', ['\\'] = '\\\\', ['\b'] = '\\b', ['\f'] = '\\f',
    ['\n'] = '\\n', ['\r'] = '\\r', ['\t'] = '\\t' }
local JSON_TEXT = {}

local function fail(message)
    io.stderr:write("npc-status-effect oracle FAILED: " .. tostring(message) .. "\n")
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

-- --------------------------------------------------------- observed native case

local function build_targets(immunities)
    if type(immunities) ~= "table" or #immunities ~= TARGET_COUNT then
        fail("NPC status oracle requires all eight target immunities; scanned " ..
            tostring(type(immunities) == "table" and #immunities or 0))
    end
    local targets = {}
    for slot = 1, TARGET_COUNT do
        local target = Target.new({
            object_id = 6 + slot, current_hp = 10, pending_damage = 0, behavior_delay = 7 + slot,
            movement_speed = 10, default_movement_speed = 10, damage_timer = 1, saved_speed = 1,
            pending_pose_selector = 0, action_counter = 0, status_flags = INITIAL_STATUS,
            collision_flags = 0, default_collision_flags = 0, current_behavior = 1, action_phase = 1,
            direction = 1, immunity_mask = immunities[slot],
        })
        if not target then fail("target " .. slot .. " is outside the native target bounds") end
        targets[slot] = target
    end
    return targets
end

local function prepare_selection(case, inventory)
    local unified_id = case.unified_id
    if case.source_kind == "spell" then
        local magic = inventory:give_magic(unified_id)
        if not magic.ok or not magic.added or not inventory:equip_magic(unified_id) then
            fail(string.format("%s: could not equip spell $%02x", case.case_id, unified_id))
        end
        return
    end
    local item = inventory:give_item(unified_id)
    if not item.ok or not item.added or not inventory:equip_item(unified_id) then
        fail(string.format("%s: could not equip item $%02x", case.case_id, unified_id))
    end
end

local function apply_effect(case, context)
    if case.source_kind == "spell" then
        return context.effects:cast_equipped_spell(context.targets)
    end
    return context.effects:use_equipped_item(context.targets)
end

local function suppression(npc_status, target)
    local resolved = {}
    for index, action in ipairs(ACTIONS) do
        local outcome = npc_status:resolve_action(target, action)
        resolved[index] = outcome.ok and outcome.suppressed and true or false
    end
    return resolved
end

local function immunity_values(targets)
    local values = {}
    for index, target in ipairs(targets) do values[index] = target.immunity_mask end
    return values
end

local function status_values(targets)
    local values = {}
    for index, target in ipairs(targets) do values[index] = target.status_flags end
    return values
end

local function timer_property(effect_kind)
    if effect_kind == "mute" then return "mute_remaining_ticks" end
    return "sleep_remaining_ticks"
end

local function require_ok(result, message)
    if type(result) ~= "table" or not result.ok then
        fail(message .. ": " .. (type(result) == "table" and tostring(result.error) or tostring(result)))
    end
    return result
end

local function require_object(result, message)
    if type(result) ~= "table" then fail(message .. ": " .. tostring(result)) end
    return result
end

local function run_case(case, tables, rom)
    local targets = build_targets(case.target_immunities)
    local inventory = require_object(Inventory.new(tables.items, tables.spells, tables.equipment),
        "inventory tables are unusable")
    prepare_selection(case, inventory)
    local mana = require_object(PlayerMana.new(case.initial_mana, case.initial_mana),
        "initial mana is invalid")
    local will = WillCharge.new(case.initial_will, case.initial_subpoint)
    local effects = require_object(PlayerEffects.new(inventory, tables.items, tables.spells,
        require_object(PlayerVitals.new(1, 1), "player vitals are invalid"), mana, PlayerStatus.new(),
        require_object(Random.from_rom(rom, 0, 0), "FFA random table is unavailable"), will,
        require_object(PlayerStats.new(), "player stats are invalid")), "player effects are unavailable")
    local context = { effects = effects, inventory = inventory, targets = targets,
        mana = mana, will = will }

    local first = require_ok(apply_effect(case, context), case.case_id .. ": first effect failed")
    local first_statuses = status_values(targets)
    local first_consumed = case.source_kind == "item" and inventory.equipped_item_id == Inventory.EMPTY_ID

    context.will.charge = case.recast_will
    if case.source_kind == "item" then prepare_selection(case, inventory) end
    local recast = require_ok(apply_effect(case, context), case.case_id .. ": recast failed")
    local recast_statuses = status_values(targets)
    local recast_consumed = case.source_kind == "item" and inventory.equipped_item_id == Inventory.EMPTY_ID

    local vulnerable_suppressed = suppression(effects.npc_status, targets[1])
    local immune_suppressed = suppression(effects.npc_status, targets[2])

    local property = timer_property(case.effect_kind)
    effects.npc_status[property] = 1
    require_ok(effects.npc_status:advance(), case.case_id .. ": status expiry failed")
    local expired_action = case.effect_kind == "mute" and 2 or 4
    local expired = require_ok(effects.npc_status:resolve_action(targets[1], expired_action),
        case.case_id .. ": expired action resolution failed")

    local definitions = case.source_kind == "spell" and tables.spells or tables.items
    local definition = definitions[case.unified_id]
    if not definition then
        fail(string.format("%s: $%02x has no decoded %s record", case.case_id, case.unified_id,
            case.source_kind))
    end

    return json_object({
        { "record", "case" },
        { "case_id", case.case_id },
        { "source_kind", case.source_kind },
        { "effect_kind", case.effect_kind },
        { "unified_id", case.unified_id },
        { "status_mask", case.status_mask },
        { "element_mask", definition.element_mask },
        { "initial_will", case.initial_will },
        { "initial_subpoint", case.initial_subpoint },
        { "initial_mana", case.initial_mana },
        { "mana_cost", case.source_kind == "spell" and (definition.mana_cost or 0) or 0 },
        { "duration", first.npc_status_remaining_ticks },
        { "affected", first.npc_status_affected },
        { "final_will", context.will.charge },
        { "final_subpoint", context.will.subpoint },
        { "final_mana", context.mana.current_mana },
        { "target_immunities", json_array(immunity_values(targets)) },
        { "target_statuses", json_array(first_statuses) },
        { "actions", json_array(ACTIONS) },
        { "vulnerable_suppressed", json_array(vulnerable_suppressed) },
        { "immune_suppressed", json_array(immune_suppressed) },
        { "recast_will", case.recast_will },
        { "recast_duration", recast.npc_status_remaining_ticks },
        { "recast_target_statuses", json_array(recast_statuses) },
        { "expired_timer_active", effects.npc_status[property] > 0 },
        { "expired_action_suppressed", expired.suppressed and true or false },
        { "expired_target_statuses", json_array(status_values(targets)) },
        { "source_record_bytes", json_bytes(definition.record_bytes) },
        { "native_first_item_consumed", first_consumed },
        { "native_recast_item_consumed", recast_consumed },
    })
end

local function main()
    local options = parse_arguments(arg or {})
    local cases = load_guest_cases(options.guest)
    local rom = load_rom()
    local tables, tables_error = ItemTables.decode_tables(rom)
    if not tables then fail("item/spell/equipment tables are undecodable: " .. tostring(tables_error)) end
    local output, open_error = io.open(options.out, "wb")
    if not output then
        fail("cannot write native NPC status trace " .. options.out .. ": " .. tostring(open_error))
    end
    output:write(json_object({
        { "record", "metadata" }, { "schema", SCHEMA }, { "producer", PRODUCER },
        { "declared_cases", #cases },
    }) .. "\n")
    for _, case in ipairs(cases) do
        output:write(run_case(case, tables, rom) .. "\n")
    end
    output:close()
    print(string.format("native NPC status oracle: %d/%d effect cases", #cases, CASE_COUNT))
end

main()

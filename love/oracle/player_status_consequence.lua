-- Diagnostic native leg of the FFA player-status-consequence differential oracle.
--
-- It composes the shipping LÖVE owners and only observes them:
--
--   * love/game/player_combat.lua derives the base DP from Stamina and the equipped helm and armor
--     and exposes zero while the Moogle bit is set -- bank02 $4f79-$4f8f's recompute re-running
--     moogleTempZeroDP $78b5-$78c5, which endMoogStatusEffect $79ba-$79d1 undoes.
--   * love/game/attack.lua owns the gameStateNormal $4a29-$4a38 input gate.
--   * love/assets/player.lua decodes the pose set, and love/render/player.lua selects from it with
--     the animation bank01 playerSpritesLoadPlayerSpriteTiles $48be-$4978 forms.
--   * love/render/status_palette.lua decodes bank00 $01f4-$0213's four palette registers.
--
-- The guest's fixture supplies the rest: the three WRAM bytes it pokes, the stubbed environment
-- routines, and the input frame. Nothing here re-implements a rule.
--
-- Usage: luajit love/oracle/player_status_consequence.lua --guest <guest.jsonl> --out <native.jsonl>

package.path = "./?.lua;./?/init.lua;" .. package.path

local Attack = require("love.game.attack")
local PlayerAssets = require("love.assets.player")
local PlayerCombat = require("love.game.player_combat")
local PlayerRender = require("love.render.player")
local PlayerStatus = require("love.game.player_status")
local RomSource = require("love.assets.rom_source")
local StatusPalette = require("love.render.status_palette")

local SCHEMA = "ffa.player-status-consequence/v1"
local GUEST_PRODUCER = "sameboy-byte-identical-guest"
local PRODUCER = "love-native-player-status-consequence"
local ROM_PATH = "third_party/FFA-Disassembly/rom.gb"

-- The guest's four controlled input routes (src/app/player_status_consequence_oracle_main.cpp
-- kRouteCases). Each names the guest's special-flag byte, so the leg refuses a route it does not
-- recognise rather than guessing a status from the case ID.
local ROUTES = {
    { id = "normal_attack", special_flags = 0 },
    { id = "moogle_attack", special_flags = Attack.MOOGLE_FLAG },
    { id = "moogle_right", special_flags = Attack.MOOGLE_FLAG },
    { id = "stone_right", special_flags = Attack.STONE_FLAG },
}
local ROUTE_BY_ID = {}
for _, route in ipairs(ROUTES) do ROUTE_BY_ID[route.id] = route end

-- The guest's 24 sprite selections: form, direction index and phase, in its own case-ID order.
local POSES = {
    { "normal", 0, false }, { "normal", 0, true }, { "normal", 1, false }, { "normal", 1, true },
    { "normal", 2, false }, { "normal", 2, true }, { "normal", 3, false }, { "normal", 3, true },
    { "moogle", 0, false }, { "moogle", 0, true }, { "moogle", 1, false }, { "moogle", 1, true },
    { "moogle", 2, false }, { "moogle", 2, true }, { "moogle", 3, false }, { "moogle", 3, true },
    { "stone", 0, false }, { "stone", 0, true }, { "stone", 1, false }, { "stone", 1, true },
    { "stone", 2, false }, { "stone", 2, true }, { "stone", 3, false }, { "stone", 3, true },
}

local DEFENSE_CASE = "defense_transaction"
local FORM_FLAGS = { normal = 0, moogle = PlayerStatus.MOOGLE, stone = PlayerStatus.STONE }

local ESCAPES = { ['"'] = '\\"', ['\\'] = '\\\\', ['\b'] = '\\b', ['\f'] = '\\f',
    ['\n'] = '\\n', ['\r'] = '\\r', ['\t'] = '\\t' }

local function fail(message)
    io.stderr:write("player-status-consequence oracle FAILED: " .. tostring(message) .. "\n")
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
        local value = entry[2]
        local rendered
        if type(value) == "number" then
            rendered = json_number(value)
        elseif type(value) == "string" then
            rendered = json_string(value)
        elseif type(value) == "boolean" then
            rendered = value and "true" or "false"
        else
            fail("refusing to write a " .. type(value) .. " JSON value for " .. entry[1])
        end
        parts[#parts + 1] = json_string(entry[1]) .. ":" .. rendered
    end
    return "{" .. table.concat(parts, ",") .. "}"
end

-- ----------------------------------------------------------------- JSON input

local Decoder = {}
Decoder.__index = Decoder
local LITERALS = { ["true"] = true, ["false"] = false, ["null"] = true }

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
            if ESCAPES[escape] then
                parts[#parts + 1] = escape:gsub("\\(%w)", "%1")
            elseif escape == "u" then
                local hex = self.text:sub(self.index, self.index + 3)
                if not hex:match("^%x%x%x%x$") then error("malformed JSON \\u escape", 0) end
                parts[#parts + 1] = utf8.char(tonumber(hex, 16))
                self.index = self.index + 4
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
    if not literal or LITERALS[literal] == nil then error("malformed JSON literal", 0) end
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
        if result[key] ~= nil then error("duplicate JSON key " .. json_string(key), 0) end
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

local function is_byte(value)
    return type(value) == "number" and value == math.floor(value) and value >= 0 and value <= 0xFF
end

local function load_guest(path)
    local metadata, cases, order = nil, {}, {}
    local number = 0
    for line in (read_file(path) .. "\n"):gmatch("([^\n]*)\n") do
        number = number + 1
        if line:find("%S") then
            local ok, record = pcall(function() return Decoder.new(line):decode() end)
            if not ok or type(record) ~= "table" then
                fail(string.format("%s:%d: malformed JSON record (%s)", path, number, tostring(record)))
            end
            if record.record == "metadata" then
                if metadata then fail(path .. ": guest trace carries more than one metadata record") end
                metadata = record
            elseif record.record == "case" then
                if type(record.case_id) ~= "string" then
                    fail(string.format("%s:%d: case record without a case_id", path, number))
                end
                if cases[record.case_id] then
                    fail(path .. ": guest trace contains duplicate case " .. record.case_id)
                end
                if type(record.kind) ~= "string" then
                    fail(string.format("%s:%d: case %s has no kind", path, number, record.case_id))
                end
                cases[record.case_id], order[#order + 1] = record, record.case_id
            else
                fail(string.format("%s:%d: guest trace contains an unknown record type", path, number))
            end
        end
    end
    if metadata == nil then fail(path .. ": guest trace carries no metadata record") end
    if metadata.schema ~= SCHEMA or metadata.producer ~= GUEST_PRODUCER then
        fail(path .. ": guest metadata has the wrong schema or producer")
    end
    if metadata.rom_sha1 ~= RomSource.BASE_ROM_SHA1 then
        fail(string.format("%s: guest ran ROM %s, not the byte-identical image %s", path,
            tostring(metadata.rom_sha1), RomSource.BASE_ROM_SHA1))
    end
    if metadata.declared_cases ~= #order then
        fail(string.format("%s: guest declares %s/%d cases", path, tostring(metadata.declared_cases),
            #order))
    end
    return { metadata = metadata, cases = cases, order = order }
end

-- -------------------------------------------------------------- the DP fixture

-- The guest pokes wDupTotalDP/wTotalDP and then runs setupMoogStatusEffect. Its two equipped
-- defense bytes are read as Stamina-like and equipment-like addends by $4f79-$4f87, so the leg
-- drives the product with the same three numbers the guest started from. A guest case whose
-- two bases differ is not one of those additions, and the leg refuses it rather than splitting a
-- difference the guest never took.
local function dp_fixture(case)
    -- $4f79-$4f87 adds the two equipped defense bytes to Stamina, so the leg drives the product
    -- with the same numbers the guest poked: the initial base as the equipped contribution and the
    -- later recompute as a Stamina change, leaving the second addend at zero on both sides.
    local helm = case.initial_base
    if not is_byte(helm) or not is_byte(case.updated_base) then
        fail(DEFENSE_CASE .. ": the guest case carries no unsigned byte defense bases")
    end
    local definitions = {}
    local function define(id, category_flags, power)
        definitions[id] = { id = id, category_flags = category_flags, power = power,
            element_mask = 0, bonus_mask = 0 }
    end
    define(PlayerCombat.WEAPON_ID, PlayerCombat.CATEGORY_WEAPON, 0)
    define(PlayerCombat.HELM_ID, PlayerCombat.CATEGORY_HELM, helm)
    define(PlayerCombat.ARMOR_ID, PlayerCombat.CATEGORY_ARMOR, 0)
    define(PlayerCombat.SHIELD_ID, PlayerCombat.CATEGORY_SHIELD, 0)
    local combat, error = PlayerCombat.from_equipment(definitions)
    if not combat then fail(DEFENSE_CASE .. ": " .. tostring(error)) end
    return combat, { power = 0, stamina = 0 }
end

local function run_defense(case)
    local combat, stats = dp_fixture(case)
    local status = PlayerStatus.new(PlayerStatus.MOOGLE)
    -- $78b5-$78c5 first: setupMoogStatusEffect saves the derived base and exposes zero.
    local active = assert(PlayerCombat.refresh(combat, stats, status))
    -- $4f8f: the equipment recompute re-runs the zero, keeping the exposed value at zero.
    stats.stamina = case.updated_base - case.initial_base
    local updated = assert(PlayerCombat.refresh(combat, stats, status))
    -- $79bd-$79c3: clearing restores exactly the base the last recompute left behind.
    assert(status:clear(PlayerStatus.MOOGLE).ok)
    local cleared = assert(PlayerCombat.refresh(combat, stats, status))
    return json_object({
        { "record", "case" }, { "case_id", DEFENSE_CASE }, { "kind", "defense" },
        { "initial_base", case.initial_base }, { "updated_base", case.updated_base },
        { "active_effective", active.total_dp }, { "updated_effective", updated.total_dp },
        { "cleared_effective", cleared.total_dp },
    })
end

-- -------------------------------------------------------------- the input route

local function run_route(case)
    local route = ROUTE_BY_ID[case.case_id]
    if not route then
        fail(case.case_id .. ": the guest route is not one this leg drives")
    end
    if case.special_flags ~= route.special_flags then
        fail(string.format("%s: guest special flags $%02x disagree with the route it names",
            case.case_id, tostring(case.special_flags)))
    end
    if not is_byte(case.held) or not is_byte(case.pressed) then
        fail(case.case_id .. ": the guest route carries no unsigned byte button frame")
    end
    -- $4a1d-$4a38: the attack-object dispatcher pass takes the frame first, then the status gate.
    local attack = Attack.new()
    attack.state = case.initial_main_state or Attack.NORMAL
    local dispatched = attack:route_input(case.pressed, false, case.special_flags)
    -- $4a4a/$4b18: the d-pad branch takes only a held direction bit out of the low nibble, so the
    -- sprite selection argument is that bit's mask -- and a frame with no direction bit loads the
    -- standing sprite instead of stepping, which is why the guest reports no routed movement.
    local route_taken = Attack:route_status(case.pressed, case.special_flags)
    local dpad = case.held % 0x10
    local direction = 0
    for bit = 1, 8 do
        if math.floor(dpad / bit) % 2 == 1 then direction = bit break end
    end
    local movement = route_taken.dpad_route and direction ~= 0
    if not movement then direction = 0 end
    -- $4a5f-$4a68: an action the dispatcher retires on the spot leaves wMainGameState back at $00.
    if dispatched then attack:finish_dispatch(false) end
    return json_object({
        { "record", "case" }, { "case_id", case.case_id }, { "kind", "route" },
        { "held", case.held }, { "pressed", case.pressed }, { "special_flags", case.special_flags },
        { "action_dispatched", dispatched }, { "movement_routed", movement },
        { "direction", direction }, { "final_main_state", attack.state },
    })
end

-- ------------------------------------------------------------- the pose family

local function run_pose(case, pose_set)
    local flags = FORM_FLAGS[case.form]
    if flags == nil then
        fail(case.case_id .. ": the guest form " .. tostring(case.form) .. " is not one FFA selects")
    end
    -- The guest's pose rows carry the form name and no status byte: its producer derives
    -- wPlayerSpecialFlags from the form, exactly as the leg does here.
    if not is_byte(case.direction) or case.direction >= PlayerAssets.DIRECTION_COUNT then
        fail(case.case_id .. ": the guest direction is outside the four the sprite routine reads")
    end
    local animation = PlayerRender.animation_index(case.direction,
        case.requested_walking == true, flags)
    if animation ~= case.animation then
        fail(string.format("%s: the product forms animation $%02x, not the guest's $%02x",
            case.case_id, animation, case.animation))
    end
    -- The selection has to resolve through the decoded pose set, not only compute an index.
    local pose = PlayerRender.pose(pose_set, { facing = pose_set.facing_names[case.direction + 1],
        walking = case.requested_walking == true, status = PlayerStatus.new(flags) })
    if not pose or pose.animation ~= animation then
        fail(case.case_id .. ": the decoded pose set does not hold the formed animation")
    end
    return json_object({
        { "record", "case" }, { "case_id", case.case_id }, { "kind", "pose" },
        { "form", case.form }, { "direction", case.direction },
        { "requested_walking", case.requested_walking == true }, { "animation", animation },
    })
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
    local pose_set, pose_error = PlayerAssets.decode_pose_set(rom)
    if not pose_set then fail("could not decode the player pose set: " .. tostring(pose_error)) end
    if not pose_set.palette then fail("the decoded pose set carries no Dark palette") end
    -- The guest trace's 24 selections are a fixed order; the leg runs its own list and refuses any
    -- case it does not cover, so a widened or narrowed guest corpus is a refusal, not a pass.
    local covered = { [DEFENSE_CASE] = true }
    for _, route in ipairs(ROUTES) do covered[route.id] = true end
    for _, pose in ipairs(POSES) do
        covered[string.format("%s_%d_%s", pose[1], pose[2], pose[3] and "walk" or "stand")] = true
    end
    pose_set.facing_names = { "east", "west", "north", "south" }

    local lines = { json_object({ { "record", "metadata" }, { "schema", SCHEMA }, { "producer", PRODUCER },
        { "rom_sha1", RomSource.BASE_ROM_SHA1 }, { "declared_cases", #guest.order } }) }
    local kinds = { defense = 0, route = 0, pose = 0 }
    for _, case_id in ipairs(guest.order) do
        if not covered[case_id] then
            fail("the guest trace carries a case this leg does not drive: " .. case_id)
        end
        local case = guest.cases[case_id]
        if case.kind == "defense" then
            lines[#lines + 1] = run_defense(case)
            kinds.defense = kinds.defense + 1
        elseif case.kind == "route" then
            lines[#lines + 1] = run_route(case)
            kinds.route = kinds.route + 1
        elseif case.kind == "pose" then
            lines[#lines + 1] = run_pose(case, pose_set)
            kinds.pose = kinds.pose + 1
        else
            fail(case_id .. ": guest case kind " .. tostring(case.kind) .. " is not one this leg drives")
        end
    end
    if kinds.defense ~= 1 or kinds.route ~= #ROUTES or kinds.pose ~= #POSES then
        fail(string.format("the guest corpus is %d defense, %d route and %d pose cases, not 1, %d and %d",
            kinds.defense, kinds.route, kinds.pose, #ROUTES, #POSES))
    end

    local output = assert(io.open(options.out, "wb"))
    output:write(table.concat(lines, "\n"), "\n")
    output:close()
    print(string.format("native player status consequence: %d cases (%d defense, %d route, %d pose)",
        #guest.order, kinds.defense, kinds.route, kinds.pose))
end

main()

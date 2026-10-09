-- Diagnostic native leg of the FFA NPC damage-recovery differential oracle.
--
-- It composes the shipping LÖVE owners under love/game -- Target (runtime record bytes, behavior
-- delay and pending damage), DamageReaction (processHitNpc/npcDamageKnockback), CollisionDirection
-- and RoomObjectCollision (the damage snap) with NpcMotion's voxel scale -- and only observes them.
-- It never re-implements a knockback, reversal, collision-class, delay or damage rule: every compared
-- byte comes out of one of those owners. The remaining runner-side values are the diagnostic call
-- counters the guest producer derives from its PC observation seam, and the room-local source
-- position the guest fixture writes into the object record.
--
-- The guest's damageNpc zeroes the NPC runtime action bytes (+4 behaviour, +5 action phase) on its
-- .killed branch at 03:48fb, once subHPNpc has written the HP word and left Z set. Target owns that
-- transition in apply_pending_damage, so a defeated target reports 0/0 and not its pre-death pair.
-- tools/check_npc_damage_recovery_oracle.py compares all 1241 cases field for field; until it is
-- green this trace proves nothing about the death transition.
--
-- Usage: luajit love/oracle/npc_damage_recovery.lua --guest <guest.jsonl> --out <native.jsonl>

package.path = "./?.lua;./?/init.lua;" .. package.path

local DamageReaction = require("love.game.damage_reaction")
local NpcMotion = require("love.game.npc_motion")
local RoomObjectCollision = require("love.game.room_object_collision")
local Target = require("love.game.target")
local Terrain = require("love.world.terrain")

local SCHEMA = "ffa.npc-damage-recovery/v1"
local PRODUCER = "love-native-npc-damage-recovery"
local CASE_COUNT = 1241
local OBJECT_ID = 7

local STATE_FIELDS = {
    "behavior", "action", "speed", "saved_speed", "delay", "timer", "pending_damage", "hp",
    "direction", "collision_flags", "source_collision_flags", "x", "y",
}
local STATE_BYTE_FIELDS = {
    "behavior", "action", "speed", "saved_speed", "delay", "timer", "direction",
    "collision_flags", "source_collision_flags", "x", "y",
}
local METADATA_FIELDS = {
    "record", "schema", "rom_sha1", "declared_cases", "entry_address", "tick_address",
    "tick_sample_address", "npc_object_slot",
}
local CASE_FIELDS = {
    "record", "case_id", "kind", "collision_direction", "initial", "sample", "due",
    "recovery_calls", "damage_calls", "boundary_count", "sfx_calls", "last_sfx",
}

local ESCAPES = { ['"'] = '\\"', ['\\'] = '\\\\', ['\b'] = '\\b', ['\f'] = '\\f',
    ['\n'] = '\\n', ['\r'] = '\\r', ['\t'] = '\\t' }

local function fail(message)
    io.stderr:write("npc-damage-recovery oracle FAILED: " .. tostring(message) .. "\n")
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
    if type(value) ~= "number" or value ~= math.floor(value) or value ~= value or value == math.huge
        or value == -math.huge then
        fail("refusing to write a non-integer JSON number")
    end
    return tostring(value)
end

-- The guest state is re-emitted verbatim in the validated field order; nothing here re-derives it.
local function json_state(state)
    local parts = {}
    for _, field in ipairs(STATE_FIELDS) do
        parts[#parts + 1] = json_string(field) .. ":" .. json_number(state[field])
    end
    return "{" .. table.concat(parts, ",") .. "}"
end

-- Values are emitted as a pre-rendered table so every field keeps the JSON type the retired
-- Godot runner produced; nothing here re-derives a gameplay rule.
local function json_object(fields)
    local parts = {}
    for _, entry in ipairs(fields) do
        local value = entry[2]
        local rendered
        if value == true then rendered = "true"
        elseif value == false then rendered = "false"
        elseif type(value) == "number" then rendered = json_number(value)
        elseif type(value) == "string" then rendered = json_string(value)
        elseif type(value) == "table" then rendered = json_state(value)
        else fail("refusing to write a " .. type(value) .. " JSON value for " .. entry[1]) end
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

local function is_integer(value)
    return type(value) == "number" and value == math.floor(value)
        and value ~= math.huge and value ~= -math.huge
end

local function contains(list, value)
    for _, entry in ipairs(list) do
        if entry == value then return true end
    end
    return false
end

local function validate_state(state, where)
    if type(state) ~= "table" then
        fail(where .. " must be an object")
    end
    for key in pairs(state) do
        if not contains(STATE_FIELDS, key) then
            fail(where .. " has unknown field " .. tostring(key))
        end
    end
    for _, field in ipairs(STATE_FIELDS) do
        if not is_integer(state[field]) or state[field] < 0 or state[field] > 0xFFFF then
            fail(string.format("%s is missing or has malformed %s", where, field))
        end
    end
    for _, field in ipairs(STATE_BYTE_FIELDS) do
        if state[field] > 0xFF then fail(string.format("%s has malformed %s", where, field)) end
    end
end

local function validate_case(record)
    for key in pairs(record) do
        if not contains(CASE_FIELDS, key) then
            fail("guest case has unknown field " .. tostring(key))
        end
    end
    for _, field in ipairs(CASE_FIELDS) do
        if record[field] == nil then fail("guest case is missing " .. field) end
    end
    if type(record.case_id) ~= "string" or record.case_id == "" then
        fail("guest case has no case_id")
    end
    if record.kind ~= "entry" and record.kind ~= "tick" then
        fail("guest case " .. record.case_id .. " has an unknown kind")
    end
    if not is_integer(record.collision_direction) or record.collision_direction < 0
        or record.collision_direction > 0xFF then
        fail("guest case " .. record.case_id .. " has a malformed collision_direction")
    end
    validate_state(record.initial, "guest " .. record.case_id .. ".initial")
    validate_state(record.sample, "guest " .. record.case_id .. ".sample")
    if type(record.due) ~= "boolean" then
        fail("guest case " .. record.case_id .. " has a malformed due")
    end
    for _, field in ipairs({ "recovery_calls", "damage_calls", "boundary_count", "sfx_calls" }) do
        if not is_integer(record[field]) or record[field] < 0 then
            fail("guest case " .. record.case_id .. " has a malformed " .. field)
        end
    end
    if not is_integer(record.last_sfx) or record.last_sfx < -1 or record.last_sfx > 0xFF then
        fail("guest case " .. record.case_id .. " has a malformed last_sfx")
    end
end

local function validate_metadata(record)
    for key in pairs(record) do
        if not contains(METADATA_FIELDS, key) then
            fail("guest metadata has unknown field " .. tostring(key))
        end
    end
    for _, field in ipairs(METADATA_FIELDS) do
        if record[field] == nil then fail("guest metadata is missing " .. field) end
    end
    if type(record.schema) ~= "string" or record.schema ~= SCHEMA then
        fail("guest metadata has schema " .. tostring(record.schema))
    end
    if type(record.rom_sha1) ~= "string" then fail("guest metadata has a malformed rom_sha1") end
    for _, field in ipairs({ "declared_cases", "entry_address", "tick_address", "tick_sample_address",
        "npc_object_slot" }) do
        if not is_integer(record[field]) or record[field] < 0 then
            fail("guest metadata has a malformed " .. field)
        end
    end
end

local function load_guest_trace(path)
    local cases, seen, metadata, metadata_count = {}, {}, nil, 0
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
                if metadata_count > 1 then fail("guest trace contains duplicate metadata") end
                validate_metadata(record)
                metadata = record
            elseif record.record == "case" then
                validate_case(record)
                if seen[record.case_id] then
                    fail("guest trace contains duplicate case " .. record.case_id)
                end
                seen[record.case_id] = true
                cases[#cases + 1] = record
            else
                fail("guest trace has unknown record " .. tostring(record.record))
            end
        end
    end
    if metadata == nil then fail("guest trace is missing metadata") end
    if #cases ~= metadata.declared_cases then
        fail(string.format("guest trace is incomplete: %d/%d cases", #cases, metadata.declared_cases))
    end
    if #cases == 0 then fail("guest trace contains zero cases; VERIFIED NOTHING") end
    if #cases ~= CASE_COUNT then
        fail(string.format("guest trace carries %d/%d cases", #cases, CASE_COUNT))
    end
    return metadata, cases
end

-- ----------------------------------------------------------------- the case

-- The guest fixture writes one room-local source position into the object record ($65,$43) and one
-- synthetic NPC runtime record. The LÖVE fixture builds the same record through the shipping Target
-- owner; every state field below is the owner's field name, not a copy of the record layout.
local function build_target(initial)
    local entry, entry_error = Target.new({
        object_id = OBJECT_ID,
        current_hp = initial.hp,
        pending_damage = initial.pending_damage,
        behavior_delay = initial.delay,
        movement_speed = initial.speed,
        default_movement_speed = initial.speed,
        damage_timer = initial.timer,
        saved_speed = initial.saved_speed,
        pending_pose_selector = 0xFF,
        action_counter = 0,
        status_flags = 0,
        collision_flags = initial.collision_flags,
        default_collision_flags = initial.source_collision_flags,
        current_behavior = initial.behavior,
        action_phase = initial.action,
        direction = initial.direction,
    })
    if not entry then fail("target construction failed: " .. tostring(entry_error)) end
    return entry
end

-- The case's object sits in room (0,0); Terrain:source_pixel_position is a stateless projection.
local function source_pixels(position)
    local source = Terrain.source_pixel_position(nil, position)
    if not source then fail(string.format("native position (%s,%s) has no source pixels", position.x, position.z)) end
    return source
end

-- The guest's processHitNpc snaps the damaged object onto the 8-pixel grid and only then resolves the
-- direction. The snap itself belongs to the shipping collision owner; the grid decision belongs to
-- the shipping reaction, which reports snap_to_grid.
local function apply_damage_snap(position, reaction)
    if not reaction.snap_to_grid then return position end
    local source = source_pixels(position)
    local snapped = RoomObjectCollision.snap_position_to_nearest_tile_8px(source)
    if not snapped.ok then fail("damage snap failed: " .. tostring(snapped.error)) end
    return {
        x = position.x + (snapped.position.x - source.x) * NpcMotion.VOXEL_SIZE,
        y = position.y,
        z = position.z + (snapped.position.y - source.y) * NpcMotion.VOXEL_SIZE,
    }
end

local function commit(entry, state)
    for key, value in pairs(state) do
        entry[key] = value
    end
end

local function run_entry(test_case, initial)
    local entry = build_target(initial)
    local position = { x = initial.x * NpcMotion.VOXEL_SIZE, y = 0, z = initial.y * NpcMotion.VOXEL_SIZE }
    local reaction = DamageReaction.begin(entry, test_case.collision_direction)
    if not reaction.ok then fail(test_case.case_id .. ": " .. reaction.error) end
    position = apply_damage_snap(position, reaction)
    commit(entry, reaction.state)
    return {
        due = false,
        recovery_calls = 0,
        damage_calls = 0,
        boundary_count = 0,
        play_sfx = reaction.play_sfx,
        entry = entry,
        position = position,
    }
end

-- The guest's npcRunBehavior reloads the behavior delay from the movement speed still held before
-- the recovery step, then runs the recovery. Target:tick_behavior_timer is that owner, and its
-- "ready" phase is the guest's due boundary.
local function run_tick(test_case, initial)
    local entry = build_target(initial)
    local position = { x = initial.x * NpcMotion.VOXEL_SIZE, y = 0, z = initial.y * NpcMotion.VOXEL_SIZE }
    local timer = entry:tick_behavior_timer()
    local due = timer.phase == "ready"
    local recovery_calls, damage_calls, play_sfx = 0, 0, -1
    if due then
        local recovered = DamageReaction.tick(entry)
        if not recovered.ok then fail(test_case.case_id .. ": " .. recovered.error) end
        commit(entry, recovered.state)
        play_sfx = recovered.play_sfx
        -- The guest counts its CALL NZ,npcDamageKnockback: a zero damage timer never enters it.
        if initial.timer ~= 0 then recovery_calls = 1 end
        if recovered.apply_pending_damage then
            local applied = entry:apply_pending_damage()
            if not applied.applied then
                fail(string.format("%s: reaction armed %d pending damage but the target applied none",
                    test_case.case_id, entry.pending_damage))
            end
            damage_calls = 1
        end
    end
    return {
        due = due,
        recovery_calls = recovery_calls,
        damage_calls = damage_calls,
        boundary_count = due and 1 or 0,
        play_sfx = play_sfx,
        entry = entry,
        position = position,
    }
end

local function run_case(test_case)
    local initial = test_case.initial
    local outcome = test_case.kind == "entry" and run_entry(test_case, initial) or run_tick(test_case, initial)
    local entry, position = outcome.entry, outcome.position
    return {
        { "record", "case" }, { "case_id", tostring(test_case.case_id) },
        { "kind", tostring(test_case.kind) },
        { "collision_direction", test_case.collision_direction },
        { "initial", initial },
        { "sample", {
            behavior = entry.current_behavior,
            action = entry.action_phase,
            speed = entry.movement_speed,
            saved_speed = entry.saved_speed,
            delay = entry.behavior_delay,
            timer = entry.damage_timer,
            pending_damage = entry.pending_damage,
            hp = entry.current_hp,
            direction = entry.direction,
            collision_flags = entry.collision_flags,
            source_collision_flags = entry.default_collision_flags,
            x = source_pixels(position).x,
            y = source_pixels(position).y,
        } },
        { "due", outcome.due },
        { "recovery_calls", outcome.recovery_calls },
        { "damage_calls", outcome.damage_calls },
        { "boundary_count", outcome.boundary_count },
        { "sfx_calls", outcome.play_sfx >= 0 and 1 or 0 },
        { "last_sfx", outcome.play_sfx },
    }
end

-- --------------------------------------------------------------------- main

local function main()
    local options = parse_arguments(arg)
    local metadata, cases = load_guest_trace(options.guest)
    local lines = { json_object({
        { "record", "metadata" }, { "schema", SCHEMA },
        { "rom_sha1", metadata.rom_sha1 }, { "declared_cases", metadata.declared_cases },
        { "entry_address", metadata.entry_address }, { "tick_address", metadata.tick_address },
        { "tick_sample_address", metadata.tick_sample_address },
        { "npc_object_slot", metadata.npc_object_slot }, { "producer", PRODUCER },
    }) }
    for _, test_case in ipairs(cases) do
        lines[#lines + 1] = json_object(run_case(test_case))
    end
    local output = assert(io.open(options.out, "wb"))
    output:write(table.concat(lines, "\n"), "\n")
    output:close()
    local entries, ticks = 0, 0
    for _, test_case in ipairs(cases) do
        if test_case.kind == "entry" then entries = entries + 1 else ticks = ticks + 1 end
    end
    print(string.format(
        "native NPC damage recovery oracle: %d/%d cases (%d processHitNpc entries, %d npcRunBehavior ticks)",
        #cases, CASE_COUNT, entries, ticks))
end

main()
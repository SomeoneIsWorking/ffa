-- Diagnostic native leg of the FFA player attack-object differential oracle.
--
-- It composes the shipping LÖVE owners -- love/assets/attack.lua decodes the bank01 attack frame
-- header and its record streams, love/game/attack_runtime.lua owns the seven-slot table, the
-- dispatcher pass and the 480-tick special attack timer, and love/game/attack.lua owns
-- wMainGameState -- and only observes them. It never re-implements the speed tick, the record
-- advance, the state-3 wrap, the steering table, the placement seam, the retirement or the
-- attack-state transition.
--
-- The guest fixture is one in-RAM object table: every object's byte 0 is $ff, the frame header's
-- object id names the live slot, and that slot's record starts at selector 8, the header's
-- collision class, Y 0 and X 248, with the player record at object 4. The guest's environment
-- supplies only the collision verdict, so this leg supplies the two environment seams the product
-- asks for: a source projector that returns the fixture's player source pixel, and a collision
-- query that returns the case's verdict. Neither is a rule the guest owns either.
--
-- The guest's per-case fixture primes the launched slot's speed timer to $01 -- bank01
-- playerUseWeaponOrItem $5ba8 writes $01 into wAttackFrameSpeedTimers before $5b3c calls
-- attackObjectFunctionNormal, and the guest producer's own prepare() writes the same byte -- which
-- is what makes the entry call apply the first record. AttackRuntime:begin primes that timer to
-- the frame header's speed instead and applies no record, so the leg writes the $01 back and says
-- so: the fixture is the guest's, and every state change after it is the product's.
--
-- The lifecycle rows drive one whole launch frame -- Attack:route_input, then AttackRuntime:begin,
-- then one AttackRuntime:tick dispatcher pass -- with nothing primed, because that frame is what
-- the product does. gameStateAttack and gameStateNormal.a_or_b_button both branch on the survivor
-- count the dispatcher returns, which the product publishes as AttackRuntime:is_active.
--
-- Usage: luajit love/oracle/player_attack.lua --guest <guest.jsonl> --out <native.jsonl>

package.path = "./?.lua;./?/init.lua;" .. package.path

local Attack = require("love.game.attack")
local AttackAssets = require("love.assets.attack")
local AttackRuntime = require("love.game.attack_runtime")
local RomSource = require("love.assets.rom_source")

local SCHEMA = "ffa.player-attack/v1"
local GUEST_PRODUCER = "sameboy-byte-identical-guest"
local PRODUCER = "love-native-player-attack"
local ROM_PATH = "third_party/FFA-Disassembly/rom.gb"

-- The two function states the guest's per-tick loop drives. A tick that finds anything else live
-- is the guest producer's own "unsupported live function" refusal, not a state to guess at.
local WRAPPING_STATE = 3
local STEERING_STATE = 8
local LIVE_STATES = { [WRAPPING_STATE] = true, [STEERING_STATE] = true }
-- The standing full-Will sword stream whose eight-record wrap never retits on its own, so the
-- special attack budget is the only thing that can end it.
local SPECIAL_TIMER_STREAM = 12
-- bank00 initSpecialAttackTimer $2ec9 gives the budget only for a special attack, which is exactly
-- the context AttackRuntime:begin arms the 480-tick timer from.
local SPECIAL_ATTACK_CONTEXT = { special = true }

local SAMPLE_FIELDS = { "active", "function_state", "speed_timer", "direction", "x", "y",
    "collision_flags", "sprite_direction", "sprite_calls", "tile_collision_calls", "gridless_calls",
    "program_step" }
local LIFECYCLE_FIXTURE = { "case_id", "phase", "direction", "collision_succeeds", "animation_type",
    "stream_index", "frame_pointer", "stream_pointer", "object_slot", "initial_main_state",
    "initial_functions", "initial_speed_timers", "initial_program_step", "held_buttons",
    "pressed_buttons" }

local ESCAPES = { ['"'] = '\\"', ['\\'] = '\\\\', ['\b'] = '\\b', ['\f'] = '\\f',
    ['\n'] = '\\n', ['\r'] = '\\r', ['\t'] = '\\t' }

local function fail(message)
    io.stderr:write("player-attack oracle FAILED: " .. tostring(message) .. "\n")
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
    if type(values) ~= "table" then fail("refusing to write a " .. type(values) .. " JSON array") end
    local parts = {}
    for index, value in ipairs(values) do parts[index] = json_number(value) end
    return "[" .. table.concat(parts, ",") .. "]"
end

local function json_object(fields)
    local parts = {}
    for _, entry in ipairs(fields) do
        local value = entry[2]
        local rendered
        if entry[3] == "sample" then
            rendered = json_object((function()
                local nested = {}
                for index, field in ipairs(SAMPLE_FIELDS) do nested[index] = { field, value[field] } end
                return nested
            end)())
        elseif entry[3] == "array" then
            rendered = json_array(value)
        elseif type(value) == "number" then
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
    local metadata, cases, ticks, order = nil, {}, {}, {}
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
                cases[record.case_id], order[#order + 1] = record, record.case_id
                ticks[record.case_id] = {}
            elseif record.record == "tick" then
                if type(record.case_id) ~= "string" or ticks[record.case_id] == nil then
                    fail(string.format("%s:%d: tick record for an unopened case", path, number))
                end
                local list = ticks[record.case_id]
                if list[#list] ~= nil and list[#list].tick ~= record.tick - 1 then
                    fail(string.format("%s:%d: case %s ticks are not consecutive", path, number,
                        record.case_id))
                end
                list[#list + 1] = record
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
    if type(metadata.ordinary_lifecycle_cases) ~= "table"
        or type(metadata.special_timer_samples) ~= "table" then
        fail(path .. ": guest metadata carries no lifecycle rows or special timer samples")
    end
    return { metadata = metadata, cases = cases, ticks = ticks, order = order }
end

-- ------------------------------------------------------------- the fixture rig

local function decode_frame(rom, frames, animation_type, where)
    local cached = frames[animation_type]
    if cached then return cached end
    local frame, frame_error = AttackAssets.decode_animation_frame(rom, animation_type)
    if not frame then fail(where .. ": " .. tostring(frame_error)) end
    frames[animation_type] = frame
    return frame
end

-- AttackRuntime:begin, with the two environment seams configured. The caller decides afterwards
-- whether the guest's fixture primes the slot's speed timer; nothing here is a game rule.
--
-- `verdict` is the guest's collision environment: one mutable boolean the leg flips between the
-- entry call and the ticks, exactly as the guest producer flips collision_succeeds_.
local function launch_slot(rom, frames, where, animation_type, stream_index, window_y, player,
    verdict, spell_attack)
    local frame = decode_frame(rom, frames, animation_type, where)
    if not is_byte(stream_index) or stream_index < 0
        or stream_index >= AttackAssets.DIRECTIONAL_STREAM_COUNT then
        fail(string.format("%s: stream index %s is outside the frame's %d streams", where,
            tostring(stream_index), AttackAssets.DIRECTIONAL_STREAM_COUNT))
    end
    if not is_byte(window_y) or not is_byte(player.x) or not is_byte(player.y) then
        fail(where .. ": window_y and the player source position must be unsigned bytes")
    end
    local program = frame.programs[stream_index + 1]
    if program == nil then
        fail(string.format("%s: attack frame $%02x has no stream %d", where, animation_type,
            stream_index))
    end
    local runtime = AttackRuntime.new()
    runtime:configure(nil, nil, function() return player end,
        function() return { ok = true, allowed = verdict.allowed } end)
    -- A refused launch is a real guest outcome, not a leg failure: the launch frame retires on the
    -- spot when the tile seam refuses, so the product keeps the slot with its function byte at $00
    -- and the case still has something to compare.
    runtime:begin(frame, program, 0, player, {}, spell_attack)
    local slot = runtime.slots[frame.object_id + 1]
    if slot == nil then
        fail(string.format("%s: attack frame $%02x did not occupy its header slot %d", where,
            animation_type, frame.object_id))
    end
    slot.window_y = window_y
    -- The guest's wAttackFrameFunctions and wAttackFrameSpeedTimers are two seven-byte WRAM tables
    -- indexed by slot, and a retirement writes $00 into the function byte while leaving the timer
    -- byte at the value the speed tick just reloaded. The product holds the live slots in a sparse
    -- table and drops one on retirement, so this mirror keeps each launched slot object at its own
    -- index. It is the guest's table shape, not a rule: every value is read back off the product's
    -- own slot.
    local table_mirror = {}
    table_mirror[slot.slot + 1] = slot
    return { runtime = runtime, slot = slot, frame = frame, program = program,
        table_mirror = table_mirror, verdict = verdict }
end

local function tick(rig, where, input_direction)
    rig.runtime.last_error = nil
    rig.runtime:tick({}, input_direction or 0)
    if rig.runtime.last_error then
        fail(where .. ": a product owner refused the tick: " .. tostring(rig.runtime.last_error))
    end
end



-- The guest's seven-byte tables, read off the product's own slot objects through the mirror above.
local function slot_table(rig, field)
    local values = {}
    for index = 1, AttackRuntime.SLOT_COUNT do
        local slot = rig.table_mirror[index]
        values[index] = (slot and slot[field]) or 0
    end
    return values
end

local function header_fields(rig, stream_index)
    return {
        { "object_slot", rig.frame.object_id },
        { "stream_index", stream_index },
        { "stream_pointer", rig.program.sprite_offset },
        { "frame_pointer", rig.frame.rom_offset },
        { "header_speed_ticks", rig.frame.speed_ticks },
        { "header_collision_flags", rig.frame.collision_flags },
        { "tile_mapping_pointer", rig.frame.tile_mapping_pointer },
    }
end

-- ----------------------------------------------------------- the case families

-- The guest's case families write the slot's direction byte and source pixel before the first
-- tick, and three of them also override the speed timer. The case ID carries those values because
-- the guest producer records them nowhere else, so the leg parses them and refuses an ID it does
-- not recognise rather than guessing a position.
local function split(case_id)
    local parts = {}
    for part in case_id:gmatch("[^%-]+") do parts[#parts + 1] = part end
    return parts
end

local function case_position_override(case_id)
    local parts = split(case_id)
    if parts[1] == "input" then
        if #parts ~= 6 then
            fail(case_id .. ": expected input-<n>-retained-<dir>-collision-<verdict>")
        end
        return { direction = tonumber(parts[4]), source_x = 64, source_y = 64 }
    elseif parts[1] == "edge" then
        if #parts ~= 4 then fail(case_id .. ": expected edge-<dir>-<x>-<y>") end
        return { direction = tonumber(parts[2]), source_x = tonumber(parts[3]),
            source_y = tonumber(parts[4]) }
    elseif case_id == "timer-zero-wrap" then
        return { direction = 1 }
    elseif case_id == "lower-window-edge" then
        return { direction = 8, source_x = 64, source_y = 87 }
    end
    return nil
end

local function case_timer_override(case_id)
    if case_id:match("^edge%-") or case_id == "lower-window-edge" then return 1 end
    if case_id:sub(-8) == "-timer-0" then return 0 end
    if case_id == "timer-zero-wrap" then return 0 end
    return nil
end

-- --------------------------------------------------------------------- a case

local function run_case(rom, frames, guest, case_id)
    local case = guest.cases[case_id]
    local tick_rows = guest.ticks[case_id]
    for _, field in ipairs({ "animation_type", "stream_index", "window_y", "player_x", "player_y" }) do
        if case[field] == nil then fail(case_id .. ": guest case row has no " .. field) end
    end
    local player = { x = case.player_x, y = case.player_y, z = 0 }
    local rig = launch_slot(rom, frames, case_id, case.animation_type, case.stream_index,
        case.window_y, player, { allowed = case.entry_collision_succeeds == true })
    local slot = rig.slot
    -- AttackRuntime:begin already ran the guest's normal entry (playerUseWeaponOrItem $5ba8 then
    -- $5b3c attackObjectFunctionNormal), so the entry sample is the launch frame itself.
    local entry = slot:sample()
    -- The guest swaps in the case's steady-state collision environment once the entry is done.
    rig.verdict.allowed = case.collision_succeeds == true

    -- The guest's position and timer overrides are two independent branches: any case family may
    -- override one without the other, and both apply only while the slot is still alive.
    if entry.active then
        local override = case_position_override(case_id)
        if override ~= nil then
            if not is_byte(override.direction) then fail(case_id .. ": override direction is not a byte") end
            slot.runtime.selector = override.direction
            if override.source_x ~= nil then slot.runtime.source_x = override.source_x end
            if override.source_y ~= nil then slot.runtime.source_y = override.source_y end
        end
        local timer = case_timer_override(case_id)
        if timer ~= nil then slot.speed_timer = timer end
    end
    slot:reset_call_counts()

    local fields = { { "record", "case" }, { "case_id", case_id } }
    for _, field in ipairs(header_fields(rig, case.stream_index)) do fields[#fields + 1] = field end
    fields[#fields + 1] = { "normal_entry", entry, "sample" }
    fields[#fields + 1] = { "initial", slot:sample(), "sample" }
    local lines = { json_object(fields) }

    for index, row in ipairs(tick_rows) do
        if row.tick ~= index - 1 then fail(case_id .. ": guest tick rows are not consecutive") end
        if not is_byte(row.input_direction) or row.input_direction > 0xFF then
            fail(string.format("%s tick %d: input direction is not an unsigned byte", case_id, index - 1))
        end
        slot:reset_call_counts()
        local live = slot:sample().function_state
        if live ~= 0 then
            if not LIVE_STATES[live] then
                fail(string.format("%s tick %d: live function state %d is not one the guest drives",
                    case_id, index - 1, live))
            end
            tick(rig, string.format("%s tick %d", case_id, index - 1), row.input_direction)
        end
        lines[#lines + 1] = json_object({ { "record", "tick" }, { "case_id", case_id },
            { "tick", index - 1 }, { "input_direction", row.input_direction },
            { "sample", slot:sample(), "sample" } })
    end
    return lines, #tick_rows
end

-- ------------------------------------------------------------ the special timer

-- The guest measures the special attack's budget on a bare timer record: timerStart, then three
-- timerCheckExpiredOrTickAllTimers passes, and never an attack function. The product owns it as a
-- budget that retires the slot, so this leg launches the standing full-Will sword -- an eight record
-- wrap that never retires on its own -- with a special attack attached, and samples the product's
-- own remaining count and slot lifetime after the same number of AttackRuntime:tick dispatcher
-- passes. Sample zero is the launch frame itself, before any pass, which is where the guest's
-- timerStart leaves its budget.
local function run_special_timer(rom, frames, samples)
    local where = "special attack timer"
    local player = { x = 64, y = 64, z = 0 }
    local -- A special attack is one the guest launched through initSpecialAttackTimer, so the leg attaches
    -- the spell context AttackRuntime:begin treats as a special attack; the empty table would leave
    -- the budget at zero.
    rig = launch_slot(rom, frames, where, 1, SPECIAL_TIMER_STREAM, 128, player,
        { allowed = true }, SPECIAL_ATTACK_CONTEXT)
    local lines, previous = {}, 0
    for _, sample in ipairs(samples) do
        if type(sample.ticks) ~= "number" or sample.ticks < previous then
            fail(where .. ": guest timer samples are not ascending ticks")
        end
        for _ = previous + 1, sample.ticks do tick(rig, where, 0) end
        previous = sample.ticks
        lines[#lines + 1] = json_object({ { "record", "timer" }, { "case_id", "special-timer" },
            { "ticks", sample.ticks },
            { "remaining", rig.runtime:special_timer_remaining() },
            { "expired", not rig.runtime:is_active() } })
    end
    return lines
end

-- -------------------------------------------------------------- the lifecycle

local function lifecycle_slot(rom, frames, row)
    -- The waiting and final-retirement phases begin from a slot the guest built by running
    -- attackObjectFunctionNormal once over the same fixture, with the two WRAM bytes the guest
    -- overwrote afterwards copied straight out of the row.
    local rig = launch_slot(rom, frames, row.case_id, row.animation_type, row.stream_index, 128,
        { x = 64, y = 64, z = 0 }, { allowed = true })
    local index = row.object_slot + 1
    if rig.slot.function_state ~= row.initial_functions[index] then
        fail(string.format("%s: prepared slot is in function state %d, not the guest's %d",
            row.case_id, rig.slot.function_state, row.initial_functions[index]))
    end
    if rig.slot.slot ~= row.object_slot then
        fail(string.format("%s: prepared slot is index %d, not the guest's %d", row.case_id,
            rig.slot.slot, row.object_slot))
    end
    rig.slot.speed_timer = row.initial_speed_timers[index]
    rig.slot.current_step = row.initial_program_step
    rig.slot:reset_call_counts()
    rig.verdict.allowed = row.collision_succeeds == true
    return rig
end

-- One whole frame: the button route, the launch the route asked for, and the one dispatcher pass
-- the guest's game state runs. Nothing is primed, because this frame is what the product does.
local function run_lifecycle(rom, frames, row)
    local where = row.case_id
    local attack = Attack.new()
    attack.state = row.initial_main_state
    local rig = { table_mirror = {} }
    if row.initial_functions[row.object_slot + 1] ~= 0 then
        rig = lifecycle_slot(rom, frames, row)
    end
    local live = rig.runtime ~= nil and rig.runtime:is_active() or false
    local started = attack:route_input(row.pressed_buttons, live, 0)
    if started then
        -- The launch frame's own placement calls are part of what this row compares, so the
        -- counters begin at zero inside AttackRuntime:begin and are not reset afterwards.
        rig = launch_slot(rom, frames, where, row.animation_type, row.stream_index, 128,
            { x = 64, y = 64, z = 0 }, { allowed = row.collision_succeeds == true })
    end
    local dispatcher_calls = 0
    if row.initial_main_state ~= 0 then
        if rig.runtime == nil then
            rig.runtime = AttackRuntime.new()
            rig.runtime:configure(nil, nil, function() return { x = 64, y = 64, z = 0 } end,
                function() return { ok = true, allowed = row.collision_succeeds == true } end)
        end
        tick(rig, where .. " dispatcher pass", 0)
        dispatcher_calls = 1
    end
    -- gameStateAttack and gameStateNormal.a_or_b_button both branch on the survivor count the
    -- dispatcher returned, which the product publishes as AttackRuntime:is_active.
    if row.initial_main_state ~= 0 or started then
        attack:finish_dispatch(rig.runtime:is_active())
    end
    local counts = rig.slot and rig.slot:sample() or nil
    local fields = { { "record", "lifecycle" } }
    for _, field in ipairs(LIFECYCLE_FIXTURE) do
        if row[field] == nil then fail(where .. ": guest lifecycle row has no " .. field) end
        fields[#fields + 1] = { field, row[field], type(row[field]) == "table" and "array" or nil }
    end
    fields[#fields + 1] = { "main_state", attack.state }
    fields[#fields + 1] = { "functions", slot_table(rig, "function_state"), "array" }
    fields[#fields + 1] = { "speed_timers", slot_table(rig, "speed_timer"), "array" }
    fields[#fields + 1] = { "program_step", counts and counts.program_step or 0 }
    fields[#fields + 1] = { "dispatcher_calls", dispatcher_calls }
    fields[#fields + 1] = { "tile_collision_calls", counts and counts.tile_collision_calls or 0 }
    fields[#fields + 1] = { "sprite_calls", counts and counts.sprite_calls or 0 }
    return json_object(fields)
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
    local frames, lines, cases, ticks = {}, {}, 0, 0
    lines[1] = json_object({ { "record", "metadata" }, { "schema", SCHEMA }, { "producer", PRODUCER },
        { "rom_sha1", RomSource.BASE_ROM_SHA1 }, { "declared_cases", #guest.order } })
    for _, case_id in ipairs(guest.order) do
        local produced, tick_count = run_case(rom, frames, guest, case_id)
        for _, line in ipairs(produced) do lines[#lines + 1] = line end
        cases, ticks = cases + 1, ticks + tick_count
    end
    for _, row in ipairs(guest.metadata.ordinary_lifecycle_cases) do
        lines[#lines + 1] = run_lifecycle(rom, frames, row)
    end
    for _, line in ipairs(run_special_timer(rom, frames, guest.metadata.special_timer_samples)) do
        lines[#lines + 1] = line
    end

    local output = assert(io.open(options.out, "wb"))
    output:write(table.concat(lines, "\n"), "\n")
    output:close()
    print(string.format("native player attack: %d cases, %d ticks, %d lifecycle rows, %d special timer samples",
        cases, ticks, #guest.metadata.ordinary_lifecycle_cases,
        #guest.metadata.special_timer_samples))
end

main()
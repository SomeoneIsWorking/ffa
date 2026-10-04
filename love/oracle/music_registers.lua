-- Diagnostic LÖVE leg of the FFA music register-lifecycle differential.
--
-- It composes the shipping LÖVE owners and re-implements no rule of its own:
-- love.assets.music_program decodes bank $0F's track pointers, program bytes, data tables and
-- opcode dispatch tables, and love.game.music_player is the musicInitChannels state, the
-- musicPlayStep frame and the thirty-three opcode handlers, whose 0f: provenance is documented in
-- their headers. This leg only records what the guest producer records -- the ordered register
-- writes of each frame and the lifecycle class -- and validates the guest trace's metadata so a
-- schema, producer, case-count, frame-bound or ROM-identity mismatch is refused rather than
-- compared.
--
-- The lifecycle is the guest producer's repeated-state observation, not a source rule:
-- love.game.music_player.state:cycle_key() computes the same key (the WRAM span
-- wMusicTempoTimeCounter..wSoundsMusicRestorePitchChannel1.high, the HRAM span
-- hVibratoVolumeChannelSelection..hWaveTablePointer.high, and NR51), a request is `finished` when
-- all three music channels are ended (0f:411d), `looped` when a key recurs, and `active` when the
-- frame bound the guest declares is reached first. `active` is a bound, not a completion: it says
-- the song was still playing when the comparison stopped looking.
--
-- Usage: luajit love/oracle/music_registers.lua --guest <guest.jsonl> --out <native.jsonl>

package.path = "./?.lua;./?/init.lua;" .. package.path

local MusicProgram = require("love.assets.music_program")
local MusicPlayer = require("love.game.music_player")
local MusicState = require("love.game.music_state")
local RomSource = require("love.assets.rom_source")

local SCHEMA = "ffa.music-register-lifecycle/v2"
local PRODUCER = "love-native-music-register-lifecycle"
local GUEST_PRODUCER = "sameboy-byte-identical-guest"
local ROM_PATH = "third_party/FFA-Disassembly/rom.gb"
local FLUSH_LINES = 512

local function fail(message)
    io.stderr:write("music-register oracle FAILED: " .. tostring(message) .. "\n")
    os.exit(1)
end

-- ---------------------------------------------------------------- JSON output

local ESCAPES = { ['"'] = '\\"', ['\\'] = '\\\\', ['\b'] = '\\b', ['\f'] = '\\f',
    ['\n'] = '\\n', ['\r'] = '\\r', ['\t'] = '\\t' }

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

local function json_object(entries)
    local parts = {}
    for _, entry in ipairs(entries) do
        parts[#parts + 1] = json_string(entry[1]) .. ":" .. entry[2]
    end
    return "{" .. table.concat(parts, ",") .. "}"
end

-- ---------------------------------------------------------------- JSON input

-- The guest trace is ninety megabytes of frame records this leg does not compare, so only the
-- metadata record is decoded. A minimal strict object reader is enough, and it refuses anything
-- it does not understand rather than guessing.
local function decode_object(text)
    local index = 1
    local function skip()
        index = index + #(text:match("^[ \t\r\n]*", index))
    end
    local function literal(char)
        if text:sub(index, index) ~= char then
            error(string.format("expected %q at byte %d of the record", char, index), 0)
        end
        index = index + 1
    end
    local function parse_string()
        literal('"')
        local parts = {}
        while true do
            local char = text:sub(index, index)
            if char == "" then error("unterminated JSON string", 0) end
            index = index + 1
            if char == '"' then break end
            if char ~= "\\" then
                parts[#parts + 1] = char
            else
                local escape = text:sub(index, index)
                index = index + 1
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
    local function parse_value()
        skip()
        local char = text:sub(index, index)
        if char == "{" then
            literal("{")
            skip()
            local result = {}
            if text:sub(index, index) == "}" then
                index = index + 1
                return result
            end
            while true do
                skip()
                local key = parse_string()
                skip()
                literal(":")
                result[key] = parse_value()
                skip()
                local separator = text:sub(index, index)
                index = index + 1
                if separator == "}" then break end
                if separator ~= "," then error("malformed JSON object", 0) end
            end
            return result
        elseif char == "[" then
            literal("[")
            skip()
            local result = {}
            if text:sub(index, index) == "]" then
                index = index + 1
                return result
            end
            while true do
                result[#result + 1] = parse_value()
                skip()
                local separator = text:sub(index, index)
                index = index + 1
                if separator == "]" then break end
                if separator ~= "," then error("malformed JSON array", 0) end
            end
            return result
        elseif char == '"' then
            return parse_string()
        elseif char == "" then
            error("truncated JSON value", 0)
        elseif not char:match("%a") then
            local number = text:match("^%-?%d+", index)
            if not number then error("malformed JSON number", 0) end
            index = index + #number
            return tonumber(number)
        end
        local word = text:match("^%a+", index)
        if word == "true" then
            index = index + #word
            return true
        elseif word == "false" then
            index = index + #word
            return false
        elseif word == "null" then
            index = index + #word
            return nil
        end
        error("malformed JSON literal", 0)
    end
    local value = parse_value()
    skip()
    if index <= #text then error("trailing bytes after the JSON value", 0) end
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
    if not file then fail("cannot read " .. path) end
    local bytes = file:read("*a")
    file:close()
    if type(bytes) ~= "string" or #bytes == 0 then fail("empty input file " .. path) end
    return bytes
end

local function load_guest_metadata(path)
    local text = read_file(path)
    local newline = text:find("\n", 1, true)
    local first = newline and text:sub(1, newline - 1) or text
    local ok, record = pcall(decode_object, first)
    if not ok or type(record) ~= "table" then
        fail(string.format("%s:1: malformed JSON record (%s)", path, tostring(record)))
    end
    if record.record ~= "metadata" then
        fail(string.format("%s:1: first record is %s, not the metadata record",
            path, tostring(record.record)))
    end
    if record.schema ~= SCHEMA then
        fail(string.format("%s: guest schema is %s, not %s", path, tostring(record.schema), SCHEMA))
    end
    if record.producer ~= GUEST_PRODUCER then
        fail(string.format("%s: guest producer is %s, not %s", path, tostring(record.producer),
            GUEST_PRODUCER))
    end
    if record.declared_cases ~= MusicProgram.REQUEST_COUNT then
        fail(string.format("%s: guest declares %s/%d cases", path, tostring(record.declared_cases),
            MusicProgram.REQUEST_COUNT))
    end
    local limit = record.max_frames_per_case
    if type(limit) ~= "number" or limit ~= math.floor(limit) or limit < 1 then
        fail(string.format("%s: guest frame bound is %s", path, tostring(limit)))
    end
    if type(record.rom_sha1) ~= "string" or #record.rom_sha1 ~= 40 then
        fail(path .. ": guest metadata has a malformed rom_sha1")
    end
    -- The two legs must have decoded the same image. The identity the shipping product validates
    -- a supplied ROM against is RomSource.BASE_ROM_SHA1; a guest that ran any other build is not
    -- this comparison.
    if record.rom_sha1 ~= RomSource.BASE_ROM_SHA1 then
        fail(string.format("%s: guest ROM identity is %s, not the provisioned FFA base image %s",
            path, record.rom_sha1, RomSource.BASE_ROM_SHA1))
    end
    return record
end

local function load_rom()
    local file, open_error = io.open(ROM_PATH, "rb")
    if not file then fail("cannot open " .. ROM_PATH .. ": " .. tostring(open_error)) end
    local bytes = file:read("*a")
    file:close()
    if type(bytes) ~= "string" or #bytes ~= RomSource.BASE_ROM_SIZE then
        fail(string.format("%s holds %d bytes, not the %d-byte FFA base image",
            ROM_PATH, type(bytes) == "string" and #bytes or 0, RomSource.BASE_ROM_SIZE))
    end
    return bytes
end

-- ------------------------------------------------------------- the native leg

local Writer = {}
Writer.__index = Writer

function Writer.new(path)
    local file, open_error = io.open(path, "wb")
    if not file then fail("cannot open " .. path .. ": " .. tostring(open_error)) end
    return setmetatable({ file = file, pending = {}, count = 0 }, Writer)
end

function Writer:write(line)
    self.pending[#self.pending + 1] = line
    self.count = self.count + 1
    if #self.pending >= FLUSH_LINES then self:flush() end
end

function Writer:flush()
    if #self.pending == 0 then return end
    self.file:write(table.concat(self.pending, "\n"), "\n")
    self.pending = {}
end

function Writer:close()
    self:flush()
    self.file:close()
end

local function frame_record(request_id, frame, writes)
    local parts = {}
    for position = 1, #writes do
        local packed = writes[position]
        parts[position] = json_object({
            { "register", json_string(MusicState.register_name(math.floor(packed / 0x100))) },
            { "value", json_number(packed % 0x100) },
        })
    end
    return json_object({
        { "record", '"frame"' },
        { "request_id", json_number(request_id) },
        { "frame", json_number(frame) },
        { "writes", "[" .. table.concat(parts, ",") .. "]" },
    })
end

local function lifecycle_record(request_id, state, frame_count, loop_start)
    local entries = {
        { "record", '"lifecycle"' },
        { "request_id", json_number(request_id) },
        { "state", json_string(state) },
        { "frame_count", json_number(frame_count) },
    }
    if loop_start ~= nil then
        entries[#entries + 1] = { "loop_start", json_number(loop_start) }
        entries[#entries + 1] = { "loop_period", json_number(frame_count - loop_start) }
    end
    return json_object(entries)
end

local function observe_request(writer, rom, request_id, frame_limit)
    local program, program_error = MusicProgram.decode_request(rom, request_id)
    if program == nil then
        fail(string.format("music request $%02x did not decode: %s", request_id, program_error))
    end
    local player, player_error = MusicPlayer.new(program, { rom = rom })
    if player == nil then
        fail(string.format("music request $%02x did not start: %s", request_id, player_error))
    end
    -- The guest seeds the state map with the key taken after musicSongPlay and before the first
    -- musicPlayStep, valued zero, so a repeat of that key reports loop_start 0.
    local seen = { [player.state:cycle_key()] = 0 }
    for frame = 0, frame_limit - 1 do
        player.state:clear_writes()
        local stepped, step_error = player:play_step()
        if stepped == nil then
            fail(string.format("music request $%02x frame %d: %s", request_id, frame, step_error))
        end
        writer:write(frame_record(request_id, frame, player.state.writes))
        if player:is_finished() then
            writer:write(lifecycle_record(request_id, "finished", frame + 1))
            return { state = "finished", frame_count = frame + 1 }
        end
        local key = player.state:cycle_key()
        local first = seen[key]
        if first ~= nil then
            writer:write(lifecycle_record(request_id, "looped", frame + 1, first))
            return { state = "looped", frame_count = frame + 1, loop_start = first }
        end
        seen[key] = frame + 1
    end
    writer:write(lifecycle_record(request_id, "active", frame_limit))
    return { state = "active", frame_count = frame_limit }
end

local function main()
    local options = parse_arguments(arg)
    local metadata = load_guest_metadata(options.guest)
    local rom = load_rom()
    local writer = Writer.new(options.out)
    writer:write(json_object({
        { "record", '"metadata"' },
        { "schema", json_string(SCHEMA) },
        { "producer", json_string(PRODUCER) },
        { "rom_sha1", json_string(metadata.rom_sha1) },
        { "declared_cases", json_number(MusicProgram.REQUEST_COUNT) },
        { "max_frames_per_case", json_number(metadata.max_frames_per_case) },
    }))
    local frames = 0
    local classes = {}
    classes.finished = 0
    classes.looped = 0
    classes.active = 0
    for request_id = MusicProgram.REQUEST_FIRST_ID, MusicProgram.REQUEST_COUNT do
        local outcome = observe_request(writer, rom, request_id, metadata.max_frames_per_case)
        local state = outcome.state
        classes[state] = classes[state] + 1
        frames = frames + outcome.frame_count
    end
    writer:close()
    print(string.format(
        "native music register oracle: %d/%d requests, %d frames, %d finished / %d looped / %d active",
        MusicProgram.REQUEST_COUNT, metadata.declared_cases, frames,
        classes.finished, classes.looped, classes.active))
end

main()
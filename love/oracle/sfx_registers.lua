-- Diagnostic LÖVE leg of the FFA sound-effect register-program differential.
--
-- It composes the shipping LÖVE owners and re-implements no rule of its own:
-- love.assets.apu_program is the bank-$0F program decoder and player, whose address-level
-- provenance is documented in its header. This leg only decodes each request, records the
-- register events in the guest producer's JSON shape, adds the one frame the guest producer
-- records but does not label -- the frame 0f:4982 runs soundEffectRestoreChannel1 on -- and
-- validates the guest trace's metadata so a schema, producer, case-count or ROM-identity
-- mismatch is refused rather than compared.
--
-- Usage: luajit love/oracle/sfx_registers.lua --guest <guest.jsonl> --out <native.jsonl>

package.path = "./?.lua;./?/init.lua;" .. package.path

local ApuProgram = require("love.assets.apu_program")
local RomSource = require("love.assets.rom_source")

local SCHEMA = "ffa.sfx-register-program/v1"
local PRODUCER = "love-native-sfx-register-program"
local GUEST_PRODUCER = "sameboy-byte-identical-guest"
local ROM_PATH = "third_party/FFA-Disassembly/rom.gb"
local CHANNELS = { "channel_1", "channel_4" }

local ESCAPES = { ['"'] = '\\"', ['\\'] = '\\\\', ['\b'] = '\\b', ['\f'] = '\\f',
    ['\n'] = '\\n', ['\r'] = '\\r', ['\t'] = '\\t' }
local JSON_TEXT = {}

local function fail(message)
    io.stderr:write("sfx-register oracle FAILED: " .. tostring(message) .. "\n")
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

local function json_bytes_array(bytes)
    local values = {}
    for index = 1, #bytes do values[index] = bytes[index] end
    return json_array(values)
end

local function json_line(value)
    if getmetatable(value) ~= JSON_TEXT then
        fail("refusing to write a nested JSON object as a record line")
    end
    return value.text
end

-- json_object and json_array return raw text so a nested structure is spliced into its
-- parent object rather than re-encoded as a JSON string.
local function json_object(entries)
    local parts = {}
    for _, entry in ipairs(entries) do
        parts[#parts + 1] = json_string(entry[1]) .. ":" .. json_value(entry[2])
    end
    return raw("{" .. table.concat(parts, ",") .. "}")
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
    if not file then fail("cannot read " .. path) end
    local bytes = file:read("*a")
    file:close()
    if type(bytes) ~= "string" or #bytes == 0 then fail("empty input file " .. path) end
    return bytes
end

local function load_guest_metadata(path)
    local text = read_file(path) .. "\n"
    local found, cases_before_metadata, number = nil, 0, 0
    for line in text:gmatch("([^\n]*)\n") do
        number = number + 1
        if line:find("%S") then
            local ok, record = pcall(function() return Decoder.new(line):decode() end)
            if not ok or type(record) ~= "table" then
                fail(string.format("%s:%d: malformed JSON record (%s)", path, number, tostring(record)))
            end
            if record.record == "metadata" then
                if found then
                    fail(path .. ": guest trace has more than one metadata record")
                end
                found = record
            elseif record.record == "case" then
                if found == nil then cases_before_metadata = cases_before_metadata + 1 end
            else
                fail(string.format("%s:%d: guest trace contains an unknown record", path, number))
            end
        end
    end
    if cases_before_metadata > 0 then
        fail(path .. ": guest cases appear before the metadata record")
    end
    if found == nil then
        fail(path .. ": guest trace has no metadata record; VERIFIED NOTHING")
    end
    if found.schema ~= SCHEMA then
        fail(string.format("%s: guest schema is %s, not %s", path, tostring(found.schema), SCHEMA))
    end
    if found.producer ~= GUEST_PRODUCER then
        fail(string.format("%s: guest producer is %s, not %s", path, tostring(found.producer),
            GUEST_PRODUCER))
    end
    if found.declared_cases ~= ApuProgram.REQUEST_COUNT then
        fail(string.format("%s: guest declares %s/%d cases", path, tostring(found.declared_cases),
            ApuProgram.REQUEST_COUNT))
    end
    if type(found.rom_sha1) ~= "string" or #found.rom_sha1 ~= 40 then
        fail(path .. ": guest metadata has a malformed rom_sha1")
    end
    -- The two legs must have decoded the same image. The identity the shipping product
    -- validates a supplied ROM against is RomSource.BASE_ROM_SHA1; a guest that ran any
    -- other build is not this comparison.
    if found.rom_sha1 ~= RomSource.BASE_ROM_SHA1 then
        fail(string.format("%s: guest ROM identity is %s, not the provisioned FFA base image %s",
            path, found.rom_sha1, RomSource.BASE_ROM_SHA1))
    end
    return found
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

-- ------------------------------------------------------------- observed records

local function channel_record(trace, name)
    local channel = trace[name]
    local events = {}
    for index, event in ipairs(channel.events) do
        events[index] = json_object({
            { "start_tick", event.start_tick },
            { "duration_ticks", event.duration_ticks },
            { "registers", json_bytes_array(event.registers) },
        })
    end
    return json_object({
        { "events", json_array(events) },
        { "total_ticks", channel.total_ticks },
        { "loop_event_index", channel.loop_event_index },
        { "loop_start_tick", channel.loop_start_tick },
        { "loop_period_ticks", channel.loop_period_ticks },
    })
end

-- The frame 0f:4982 runs soundEffectRestoreChannel1 on. The guest leg records that frame as the
-- tick at which channel 1's duration counter reached zero, so this publishes the LÖVE side of the
-- same fact and nothing else: the restore's register bytes come from music-owned WRAM, which this
-- leg deliberately does not stand in for. -1 means the channel-1 program loops and never reaches
-- its terminator, so there is no restore frame to compare.
local function restore_record(trace)
    local tick, tick_error = ApuProgram.restore_tick(trace)
    if tick == nil and tick_error ~= nil then
        fail(tick_error)
    end
    return json_object({
        { "tick", tick == nil and -1 or tick },
        { "performed", tick ~= nil },
    })
end

local function main()
    local options = parse_arguments(arg)
    local metadata = load_guest_metadata(options.guest)
    local rom = load_rom()
    local lines = { json_object({
        { "record", "metadata" },
        { "schema", SCHEMA },
        { "producer", PRODUCER },
        { "rom_sha1", metadata.rom_sha1 },
        { "declared_cases", ApuProgram.REQUEST_COUNT },
    }) }
    local events = 0
    local restores = 0
    for request_id = ApuProgram.REQUEST_FIRST_ID, ApuProgram.REQUEST_COUNT do
        local trace, trace_error = ApuProgram.decode_and_run(rom, request_id)
        if trace == nil then
            fail(string.format("request $%02x did not decode: %s", request_id, trace_error))
        end
        for _, name in ipairs(CHANNELS) do
            events = events + #trace[name].events
        end
        local restore_tick = ApuProgram.restore_tick(trace)
        if restore_tick ~= nil then restores = restores + 1 end
        lines[#lines + 1] = json_object({
            { "record", "case" },
            { "request_id", request_id },
            { "total_ticks", trace.total_ticks },
            { "channel_1", channel_record(trace, "channel_1") },
            { "channel_4", channel_record(trace, "channel_4") },
            { "restore", restore_record(trace) },
        })
    end
    local output = assert(io.open(options.out, "wb"))
    for index, line in ipairs(lines) do
        output:write(json_line(line), "\n")
    end
    output:close()
    print(string.format(
        "native SFX register oracle: %d/%d requests, %d channel register events, %d channel-1"
        .. " restore frames",
        ApuProgram.REQUEST_COUNT, metadata.declared_cases, events, restores))
end

main()
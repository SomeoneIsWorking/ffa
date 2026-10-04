-- Diagnostic native leg of the FFA level-up lifecycle differential oracle.
--
-- It drives the shipping LÖVE owners and only reports them. love/game/progression.lua owns the
-- level and the thresholds, love/game/player_stats.lua, love/game/player_vitals.lua and
-- love/game/player_mana.lua own the stats the growth applies, love/game/level_up_window.lua owns the
-- FFA window row transitions, the text rows and the $96 fanfare hold, and love/game/level_up.lua
-- owns the phase route, the button rules and the growth commit. One handle() call is one menu tick,
-- which is what the guest's gameStateMenu invocation is.
--
-- Nothing here re-implements a level-up rule and nothing is keyed by tick. Every event is a state
-- delta measured across one handle() call: a frame the window set up, a row it revealed, a text row
-- it printed, a close step it spent inside windowCloseAndRestoreHidden, the level the progression
-- incremented, the growth the route committed. The guest's watch points are drawWindowStart,
-- drawWindowTopOrBottom, windowDrawMiddle, windowPrintMenuText, drawMoneyOnDialog, jp_02_5959,
-- windowCloseAndRestoreHidden, increaseLevel and jp_02_531c, and those nine addresses are what the
-- event kinds below name. The counts are the window's own: Window.STATUS_DIALOGS,
-- Window.DIALOG_CONFIG, WindowTransition's visible row counter and
-- Window.FANFARE_HOLD_TICKS/OUTER_ROWS/CONTENT_ITEMS.
--
-- The input route is the leg's own and it reads the owners, never the events: the guest presses A
-- once its menu function reports the prompt ready, and its producer only presses on the tick after
-- it has seen that readiness for a whole tick, so the route here arms on the first tick a phase can
-- consume A and presses on the next one, re-arming after every press for as long as the prompt
-- stays ready. That cadence is what turns one accepted press into the guest's four edges at ticks
-- 270, 272, 274 and 276, and the presses that draw nothing are still recorded in the tick's input
-- byte. The native route leaves its prompt on the tick it accepts the press, so it presses once per
-- stage; the guest's press at tick 251 and its press at tick 270 both draw nothing, and the leg's
-- tick records carry those ticks either way.
--
-- The guest trace is the alignment target, not a source: it is read for its schema, its ROM sha1,
-- its declared tick budget and the completion it claims, and no event is ever copied out of it.
--
-- Usage: luajit love/oracle/level_up_lifecycle.lua --guest <guest.jsonl> --out <native.jsonl>

package.path = "./?.lua;./?/init.lua;" .. package.path

local Input = require("love.input")
local LevelUp = require("love.game.level_up")
local PlayerMana = require("love.game.player_mana")
local PlayerStats = require("love.game.player_stats")
local PlayerVitals = require("love.game.player_vitals")
local Progression = require("love.game.progression")
local ProgressionAssets = require("love.assets.progression")
local RomSource = require("love.assets.rom_source")
local Window = require("love.game.level_up_window")

local SCHEMA = "ffa.level-up-lifecycle/v1"
local GUEST_PRODUCER = "sameboy-byte-identical-guest"
local PRODUCER = "love-native-level-up-lifecycle"
local ROM_PATH = "third_party/FFA-Disassembly/rom.gb"
-- The guest's own bound (kTickBudget in src/app/level_up_lifecycle_oracle_main.cpp). The leg refuses
-- to run longer than the route it is compared against was allowed to run.
local TICK_BUDGET = 512
-- The A button, as the guest encodes a pressed tick in its input field and as love/input.lua names it.
local BUTTON_A = Input.A
-- The route's five A prompts: the status screen's increment, the growth message's selection, the
-- selection's preview, the confirmation's growth, and the post-growth status screen's end of the
-- route. Every prompt on it is the A button, so a route that needed a direction would be modelling
-- something the guest never did.
local INPUT_STAGES = 5
-- Dialog $1a is the growth preview totals window. Its text is drawn by none of the guest's three
-- watched print routines -- windowPrintMenuText, drawMoneyOnDialog and jp_02_5959 -- so the guest
-- records its drawWindowStart and nothing else, while the window still spends its content ticks on
-- it. Those ticks are what put the confirmation's frame on the guest's tick 259.
local TOTALS_DIALOG = 0x1A
-- Phase -> the guest's input stage. The guest advances a stage when its menu function changes dialog,
-- and the native route's phases are the same five prompts in the same order: the status screen
-- accepts the increment, the growth message accepts the selection, the selection accepts the
-- preview, the confirmation accepts the growth, and the post-growth status screen ends the route.
local STAGE_OF_PHASE = {
    [LevelUp.PRE_STATUS] = 0,
    [LevelUp.GROWTH_MESSAGE] = 1,
    [LevelUp.SELECT] = 2,
    [LevelUp.CONFIRM] = 3,
    [LevelUp.POST_STATUS] = 4,
}

local function fail(message)
    io.stderr:write("level-up lifecycle oracle FAILED: " .. tostring(message) .. "\n")
    os.exit(1)
end

-- ---------------------------------------------------------------- JSON output

local ESCAPES = { ['"'] = '\\"', ['\\'] = '\\\\', ['\b'] = '\\b', ['\f'] = '\\f',
    ['\n'] = '\\n', ['\r'] = '\\r', ['\t'] = '\\t' }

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
        fail("refusing to write a non-integer JSON number: " .. tostring(value))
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
        local value, rendered = entry[2], nil
        if entry[3] == "array" then
            rendered = json_array(value)
        elseif entry[3] == "raw" then
            rendered = value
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

-- The events are objects, so they are rendered here rather than by the integer-array writer. A tick
-- that drew nothing still carries a list, because a tick that drew nothing and a tick that is not
-- there are different things.
local function json_events(events)
    local parts = {}
    for index, event in ipairs(events) do
        parts[index] = json_object({ { "kind", event.kind }, { "dialog", event.dialog } })
    end
    return "[" .. table.concat(parts, ",") .. "]"
end

-- ----------------------------------------------------------------- JSON input

local Decoder = {}
Decoder.__index = Decoder
local LITERALS = { ["true"] = true, ["false"] = true, ["null"] = true }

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

function Decoder:parse_value()
    self:skip()
    local char = self.text:sub(self.index, self.index)
    if char == "{" then return self:parse_object() end
    if char == "[" then return self:parse_array() end
    if char == '"' then return self:parse_string() end
    if char == "" then error("truncated JSON value", 0) end
    if char:match("[%-%d]") then
        local literal = self.text:match("^%-?%d+", self.index)
        if not literal then error("malformed JSON number", 0) end
        self.index = self.index + #literal
        return tonumber(literal)
    end
    local literal = self.text:match("^%a+", self.index)
    if not literal or LITERALS[literal] == nil then error("malformed JSON literal", 0) end
    self.index = self.index + #literal
    return literal == "true"
end

function Decoder:parse_object()
    self:expect("{")
    local result, seen = {}, {}
    self:skip()
    if self.text:sub(self.index, self.index) == "}" then
        self.index = self.index + 1
        return result
    end
    while true do
        self:skip()
        local key = self:parse_string()
        if seen[key] then error("duplicate JSON key " .. json_string(key), 0) end
        seen[key] = true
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

-- The guest trace answers three questions for the leg and nothing else: is this the same ROM, is
-- this the same bounded route, and what completion does it claim. Its events are never read.
local function load_guest(path)
    local metadata, complete, ticks, pressed, number = nil, nil, 0, {}, 0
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
            elseif record.record == "tick" then
                if type(record.tick) ~= "number" then
                    fail(string.format("%s:%d: tick record without a tick number", path, number))
                end
                if record.tick ~= ticks then
                    fail(string.format("%s:%d: guest ticks are not consecutive from zero", path, number))
                end
                if type(record.input) ~= "number" then
                    fail(string.format("%s:%d: tick record without an input byte", path, number))
                end
                if math.floor(record.input / BUTTON_A) % 2 == 1 then pressed[#pressed + 1] = record.tick end
                ticks = ticks + 1
            elseif record.record == "complete" then
                if complete then fail(path .. ": guest trace carries more than one completion record") end
                complete = record
            else
                fail(string.format("%s:%d: guest trace carries an unknown record type", path, number))
            end
        end
    end
    if metadata == nil then fail(path .. ": guest trace carries no metadata record") end
    if complete == nil then fail(path .. ": guest trace carries no completion record") end
    if metadata.schema ~= SCHEMA or metadata.producer ~= GUEST_PRODUCER then
        fail(path .. ": guest metadata has the wrong schema or producer")
    end
    if metadata.rom_sha1 ~= RomSource.BASE_ROM_SHA1 then
        fail(string.format("%s: guest ran ROM %s, not the byte-identical image %s", path,
            tostring(metadata.rom_sha1), RomSource.BASE_ROM_SHA1))
    end
    if type(metadata.tick_budget) ~= "number" or metadata.tick_budget <= 0 then
        fail(path .. ": guest declares no positive tick budget")
    end
    if complete.input_stages ~= INPUT_STAGES then
        fail(string.format("%s: guest completed %s/%d input stages", path,
            tostring(complete.input_stages), INPUT_STAGES))
    end
    if type(complete.ticks) ~= "number" or complete.ticks ~= ticks then
        fail(string.format("%s: guest claims %s ticks and wrote %d", path, tostring(complete.ticks), ticks))
    end
    if type(complete.stats) ~= "table" or #complete.stats ~= #PlayerStats.NAMES then
        fail(path .. ": guest completion does not carry one value per stat")
    end
    return { metadata = metadata, complete = complete, ticks = ticks, pressed = pressed }
end

-- -------------------------------------------------------------- the route rig

-- The fixture is the guest's own: initStartingStatsAndTimers leaves level 1, experience at the first
-- threshold, four stats of 2, and HP and mana already at their maxima for those stats. The growth
-- the route commits is the guest's default selection -- wSelectedMenuIndex is 0 and the trace never
-- moves it -- which is this owner choice table's first row, so the default cursor is left alone and
-- the growth is the product's.
local function new_session(rom)
    local tables, tables_error = ProgressionAssets.decode(rom)
    if not tables then fail("progression tables: " .. tostring(tables_error)) end
    local progression, progression_error = Progression.new(1, tables.thresholds[2], 0)
    if not progression then fail("progression: " .. tostring(progression_error)) end
    local level_up, level_up_error = LevelUp.new(progression, tables)
    if not level_up then fail("level-up: " .. tostring(level_up_error)) end
    local stats = PlayerStats.new()
    if not stats then fail("level-up lifecycle needs valid starting stats") end
    local vitals, vitals_error = PlayerVitals.new(19, 19)
    if not vitals then fail("level-up lifecycle needs valid vitals: " .. tostring(vitals_error)) end
    local mana, mana_error = PlayerMana.new(6, 6)
    if not mana then fail("level-up lifecycle needs valid mana: " .. tostring(mana_error)) end
    return { level_up = level_up, progression = progression, stats = stats, vitals = vitals,
        mana = mana, refresh = function() return { ok = true } end }
end

-- The four stat values in the guest's own order: wStatStamina, wStatPower, wStatWisdom, wStatWill,
-- which is love/game/player_stats.lua's NAMES order.
local function stat_row(session)
    local row = {}
    for index, name in ipairs(PlayerStats.NAMES) do row[index] = session.stats.values[name] end
    return row
end

-- Everything one tick's observation compares against. It is read off the owners, never assumed.
local function snapshot(session)
    local window = session.level_up.window
    local view = window:view()
    local layers = view.layers
    local top = layers[#layers]
    -- The printed text row is the window's own per-layer counter, because a dialog whose last text
    -- row completes its chain hand-off has its counter reset inside the same tick: the counter on the
    -- layer it left behind is the one that still says a row was printed. The dialogs keep the
    -- window's own layer order, so a tick that prints in two layers reports them in that order.
    local printed, order = {}, {}
    for _, layer in ipairs(layers) do
        if printed[layer.dialog] == nil then order[#order + 1] = layer.dialog end
        printed[layer.dialog] = layer.visible_content_item_count
    end
    return {
        phase = window.phase,
        dialog = view.active_dialog,
        top_dialog = top and top.dialog or nil,
        transition = window.transition,
        setup_pending = window.transition ~= nil and window.transition.setup_pending or false,
        visible_rows = window.transition and window.transition.visible_row_count or 0,
        printed = printed,
        printed_order = order,
        preview_content = window.preview_visible_content_items,
        preview_refresh = window.preview_refresh,
        preview_setup_pending = window.preview_setup_pending,
        stage = session.level_up.window_stage,
        level = session.progression.level,
        -- The growth writes the four stat values in place, so the observation owns its copy.
        stats = stat_row(session),
    }
end

-- One tick of observation. Every event below is the difference between the two snapshots.
local function observe(before, after, events)
    -- drawWindowStart. A row-bearing window carries its setup flag on its own WindowTransition, so
    -- the frame is drawn on the tick that consumes it. $1a has no row transition at all, so its flag
    -- is the preview handoff's, and in the post-growth chain it is the tick the window spends in
    -- OPENING with no transition to run.
    if before.transition == after.transition and before.setup_pending and not after.setup_pending then
        events[#events + 1] = { kind = "frame_setup", dialog = after.dialog }
    elseif before.dialog == TOTALS_DIALOG and before.phase == Window.OPENING then
        if before.preview_setup_pending or (not before.preview_refresh and before.transition == nil) then
            events[#events + 1] = { kind = "frame_setup", dialog = TOTALS_DIALOG }
        end
    end
    -- drawWindowTopOrBottom and windowDrawMiddle. A fresh dialog's transition starts empty, so a row
    -- is only a row when the same transition revealed one.
    if after.transition == before.transition and after.visible_rows > before.visible_rows then
        events[#events + 1] = { kind = "frame_row", dialog = after.dialog }
    end
    -- windowPrintMenuText, drawMoneyOnDialog and jp_02_5959. Two of them print a dialog's own text
    -- rows and one prints the preview's four $12 rows, which the window counts separately; $1a's
    -- totals are drawn by none of the three, so it reports no text row. Every open layer is read,
    -- because the guest watches the print routine wherever it runs and a layer can still be printing
    -- behind the dialog in front of it.
    for _, dialog in ipairs(after.printed_order) do
        if after.printed[dialog] > (before.printed[dialog] or 0) and dialog ~= TOTALS_DIALOG then
            events[#events + 1] = { kind = "content_item", dialog = dialog }
        end
    end
    if after.preview_content > before.preview_content then
        events[#events + 1] = { kind = "content_item", dialog = before.dialog }
    end
    -- windowCloseAndRestoreHidden. call_02_4a14's `dec [HL] / ret NZ` does not return on the tick the
    -- fanfare delay reaches zero: it runs openLevelUpStatusScreen, whose first statement is the
    -- close. So a close step is a tick that began inside the close, plus the last hold tick, which
    -- is spent inside it too.
    if before.phase == Window.CLOSING
        or (before.phase == Window.HOLDING and after.phase == Window.CLOSING) then
        events[#events + 1] = { kind = "close_step", dialog = before.dialog }
    end
    -- increaseLevel and jp_02_531c, the growth commit. The guest names wDialogType at the moment each
    -- routine runs, which is the window it is drawn inside: the last status window for the
    -- increment, the confirmation for the commit. The route has already moved on to the next prompt
    -- by the time either one runs, so both read the topmost open layer instead of the active dialog.
    -- The commit is the four stat values themselves, so it is their change and nothing else.
    if after.level > before.level then
        events[#events + 1] = { kind = "level_increment", dialog = before.top_dialog }
    end
    for index = 1, #after.stats do
        if after.stats[index] ~= before.stats[index] then
            events[#events + 1] = { kind = "growth_commit", dialog = before.top_dialog }
            break
        end
    end
end

-- The A prompt. A phase consumes A only once its window has finished, so readiness is the phase plus
-- no pending window stage; anything else is the guest's own `dialog == .. && state == ..` shape.
local function ready_for_input(session)
    local level_up = session.level_up
    if not level_up:is_active() then return nil end
    if level_up.window_stage ~= nil then return nil end
    return STAGE_OF_PHASE[level_up.phase] or nil
end

-- One menu tick: the guest's edge-triggered A press, the product's own handle() call, and the state
-- delta that call produced.
local function step(session, where, pressed)
    local before = snapshot(session)
    local result = session.level_up:handle(pressed and BUTTON_A or 0, session.stats.values,
        session.vitals, session.mana, nil, session.refresh)
    if not result.ok then fail(where .. ": a product owner refused the tick: " .. tostring(result.error)) end
    local after = snapshot(session)
    local events = {}
    observe(before, after, events)
    return events, result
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
    local session = new_session(rom)
    local budget = math.min(guest.metadata.tick_budget, TICK_BUDGET)
    local lines = { json_object({ { "record", "metadata" }, { "schema", SCHEMA }, { "producer", PRODUCER },
        { "rom_sha1", RomSource.BASE_ROM_SHA1 }, { "tick_budget", budget } }) }

    -- Tick zero is the guest's own startLevelUp invocation: the route is entered before it and the
    -- window it names is not drawn until the first menu tick, so the leg records the pre-route tick
    -- and enters the route on the next one, exactly as the guest's startLevelUp writes wDialogType =
    -- $21 and its first gameStateMenu is the tick that draws it.
    lines[#lines + 1] = json_object({ { "record", "tick" }, { "tick", 0 }, { "input", 0 },
        { "events", "[]", "raw" } })

    local armed, pressed_last, stages, ticks = -1, false, 0, 1
    for tick = 1, budget - 1 do
        local stage = ready_for_input(session)
        local target_ready = stage ~= nil
        local pressed = not pressed_last and target_ready and armed == stage
        if target_ready and armed ~= stage then armed = stage end
        if pressed then armed = -1 end
        if stage ~= nil and stage + 1 > stages then stages = stage + 1 end
        local events, result = step(session, "tick " .. tick, pressed)
        lines[#lines + 1] = json_object({ { "record", "tick" }, { "tick", tick },
            { "input", pressed and BUTTON_A or 0 },
            { "events", json_events(events), "raw" } })
        pressed_last, ticks = pressed, ticks + 1
        if result.completed then
            local stats = stat_row(session)
            lines[#lines + 1] = json_object({ { "record", "complete" }, { "ticks", ticks },
                { "input_stages", stages }, { "level", session.progression.level },
                { "stats", stats, "array" } })
            print(string.format("native level-up lifecycle: %d ticks, %d input stages, level %d, stats %s "
                .. "(guest: %d ticks, %d A presses)", ticks, stages, session.progression.level,
                table.concat(stats, ","), guest.complete.ticks, #guest.pressed))
            local output = assert(io.open(options.out, "wb"))
            output:write(table.concat(lines, "\n"), "\n")
            output:close()
            return
        end
    end
    fail(string.format("the level-up route scanned %d/%d ticks without completing", ticks, budget))
end

main()
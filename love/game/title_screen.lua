-- The startup menu: the two decisions FFA's title screen offers, and the save-slot list behind them.
--
-- Source map, from third_party/FFA-Disassembly:
--   02:$7e52 titleScreenOptions is the option text wWindowTextPointers[$1f] resolves, and
--            titleScreenShowMenu (02:$7b8a) opens dialog $1f with it: "New Game", "Continue".
--   02:$7bad menuSelectionTitleSelection reads wSelectedMenuIndex; zero starts a new game and any
--            other index opens the load screen, unless wWindowFlags bits 3 and 4 are both clear --
--            the two bits checkSaveGameIntegrity (02:$747c) clears per unreadable slot header.
--   02:$71dd openLoadScreen is the two-slot list, and jp_02_720b maps wSelectedMenuIndex zero to
--            sSave1Header and anything else to sSave2Header.
--
-- This is the decision state only: navigation, the honest slot list read from the authoritative save
-- store, and the hand-off. It starts nothing and draws nothing; love/app.lua installs a session
-- through the start seam, love/render/title_art.lua draws the page with FFA's logo, and
-- love/render/native_menu.lua the bare list where the logo could not be read.
--
-- The art is FFA's own, not a stand-in. FFA's title screen is not a bespoke logo blob: titleScreenInit
-- (02:$7b6a) does `ld A,$07 / ld DE,$0101 / call loadMap` and `call drawRoom_trampoline`, so the crest
-- and the "FINAL FANTASY ADVENTURE" wordmark are room (1,1) of map $07 drawn by the ordinary tile
-- engine from tilesetGfxTitle at 0b:$4000. love/assets/title_art.lua decodes exactly that room from the
-- ROM and this screen only carries the result into the view. The art is presentation: it never decides
-- anything, and no phase, input or cancel route below reads it.
--
-- A missing ROM is not a missing screen. The decode refuses by naming the address it could not read,
-- set_art_error records that, and the screen falls back to the text heading it always had -- options,
-- store note and controls all still present. There is no substitute image.
--
-- One deliberate deviation from the source: FFA falls back to a new game when Continue is chosen
-- with no readable slot. A remake that silently replaced a load request with a new game would
-- destroy a save in progress, so an empty or unreadable slot is refused here and the title screen
-- stays up with the store's own reason.

local Input = require("love.input")
local SaveStore = require("love.game.save_store")

local TitleArt = require("love.assets.title_art")

local TitleScreen = {}
TitleScreen.__index = TitleScreen

TitleScreen.TITLE = "title"
TitleScreen.SLOTS = "slots"

-- The two entries the title offers, in bank02's order, and the port's own options (love/app/options_menu.lua). `continue` opens the slot list; it does not
-- decide anything by itself.
TitleScreen.OPTIONS = {
    { kind = "new_game", label = "New Game" },
    { kind = "continue", label = "Continue" },
    { kind = "options", label = "Options" },
}

-- SaveStore:inspect is the authority for what each slot holds, and its `state` is what this table
-- names on screen. An unknown state reads UNKNOWN rather than being drawn as a save.
local SLOT_STATE_LABELS = {
    available = "SAVED",
    empty = "EMPTY",
    invalid = "UNREADABLE",
    unavailable = "UNAVAILABLE",
}

local TITLE_HINT = "ARROWS MOVE   Z SELECT"
local SLOT_HINT = "ARROWS MOVE   Z SELECT   X BACK"

-- The panel heading and page titles this screen presents.
TitleScreen.HEADING = "FINAL FANTASY ADVENTURE"
TitleScreen.TITLE_PAGE = "NEW GAME"
TitleScreen.SLOTS_PAGE = "CONTINUE"

-- `art` is love/assets/title_art.lua's decoded bundle, or nil. Either way the screen is usable: the art
-- is decoration above the options, never a precondition for choosing one.
function TitleScreen.new(store, start, art)
    assert(store and type(store.inspect) == "function"
        and type(start) == "function", "the title screen needs the save store and a session start seam")
    if art ~= nil and type(art) ~= "table" then
        return nil, "title screen art must be the decoded bundle or nil"
    end
    return setmetatable({ store = store, start = start, art = art, art_error = nil,
        active = false, phase = TitleScreen.TITLE, cursor = 1, message = "", decision = nil,
        released = true }, TitleScreen)
end

-- Decode FFA's own title from the ROM: room (1,1) of map $07 drawn by the ordinary tile engine
-- (titleScreenInit 02:$7b6a -> loadMap $07,$0101) from tilesetGfxTitle at 0b:$4000, so there is nothing
-- to place that is not decoded. A refusal is recorded on the screen, never substituted.
function TitleScreen:attach_rom(rom)
    if type(rom) ~= "string" then return self:set_art_error("no FFA ROM to decode the title from") end
    local art, art_error = TitleArt.decode(rom)
    if art then return self:set_art(art) end
    return self:set_art_error(art_error)
end

-- A decoded bundle. The constructor also takes one, for a screen built after the ROM is loaded; App
-- builds the screen before provisioning, so it uses attach_rom.
function TitleScreen:set_art(art)
    assert(type(art) == "table", "decoded title art must be a bundle")
    self.art, self.art_error = art, nil
    return self
end

-- A refused decode, which is the missing-ROM path. The screen stays fully usable: this only changes
-- what the render layer is told, and the refusal is surfaced beside the controls rather than swallowed
-- or replaced by something that is not FFA's logo.
function TitleScreen:set_art_error(reason)
    assert(type(reason) == "string" and #reason > 0, "a refused title decode must name what failed")
    self.art, self.art_error = nil, reason
    return self
end

-- What love/render/title_art.lua is handed: the decoded bundle, or nil with the refusal. The render
-- layer reads only this and never the ROM.
function TitleScreen:art_view()
    if self.art then return self.art end
    return nil, self.art_error
end

function TitleScreen:open()
    self.active, self.phase, self.cursor, self.message = true, TitleScreen.TITLE, 1, ""
    self.decision, self.released = nil, true
end

function TitleScreen:is_active()
    return self.active
end

function TitleScreen:current_phase()
    return self.phase
end

function TitleScreen:current_decision()
    return self.decision
end

-- The gate the fixed step waits on. A decision made with a button still held would otherwise spend
-- that button in the game, so the session stays out of the fixed step until the selection input has
-- been released once. After that the latch stays open and the session owns input again.
function TitleScreen:input_released(held_buttons)
    if not self.decision then return true end
    if self.released then return true end
    self.released = (held_buttons or 0) == 0
    return self.released
end

-- One entry per store slot, read fresh every time: the list can only ever show what the store holds
-- now, so a save written or removed since the title opened is reflected without a stale copy.
function TitleScreen:slots()
    local slots = {}
    for index = 1, SaveStore.SLOT_COUNT do
        local summary = self.store:inspect(index)
        local text = SLOT_STATE_LABELS[summary.state] or "UNKNOWN"
        if summary.available and type(summary.generation) == "number" then
            text = string.format("SAVED  GEN %d", summary.generation)
        end
        slots[index] = { slot = index, available = summary.available == true, state = summary.state,
            message = summary.message or "Save slot " .. index .. " could not be read",
            label = string.format("Slot %d   %s", index, text) }
    end
    return slots
end

function TitleScreen:handle(newly_pressed)
    if not self.active then return { kind = "inactive" } end
    if Input.pressed(newly_pressed, Input.B) then return self:_cancel() end
    if Input.pressed(newly_pressed, Input.UP) then
        self:_move_cursor(-1)
        return { kind = "changed" }
    end
    if Input.pressed(newly_pressed, Input.DOWN) then
        self:_move_cursor(1)
        return { kind = "changed" }
    end
    if Input.pressed(newly_pressed, Input.A) then return self:_select() end
    return { kind = "blocked" }
end

-- The complete cancel route: the slot list is the only phase away from the title, and B returns to
-- it from there. The title itself is the root of the startup flow, so B there is refused rather than
-- left to fall through to gameplay.
function TitleScreen:_cancel()
    if self.phase ~= TitleScreen.SLOTS then return { kind = "blocked" } end
    self.phase, self.cursor, self.message = TitleScreen.TITLE, 1, ""
    return { kind = "cancel" }
end

function TitleScreen:_move_cursor(delta)
    local count = self.phase == TitleScreen.SLOTS and #self:slots() or #TitleScreen.OPTIONS
    if count == 0 then
        self.cursor = 1
        return
    end
    self.cursor = (self.cursor - 1 + delta) % count + 1
    self.message = ""
end

function TitleScreen:_select()
    if self.phase == TitleScreen.TITLE then return self:_select_title() end
    local slot = self:slots()[self.cursor]
    if not slot.available then
        -- An empty or unreadable slot is refused where it was chosen: the store's own reason is shown
        -- and the list stays up.
        self.message = slot.message
        return { kind = "blocked" }
    end
    return self:_decide({ kind = "load", slot = slot.slot })
end

function TitleScreen:_select_title()
    local kind = TitleScreen.OPTIONS[self.cursor].kind
    if kind == "new_game" then return self:_decide({ kind = "new_game" }) end
    if kind == "options" then return { kind = "options" } end
    self.phase, self.cursor, self.message = TitleScreen.SLOTS, 1, ""
    return { kind = "opened" }
end

-- The hand-off. A refused start is reported on the title screen and nothing is installed, so the
-- player stays in startup rather than entering a world that does not match what they chose.
function TitleScreen:_decide(choice)
    local started = self.start(choice)
    if not started.ok then
        self.message = started.error
        return { kind = "blocked" }
    end
    self.decision, self.message, self.active, self.released = started, "", false, false
    return { kind = "decided", choice = choice }
end

function TitleScreen:view()
    local slots = self:slots()
    local slot_list = self.phase == TitleScreen.SLOTS
    local options = {}
    for index, option in ipairs(slot_list and slots or TitleScreen.OPTIONS) do
        options[index] = { label = option.label, selected = index == self.cursor }
    end
    return { open = true, heading = TitleScreen.HEADING,
        page_title = slot_list and TitleScreen.SLOTS_PAGE or TitleScreen.TITLE_PAGE, options = options,
        message = self.message, note = self:_store_note(slots),
        hint = slot_list and SLOT_HINT or TITLE_HINT,
        -- The art and its refusal ride along for love/render/title_art.lua. Neither is required:
        -- the heading, options, note and hint above are what make the screen usable, and they are
        -- all present whether or not a ROM was available to decode.
        art = self.art, art_error = self.art_error }
end

-- The honest line under the list: what the store actually holds. It is standing state rather than a
-- refusal, so it stays visible beside the controls instead of replacing them.
function TitleScreen:_store_note(slots)
    local available = 0
    for _, slot in ipairs(slots) do
        if slot.available then available = available + 1 end
    end
    return string.format("%d of %d save slots hold a game", available, #slots)
end

return TitleScreen
-- FFA's naming screen, script opcode $C6 (scriptOpCodeStartNameEntry 00:39C7): the hero's name, then the
-- girl's. One of the 81 letters at 02:7E01 is under the cursor; A adds it (windowNamingEntryAddLetter
-- 02:52C6, four at most), B rubs the last one out (windowNamingEntryRubLetter 02:4BA1), and Start keeps a
-- name of at least one letter (02:6943). The cursor stops at the grid's edges (processWindowInput 02:6893).
-- Ours besides: the names of the American manual stand there already, the first letter written over one replaces it, and the cursor starts
-- on an OK above the grid that keeps the name. A finger may tap the letters and the OK.
local Input = require("love.input")
local MessageDecoder = require("love.game.message_decoder")

local NameEntry = {}
NameEntry.__index = NameEntry

NameEntry.LETTERS_OFFSET, NameEntry.COLUMNS, NameEntry.ROWS = 2 * 0x4000 + 0x7E01 - 0x4000, 9, 9
NameEntry.LABELS_OFFSET = 2 * 0x4000 + 0x7DF9 - 0x4000
NameEntry.MAX_LENGTH, NameEntry.BUTTON_SFX = 4, 0x12
NameEntry.HERO, NameEntry.HEROINE = 1, 2
NameEntry.GIVEN = { "Sumo", "Fuji" }
NameEntry.OK_ROW = -1

local function text_at(rom, offset, length)
    local text, letters = "", {}
    for index = 1, length do
        local value = rom:byte(offset + index)
        if value == 0 then break end
        local decoded = MessageDecoder.decode(string.char(value))
        if not decoded.ok then return nil, decoded.error end
        letters[index], text = decoded.text, text .. decoded.text
    end
    return text, letters
end

-- `sound(request)` is the audio boundary; `done(hero, heroine)` takes the two names.
function NameEntry.new(rom, held_buttons, sound, done)
    local grid_text, letters = text_at(rom, NameEntry.LETTERS_OFFSET, NameEntry.COLUMNS * NameEntry.ROWS)
    if not grid_text then return nil, letters end
    local hero, hero_error = text_at(rom, NameEntry.LABELS_OFFSET, 4)
    local heroine, heroine_error = text_at(rom, NameEntry.LABELS_OFFSET + 4, 4)
    if not hero or not heroine then return nil, hero_error or heroine_error end
    local self = setmetatable({ letters = letters, labels = { hero, heroine }, names = {}, held = held_buttons or 0, sound = sound,
        done = done }, NameEntry)
    self:_ask(NameEntry.HERO)
    return self
end

function NameEntry:_ask(phase)
    self.phase, self.column, self.row, self.entered, self.given = phase, 0, NameEntry.OK_ROW, {}, true
    for letter in (NameEntry.GIVEN[phase] or ""):gmatch(".") do self.entered[#self.entered + 1] = letter end
end

function NameEntry:_move(pressed)
    if self.row == NameEntry.OK_ROW and Input.pressed(pressed, Input.RIGHT) then
        return true
    elseif Input.pressed(pressed, Input.RIGHT) then
        self.column = math.min(self.column + 1, NameEntry.COLUMNS - 1)
    elseif self.row == NameEntry.OK_ROW and Input.pressed(pressed, Input.LEFT) then
        return true
    elseif Input.pressed(pressed, Input.LEFT) then
        self.column = math.max(self.column - 1, 0)
    elseif Input.pressed(pressed, Input.UP) then
        self.row = math.max(self.row - 1, NameEntry.OK_ROW)
    elseif Input.pressed(pressed, Input.DOWN) then
        self.row = math.min(self.row + 1, NameEntry.ROWS - 1)
    else
        return false
    end
    return true
end

function NameEntry:_confirm()
    if #self.entered == 0 then return false end
    self.names[self.phase] = table.concat(self.entered)
    self:_ask(self.phase + 1)
    if self.phase <= NameEntry.HEROINE then return false end
    self.done(self.names[NameEntry.HERO], self.names[NameEntry.HEROINE])
    return true
end

-- The letter under the cursor, or the OK; a full name leads to the OK.
function NameEntry:_pick()
    if self.row == NameEntry.OK_ROW then return self:_confirm() end
    if self.given then self.entered, self.given = {}, false end
    if #self.entered < NameEntry.MAX_LENGTH then
        self.entered[#self.entered + 1] = self.letters[self.row * NameEntry.COLUMNS + self.column + 1]
    end
    if #self.entered == NameEntry.MAX_LENGTH then self.row = NameEntry.OK_ROW end
    return false
end

-- A finger on a letter or, with OK_ROW, on the OK: the next frame takes it.
function NameEntry:tap(column, row)
    self.tapped = { column = column, row = row }
end

-- One frame of held buttons; `complete` once both names are kept.
function NameEntry:tick(held_buttons)
    local pressed = Input.edges(held_buttons, self.held)
    self.held = held_buttons
    if self.tapped then
        self.column, self.row, self.tapped = self.tapped.column, self.tapped.row, nil
        self.sound(NameEntry.BUTTON_SFX)
        return { ok = true, complete = self:_pick() }
    end
    if self:_move(pressed) then return { ok = true, complete = false } end
    if Input.pressed(pressed, Input.A) then
        self.sound(NameEntry.BUTTON_SFX)
        return { ok = true, complete = self:_pick() }
    elseif Input.pressed(pressed, Input.MENU) then
        self.sound(NameEntry.BUTTON_SFX)
        return { ok = true, complete = self:_confirm() }
    elseif Input.pressed(pressed, Input.B) then
        self.sound(NameEntry.BUTTON_SFX)
        self.entered[#self.entered], self.given = nil, false
    end
    return { ok = true, complete = false }
end

function NameEntry:view()
    return { label = self.labels[self.phase] or "", name = table.concat(self.entered), letters = self.letters,
        column = self.column, row = self.row, columns = NameEntry.COLUMNS, rows = NameEntry.ROWS,
        hint = self.row == NameEntry.OK_ROW and "Z OK   X ERASE" or "Z PICK   X ERASE" }
end

return NameEntry

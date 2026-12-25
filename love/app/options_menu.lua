-- The options menu: one row per presentation setting, changed on the spot, so the game behind it shows the choice at once.
-- Escape opens and closes it anywhere; the title screen and the game menu's system page offer it too. While it is open the
-- game stands still. love/app/settings.lua keeps the values, love/render/native_menu.lua draws the panel.
local Input = require("love.input")

local OptionsMenu = {}
OptionsMenu.__index = OptionsMenu

OptionsMenu.ROWS = {
    { key = "difficulty", label = "Difficulty", names = { normal = "Normal", expert = "Expert" } },
    { key = "colour_mode", label = "Colours", names = { gb = "Game Boy", colour = "Full colour" } },
    { key = "hud", label = "Status bar", names = { ffa = "FFA's own", minimal = "Minimal" } },
    { key = "ffa_vines", label = "Vines", names = { [false] = "Twining", [true] = "FFA's own" } },
    { key = "drawn_fire", label = "Fire", names = { [false] = "Burning", [true] = "Drawn" } },
    { key = "drawn_spells", label = "Spells", names = { [false] = "Light", [true] = "FFA's own" } },
    { key = "mana_tree", label = "Mana Tree", names = { ffa = "FFA's own", ancient = "Ancient", hanging = "Hanging" } },
    { key = "tilt_shift", label = "Miniature blur" },
    { key = "contact_shadows", label = "Shadows" },
    { key = "camera_lean", label = "Camera leans" },
}
local SWITCH = { [true] = "On", [false] = "Off" }
local HINT = "ARROWS CHANGE   X BACK"

function OptionsMenu.new()
    return setmetatable({ open = false, cursor = 1 }, OptionsMenu)
end

function OptionsMenu:is_open()
    return self.open
end

function OptionsMenu:toggle()
    self.open, self.cursor = not self.open, 1
end

function OptionsMenu:handle(newly_pressed, settings)
    if Input.pressed(newly_pressed, Input.B) or Input.pressed(newly_pressed, Input.MENU) then
        self.open = false
    elseif Input.pressed(newly_pressed, Input.UP) then
        self.cursor = (self.cursor - 2) % #OptionsMenu.ROWS + 1
    elseif Input.pressed(newly_pressed, Input.DOWN) then
        self.cursor = self.cursor % #OptionsMenu.ROWS + 1
    elseif Input.pressed(newly_pressed, Input.A) or Input.pressed(newly_pressed, Input.LEFT)
        or Input.pressed(newly_pressed, Input.RIGHT) then
        settings:toggle(OptionsMenu.ROWS[self.cursor].key, Input.pressed(newly_pressed, Input.LEFT))
    end
end

function OptionsMenu:view(settings)
    local options = {}
    for index, row in ipairs(OptionsMenu.ROWS) do
        options[index] = { label = row.label, value = (row.names or SWITCH)[settings:get(row.key)], selected = index == self.cursor }
    end
    return { open = self.open, heading = "OPTIONS", options = options, hint = HINT, at_side = true }
end

return OptionsMenu

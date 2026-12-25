-- The status bar for those who would rather see the world: small lines in the corner, each there only while it has something to say
-- and gone again soon after. HP stays while it is low, the will line until it is full.
local WillBar = require("love.render.will_bar")

local MinimalHud = {}
MinimalHud.__index = MinimalHud

MinimalHud.STAYS, MinimalHud.MOVES = 3.5, 0.2 -- seconds a line stays after a change, and takes to come or go
MinimalHud.LOW = 1 / 3
-- `most` names the full value a line is a part of; a line without one is its number alone.
local LINES = {
    { key = "hp", most = "max_hp", sign = "H" },
    { key = "mana", most = "max_mana", sign = "M" },
    { key = "will_charge", most = "max_will", thin = true },
    { key = "money", sign = "G" },
}
-- In pixels of FFA's: a line's height with the gap under it, a thin one's, and where bar and number begin.
local HEIGHT, THIN, BAR, WIDE, NUMBER, EDGE = 10, 6, 11, 40, 54, 4
local FILLS = { hp = { 0.89, 0.27, 0.25 }, mana = { 0.32, 0.55, 0.95 }, will_charge = { 0.98, 0.8, 0.3 } }

function MinimalHud.new() return setmetatable({ last = {}, stays = {}, shown = {}, inks = {} }, MinimalHud) end

local function insists(line, view)
    if line.key == "hp" then return view.hp <= view.max_hp * MinimalHud.LOW end
    return line.key == "will_charge" and view.will_charge < view.max_will
end

-- Notes what changed since the last frame; `all` is while a menu is open, which shows every number.
function MinimalHud:step(view, seconds, all)
    for _, line in ipairs(LINES) do
        local key = line.key
        if view[key] ~= self.last[key] then self.last[key], self.stays[key] = view[key], MinimalHud.STAYS end
        -- The will line has said all once it is full.
        if key == "will_charge" then self.stays[key] = 0 end
        local wanted = all or insists(line, view) or self.stays[key] > 0
        self.stays[key] = math.max(0, self.stays[key] - seconds)
        local shown, by = self.shown[key] or wanted and 1 or 0, seconds / MinimalHud.MOVES
        self.shown[key] = wanted and math.min(1, shown + by) or not wanted and math.max(0, shown - by) or shown
    end
end

-- Two colour tables for a ramp, light letters and their dark rim; one table stays one picture of the font.
function MinimalHud:_inks(ramp)
    if not self.inks[ramp] then
        local light, dark = ramp[1], ramp[4]
        self.inks[ramp] = { light = { light, light, light, light }, dark = { dark, dark, dark, dark } }
    end
    return self.inks[ramp]
end

local function write(font, inks, text, x, y, scale)
    font:set_colors(inks.dark)
    for _, way in ipairs({ { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 }, { 1, 1 } }) do assert(font:draw_text(text, x + way[1] * scale, y + way[2] * scale, scale)) end
    font:set_colors(inks.light)
    assert(font:draw_text(text, x, y, scale))
end

local function box(color, x, y, width, height)
    love.graphics.setColor(color[1], color[2], color[3], 1)
    love.graphics.rectangle("fill", x, y, width, height)
end

-- From (left, top) down; `coloured` fills the bars with colours of their own rather than the ramp's.
function MinimalHud:draw(view, left, top, height, font, ramp, coloured)
    local scale, before = math.max(1, math.floor(height / 300 + 0.5)), font.atlas.colors
    local inks, y = self:_inks(ramp), top + EDGE * scale
    for _, line in ipairs(LINES) do
        local shown, value = self.shown[line.key] or 0, view[line.key]
        if shown > 0 then
            local x = left + (EDGE - (1 - shown) * (NUMBER + 5 * 8 + EDGE)) * scale
            if line.sign then write(font, inks, line.sign, x, y, scale) end
            if line.most then
                local part, bar, tall = value / math.max(1, view[line.most]), x + BAR * scale, line.thin and 2 or 4
                local over = y + (line.thin and 1 or 2) * scale
                box(ramp[4], bar - scale, over - scale, (WIDE + 2) * scale, (tall + 2) * scale)
                box(ramp[3], bar, over, WIDE * scale, tall * scale)
                box(coloured and FILLS[line.key] or ramp[1], bar, over, math.ceil(WIDE * math.min(1, part)) * scale, tall * scale)
            end
            if not line.thin then write(font, inks, tostring(value), x + (line.most and NUMBER or BAR + 1) * scale, y, scale) end
            y = y + (line.thin and THIN or HEIGHT) * scale * shown
        end
    end
    font:set_colors(before)
    love.graphics.setColor(1, 1, 1, 1)
end

-- What it shows of the game.
function MinimalHud.view(app)
    return { hp = app.player_vitals.current_hp, max_hp = app.player_vitals.max_hp, mana = app.player_mana.current_mana, max_mana = app.player_mana.max_mana,
        will_charge = app.will_charge.charge, max_will = WillBar.MAX_CHARGE, money = app.progression.money }
end

return MinimalHud

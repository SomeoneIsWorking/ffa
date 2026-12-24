local HudTiles = require("love.assets.hud_tiles")
local Atlas = require("love.render.ffa_ui_atlas")
local Window = require("love.render.ffa_window")
local WillBar = require("love.render.will_bar")

local StatusHud = {}
StatusHud.__index = StatusHud
StatusHud.HP_END_COLUMN, StatusHud.MANA_END_COLUMN, StatusHud.MONEY_END_COLUMN = 6, 12, 19

local function valid_value(value, limit)
    return type(value) == "number" and value == math.floor(value) and value >= 0 and value <= limit
end

local function write_number(row, value, end_column)
    local digits = tostring(value)
    for index = #digits, 1, -1 do
        row[end_column - (#digits - index) + 1] = 0x30 + digits:byte(index) - 48
    end
end

function StatusHud.top_row(source_row, hp, mana, money)
    if type(source_row) ~= "table" or #source_row ~= HudTiles.SCREEN_ROW_TILES then
        return nil, "status HUD requires the source 20-tile top row"
    end
    if not valid_value(hp, 0xFFFF) or not valid_value(mana, 0xFFFF)
        or not valid_value(money, 0xFFFF) then
        return nil, "status HUD values must be unsigned 16-bit integers"
    end
    local row = {}
    for index, tile_id in ipairs(source_row) do row[index] = tile_id end
    write_number(row, hp, StatusHud.HP_END_COLUMN)
    write_number(row, mana, StatusHud.MANA_END_COLUMN)
    write_number(row, money, StatusHud.MONEY_END_COLUMN)
    return row
end

function StatusHud.new(assets, font)
    local valid, err = HudTiles.validate(assets)
    if not valid then return nil, err end
    if not font or type(font.draw_tile) ~= "function" then
        return nil, "status HUD requires the source font renderer"
    end
    return setmetatable({ font = font, status = Atlas.new(assets.status, 0xF0),
        top_source = assets.top_row, will_source = assets.will_empty_row }, StatusHud)
end

-- FFA's letters begin on the Game Boy's first row of pixels; on a wide screen that looks cut off, so the bar has a margin.
local ABOVE, SIDE = 3, 4

function StatusHud:draw(view, width, height)
    if type(view) ~= "table" then return false, "status HUD view is missing" end
    local top, top_error = StatusHud.top_row(self.top_source, view.hp, view.mana, view.money)
    if not top then return false, top_error end
    local will, will_error = WillBar.tiles(self.will_source, view.will_charge)
    if not will then return false, will_error end
    local metrics = Window.metrics(width, height)
    self.status:set_colors(self.font.atlas.colors)
    local panel = self.font:panel_color()
    love.graphics.setColor(panel[1], panel[2], panel[3], 1)
    love.graphics.rectangle("fill", metrics.left - SIDE * metrics.scale, metrics.top,
        (HudTiles.SCREEN_ROW_TILES * 8 + 2 * SIDE) * metrics.scale, (2 * 8 + ABOVE) * metrics.scale)
    local rows = metrics.top + ABOVE * metrics.scale
    for column, tile_id in ipairs(top) do
        local drawn, err = self.font:draw_tile(tile_id,
            metrics.left + (column - 1) * 8 * metrics.scale, rows, metrics.scale)
        if not drawn then return false, err end
    end
    for column, tile_id in ipairs(will) do
        if tile_id ~= 0x7F then
            local drawn, err = self.status:draw(tile_id,
                metrics.left + (column - 1) * 8 * metrics.scale,
                rows + 8 * metrics.scale, metrics.scale)
            if not drawn then return false, err end
        end
    end
    return true
end

function StatusHud:release()
    self.status:release()
end

return StatusHud

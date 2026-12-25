-- The hand on the glass of a phone or tablet: joins the touches LÖVE reports and the buttons on the screen (love/app/touch_controls.lua) to
-- the app, whose keys they press as a hand at the keyboard does.
local NameEntryRender = require("love.render.name_entry")
local TouchControls = require("love.app.touch_controls")

local Glass = {}
Glass.__index = Glass

function Glass.new(app)
    local sink = { press = function(key) app:keypressed(key) end, release = function(key) app.input:keyreleased(key) end }
    return setmetatable({ app = app, sink = sink, controls = TouchControls.new(love ~= nil and love._os == "Android") }, Glass)
end

-- Whether a window or a talk has the buttons, rather than the hero.
function Glass:in_menus()
    local app = self.app
    return not app.simulation or app.options_menu:is_open() or app.player_menu:is_open() or app.level_up:is_active() or app.name_entry ~= nil
        or app.message_controller:is_active() or app.shop_window:view().open == true
end

-- The buttons' places, and the width of the screen they lie on.
function Glass:layout()
    local width, height = love.graphics.getDimensions()
    local x, y, wide, high = love.window.getSafeArea()
    return TouchControls.layout(width, height, { x = x, y = y, width = wide, height = high }, love.window.getNativeDPIScale(), self:in_menus()), width
end

function Glass:pressed(id, x, y)
    if not self.app.rom_ready then return self.app.rom_setup:open_picker() end
    local entry = self.controls.shown and self.app.name_entry
    if entry then
        local width, height = love.graphics.getDimensions()
        local column, row = NameEntryRender.at(entry:view(), width, height, x, y)
        if column then return entry:tap(column, row) end
    end
    local layout, width = self:layout()
    self.controls:pressed(id, x, y, layout, width, self.sink)
end

function Glass:moved(id, x, y)
    if self.app.rom_ready then self.controls:moved(id, x, y, self:layout(), self.sink) end
end

function Glass:released(id) self.controls:released(id, self.sink) end

-- Another hand plays.
function Glass:rest() self.controls:rest(self.sink) end

return Glass

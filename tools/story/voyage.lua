-- The scripted player and its companion: the menu's Ask, the ride on the Chocobot, and its swim from shore to shore.
local NativeMenu = require("love.game.native_menu")
local PlayerForm = require("love.game.player_form")

local Voyage = {}

local function press(player, button)
    player:tick(button)
    player:tick()
end

-- Asks the companion by the menu's own row.
function Voyage:ask()
    if self:busy() then self:settle() end
    local menu = self.app.player_menu
    for _ = 1, 600 do if menu:is_open() then break end press(self, "m") end
    if not menu:is_open() then self:fail("the menu does not open") end
    while menu.page ~= NativeMenu.SYSTEM do press(self, "left") end
    for _ = 1, #menu:entries() do
        if menu:entries()[menu.cursor].operation == "ask" then break end
        press(self, "down")
    end
    press(self, "z")
    for _ = 1, 30 do self:tick() end
    self:settle()
end

-- Gets on the companion, or off it.
function Voyage:mount(on)
    for _ = 1, 4 do
        if (self.app.simulation.form ~= PlayerForm.NORMAL) == on then return end
        self:ask()
    end
    self:fail(on and "the Chocobot carries nobody" or "there is no getting off")
end

-- Rides over the land or the water to a shore's tile, where the Chocobot turns into a boat or back.
function Voyage:shore(x, z, tile_x, tile_y)
    local form = self.app.simulation.form
    local target = self:spot(x, z, tile_x, tile_y)
    target.z = target.z + 0.5 -- its feet on the tile
    for _ = 1, 20 do
        self:walk(target, 0.5)
        if self:busy() then self:settle() end
        if self.app.simulation.form ~= form then
            self:say("%s at the shore (%d,%d)", self.app.simulation.form, tile_x, tile_y)
            return
        end
        for _, button in ipairs({ "up", "down", "left", "right" }) do
            for _ = 1, 4 do self:tick(button) end
        end
    end
    self:fail("the %s never comes to the shore of (%d,%d)", form, x, z)
end

-- Off the edge of the map and in again at its far side: FFA's overworld is round.
function Voyage:over_the_edge(button)
    local from = self:here().room
    for _ = 1, 120 do
        self:tick(button)
        if self:busy() then self:settle() end
        local room = self:here().room
        if room.x ~= from.x or room.z ~= from.z then
            for _ = 1, 8 do self:tick(button) end
            self:say("over the edge of the map to (%d,%d)", room.x, room.z)
            return
        end
    end
    self:fail("the map ends here")
end

return function(Player) for name, skill in pairs(Voyage) do Player[name] = skill end end

-- The vendor window scriptOpCodeOpenShop 00:3C97 opens (wDialogType $0F): the greeting with Buy / Sell /
-- Exit (vendorOptions 02:7D8E), the buy list ($0E), the sell list ($0D) and its Sell / No confirm ($10),
-- and the result line a purchase waits on (windowWaitForAnyButton 02:51D5). Every transaction returns to
-- the greeting; Exit is windowReturnToScript 02:5638. Trade rules are love/game/vendor.lua's. The panel is
-- the native menu's; B backing out one level (Exit at the greeting) is the native panel's control.
local Input = require("love.input")
local Vendor = require("love.game.vendor")
local FullPack = require("love.game.full_pack")
local GearUpgrade = require("love.game.gear_upgrade")

local ShopWindow = {}
ShopWindow.__index = ShopWindow

ShopWindow.OPTIONS, ShopWindow.BUY, ShopWindow.SELL = "options", "buy", "sell"
ShopWindow.CONFIRM_SELL, ShopWindow.NOTICE, ShopWindow.CLOSED = "confirm_sell", "notice", "closed"
ShopWindow.ROWS = 7 -- a vendor's own seven goods
ShopWindow.GREETING = "Hello! May I help you?"
ShopWindow.OPTION_LABELS = { "Buy", "Sell", "Exit" }
ShopWindow.CONFIRM_LABELS = { "Sell", "No" }
-- windowVendorShowBuyMessage 02:5182 and call_02_547e's cantCarryTextLabel 00:3F10.
ShopWindow.NOT_ENOUGH_MONEY = "Not enough GP!"

local function failure(message)
    return { ok = false, error = message }
end

-- `vendors` is love/assets/vendor_inventories.lua's table, `sound` the session's sound-effect request.
function ShopWindow.new(vendors, item_tables, sound)
    if type(vendors) ~= "table" or type(item_tables) ~= "table" or type(sound) ~= "function" then
        return nil, "shop window requires vendor stock, item tables and a sound request"
    end
    return setmetatable({ vendors = vendors, item_tables = item_tables, sound = sound, state = ShopWindow.CLOSED,
        cursor = 1, entries = {}, notice = "", held = 0 }, ShopWindow)
end

-- The session's owners a trade writes; bound once per session.
function ShopWindow:bind(inventory, progression)
    self.inventory, self.progression = inventory, progression
end

function ShopWindow:close()
    self.state, self.selling = ShopWindow.CLOSED, nil
end

function ShopWindow:is_open()
    return self.state ~= ShopWindow.CLOSED
end

-- Buttons held when the window opens are not presses: the talk that opened it must be released first.
function ShopWindow:open(vendor_number, held_buttons)
    if not self.inventory or not self.progression then return failure("shop window has no bound inventory") end
    local stock, stock_error = Vendor.stock(self.vendors, self.item_tables, vendor_number)
    if not stock then return failure(stock_error) end
    self.vendor_number, self.stock, self.held = vendor_number, stock, held_buttons
    self:_greet()
    return { ok = true }
end

function ShopWindow:_greet()
    self.state, self.cursor, self.entries = ShopWindow.OPTIONS, 1, {}
end

function ShopWindow:_rows()
    if self.state == ShopWindow.OPTIONS then return #ShopWindow.OPTION_LABELS end
    if self.state == ShopWindow.CONFIRM_SELL then return #ShopWindow.CONFIRM_LABELS end
    if self.state == ShopWindow.BUY then return #self.stock end
    return #self.entries
end

-- Returns { ok, closed } once per tick while open.
function ShopWindow:tick(held_buttons)
    if not self:is_open() then return failure("shop window is not open") end
    local pressed = Input.edges(held_buttons, self.held)
    self.held = held_buttons
    if self.state == ShopWindow.NOTICE then
        if pressed ~= 0 then self:_greet() end
        return { ok = true, closed = false }
    end
    local rows = self:_rows()
    if Input.pressed(pressed, Input.UP) and rows > 0 then self.cursor = (self.cursor - 2) % rows + 1 end
    if Input.pressed(pressed, Input.DOWN) and rows > 0 then self.cursor = self.cursor % rows + 1 end
    if Input.pressed(pressed, Input.B) then return self:_back() end
    if Input.pressed(pressed, Input.A) then return self:_select() end
    return { ok = true, closed = false }
end

function ShopWindow:_back()
    if self.state == ShopWindow.OPTIONS then
        self.state = ShopWindow.CLOSED
        return { ok = true, closed = true }
    end
    self:_greet()
    return { ok = true, closed = false }
end

function ShopWindow:_select()
    local state, cursor = self.state, self.cursor
    if state == ShopWindow.OPTIONS then
        if cursor == 1 then
            self.state, self.cursor = ShopWindow.BUY, 1
        elseif cursor == 2 then
            self.entries = Vendor.sell_list(self.item_tables, self.inventory)
            self.state, self.cursor = ShopWindow.SELL, 1
        else
            self.state = ShopWindow.CLOSED
            return { ok = true, closed = true }
        end
        return { ok = true, closed = false }
    end
    if state == ShopWindow.BUY then return self:_buy(self.stock[cursor]) end
    if state == ShopWindow.SELL then
        if #self.entries == 0 then return { ok = true, closed = false } end
        self.selling, self.state, self.cursor = self.entries[cursor], ShopWindow.CONFIRM_SELL, 1
        return { ok = true, closed = false }
    end
    -- sellToVendor 02:51FB: Sell (index 0) sells; No returns to the greeting.
    if cursor == 1 then
        local sold = Vendor.sell(self.selling, self.progression, self.inventory)
        if not sold.ok then return sold end
    end
    self.selling = nil
    self:_greet()
    return { ok = true, closed = false }
end

function ShopWindow:_buy(entry)
    local bought = Vendor.buy(entry, self.progression, self.inventory)
    if not bought.ok then return bought end
    if bought.sound then assert(self.sound(bought.sound)) end
    if bought.outcome == "empty" then
        self:_greet()
        return { ok = true, closed = false }
    end
    self.notice = ({ bought = "Bought " .. tostring(bought.name) .. "." .. GearUpgrade.line(bought), not_enough_money = ShopWindow.NOT_ENOUGH_MONEY,
        have_one = FullPack.HAVE_ONE,
        cannot_carry = bought.definition and FullPack.line(bought.definition, bought.kind_full) })[bought.outcome]
    self.state = ShopWindow.NOTICE
    return { ok = true, closed = false, outcome = bought.outcome }
end

local function stock_label(entry)
    if entry.empty then return "-" end
    return string.format("%-8s %5d GP", entry.name, entry.price)
end

function ShopWindow:view()
    if not self:is_open() then return { open = false } end
    local labels, rows, goods = {}, {}, {}
    if self.state == ShopWindow.OPTIONS or self.state == ShopWindow.NOTICE then
        rows = ShopWindow.OPTION_LABELS
    elseif self.state == ShopWindow.CONFIRM_SELL then
        rows = ShopWindow.CONFIRM_LABELS
    elseif self.state == ShopWindow.BUY then
        goods = self.stock
        for index, entry in ipairs(self.stock) do rows[index] = stock_label(entry) end
    else
        goods = self.entries
        for index, entry in ipairs(self.entries) do
            rows[index] = string.format("%-8s x%-3d %5d GP", entry.name, entry.quantity, entry.price)
        end
    end
    -- A pack may hold more than the window: the list goes along with the pointer.
    local first = math.max(0, math.min(self.cursor - ShopWindow.ROWS, #rows - ShopWindow.ROWS))
    for index = first + 1, math.min(first + ShopWindow.ROWS, #rows) do
        local label = rows[index]
        labels[index - first] = { label = label, icon = goods[index] and goods[index].icon, selected = self.state ~= ShopWindow.NOTICE and index == self.cursor }
    end
    local message = self.state == ShopWindow.NOTICE and self.notice
        or self.state == ShopWindow.CONFIRM_SELL and string.format("Sell %s for %d GP?", self.selling.name, self.selling.price)
        or self.state == ShopWindow.SELL and #self.entries == 0 and "Nothing to sell" or ShopWindow.GREETING
    return { open = true, heading = string.format("SHOP   %d GP", self.progression.money), options = labels,
        message = message, hint = "Z SELECT   X BACK" }
end

return ShopWindow

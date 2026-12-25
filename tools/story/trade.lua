-- The scripted player at a shop's counter: it buys and sells by the shop's own window.
local Trade = {}

local function press(player, button)
    player:tick(button)
    player:tick()
end

-- A better axe has the Battle Axe's place, and is kept for it.
local function trimmed(entry) return entry.icon == "AXE" and "Battle" or (entry.name:gsub("%s+$", "")) end

-- Money it lacks is given and counted.
function Trade:afford(price)
    local progression = self.app.progression
    if progression.money < price then
        self.given_gold = (self.given_gold or 0) + price - progression.money
        progression.money = price
    end
end

-- Talks to the nearest vendor until the window is open.
function Trade:counter()
    local window = self.app.shop_window
    self:walk_into(self:person(1), function() return self:busy() ~= nil end)
    for _ = 1, 3000 do
        if window:is_open() then return window end
        press(self, "z")
        for _ = 1, 8 do self:tick() end
    end
    self:fail("no shop opens")
end

-- Each want is { name, how many, the price where names are shared }.
function Trade:buy(...)
    for _, want in ipairs({ ... }) do
        for _ = 1, want[2] do
            local window = self:counter()
            local row, entry
            for index, candidate in ipairs(window.stock) do
                if candidate.name and trimmed(candidate) == want[1] and (not want[3] or candidate.price == want[3]) then
                    row, entry = index, candidate
                end
            end
            if not row then self:fail("%s is not sold here", want[1]) end
            self:afford(entry.price)
            press(self, "z")
            while window.cursor ~= row do press(self, "down") end
            press(self, "z")
            self:settle()
        end
        self:say("bought %d %s", want[2], want[1])
    end
end

-- Sells every piece of gear in the pack that is not worn, but for those with one of the names to `keep`.
function Trade:sell_gear(keep)
    local kept = {}
    for _, name in ipairs(keep) do kept[name] = true end
    for _ = 1, 12 do
        local window, sold = self:counter(), nil
        press(self, "down")
        press(self, "z")
        for row, entry in ipairs(window.entries) do
            if not sold and entry.kind == "equipment" and not kept[trimmed(entry)] then
                while window.cursor ~= row do press(self, "down") end
                press(self, "z")
                press(self, "z")
                sold = entry
            end
        end
        self:settle()
        if not sold then return end
        self:say("sold %s for %d", trimmed(sold), sold.price)
    end
end

return function(Player) for name, skill in pairs(Trade) do Player[name] = skill end end

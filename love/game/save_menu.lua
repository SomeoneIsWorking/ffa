local Input = require("love.input")

local SaveMenu = {}
SaveMenu.__index = SaveMenu
SaveMenu.OPTIONS = {
    { operation = "save", slot = 1, label = "Save slot 1" },
    { operation = "save", slot = 2, label = "Save slot 2" },
    { operation = "load", slot = 1, label = "Load slot 1" },
    { operation = "load", slot = 2, label = "Load slot 2" },
}

local function pressed(mask, bit)
    return math.floor(mask / bit) % 2 == 1
end

function SaveMenu.new()
    return setmetatable({ open = false, cursor = 1, message = "" }, SaveMenu)
end

function SaveMenu:open_menu()
    self.open = true
    self.cursor = 1
    self.message = ""
end

function SaveMenu:close()
    self.open = false
    self.message = ""
end

function SaveMenu:is_open()
    return self.open
end

function SaveMenu:handle(newly_pressed)
    if not self.open then
        return nil
    end
    if pressed(newly_pressed, Input.MENU) or pressed(newly_pressed, Input.B) then
        self:close()
        return { kind = "closed" }
    end
    if pressed(newly_pressed, Input.UP) then
        self.cursor = (self.cursor - 2) % #self.OPTIONS + 1
    elseif pressed(newly_pressed, Input.DOWN) then
        self.cursor = self.cursor % #self.OPTIONS + 1
    elseif pressed(newly_pressed, Input.A) then
        local option = self.OPTIONS[self.cursor]
        return { kind = "execute", operation = option.operation, slot = option.slot }
    end
    return nil
end

function SaveMenu:set_message(message)
    self.message = message or ""
end

function SaveMenu:view()
    local options = {}
    for index, option in ipairs(self.OPTIONS) do
        options[index] = { label = option.label, selected = index == self.cursor }
    end
    return { open = self.open, options = options, message = self.message }
end

return SaveMenu

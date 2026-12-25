-- The player's presentation settings, the product's one config owner for them; love/app/options_menu.lua changes them. Persisted as
-- `key value` lines in settings.txt in LÖVE's save directory, apart from the game saves.
local Settings = {}
Settings.__index = Settings

Settings.PATH = "settings.txt"
Settings.DEFAULTS = { colour_mode = "gb", tilt_shift = true, contact_shadows = true, diorama_base = true, camera_lean = true, ffa_vines = false,
    drawn_fire = false, drawn_spells = false, mana_tree = "ffa", hud = "ffa", difficulty = "normal" }
-- The settings that are more than a switch, each with its values in the order the menu goes through them.
Settings.CHOICES = { colour_mode = { "gb", "colour" }, mana_tree = { "ffa", "ancient", "hanging" }, hud = { "ffa", "minimal" },
    difficulty = { "normal", "expert" } }

local function place_of(key, value)
    for place, choice in ipairs(Settings.CHOICES[key]) do
        if choice == value then return place end
    end
end

local function love_store()
    return {
        read = function(path)
            if not love.filesystem.getInfo(path) then return nil end
            return assert(love.filesystem.read(path))
        end,
        write = function(path, text) return love.filesystem.write(path, text) end,
    }
end

-- A store that keeps settings for this process only: tests, and scene captures that pin a mode.
function Settings.memory_store(text)
    local files = { [Settings.PATH] = text }
    return {
        read = function(path) return files[path] end,
        write = function(path, value)
            files[path] = value
            return true
        end,
    }
end

local function parse_value(key, text)
    local default = Settings.DEFAULTS[key]
    if type(default) == "boolean" then
        assert(text == "true" or text == "false", string.format("setting %s must be true or false, not %s", key, text))
        return text == "true"
    end
    assert(place_of(key, text), string.format("setting %s must be %s, not %s", key, table.concat(Settings.CHOICES[key], " or "), text))
    return text
end

-- A store with no settings file yields the defaults; a malformed file is refused, not repaired.
function Settings.load(store)
    store = store or ((love and love.filesystem) and love_store() or Settings.memory_store())
    local values = {}
    for key, value in pairs(Settings.DEFAULTS) do values[key] = value end
    local text = store.read(Settings.PATH)
    for line in (text or ""):gmatch("[^\n]+") do
        local key, value = line:match("^(%S+)%s+(%S+)$")
        assert(key and Settings.DEFAULTS[key] ~= nil, Settings.PATH .. ": unknown setting line " .. line)
        values[key] = parse_value(key, value)
    end
    return setmetatable({ store = store, values = values }, Settings)
end

function Settings:get(key)
    local value = self.values[key]
    assert(value ~= nil, "unknown setting " .. tostring(key))
    return value
end

function Settings:encode()
    local keys = {}
    for key in pairs(Settings.DEFAULTS) do keys[#keys + 1] = key end
    table.sort(keys)
    local lines = {}
    for _, key in ipairs(keys) do lines[#lines + 1] = key .. " " .. tostring(self.values[key]) end
    return table.concat(lines, "\n") .. "\n"
end

-- The next value of a setting, or with `back` the one before; it is kept at once.
function Settings:toggle(key, back)
    local value = self:get(key)
    if type(value) == "boolean" then
        self.values[key] = not value
    else
        local choices = Settings.CHOICES[key]
        self.values[key] = choices[(place_of(key, value) - 1 + (back and -1 or 1)) % #choices + 1]
    end
    assert(self.store.write(Settings.PATH, self:encode()), "could not write " .. Settings.PATH)
    return self.values[key]
end

return Settings

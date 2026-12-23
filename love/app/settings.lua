-- The player's presentation settings, the product's one config owner for them. Persisted as
-- `key value` lines in settings.txt in LÖVE's save directory, apart from the game saves.
local Settings = {}
Settings.__index = Settings

Settings.PATH = "settings.txt"
Settings.DEFAULTS = { colour_mode = "gb", tilt_shift = true, contact_shadows = true, diorama_base = true, camera_lean = true }
Settings.COLOUR_MODES = { gb = "colour", colour = "gb" }
-- F1 switches the colour mode; F2 the tilt-shift blur; F3 the camera's lean.
Settings.KEYS = { f1 = "colour_mode", f2 = "tilt_shift", f3 = "camera_lean" }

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
    assert(Settings.COLOUR_MODES[text], string.format("setting %s must be gb or colour, not %s", key, text))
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

function Settings:toggle(key)
    local value = self:get(key)
    if type(value) == "boolean" then
        self.values[key] = not value
    else
        self.values[key] = Settings.COLOUR_MODES[value]
    end
    assert(self.store.write(Settings.PATH, self:encode()), "could not write " .. Settings.PATH)
    return self.values[key]
end

-- The setting a key toggles, or nil when the key is not a settings key.
function Settings:handle_key(key)
    local setting = Settings.KEYS[key]
    if not setting then return nil end
    return self:toggle(setting)
end

return Settings

local RomStore = require("love.assets.rom_store")

local RomSetup = {}
local FILTERS = { ["FFA ROM or ZIP"] = "*.gb;*.gbc;*.sgb;*.zip" }
RomSetup.__index = RomSetup

-- The one explicit ROM selection the product accepts on its command line. Reading it here keeps
-- the whole selection contract -- the argument, the stored install and the first-run screen -- in
-- the owner that resolves a ROM, rather than in the entry point that starts the process.
function RomSetup.argument(arguments)
    if type(arguments) ~= "table" then
        return nil
    end
    for index = 1, #arguments - 1 do
        if arguments[index] == "--ffa-rom" then
            return arguments[index + 1]
        end
    end
    return nil
end

-- The ROM this session runs on: the explicit selection the entry point was given, else the stored
-- install, else the first-run screen. The order lives here because the status the user sees when an
-- explicit selection is refused is this owner's, not the entry point's.
function RomSetup:resolve(selection, path)
    if selection then
        return selection
    end
    if path then
        local accepted = self.store:accept_path(path)
        if accepted.ok then
            return accepted.bytes
        end
        self.status = accepted.error
        return nil
    end
    local loaded = self:load()
    if loaded.ok then
        return loaded.bytes
    end
    return nil
end

function RomSetup.new(on_ready, store)
    return setmetatable({ on_ready = on_ready, store = store or RomStore.new(), path_text = "",
        status = "Final Fantasy Adventure (USA), as a .gb file or in a ZIP.", dialog_open = false,
        ready = false, handed = love and love.system and love.system.getOS() == "Android"
            and RomSetup.handed_folder(love.filesystem.getSaveDirectory()) or nil }, RomSetup)
end

-- Where a computer leaves the ROM for an Android device it sets up (android-port's docs/remote-setup.md): `handed` in the app's own folder on
-- the shared storage. Nothing else is asked of the player then. LÖVE's save folder is /data/user/<user>/<app>/files/...
function RomSetup.handed_folder(save_directory)
    local user, app = tostring(save_directory):match("^/data/user/(%d+)/([^/]+)/")
    if not app then
        user, app = "0", tostring(save_directory):match("^/data/data/([^/]+)/")
    end
    return app and ("/storage/emulated/%s/Android/data/%s/files/"):format(user, app) or nil
end

-- The ROM a computer left, kept like a chosen one. That its folder goes, or the reason beside it, is the computer's answer.
function RomSetup:_take_handed()
    local path = self.handed and self.handed .. "handed/ffa.gb"
    local file = path and io.open(path, "rb")
    if not file then
        return nil
    end
    file:close()
    local result = self.store:accept_path(path)
    if result.ok then
        os.remove(path)
        os.remove(self.handed .. "handed")
    else
        local reason = io.open(self.handed .. "handed.refused", "wb")
        if reason then reason:write(result.error, "\n"); reason:close() end
    end
    return result
end

function RomSetup:load()
    local result = self.store:load()
    if not result.ok then
        result = self:_take_handed() or result
    end
    self.ready = result.ok
    -- On a first start nothing is wrong yet: the screen keeps saying what it asks for.
    if not result.ok and not result.missing then
        self.status = result.error
    end
    return result
end

function RomSetup:_accept(result)
    if not result.ok then
        self.status = result.error
        return result
    end
    self.ready = true
    self.status = ""
    if self.on_ready then
        self.on_ready(result)
    end
    return result
end

function RomSetup:accept_path(path)
    self.path_text = path or ""
    return self:_accept(self.store:accept_path(self.path_text))
end

function RomSetup:accept_file(file)
    return self:_accept(self.store:accept_file(file))
end

function RomSetup:open_picker()
    if self.dialog_open then
        return { ok = true, opened = false }
    end
    if not love.window or not love.window.showFileDialog then
        self.status = "Native Browse is unavailable; drop a ROM/ZIP or type its path."
        return { ok = false, unavailable = true, error = self.status }
    end
    self.dialog_open = true
    love.window.showFileDialog("openfile", function(files, _, error_message)
        self.dialog_open = false
        if error_message then
            self.status = "ROM picker failed: " .. tostring(error_message)
        elseif #files == 1 then
            self:accept_path(files[1])
        elseif #files > 1 then
            self.status = "Select exactly one FFA base ROM."
        else
            self.status = "No ROM was selected."
        end
    end, { title = "Select Final Fantasy Adventure ROM or ZIP", acceptlabel = "Use file",
        cancellabel = "Cancel", 
        -- Android knows no kind of file called .gb and would let none be chosen.
        filters = love.system.getOS() ~= "Android" and FILTERS or nil,
        multiselect = false, attachtowindow = true })
    return { ok = true, opened = true }
end

function RomSetup:keypressed(key)
    if key == "return" or key == "kpenter" then
        if self.path_text ~= "" then
            return self:accept_path(self.path_text)
        end
        return self:open_picker()
    end
    if key == "backspace" then
        self.path_text = self.path_text:sub(1, math.max(0, #self.path_text - 1))
        return { ok = true, edited = true }
    end
    if key == "escape" then
        self.path_text = ""
        self.status = "Final Fantasy Adventure (USA), as a .gb file or in a ZIP."
        return { ok = true, edited = true }
    end
    return { ok = true, handled = false }
end

function RomSetup:textinput(text)
    if type(text) == "string" then
        self.path_text = self.path_text .. text
    end
end

function RomSetup:view()
    return { path_text = self.path_text, status = self.status, dialog_open = self.dialog_open,
        ready = self.ready }
end

return RomSetup

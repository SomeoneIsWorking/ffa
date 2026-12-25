local RomSource = require("love.assets.rom_source")
local RomStore = require("love.assets.rom_store")
local RomSetup = require("love.app.rom_setup")

local function run()
    local valid_rom = string.rep("\0", RomSource.BASE_ROM_SIZE)
    local function valid_hash(bytes)
        return bytes == valid_rom and RomSource.BASE_ROM_SHA1 or "wrong"
    end
    assert(RomSource.validate(valid_rom, valid_hash).ok)
    assert(not RomSource.validate("short", valid_hash).ok)
    assert(not RomSource.validate(valid_rom, function() return "wrong" end).ok)

    local files = {}
    local fs = {
        exists = function(path) return files[path] ~= nil end,
        read = function(path) return files[path] end,
        write = function(path, bytes) files[path] = bytes; return true end,
        remove = function(path) files[path] = nil; return true end,
        rename = function(old_path, new_path)
            if files[old_path] == nil then return false end
            files[new_path] = files[old_path]
            files[old_path] = nil
            return true
        end,
        create_directory = function(path) files[path] = true; return true end,
    }
    local store = RomStore.new(fs, valid_hash)
    local accepted = store:accept_validation({ ok = true, bytes = valid_rom,
        sha1 = RomSource.BASE_ROM_SHA1, path = "/user/ffa.gb" })
    assert(accepted.ok and files[RomStore.SLOT_PATHS[2]] ~= nil)
    local loaded = store:load()
    assert(loaded.ok and loaded.bytes == valid_rom and loaded.path == "/user/ffa.gb")
    local replaced = store:accept_validation({ ok = true, bytes = valid_rom,
        sha1 = RomSource.BASE_ROM_SHA1, path = "/user/second-ffa.gb" })
    assert(replaced.ok and store:load().path == "/user/second-ffa.gb")
    local latest = store:load()
    files[RomStore.SLOT_PATHS[latest.slot]] = files[RomStore.SLOT_PATHS[latest.slot]] .. "corrupt"
    local fallback = store:load()
    assert(fallback.ok and fallback.path == "/user/ffa.gb")

    local callback_result
    local setup_store = {
        load = function() return { ok = false, missing = true, error = "missing" } end,
        accept_path = function(_, path)
            return { ok = true, bytes = valid_rom, path = path }
        end,
    }
    local setup = RomSetup.new(function(selection) callback_result = selection end, setup_store)
    assert(setup:load().missing and not setup.ready)
    setup:textinput("/user/ffa.gb")
    assert(setup:keypressed("return").ok and setup.ready and callback_result.bytes == valid_rom)

    -- A ROM a computer left for an Android device is taken at the start, and only then removed.
    assert(RomSetup.handed_path("/data/user/0/a.b/files/save/ffa") == "/storage/emulated/0/Android/data/a.b/files/ffa.gb")
    assert(RomSetup.handed_path("/data/data/a.b/files/save") == "/storage/emulated/0/Android/data/a.b/files/ffa.gb")
    assert(RomSetup.handed_path("/home/someone/.local/share/ffa") == nil)
    local function left(accepts)
        local path = os.tmpname()
        local waiting = RomSetup.new(nil, { load = setup_store.load, accept_path = function(_, given)
            return { ok = accepts, bytes = accepts and valid_rom or nil, path = given, error = "not FFA" }
        end })
        waiting.handed = path
        local result = waiting:load()
        local file = io.open(path, "rb")
        if file then file:close(); os.remove(path) end
        return result, waiting, file ~= nil
    end
    local taken, waiting, still_there = left(true)
    assert(taken.ok and waiting.ready and not still_there)
    taken, waiting, still_there = left(false)
    assert(not taken.ok and not waiting.ready and still_there and waiting.status == "not FFA")
end

return { run = run }

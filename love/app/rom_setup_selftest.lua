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
end

return { run = run }

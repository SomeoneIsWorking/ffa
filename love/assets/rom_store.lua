local RomSource = require("love.assets.rom_source")

local RomStore = {}
RomStore.__index = RomStore
RomStore.SLOT_PATHS = { "install/ffa-rom-v1-a.bin", "install/ffa-rom-v1-b.bin" }
RomStore.LEGACY_PREPARING_PATH = "install/ffa-rom-v1.bin.preparing"
RomStore.FORMAT = "FFA-ROM-INSTALL-V1"
RomStore.INSTALL_DIRECTORY = "install"

local function failure(message)
    return { ok = false, error = message }
end

local function default_filesystem()
    return {
        exists = function(path) return love.filesystem.getInfo(path) ~= nil end,
        read = function(path) return love.filesystem.read(path) end,
        write = function(path, bytes) return love.filesystem.write(path, bytes) end,
        remove = function(path) return love.filesystem.remove(path) end,
        rename = function(old_path, new_path) return love.filesystem.rename(old_path, new_path) end,
        create_directory = function(path) return love.filesystem.createDirectory(path) end,
    }
end

local function split_line(bytes, cursor)
    local newline = bytes:find("\n", cursor, true)
    if not newline then
        return nil, "ROM install metadata is missing a line terminator"
    end
    return bytes:sub(cursor, newline - 1), newline + 1
end

local function parse_number(value, label)
    local number = tonumber(value)
    if not number or number < 0 or number ~= math.floor(number) then
        return nil, "ROM install " .. label .. " is not a non-negative integer"
    end
    return number
end

function RomStore.new(filesystem, hash_fn)
    return setmetatable({ filesystem = filesystem or default_filesystem(), hash_fn = hash_fn }, RomStore)
end

function RomStore.unavailable()
    return {
        load = function()
            return { ok = false, missing = true, error = "private LÖVE storage is unavailable" }
        end,
        accept_path = function() return failure("private LÖVE storage is unavailable") end,
        accept_file = function() return failure("private LÖVE storage is unavailable") end,
    }
end

function RomStore:_encode(validation, generation)
    local path = tostring(validation.path or "selected file")
    if path:find("[\r\n]") then
        return failure("selected FFA ROM path contains a line break")
    end
    return table.concat({ RomStore.FORMAT, tostring(generation), validation.sha1, tostring(#path), path,
        tostring(#validation.bytes), validation.bytes }, "\n")
end

function RomStore:_decode(bytes)
    if type(bytes) ~= "string" then
        return failure("private FFA ROM install is not a byte string")
    end
    local format, cursor = split_line(bytes, 1)
    if not format then return failure(cursor) end
    if format ~= RomStore.FORMAT then
        return failure("private FFA ROM install has an unsupported version")
    end
    local generation_text
    generation_text, cursor = split_line(bytes, cursor)
    if not generation_text then return failure(cursor) end
    local generation
    local generation_error
    generation, generation_error = parse_number(generation_text, "generation")
    if not generation then return failure(generation_error) end
    local sha1
    sha1, cursor = split_line(bytes, cursor)
    if not sha1 then return failure(cursor) end
    local path_length
    local path_length_text
    path_length_text, cursor = split_line(bytes, cursor)
    if not path_length_text then return failure(cursor) end
    local path_length_error
    path_length, path_length_error = parse_number(path_length_text, "path length")
    if not path_length then return failure(path_length_error) end
    local path = bytes:sub(cursor, cursor + path_length - 1)
    if #path ~= path_length then
        return failure("private FFA ROM install path is truncated")
    end
    cursor = cursor + path_length
    if bytes:sub(cursor, cursor) ~= "\n" then
        return failure("private FFA ROM install is missing its path separator")
    end
    cursor = cursor + 1
    local rom_length_text
    rom_length_text, cursor = split_line(bytes, cursor)
    if not rom_length_text then return failure(cursor) end
    local rom_length
    local rom_length_error
    rom_length, rom_length_error = parse_number(rom_length_text, "byte length")
    if not rom_length then return failure(rom_length_error) end
    local rom = bytes:sub(cursor, cursor + rom_length - 1)
    if #rom ~= rom_length or cursor + rom_length - 1 ~= #bytes then
        return failure("private FFA ROM install payload length is invalid")
    end
    local validation = RomSource.validate(rom, self.hash_fn)
    if not validation.ok then
        return failure("private FFA ROM install failed identity validation: " .. validation.error)
    end
    if validation.sha1 ~= sha1 then
        return failure("private FFA ROM install metadata does not match its payload")
    end
    validation.path = path
    validation.source = "private LÖVE storage"
    validation.generation = generation
    return validation
end

function RomStore:_write_slot(slot_path, bytes)
    local fs = self.filesystem
    if not fs.exists(RomStore.INSTALL_DIRECTORY)
        and not fs.create_directory(RomStore.INSTALL_DIRECTORY) then
        return failure("could not create the private FFA ROM directory")
    end
    if fs.exists(RomStore.LEGACY_PREPARING_PATH) and not fs.remove(RomStore.LEGACY_PREPARING_PATH) then
        return failure("could not remove the previous incomplete FFA ROM install")
    end
    local written, write_error = fs.write(slot_path, bytes)
    if not written then
        return failure("could not prepare the private FFA ROM install: " .. tostring(write_error))
    end
    local prepared = fs.read(slot_path)
    if type(prepared) ~= "string" or #prepared ~= #bytes then
        return failure("prepared private FFA ROM install has an unexpected size")
    end
    return { ok = true }
end

function RomStore:_latest_install()
    local latest
    local invalid_error
    for index, slot_path in ipairs(RomStore.SLOT_PATHS) do
        if self.filesystem.exists(slot_path) then
            local bytes, read_error = self.filesystem.read(slot_path)
            if not bytes then
                invalid_error = "could not read " .. slot_path .. ": " .. tostring(read_error)
            else
                local candidate = self:_decode(bytes)
                if candidate.ok then
                    candidate.slot = index
                    if not latest or candidate.generation > latest.generation then
                        latest = candidate
                    end
                else
                    invalid_error = slot_path .. " is invalid: " .. candidate.error
                end
            end
        end
    end
    return latest, invalid_error
end

function RomStore:accept_validation(validation)
    if not validation or not validation.ok then
        return failure(validation and validation.error or "invalid FFA ROM selection")
    end
    local latest = self:_latest_install()
    local generation = latest and latest.generation + 1 or 1
    local slot = generation % #RomStore.SLOT_PATHS + 1
    local encoded = self:_encode(validation, generation)
    if type(encoded) ~= "string" then
        return encoded
    end
    local stored = self:_write_slot(RomStore.SLOT_PATHS[slot], encoded)
    if not stored.ok then
        return stored
    end
    validation.source = "private LÖVE storage"
    return validation
end

function RomStore:accept_path(path)
    return self:accept_validation(RomSource.read_path(path, self.hash_fn))
end

function RomStore:accept_file(file)
    return self:accept_validation(RomSource.read_file(file, self.hash_fn))
end

function RomStore:load()
    local latest, invalid_error = self:_latest_install()
    if not latest and not invalid_error then
        return { ok = false, missing = true, error = "no private FFA ROM has been selected" }
    end
    if not latest then
        return failure("no valid private FFA ROM install remains: " .. invalid_error)
    end
    return latest
end

function RomStore:forget()
    local removed = false
    for _, slot_path in ipairs(RomStore.SLOT_PATHS) do
        if self.filesystem.exists(slot_path) then
            if not self.filesystem.remove(slot_path) then
                return failure("could not remove the private FFA ROM install")
            end
            removed = true
        end
    end
    if not removed then
        return { ok = true, removed = false }
    end
    return { ok = true, removed = true }
end

return RomStore

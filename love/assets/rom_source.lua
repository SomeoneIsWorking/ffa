local RomSource = {}
local RomArchive = require("love.assets.rom_archive")

RomSource.BASE_ROM_SIZE = 0x40000
RomSource.BASE_ROM_SHA1 = "8b93c55ee2660c60cf86dd70058f96ace98782c8"

local function failure(message)
    return { ok = false, error = message }
end

local function default_hash(bytes)
    if not love or not love.data or not love.data.hash or not love.data.encode then
        return nil, "LÖVE data hashing is unavailable"
    end
    if love._version_major == 12 then
        return love.data.encode("string", "hex", love.data.hash("string", "sha1", bytes))
    end
    return love.data.encode("string", "hex", love.data.hash("sha1", bytes))
end

local function read_path_bytes(path)
    local file, open_error
    -- LÖVE's own way opens what a phone's file chooser names, and names with any letter on Windows.
    if love and love.filesystem and love.filesystem.openNativeFile then
        file, open_error = love.filesystem.openNativeFile(path, "r")
        if file then
            local bytes, read_error = file:read()
            file:close()
            return bytes, read_error
        end
    else file, open_error = io.open(path, "rb") end
    if not file then
        return nil, string.format("could not open FFA source selected by the user: %s",
            open_error or path)
    end
    local bytes = file:read("*a")
    file:close()
    if not bytes then return nil, "could not read the selected FFA source" end
    return bytes
end

function RomSource.validate(bytes, hash_fn)
    if type(bytes) ~= "string" then
        return failure("FFA base ROM must be a byte string")
    end
    if #bytes ~= RomSource.BASE_ROM_SIZE then
        return failure(string.format("expected exactly %d bytes, got %d",
            RomSource.BASE_ROM_SIZE, #bytes))
    end
    local digest, hash_error = (hash_fn or default_hash)(bytes)
    if not digest then
        return failure(hash_error or "could not calculate the FFA base ROM SHA-1")
    end
    if digest ~= RomSource.BASE_ROM_SHA1 then
        return failure(string.format("expected SHA-1 %s, got %s", RomSource.BASE_ROM_SHA1, digest))
    end
    return { ok = true, bytes = bytes, sha1 = digest, size = #bytes }
end

function RomSource.read_path(path, hash_fn)
    if type(path) ~= "string" or path == "" then
        return failure("no FFA ROM path was selected")
    end
    local bytes, read_error = read_path_bytes(path)
    if not bytes then return failure(read_error) end
    local validation = RomSource.validate(bytes, hash_fn)
    if validation.ok then
        validation.path = path
        return validation
    end
    if not RomArchive.is_archive(bytes) then
        return failure(string.format("FFA ROM at %s is not recognized: %s", path, validation.error))
    end
    local archive = RomArchive.select(bytes, function(_, entry_bytes)
        if #entry_bytes ~= RomSource.BASE_ROM_SIZE then return nil end
        return RomSource.validate(entry_bytes, hash_fn)
    end, nil, path)
    if not archive.ok then
        return failure(string.format("FFA archive at %s is not accepted: %s", path, archive.error))
    end
    return archive
end

function RomSource.read_file(file, hash_fn)
    if type(file) ~= "userdata" and type(file) ~= "table" then
        return failure("file-drop callback did not provide a LÖVE file")
    end
    local opened_here = file.isOpen and not file:isOpen()
    if opened_here and not file:open("r") then
        return failure("could not open the dropped FFA ROM")
    end
    local bytes, read_error = file:read()
    if opened_here then
        file:close()
    end
    if not bytes then
        return failure("could not read the dropped FFA ROM: " .. tostring(read_error))
    end
    local validation = RomSource.validate(bytes, hash_fn)
    if validation.ok then
        validation.path = file.getFilename and file:getFilename() or "dropped file"
        return validation
    end
    if not RomArchive.is_archive(bytes) then
        return failure("dropped file is not recognized as the FFA base ROM: " .. validation.error)
    end
    local label = file.getFilename and file:getFilename() or "dropped archive"
    local archive = RomArchive.select(bytes, function(_, entry_bytes)
        if #entry_bytes ~= RomSource.BASE_ROM_SIZE then return nil end
        return RomSource.validate(entry_bytes, hash_fn)
    end, nil, label)
    if not archive.ok then
        return failure("dropped archive is not accepted: " .. archive.error)
    end
    return archive
end

return RomSource

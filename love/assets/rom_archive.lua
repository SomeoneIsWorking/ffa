local RomArchive = {}

RomArchive.MAX_ARCHIVE_BYTES = 64 * 1024 * 1024
RomArchive.MAX_EXPANDED_BYTES = 64 * 1024 * 1024
RomArchive.MAX_ENTRIES = 4096
RomArchive.END_OF_CENTRAL_DIRECTORY = "PK\005\006"
RomArchive.CENTRAL_DIRECTORY_ENTRY = "PK\001\002"
RomArchive.LOCAL_FILE_HEADER = "PK\003\004"

local function failure(message)
    return { ok = false, error = message }
end

local function u16(bytes, position)
    local low, high = bytes:byte(position, position + 1)
    if not high then return nil end
    return low + high * 256
end

local function u32(bytes, position)
    local a, b, c, d = bytes:byte(position, position + 3)
    if not d then return nil end
    return a + b * 256 + c * 65536 + d * 16777216
end

local function safe_name(raw_name)
    if raw_name == "" or raw_name:find("[\r\n%z]") then
        return nil, "archive entry has an empty or control-character name"
    end
    local name = raw_name:gsub("\\", "/")
    if name:sub(1, 1) == "/" or name:match("^%a:") or name:find("//", 1, true) then
        return nil, "archive entry has an absolute or ambiguous path: " .. raw_name
    end
    for component in name:gmatch("[^/]+") do
        if component == ".." or component == "." then
            return nil, "archive entry contains a traversal component: " .. raw_name
        end
    end
    if name:gsub("/", "") == "" then
        return nil, "archive entry has no usable path: " .. raw_name
    end
    return name
end

local function zip_signature(bytes)
    return bytes:sub(1, 4) == RomArchive.LOCAL_FILE_HEADER
        or bytes:sub(1, 4) == RomArchive.END_OF_CENTRAL_DIRECTORY
end

function RomArchive.is_archive(bytes)
    return type(bytes) == "string" and zip_signature(bytes)
end

local function validate_local_header(bytes, entry)
    local header = entry.local_offset + 1
    if bytes:sub(header, header + 3) ~= RomArchive.LOCAL_FILE_HEADER then
        return failure("archive entry has an invalid local header: " .. entry.path)
    end
    local name_length = u16(bytes, header + 26)
    local extra_length = u16(bytes, header + 28)
    if not name_length or not extra_length then
        return failure("archive entry local header is truncated: " .. entry.path)
    end
    local data_offset = entry.local_offset + 30 + name_length + extra_length
    if data_offset + entry.compressed_size > #bytes then
        return failure("archive entry data is truncated: " .. entry.path)
    end
    entry.data_offset = data_offset
    return { ok = true }
end

function RomArchive.inspect(bytes)
    if type(bytes) ~= "string" then
        return failure("archive input must be a byte string")
    end
    if #bytes > RomArchive.MAX_ARCHIVE_BYTES then
        return failure(string.format("archive exceeds the compressed byte limit (%d bytes)",
            RomArchive.MAX_ARCHIVE_BYTES))
    end
    local first_eocd = math.max(1, #bytes - 65557)
    local eocd
    for position = #bytes - 21, first_eocd, -1 do
        if bytes:sub(position, position + 3) == RomArchive.END_OF_CENTRAL_DIRECTORY then
            eocd = position
            break
        end
    end
    if not eocd then return failure("archive has no end-of-central-directory record") end

    local disk = u16(bytes, eocd + 4)
    local central_disk = u16(bytes, eocd + 6)
    local entries_on_disk = u16(bytes, eocd + 8)
    local entry_count = u16(bytes, eocd + 10)
    local central_size = u32(bytes, eocd + 12)
    local central_offset = u32(bytes, eocd + 16)
    local comment_length = u16(bytes, eocd + 20)
    if not comment_length or eocd + 21 + comment_length ~= #bytes then
        return failure("archive end-of-central-directory comment is truncated")
    end
    if disk ~= 0 or central_disk ~= 0 or entries_on_disk ~= entry_count then
        return failure("multi-disk ZIP archives are not supported")
    end
    if entry_count == 0xffff or central_size == 0xffffffff or central_offset == 0xffffffff then
        return failure("ZIP64 archives are not supported by the bounded importer")
    end
    if entry_count > RomArchive.MAX_ENTRIES then
        return failure(string.format("archive contains %d entries; the limit is %d",
            entry_count, RomArchive.MAX_ENTRIES))
    end
    if central_offset + central_size > #bytes then
        return failure("archive central directory is outside the archive")
    end

    local entries = {}
    local expanded_bytes = 0
    local cursor = central_offset + 1
    for _ = 1, entry_count do
        if cursor + 45 > #bytes or bytes:sub(cursor, cursor + 3) ~= RomArchive.CENTRAL_DIRECTORY_ENTRY then
            return failure("archive central directory entry is truncated or malformed")
        end
        local flags = u16(bytes, cursor + 8)
        local method = u16(bytes, cursor + 10)
        local compressed_size = u32(bytes, cursor + 20)
        local uncompressed_size = u32(bytes, cursor + 24)
        local name_length = u16(bytes, cursor + 28)
        local extra_length = u16(bytes, cursor + 30)
        local comment_size = u16(bytes, cursor + 32)
        local local_offset = u32(bytes, cursor + 42)
        if not (flags and method and compressed_size and uncompressed_size and name_length
            and extra_length and comment_size and local_offset) then
            return failure("archive central directory entry is truncated")
        end
        if compressed_size == 0xffffffff or uncompressed_size == 0xffffffff
            or local_offset == 0xffffffff then
            return failure("ZIP64 archive entry fields are not supported")
        end
        local record_size = 46 + name_length + extra_length + comment_size
        if cursor + record_size - 1 > #bytes or cursor + record_size - 1 > central_offset + central_size then
            return failure("archive central directory record exceeds its declared range")
        end
        if flags % 2 == 1 then
            return failure("encrypted archive entries are not supported")
        end
        if method ~= 0 and method ~= 8 then
            return failure("archive entry uses unsupported compression: " .. tostring(method))
        end
        local raw_name = bytes:sub(cursor + 46, cursor + 45 + name_length)
        local path, path_error = safe_name(raw_name)
        if not path then return failure(path_error) end
        local directory = path:sub(-1) == "/"
        if directory and (compressed_size ~= 0 or uncompressed_size ~= 0) then
            return failure("archive directory entry has non-zero data: " .. path)
        end
        if compressed_size > RomArchive.MAX_ARCHIVE_BYTES or uncompressed_size > RomArchive.MAX_EXPANDED_BYTES then
            return failure("archive entry exceeds its compressed or expanded byte limit: " .. path)
        end
        expanded_bytes = expanded_bytes + uncompressed_size
        if expanded_bytes > RomArchive.MAX_EXPANDED_BYTES then
            return failure(string.format("archive expanded bytes exceed the limit after %s", path))
        end
        local entry = {
            path = path,
            raw_name = raw_name,
            directory = directory,
            method = method,
            compressed_size = compressed_size,
            uncompressed_size = uncompressed_size,
            local_offset = local_offset,
        }
        local local_result = validate_local_header(bytes, entry)
        if not local_result.ok then return local_result end
        for _, previous in ipairs(entries) do
            if previous.path == entry.path then
                return failure("archive contains duplicate normalized path: " .. entry.path)
            end
            local previous_base = previous.path:gsub("/$", "")
            local entry_base = entry.path:gsub("/$", "")
            if previous_base == entry_base and previous.directory ~= entry.directory then
                return failure("archive path is both a file and a directory: " .. entry_base)
            end
            if not previous.directory and entry.path:sub(1, #previous.path + 1) == previous.path .. "/" then
                return failure("archive file is used as a parent directory: " .. previous.path)
            end
            if not entry.directory and previous.path:sub(1, #entry.path + 1) == entry.path .. "/" then
                return failure("archive file is used as a parent directory: " .. entry.path)
            end
        end
        entries[#entries + 1] = entry
        cursor = cursor + record_size
    end
    if cursor ~= central_offset + central_size + 1 then
        return failure("archive central directory has trailing records")
    end
    return { ok = true, entries = entries, expanded_bytes = expanded_bytes, entry_count = #entries }
end

local function read_mounted(fs, mountpoint, entry)
    local path = mountpoint .. "/" .. entry.path
    local bytes, read_error = fs.read(path)
    if type(bytes) ~= "string" then
        return failure(string.format("could not read archive entry %s: %s", entry.path,
            tostring(read_error or "unknown read error")))
    end
    if #bytes ~= entry.uncompressed_size then
        return failure(string.format("archive entry %s expanded to %d bytes; metadata says %d",
            entry.path, #bytes, entry.uncompressed_size))
    end
    return { ok = true, bytes = bytes }
end

local function mount_bytes(fs, bytes, archive_name, mountpoint)
    local ok, file_data = pcall(fs.new_file_data, bytes, archive_name)
    if not ok or not file_data then
        return nil, "could not create an in-memory archive"
    end
    if not fs.mount(file_data, archive_name, mountpoint, false) then
        return nil, "LÖVE could not mount the validated archive"
    end
    return file_data
end

local function unmount(fs, file_data)
    if file_data and not fs.unmount(file_data) then
        return failure("LÖVE could not unmount the temporary archive")
    end
    return { ok = true }
end

local function inspect_level(fs, bytes, archive_name, mountpoint, parsed, matches, counters)
    local file_data, mount_error = mount_bytes(fs, bytes, archive_name, mountpoint)
    if not file_data then return failure(mount_error) end
    local result
    local nested_bytes
    local ok, raised = pcall(function()
        for _, entry in ipairs(parsed.entries) do
            counters.scanned = counters.scanned + 1
            if not entry.directory then
                counters.regular = counters.regular + 1
                local content = read_mounted(fs, mountpoint, entry)
                assert(content.ok, content.error)
                if zip_signature(content.bytes) then
                    counters.nested_archives = counters.nested_archives + 1
                    if nested_bytes then
                        assert(false, "archive contains more than one nested ZIP")
                    end
                    nested_bytes = content.bytes
                else
                    local candidate = matches(entry.path, content.bytes)
                    if candidate and candidate.ok then
                        counters.matches = counters.matches + 1
                        if not result then
                            result = { validation = candidate, entry = entry }
                        end
                    end
                end
            end
        end
    end)
    local unmount_result = unmount(fs, file_data)
    if not ok then
        local message = "archive validation failed: " .. tostring(raised)
        if not unmount_result.ok then message = message .. "; " .. unmount_result.error end
        return failure(message)
    end
    if not unmount_result.ok then return unmount_result end
    return { ok = true, selected = result, nested_bytes = nested_bytes }
end

function RomArchive.select(bytes, matches, fs, archive_name)
    if type(matches) ~= "function" then return failure("archive content matcher is missing") end
    fs = fs or {
        new_file_data = love.filesystem.newFileData,
        mount = love.filesystem.mount,
        unmount = love.filesystem.unmount,
        read = love.filesystem.read,
    }
    archive_name = archive_name or "ffa-import.zip"
    local outer = RomArchive.inspect(bytes)
    if not outer.ok then return outer end
    local counters = { scanned = 0, regular = 0, matches = 0, nested_archives = 0 }
    local outer_result = inspect_level(fs, bytes, archive_name, "ffa_rom_outer", outer, matches, counters)
    if not outer_result.ok then return outer_result end
    local selected = outer_result.selected
    local inner_bytes = outer_result.nested_bytes
    if inner_bytes then
        if #bytes + #inner_bytes > RomArchive.MAX_ARCHIVE_BYTES then
            return failure("outer and nested ZIP compressed bytes exceed the combined limit")
        end
        local inner = RomArchive.inspect(inner_bytes)
        if not inner.ok then return failure("nested ZIP is invalid: " .. inner.error) end
        if outer.expanded_bytes + inner.expanded_bytes > RomArchive.MAX_EXPANDED_BYTES then
            return failure("outer and nested ZIP expanded bytes exceed the combined limit")
        end
        if outer.entry_count + inner.entry_count > RomArchive.MAX_ENTRIES then
            return failure("outer and nested ZIP entry counts exceed the combined limit")
        end
        local inner_result = inspect_level(fs, inner_bytes, archive_name .. "#nested", "ffa_rom_inner",
            inner, matches, counters)
        if not inner_result.ok then return inner_result end
        if inner_result.nested_bytes then
            return failure("archive contains a ZIP nested more than one level deep")
        end
        if inner_result.selected then
            if selected then
                counters.matches = counters.matches + 1
            else
                selected = inner_result.selected
                selected.nested = true
                selected.archive_bytes = inner_bytes
            end
        end
    end
    local denominator = string.format("scanned %d entries (%d regular), matched %d exact FFA images",
        counters.scanned, counters.regular, counters.matches)
    if counters.matches ~= 1 then
        return failure(denominator .. "; expected exactly one")
    end
    local validation = selected.validation
    validation.path = archive_name .. "#" .. selected.entry.path
    validation.archive_entry = selected.entry.path
    validation.archive_nested = selected.nested == true
    return validation
end

return RomArchive

local RomArchive = require("love.assets.rom_archive")

local function u16(value)
    return string.char(value % 256, math.floor(value / 256) % 256)
end

local function u32(value)
    return string.char(value % 256, math.floor(value / 256) % 256,
        math.floor(value / 65536) % 256, math.floor(value / 16777216) % 256)
end

local function stored_zip(entries)
    local locals, central = {}, {}
    local offset = 0
    for _, item in ipairs(entries) do
        local name, content, declared_size = item[1], item[2], item[3] or #item[2]
        local header = "PK\003\004" .. u16(20) .. u16(0) .. u16(0) .. u16(0) .. u16(0)
            .. u32(0) .. u32(#content) .. u32(declared_size) .. u16(#name) .. u16(0) .. name .. content
        locals[#locals + 1] = header
        central[#central + 1] = "PK\001\002" .. u16(20) .. u16(20) .. u16(0) .. u16(0)
            .. u16(0) .. u16(0) .. u32(0) .. u32(#content) .. u32(declared_size)
            .. u16(#name) .. u16(0) .. u16(0) .. u16(0) .. u16(0) .. u32(0) .. u32(offset)
            .. name
        offset = offset + #header
    end
    local central_bytes = table.concat(central)
    return table.concat(locals) .. central_bytes .. "PK\005\006" .. u16(0) .. u16(0)
        .. u16(#entries) .. u16(#entries) .. u32(#central_bytes) .. u32(offset) .. u16(0)
end

local function mounted_filesystem()
    local mounted = {}
    return {
        new_file_data = function(bytes, name) return { bytes = bytes, name = name } end,
        mount = function(file_data, _, mountpoint)
            mounted[mountpoint] = file_data.bytes
            return true
        end,
        unmount = function(file_data)
            for mountpoint, bytes in pairs(mounted) do
                if bytes == file_data.bytes then mounted[mountpoint] = nil; return true end
            end
            return false
        end,
        read = function() return nil, "missing fixture" end,
        mounted = mounted,
    }
end

local function run()
    local valid_rom = string.rep("R", 0x40000)
    local archive = stored_zip({ { "nested/path/ffa.gb", valid_rom } })
    local filesystem = mounted_filesystem()
    filesystem.read = function(path)
        local mountpoint, entry = path:match("^([^/]+)/(.+)$")
        local bytes = filesystem.mounted[mountpoint]
        if not bytes then return nil, "not mounted" end
        if entry == "nested/path/ffa.gb" then return valid_rom end
        return nil, "missing entry"
    end
    local selected = RomArchive.select(archive, function(_, bytes)
        if bytes == valid_rom then return { ok = true, bytes = bytes } end
        return { ok = false }
    end, filesystem, "bundle.zip")
    assert(selected.ok and selected.archive_entry == "nested/path/ffa.gb",
        selected.error or tostring(selected.archive_entry))

    local duplicate = stored_zip({ { "a.gb", valid_rom }, { "b.gb", valid_rom } })
    filesystem.read = function(path)
        local _, entry = path:match("^([^/]+)/(.+)$")
        if entry == "a.gb" or entry == "b.gb" then return valid_rom end
        return nil, "missing entry"
    end
    local ambiguous = RomArchive.select(duplicate, function(_, bytes)
        if bytes == valid_rom then return { ok = true, bytes = bytes } end
        return { ok = false }
    end, filesystem, "duplicate.zip")
    assert(not ambiguous.ok and ambiguous.error:find("matched 2 exact FFA images", 1, true))

    local unsafe = RomArchive.inspect(stored_zip({ { "../ffa.gb", valid_rom } }))
    assert(not unsafe.ok and unsafe.error:find("traversal", 1, true))
    local oversized = RomArchive.inspect(stored_zip({ { "too-large.bin", "x", RomArchive.MAX_EXPANDED_BYTES + 1 } }))
    assert(not oversized.ok and oversized.error:find("limit", 1, true))
end

return { run = run }

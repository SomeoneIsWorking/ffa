local Props = {}

-- How a model is coloured (data/diorama/voxels/README.md): tile, the game pixel above each voxel
-- column; game, the .vox entries 1..4 as colour numbers 0..3; own, the file's literal colours.
Props.PAINTS = { tile = true, game = true, own = true }

local VOXEL_SIZE = 1 / 16
local MAX_MODEL_AXIS = 256
local MAX_VOXELS = 256 * 256 * 256

local function read_u32(data, offset)
    local a, b, c, d = data:byte(offset + 1, offset + 4)
    if not d then
        return nil
    end
    return a + b * 0x100 + c * 0x10000 + d * 0x1000000
end

local function finite_aligned(value)
    return type(value) == "number" and value == value and math.abs(value) < math.huge
        and value >= 0 and value * 16 == math.floor(value * 16)
end

local function failure(message)
    return nil, message
end

local function parse_voxel_chunk(data, cursor, content_size, model_size, voxels, occupancy, palette)
    local id = data:sub(cursor, cursor + 3)
    local content_start = cursor + 12
    if id == "SIZE" then
        if content_size < 12 then
            return nil, "SIZE chunk is truncated"
        end
        local x = read_u32(data, content_start - 1)
        local y = read_u32(data, content_start + 3)
        local z = read_u32(data, content_start + 7)
        if x < 1 or y < 1 or z < 1 or x > MAX_MODEL_AXIS or y > MAX_MODEL_AXIS
            or z > MAX_MODEL_AXIS then
            return nil, "SIZE chunk declares an invalid model size"
        end
        model_size.x, model_size.y, model_size.z = x, y, z
    elseif id == "XYZI" then
        if content_size < 4 then
            return nil, "XYZI chunk is truncated"
        end
        local count = read_u32(data, content_start - 1)
        if not count or count < 1 or count > MAX_VOXELS or 4 + count * 4 > content_size then
            return nil, "XYZI chunk declares an invalid voxel count"
        end
        local offset = content_start + 4
        for _ = 1, count do
            local x, y, z, color = data:byte(offset, offset + 3)
            if color == 0 then
                return nil, "XYZI uses transparent palette index 0 for a solid voxel"
            end
            local voxel = { x = x, y = y, z = z, color = color }
            voxels[#voxels + 1] = voxel
            occupancy[string.format("%d,%d,%d", x, y, z)] = true
            offset = offset + 4
        end
    elseif id == "RGBA" then
        if content_size < 256 * 4 then
            return nil, "RGBA chunk is truncated"
        end
        for index = 0, 254 do
            local r, g, b, a = data:byte(content_start + index * 4, content_start + index * 4 + 3)
            palette[index + 1] = { r / 255, g / 255, b / 255, a / 255 }
        end
    end
    return true
end

function Props.parse_vox(data, source_path)
    source_path = source_path or "memory"
    if type(data) ~= "string" or #data < 8 or data:sub(1, 4) ~= "VOX " then
        return failure(source_path .. " is not a MagicaVoxel file")
    end
    local cursor = 9
    local model_size = {}
    local voxels = {}
    local occupancy = {}
    local palette = {}
    for index = 1, 256 do
        palette[index] = { 0, 0, 0, 0 }
    end
    local have_size = false
    local have_voxels = false
    local have_palette = false
    while cursor + 11 <= #data do
        local content_size = read_u32(data, cursor + 3)
        if not content_size then
            return failure(source_path .. " has a truncated chunk header")
        end
        local content_end = cursor + 12 + content_size - 1
        if content_end > #data then
            return failure(source_path .. " has a chunk past EOF")
        end
        local id = data:sub(cursor, cursor + 3)
        local parsed, error_message = parse_voxel_chunk(data, cursor, content_size, model_size,
            voxels, occupancy, palette)
        if not parsed then
            return failure(source_path .. " " .. error_message)
        end
        if id == "SIZE" then
            have_size = true
        elseif id == "XYZI" then
            have_voxels = true
        elseif id == "RGBA" then
            have_palette = true
        end
        cursor = content_end + 1
    end
    if not have_size or not have_voxels then
        return failure(source_path .. " has no bounded SIZE/XYZI model")
    end
    if not have_palette then
        return failure(source_path .. " has no RGBA palette")
    end
    for _, voxel in ipairs(voxels) do
        if voxel.x >= model_size.x or voxel.y >= model_size.y or voxel.z >= model_size.z then
            return failure(source_path .. " contains a voxel outside its declared size")
        end
    end
    return {
        source_path = source_path,
        size = model_size,
        voxels = voxels,
        occupancy = occupancy,
        palette = palette,
    }
end

local function document_lines(text)
    local lines = {}
    for raw in text:gmatch("[^\r\n]+") do
        local content = raw:gsub("#.*", ""):match("^%s*(.-)%s*$")
        if content ~= "" then
            local fields = {}
            for field in content:gmatch("%S+") do
                fields[#fields + 1] = field
            end
            lines[#lines + 1] = fields
        end
    end
    return lines
end

function Props.parse_document(text, source_path)
    source_path = source_path or "props"
    if type(text) ~= "string" then
        return failure(source_path .. " is not text")
    end
    local entries = {}
    for line_number, fields in ipairs(document_lines(text)) do
        if #fields < 5 or #fields > 6 or fields[1] ~= "prop" then
            return failure(string.format("%s:%d: prop needs model, x, y, z and an optional paint=", source_path, line_number))
        end
        local paint = "tile"
        if fields[6] then
            paint = fields[6]:match("^paint=(%a+)$")
            if not Props.PAINTS[paint] then
                return failure(string.format("%s:%d: paint must be paint=tile, paint=game or paint=own",
                    source_path, line_number))
            end
        end
        local model_name = fields[2]
        if model_name == "" or model_name:find("[/\\]") or model_name:find("%.") then
            return failure(string.format("%s:%d: prop model must be a bare .vox name", source_path, line_number))
        end
        local position = {}
        for index = 3, 5 do
            local value = tonumber(fields[index])
            if not finite_aligned(value) then
                return failure(string.format("%s:%d: prop coordinates must be finite, non-negative, and 1/16 aligned",
                    source_path, line_number))
            end
            if index == 3 then
                position.x = value
            elseif index == 4 then
                position.y = value
            else
                position.z = value
            end
        end
        entries[#entries + 1] = { model_name = model_name, position = position, paint = paint }
    end
    if #entries == 0 then
        return failure(source_path .. " contains no authored props")
    end
    return { source_path = source_path, entries = entries }
end

function Props.from_filesystem(fs, document_path, models_root)
    local document, document_error = Props.parse_document(fs:read(document_path), document_path)
    if not document then
        return failure(document_error)
    end
    local model_cache = {}
    for _, entry in ipairs(document.entries) do
        local model = model_cache[entry.model_name]
        if not model then
            local model_path = models_root .. "/" .. entry.model_name .. ".vox"
            local parsed, parse_error = Props.parse_vox(fs:read(model_path), model_path)
            if not parsed then
                return failure(parse_error)
            end
            model = parsed
            model_cache[entry.model_name] = model
        end
        entry.model = model
    end
    return { source_path = document.source_path, entries = document.entries }
end

Props.VOXEL_SIZE = VOXEL_SIZE
return Props

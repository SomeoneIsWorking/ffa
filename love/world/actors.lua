local Actors = {}

Actors.ACTOR_IDS = {
    chibidevil = 0x10,
    rabite = 0x11,
    goblin = 0x12,
    mushroom = 0x13,
    jellyfish = 0x14,
    swampman = 0x15,
}

local DIRECTIONS = { east = 0, west = 1, north = 2, south = 3 }

local function failure(message)
    return nil, message
end

local function fields(line)
    local result = {}
    for value in line:gmatch("%S+") do
        result[#result + 1] = value
    end
    return result
end

local function content_lines(text)
    local result = {}
    for raw in text:gmatch("[^\r\n]+") do
        local content = raw:gsub("#.*", ""):match("^%s*(.-)%s*$")
        if content ~= "" then
            result[#result + 1] = fields(content)
        end
    end
    return result
end

local function aligned(value)
    return value and value == value and math.abs(value) < math.huge and value >= 0
        and value * 16 == math.floor(value * 16)
end

function Actors.parse(text, source_path)
    source_path = source_path or "native-actors.txt"
    if type(text) ~= "string" then
        return failure(source_path .. " is not text")
    end
    local entries = {}
    local object_ids = {}
    for line_number, row in ipairs(content_lines(text)) do
        if #row ~= 7 or row[1] ~= "actor" then
            return failure(string.format("%s:%d: actor needs kind, object-id, x, y, z, and direction",
                source_path, line_number))
        end
        local actor_id = Actors.ACTOR_IDS[row[2]]
        if not actor_id then
            return failure(string.format("%s:%d: unsupported native actor kind %s",
                source_path, line_number, row[2]))
        end
        local object_id = tonumber(row[3])
        if not object_id or object_id ~= math.floor(object_id) or object_id < 1 or object_id > 0xFE
            or object_ids[object_id] then
            return failure(string.format("%s:%d: object-id must be unique and within 1..254",
                source_path, line_number))
        end
        local position = {}
        for index, coordinate_name in ipairs({ "x", "y", "z" }) do
            local coordinate = tonumber(row[index + 3])
            if not aligned(coordinate) then
                return failure(string.format("%s:%d: actor coordinates must be finite, non-negative, and 1/16 aligned",
                    source_path, line_number))
            end
            position[coordinate_name] = coordinate
        end
        local direction = DIRECTIONS[row[7]]
        if direction == nil then
            return failure(string.format("%s:%d: unsupported actor direction %s",
                source_path, line_number, row[7]))
        end
        object_ids[object_id] = true
        entries[#entries + 1] = {
            kind = row[2],
            actor_id = actor_id,
            object_id = object_id,
            position = position,
            direction = row[7],
            direction_index = direction,
        }
    end
    if #entries == 0 then
        return failure(source_path .. " contains no authored actors")
    end
    if #entries > 8 then
        return failure(source_path .. " exceeds the eight FFA NPC runtime slots")
    end
    return { source_path = source_path, entries = entries }
end

function Actors.from_filesystem(fs, path)
    return Actors.parse(fs:read(path), path)
end

return Actors

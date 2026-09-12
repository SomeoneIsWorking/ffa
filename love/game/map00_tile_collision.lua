local Collision = {}
Collision.__index = Collision

local function failure(message)
    return { ok = false, error = message }
end

local function clamp(value, low, high)
    return math.max(low, math.min(high, value))
end

local function byte(value)
    return type(value) == "number" and value >= 0 and value <= 0xFF and value == math.floor(value)
end

local function band(left, right)
    local result, bit = 0, 1
    for _ = 0, 15 do
        if left % 2 == 1 and right % 2 == 1 then result = result + bit end
        left, right, bit = math.floor(left / 2), math.floor(right / 2), bit * 2
    end
    return result
end

function Collision.new(decoded, room_x, room_z)
    local result = setmetatable({ attributes = {}, rooms = {}, room_x = -1, room_z = -1,
        error = nil }, Collision)
    if type(decoded) ~= "table" or type(decoded.metatile_attributes) ~= "table"
        or type(decoded.rooms) ~= "table" then
        result.error = "map $00 collision data is missing"
    elseif #decoded.metatile_attributes == 0 then
        result.error = "map $00 metatile attributes are missing"
    elseif type(room_x) ~= "number" or type(room_z) ~= "number"
        or room_x < 0 or room_x >= 16 or room_z < 0 or room_z >= 16
        or room_x ~= math.floor(room_x) or room_z ~= math.floor(room_z) then
        result.error = "map $00 collision room is outside the decoded map"
    else
        for _, attributes in ipairs(decoded.metatile_attributes) do
            if type(attributes) ~= "number" or attributes < 0 or attributes > 0xFFFF
                or attributes ~= math.floor(attributes) then
                result.error = "map $00 collision attribute is invalid"
                break
            end
            result.attributes[#result.attributes + 1] = attributes
        end
        if not result.error then
            for index = 1, 256 do
                local room = decoded.rooms[index]
                if type(room) ~= "table" or #room ~= 80 then
                    result.error = string.format("map $00 collision room %d has the wrong tile count", index - 1)
                    break
                end
                for tile_index, metatile in ipairs(room) do
                    if type(metatile) ~= "number" or metatile ~= math.floor(metatile)
                        or metatile < 0 or metatile >= #result.attributes then
                        result.error = string.format("map $00 collision room %d names an invalid metatile at %d",
                            index - 1, tile_index - 1)
                        break
                    end
                end
                if result.error then break end
                result.rooms[index] = room
            end
        end
        if not result.error and #result.rooms ~= 256 then
            result.error = "map $00 collision room count is not 256"
        end
        result.room_x, result.room_z = room_x, room_z
    end
    return result
end

function Collision:attribute_at(d, e)
    if self.error then return 0 end
    local bounded_d = clamp(d, 0, 0x0F)
    local bounded_e = clamp(e, 0, 0x13)
    local room = self.rooms[self.room_z * 16 + self.room_x + 1]
    local metatile = room[math.floor(bounded_d / 2) * 10 + math.floor(bounded_e / 2) + 1]
    return self.attributes[metatile + 1] or 0
end

local function parity(value)
    return value % 2 == 1
end

function Collision:_door_path(context, d, e)
    local e1 = e + 1
    if context % 4 ~= 0 then
        if (((math.floor(context / 128) % 2) + d) % 2) ~= 0 then return false end
        local e2 = context % 2 ~= 0 and e1 + 1 or e1 - 1
        return self:attribute_at(d, e2) % 16 >= 8
    end
    if e1 % 2 ~= 0 then return false end
    return self:attribute_at(d, e1) % 16 >= 8
end

function Collision:_land(attributes, context, d, e)
    local land_bits = attributes % 0x40
    if land_bits == 0 then return self:_door_path(context, d, e) end
    if land_bits == 0x30 then return true end
    if attributes % 0x40 < 0x20 then return parity(d * e) end
    if attributes % 0x20 >= 0x10 then return true end
    return parity((d + 1) * e)
end

function Collision:_water(attributes, d)
    local water_bits = math.floor(attributes / 0x40) % 4
    if water_bits == 0 then return false end
    if water_bits < 2 then return parity(d) end
    if attributes % 0x80 >= 0x40 then return true end
    return parity(d + 1)
end

function Collision:_check(flags, context, attributes, d, e)
    local mode = flags % 8
    if mode == 0 then return { ok = true, allowed = true, reason = "no_collision_mode" } end
    if mode == 1 then return { ok = true, allowed = self:_land(attributes, context, d, e), reason = "land" } end
    if mode == 2 then return { ok = true, allowed = attributes % 0x200 >= 0x100, reason = "mode_2" } end
    if mode == 3 then return { ok = true, allowed = attributes % 0x800 >= 0x400, reason = "air" } end
    if mode == 4 then return { ok = true, allowed = attributes % 0x400 >= 0x200, reason = "mode_4" } end
    if mode == 5 then return { ok = true, allowed = self:_water(attributes, d), reason = "water" } end
    return { ok = true, allowed = false, reason = "blocked_collision_mode" }
end

function Collision:projectile_allows(flags, source_tile)
    if self.error then return failure(self.error) end
    local valid_tile = type(source_tile) == "table" and type(source_tile.x) == "number"
        and type(source_tile.y) == "number" and source_tile.x >= -2 and source_tile.x <= 0xFF
        and source_tile.y >= -2 and source_tile.y <= 0xFF
        and source_tile.x == math.floor(source_tile.x) and source_tile.y == math.floor(source_tile.y)
    if not byte(flags) or not valid_tile then
        return failure("map $00 projectile collision requires source tile coordinates")
    end
    local mode = flags % 8
    if flags - flags % 16 ~= 0x40 and mode == 0 then
        return { ok = true, allowed = true, reason = "no_collision_mode", source_tile = source_tile }
    end
    local result = self:_check(flags, flags, self:attribute_at(source_tile.y, source_tile.x),
        source_tile.y, source_tile.x)
    result.source_tile = source_tile
    result.attributes = self:attribute_at(source_tile.y, source_tile.x)
    result.projectile_class = flags - flags % 16
    return result
end

function Collision:object_allows(flags, context, source_tile)
    if self.error then return failure(self.error) end
    local valid_tile = type(source_tile) == "table" and type(source_tile.x) == "number"
        and type(source_tile.y) == "number" and source_tile.x >= -2 and source_tile.x <= 0xFF
        and source_tile.y >= -2 and source_tile.y <= 0xFF
        and source_tile.x == math.floor(source_tile.x) and source_tile.y == math.floor(source_tile.y)
    if not byte(flags) or not byte(context) or not valid_tile then
        return failure("map $00 object collision requires source tile coordinates and byte flags")
    end
    local d, e = source_tile.y + 1, source_tile.x
    local attributes = band(self:attribute_at(d, e), self:attribute_at(d, e + 1))
    local result = self:_check(flags, context, attributes, d, e)
    result.source_tile, result.attributes = source_tile, attributes
    return result
end

return Collision

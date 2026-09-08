local Player = {}

Player.TILE_BYTES = 16
Player.PLAYER_GRAPHICS_OFFSET = 0x21A40
Player.PLAYER_TILE_COUNT = 0xCC
Player.METASPRITE_TABLE_OFFSET = 0x4752
Player.TILE_ORDER_TABLE_OFFSET = 0x475E
Player.DIRECTION_COUNT = 4
Player.WALKING_ANIMATION_OFFSET = 0x10
Player.MOOGLE_ANIMATION_OFFSET = 0xC0
Player.MOOGLE_TILE_FIRST = 0x9C
Player.MOOGLE_TILE_LAST = 0xB3

local function failure(message)
    return nil, message
end

local function read_byte(rom, offset)
    return rom:byte(offset + 1)
end

function Player.decode_tile(rom, source_tile)
    if type(rom) ~= "string" or source_tile < 0 or source_tile >= Player.PLAYER_TILE_COUNT then
        return failure(string.format("player tile $%02x is outside $00..$%02x", source_tile,
            Player.PLAYER_TILE_COUNT - 1))
    end
    local source = Player.PLAYER_GRAPHICS_OFFSET + source_tile * Player.TILE_BYTES
    if source + Player.TILE_BYTES > #rom then
        return failure(string.format("ROM has %d bytes; player tile $%02x is out of bounds", #rom, source_tile))
    end
    local pixels = {}
    for row = 0, 7 do
        local low = read_byte(rom, source + row * 2)
        local high = read_byte(rom, source + row * 2 + 1)
        for column = 0, 7 do
            local bit = 7 - column
            local high_bit = math.floor(high / (2 ^ bit)) % 2
            local low_bit = math.floor(low / (2 ^ bit)) % 2
            pixels[row * 8 + column + 1] = high_bit * 2 + low_bit
        end
    end
    return { pixels = pixels, source_tile = source_tile, rom_offset = source }
end

function Player.animation_index(direction, walking, moogle)
    if direction < 0 or direction >= Player.DIRECTION_COUNT then
        return -1
    end
    return direction * 4 + (walking and Player.WALKING_ANIMATION_OFFSET or 0)
        + (moogle and Player.MOOGLE_ANIMATION_OFFSET or 0)
end

function Player.decode_pose(rom, direction, walking, moogle)
    local animation = Player.animation_index(direction, walking, moogle)
    if animation < 0 then
        return failure("player direction is outside 0..3")
    end
    local order = Player.TILE_ORDER_TABLE_OFFSET + (animation % 4) * 0x100
        + animation - animation % 4
    if order + 4 > #rom then
        return failure(string.format("ROM has %d bytes; player tile-order entry is out of bounds", #rom))
    end
    local source_tiles = {}
    local tiles = {}
    for destination = 0, 3 do
        local source_tile = read_byte(rom, order + destination)
        if source_tile == 0xFF then
            return failure(string.format("player pose $%02x suppresses tile %d", animation, destination))
        end
        if moogle and (source_tile < Player.MOOGLE_TILE_FIRST or source_tile > Player.MOOGLE_TILE_LAST) then
            return failure(string.format("Moogle pose $%02x source tile $%02x is outside $%02x..$%02x",
                animation, source_tile, Player.MOOGLE_TILE_FIRST, Player.MOOGLE_TILE_LAST))
        end
        local tile, tile_error = Player.decode_tile(rom, source_tile)
        if not tile then
            return nil, tile_error
        end
        source_tiles[#source_tiles + 1] = source_tile
        tiles[#tiles + 1] = tile.pixels
    end
    local metasprite = Player.METASPRITE_TABLE_OFFSET + direction * 3
    if metasprite + 3 > #rom then
        return failure("player metasprite entry is out of bounds")
    end
    return {
        direction = direction,
        walking = walking,
        moogle = moogle,
        animation = animation,
        tile_order_offset = order,
        source_tiles = source_tiles,
        tiles = tiles,
        metasprite = {
            rom_offset = metasprite,
            attr_left = read_byte(rom, metasprite),
            attr_right = read_byte(rom, metasprite),
            tile_left = read_byte(rom, metasprite + 1),
            tile_right = read_byte(rom, metasprite + 2),
        },
    }
end

function Player.decode_pose_set(rom)
    if type(rom) ~= "string" then
        return failure("FFA ROM must be a byte string")
    end
    local poses = {}
    for moogle_index = 0, 1 do
        for walking_index = 0, 1 do
            for direction = 0, Player.DIRECTION_COUNT - 1 do
                local moogle = moogle_index == 1
                local walking = walking_index == 1
                local pose, pose_error = Player.decode_pose(rom, direction, walking, moogle)
                if not pose then
                    return nil, pose_error
                end
                poses[#poses + 1] = pose
            end
        end
    end
    return { poses = poses }
end

return Player

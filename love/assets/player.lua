local Tile2bpp = require("love.assets.tile_2bpp")
local StatusPalette = require("love.render.status_palette")

local Player = {}

Player.TILE_BYTES = Tile2bpp.TILE_BYTES
Player.PLAYER_GRAPHICS_OFFSET = 0x21A40
Player.PLAYER_TILE_COUNT = 0xCC
Player.METASPRITE_TABLE_OFFSET = 0x4752
Player.TILE_ORDER_TABLE_OFFSET = 0x475E
Player.DIRECTION_COUNT = 4
Player.WALKING_ANIMATION_OFFSET = 0x10
Player.MOOGLE_ANIMATION_OFFSET = 0xC0
Player.MOOGLE_TILE_FIRST = 0x9C
Player.MOOGLE_TILE_LAST = 0xB3
-- The base offsets getModifiedPlayerState 01:495D and playerDamagedEffect 01:4B4D hand the sprite loader.
-- The swing poses are the high nibble of an attack record's control byte (call_01_5d98).
Player.SPECIAL_TILE_ORDER_BASE = { hurt = 0x20, minecart = 0xA0, down = 0xB0,
    swing_40 = 0x40, swing_50 = 0x50, swing_60 = 0x60, swing_70 = 0x70, swing_90 = 0x90 }
Player.FORM_TILE_ORDER_BASE = {
    chocobo = 0x100,
    chocobot = 0x120,
    chocoboat = 0x140,
}
-- bank00 setDarkGraphicEffect $01f4-$0203 and removeDarkGraphicEffect $0204-$0213 each write a
-- palette register from a `ld A, nn` immediate; these are those four operand bytes. love/render/
-- status_palette.lua owns what the registers mean, so this owner only reads them.
Player.DARK_PALETTE_OPERANDS = {
    dark_background = 0x01F5,
    dark_object = 0x01FA,
    normal_background = 0x0205,
    normal_object = 0x020A,
}
local DARK_PALETTE_OPERAND_LIST = { 0x01F5, 0x01FA, 0x0205, 0x020A }
Player.DARK_PALETTE_OPERAND_COUNT = #DARK_PALETTE_OPERAND_LIST
Player.DARK_PALETTE_OPERAND_LAST = DARK_PALETTE_OPERAND_LIST[#DARK_PALETTE_OPERAND_LIST]
Player.POSE_SET_SIZE = 16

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
    local pixels = assert(Tile2bpp.decode(rom, source))
    return { pixels = pixels, source_tile = source_tile, rom_offset = source }
end

function Player.animation_index(direction, walking, moogle)
    if direction < 0 or direction >= Player.DIRECTION_COUNT then
        return -1
    end
    return direction * 4 + (walking and Player.WALKING_ANIMATION_OFFSET or 0)
        + (moogle and Player.MOOGLE_ANIMATION_OFFSET or 0)
end

-- decode_pose_set orders its array Moogle-outermost, then walking, then direction, which is the
-- reverse of how bank01 $491a forms wPlayerAnimation. This maps one to the other and refuses any
-- value the sprite routine could not have formed, rather than indexing a guessed slot.
function Player.pose_set_index(animation)
    if type(animation) ~= "number" or animation ~= math.floor(animation) then
        return nil
    end
    local direction = (animation % 0x10) / 4
    local walking = math.floor(animation / 0x10) % 2 == 1
    local moogle = math.floor(animation / 0x80) % 2 == 1
    if animation ~= Player.animation_index(direction, walking, moogle) then
        return nil
    end
    return (moogle and 8 or 0) + (walking and 4 or 0) + direction + 1
end

-- The player's two 8x16 OAM columns: playerMetaspriteTable 01:$4752 gives each direction's attributes
-- byte and the left and right OAM tile numbers into the four VRAM slots the tile order filled.
local function oam_columns(rom, direction, vram)
    local metasprite = Player.METASPRITE_TABLE_OFFSET + direction * 3
    if metasprite + 3 > #rom then
        return failure("player metasprite entry is out of bounds")
    end
    local attributes, left, right = rom:byte(metasprite + 1, metasprite + 3)
    local tiles = {}
    for _, tile in ipairs({ left, right }) do
        local top, bottom = Tile2bpp.obj16_pair(tile)
        if not vram[top + 1] or not vram[bottom + 1] then
            return failure(string.format("player metasprite tile $%02x addresses an unloaded VRAM slot", tile))
        end
        tiles[#tiles + 1] = Tile2bpp.stack(vram[top + 1], vram[bottom + 1])
    end
    return { tiles = tiles, attr = attributes,
        metasprite = { rom_offset = metasprite, tile_left = left, tile_right = right } }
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
    -- bank00 setFrameForObject $0828-$0889 picks one of a row's four three-byte metasprite entries
    -- and setMetaspriteForObject $088a-$08a9 copies that entry's FIRST byte into C and then stores
    -- C in both sprite attribute bytes of the object's shadow OAM, so the byte is the OAM
    -- attributes field itself. Bit 5 ($20) is the DMG X flip: the east row is $20 02 00, so east also
    -- swaps the columns; the west, north and south rows are $00 00 02. love/render/sprite_geometry.lua
    -- owns what the bit means, so this owner only decodes the byte, exactly as love/assets/npc.lua does.
    local columns, columns_error = oam_columns(rom, direction, tiles)
    if not columns then
        return nil, columns_error
    end
    return {
        direction = direction,
        walking = walking,
        moogle = moogle,
        animation = animation,
        tile_order_offset = order,
        source_tiles = source_tiles,
        tiles = columns.tiles,
        attr = columns.attr,
        metasprite = columns.metasprite,
    }
end

function Player.decode_form_pose(rom, form, direction, walking)
    local base = Player.FORM_TILE_ORDER_BASE[form] or Player.SPECIAL_TILE_ORDER_BASE[form]
    if not base then
        return failure("player form has no source tile-order page")
    end
    if type(direction) ~= "number" or direction < 0 or direction >= Player.DIRECTION_COUNT then
        return failure("player form direction is outside 0..3")
    end
    local order = Player.TILE_ORDER_TABLE_OFFSET + base + direction * 4 + (walking and 0x10 or 0)
    if order + 4 > #rom then
        return failure(string.format("ROM has %d bytes; player form tile-order entry is out of bounds", #rom))
    end
    local source_tiles, tiles = {}, {}
    for destination = 0, 3 do
        local source_tile = read_byte(rom, order + destination)
        if source_tile == 0xFF then
            return failure(string.format("player form %s suppresses tile %d", form, destination))
        end
        local tile, tile_error = Player.decode_tile(rom, source_tile)
        if not tile then
            return nil, tile_error
        end
        source_tiles[#source_tiles + 1] = source_tile
        tiles[#tiles + 1] = tile.pixels
    end
    local columns, columns_error = oam_columns(rom, direction, tiles)
    if not columns then
        return nil, columns_error
    end
    return { form = form, direction = direction, walking = walking, tile_order_offset = order,
        source_tiles = source_tiles, tiles = columns.tiles, attr = columns.attr, metasprite = columns.metasprite }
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
    local special = {}
    for name in pairs(Player.SPECIAL_TILE_ORDER_BASE) do
        special[name] = { poses = {} }
        for direction = 0, Player.DIRECTION_COUNT - 1 do
            local pose, pose_error = Player.decode_form_pose(rom, name, direction, false)
            if not pose then return nil, pose_error end
            special[name].poses[direction + 1] = pose
        end
    end
    local forms = {}
    for form in pairs(Player.FORM_TILE_ORDER_BASE) do
        local form_poses = {}
        for walking_index = 0, 1 do
            for direction = 0, Player.DIRECTION_COUNT - 1 do
                local pose, pose_error = Player.decode_form_pose(rom, form, direction, walking_index == 1)
                if not pose then
                    return nil, pose_error
                end
                form_poses[#form_poses + 1] = pose
            end
        end
        forms[form] = { poses = form_poses }
    end
    return { poses = poses, forms = forms, special = special,
        palette = StatusPalette.from_rom(rom, Player.DARK_PALETTE_OPERANDS) }
end

return Player

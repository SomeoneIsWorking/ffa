local MapArt = require("love.assets.map_art")
local MapCollision = require("love.assets.map_collision")
local MapHeader = require("love.assets.map_header")
local Npc = require("love.assets.npc")
local Player = require("love.assets.player")
local Projectile = require("love.assets.projectile")
local Tile2bpp = require("love.assets.tile_2bpp")

local Selftest = {}

local ROM_BYTES = 0x34000
local TILE_BYTES = string.char(0x80, 0x01) .. string.rep("\0", 14)

local function rom_builder()
    local bytes = {}
    for index = 1, ROM_BYTES do bytes[index] = "\0" end
    local builder = {}
    function builder.put(bank, address, values)
        local offset = MapHeader.bank_offset(bank, address)
        for index, value in ipairs(values) do bytes[offset + index] = string.char(value) end
    end
    function builder.text()
        return table.concat(bytes)
    end
    return builder
end

local function word(value)
    return value % 0x100, math.floor(value / 0x100)
end

local function header_bytes(graphics, table_bank)
    local graphics_low, graphics_high = word(graphics)
    return { graphics_low, graphics_high, 0, 0x00, 0x41, 3, table_bank, 0x00, 0x40 }
end

local function repeated(value, count)
    local values = {}
    for index = 1, count do values[index] = value end
    return values
end

-- Map $00 is a 2x1 RLE map in bank $05; map $01 a 1x1 templated map in bank $06. Both share the
-- metatile table at 08:4100 and the tileset at 0b:4100.
local function synthetic_rom(graphics)
    local rom = rom_builder()
    rom.put(MapHeader.BANK, MapHeader.ADDRESS, header_bytes(graphics, 0x05))
    rom.put(MapHeader.BANK, MapHeader.ADDRESS + MapHeader.BYTES, header_bytes(graphics, 0x06))
    rom.put(MapHeader.BANK, 0x4100, { 0, 1, 2, 3, 0x34, 0x12, 3, 2, 1, 0, 0, 0, 4, 0, 0, 0, 0, 0 })
    local tiles = { string.rep("\0", 16), string.rep(string.char(0xFF, 0), 8), string.rep(string.char(0, 0xFF), 8),
        string.rep(string.char(0xFF, 0xFF), 8), TILE_BYTES }
    local graphics_bank = graphics < 0x4000 and 0x0C or 0x0B
    rom.put(graphics_bank, 0x4100, { table.concat(tiles):byte(1, -1) })

    rom.put(0x05, 0x4000, { MapHeader.ENCODING_RLE, 3, 1, 2, 0x00, 0x50, 0x00, 0x41, 0x00, 0x50, 0x00, 0x42 })
    local first_room = { 0x82 }
    for index = 2, 78 do first_room[index] = 0x01 end
    rom.put(0x05, 0x4100, first_room)
    -- 27 runs of three make 81 metatiles; the room keeps the first 80.
    rom.put(0x05, 0x4200, repeated(0x80, 27))

    local templated = { MapHeader.ENCODING_TEMPLATED, 3, 1, 1, 0x00, 0x41 }
    for index = 1, MapHeader.DOOR_TILE_BYTES do templated[#templated + 1] = 0 end
    -- Door pair ((1 & 3) * 4 + 4 - 2) * 2 = 12 is the north door with type 1.
    templated[6 + 12 + 1], templated[6 + 12 + 2] = 1, 2
    for _, value in ipairs({ 0x00, 0x50, 0x00, 0x42 }) do templated[#templated + 1] = value end
    rom.put(0x06, 0x4000, templated)
    rom.put(0x06, 0x4100, repeated(0x80, 27))
    rom.put(0x06, 0x4200, { 0x80, 0x80, 0x01, 0x80, 0x02, 0x23, 0xFF })
    return rom
end

local function expect_failure(fragment, result, message)
    assert(not result and type(message) == "string" and message:find(fragment, 1, true),
        message or ("malformed map decoded: " .. fragment))
end

local function check_tile_decoders()
    local tile, tile_error = Tile2bpp.decode(TILE_BYTES, 0)
    assert(tile and not tile_error and #tile == 64 and tile[1] == 1 and tile[8] == 2
        and tile[2] == 0 and tile[64] == 0)
    assert(not Tile2bpp.decode(TILE_BYTES, 1))
    assert(not Tile2bpp.decode("", 0))
    assert(not Tile2bpp.decode(TILE_BYTES, -1))
    local npc_tile = assert(Npc.decode_tile({ graphics = { bytes = TILE_BYTES, tile_count = 1 } }, 0))
    local projectile_tile = assert(Projectile.decode_tile({ graphics = { bytes = TILE_BYTES, tile_count = 1 } }, 0))
    assert(npc_tile.pixels[1] == 1 and npc_tile.pixels[8] == 2
        and projectile_tile.pixels[1] == 1 and projectile_tile.pixels[8] == 2)
end

local function check_synthetic_maps()
    local builder = synthetic_rom(0x4100)
    local rom = builder.text()
    local rle = assert(MapCollision.decode(rom, 0x00))
    assert(rle.width == 2 and rle.height == 1 and rle.metatile_attributes[1] == 0x1234 and #rle.rooms == 2)
    local first, second = rle.rooms[1], rle.rooms[2]
    assert(#first == 80 and first[1] == 2 and first[3] == 2 and first[4] == 1 and first[80] == 1)
    assert(#second == 80 and second[1] == 0 and second[80] == 0)

    local templated = assert(MapCollision.decode(rom, 0x01))
    local room = templated.rooms[1]
    assert(#room == 80 and room[5] == 1 and room[6] == 2 and room[2 * 10 + 3 + 1] == 2)
    assert(room[1] == 0 and room[75] == 0 and room[76] == 0 and room[40] == 0 and room[50] == 0)

    local art, art_error = MapArt.decode(rom, rle)
    assert(art and not art_error and art.rooms == rle.rooms and art.metatile_count == 3 and art.width == 2
        and #art.metatiles == 3 and #art.metatiles[1] == 256)
    for y = 0, 15 do
        for x = 0, 15 do
            local expected = math.floor(y / 8) * 2 + math.floor(x / 8)
            assert(art.metatiles[1][y * 16 + x + 1] == expected)
            assert(art.metatiles[2][y * 16 + x + 1] == 3 - expected)
        end
    end
    assert(art.metatiles[3][1] == 1 and art.metatiles[3][8] == 2 and art.metatiles[3][2] == 0)
    assert(MapArt.room(art, 1, 0) == second and MapArt.room(art, 2, 0) == nil and MapArt.room(art, 0, 1) == nil)

    -- A graphics word below $4000 selects bank $0c with $4000 added.
    local bank_c = synthetic_rom(0x0100).text()
    local bank_c_art = assert(MapArt.decode(bank_c, assert(MapCollision.decode(bank_c, 0x00))))
    assert(bank_c_art.metatiles[1][9] == 1 and bank_c_art.metatiles[1][129] == 2)

    expect_failure("is not one of", MapHeader.decode(rom, MapHeader.MAP_COUNT))
    expect_failure("header is outside the ROM", MapCollision.decode("", 0x00))
    expect_failure("has no room (2,0)", MapCollision.room_tiles(rom, rle.header, 2, 0))
    expect_failure("decoded collision", MapArt.decode(rom, {}))
    expect_failure("graphics bank or the ROM", MapArt.decode(rom:sub(1, MapHeader.bank_offset(0x0B, 0x4100) + 15), rle))
    builder.put(0x05, 0x4200, { 0x05 })
    expect_failure("outside its table", MapCollision.decode(builder.text(), 0x00))
    builder.put(0x06, 0x4204, { 0x02, 0x0A })
    expect_failure("outside the room", MapCollision.decode(builder.text(), 0x01))
end

local function check_real_rom(real_rom)
    for map = 0, MapHeader.MAP_COUNT - 1 do
        local collision, collision_error = MapCollision.decode(real_rom, map)
        if map == 0x07 then
            -- The title map's table names rooms it never loads; only room (1,1) is real.
            assert(not collision and collision_error:find("outside its table", 1, true))
        else
            assert(collision, collision_error)
            local art = assert(MapArt.decode(real_rom, collision))
            assert(art.rooms == collision.rooms and art.metatile_count == #collision.metatile_attributes
                and #art.rooms == art.width * art.height)
            for _, pixels in ipairs(art.metatiles) do
                assert(#pixels == 256)
                for _, color in ipairs(pixels) do assert(color >= 0 and color <= 3 and color == math.floor(color)) end
            end
        end
    end
    local overworld = assert(MapHeader.decode(real_rom, 0x00))
    local topple = assert(MapHeader.decode(real_rom, 0x0E))
    assert(overworld.width == 16 and overworld.height == 16 and topple.width == 8 and topple.height == 8
        and topple.encoding == MapHeader.ENCODING_RLE)
    local player = assert(Player.decode_tile(real_rom, 0))
    local shared = assert(Tile2bpp.decode(real_rom, Player.PLAYER_GRAPHICS_OFFSET))
    for index = 1, 64 do assert(player.pixels[index] == shared[index]) end
    local rabite = assert(Npc.decode_actor_definition(real_rom, Npc.TARGET_ACTOR_ID))
    assert(Npc.decode_tile(rabite, 0))
    local projectile = assert(Projectile.decode_definition(real_rom, 0))
    if projectile.graphics.tile_count > 0 then assert(Projectile.decode_tile(projectile, 0)) end
end

function Selftest.run(real_rom)
    check_tile_decoders()
    check_synthetic_maps()
    if real_rom then check_real_rom(real_rom) end
    return true
end

return Selftest

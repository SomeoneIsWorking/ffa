local Collision = require("love.assets.map00_collision")
local Map00Art = require("love.assets.map00_art")
local Npc = require("love.assets.npc")
local Player = require("love.assets.player")
local Projectile = require("love.assets.projectile")
local Tile2bpp = require("love.assets.tile_2bpp")

local Selftest = {}

local function replace_bytes(rom, offset, bytes)
    return rom:sub(1, offset) .. bytes .. rom:sub(offset + #bytes + 1)
end

local function source(address)
    return { bank = Collision.MAP_HEADER_BANK, cpu_address = address,
        rom_offset = Collision.MAP_HEADER_BANK * 0x4000 + address - 0x4000 }
end

local function expect_failure(rom, collision, fragment)
    local art, message = Map00Art.decode(rom, collision)
    assert(not art and type(message) == "string" and message:find(fragment, 1, true),
        message or "malformed map $00 art decoded successfully")
end

function Selftest.run(real_rom)
    local tile_bytes = string.char(0x80, 0x01) .. string.rep("\0", 14)
    local tile, tile_error = Tile2bpp.decode(tile_bytes, 0)
    assert(tile and not tile_error and #tile == 64 and tile[1] == 1 and tile[8] == 2
        and tile[2] == 0 and tile[64] == 0)
    assert(not Tile2bpp.decode(tile_bytes, 1))
    assert(not Tile2bpp.decode("", 0))
    assert(not Tile2bpp.decode(tile_bytes, -1))
    local npc_tile = assert(Npc.decode_tile({ graphics = { bytes = tile_bytes, tile_count = 1 } }, 0))
    local projectile_tile = assert(Projectile.decode_tile(
        { graphics = { bytes = tile_bytes, tile_count = 1 } }, 0))
    assert(npc_tile.pixels[1] == 1 and npc_tile.pixels[8] == 2
        and projectile_tile.pixels[1] == 1 and projectile_tile.pixels[8] == 2)

    local metatile_address = 0x4100
    local metatile_source = source(metatile_address)
    local rooms = { { 0, 1, 2 } }
    local collision = { metatile_attributes = { 0, 0, 0 }, metatile_source = metatile_source,
        rooms = rooms }
    local graphics_address = 0x4100
    local graphics_offset = 0x0B * 0x4000 + graphics_address - 0x4000
    local rom = string.rep("\0", 0x34000)
    rom = replace_bytes(rom, Collision.MAP_HEADER_OFFSET,
        string.char(0x00, 0x41, 0, 0x00, 0x41, 3) .. string.rep("\0", 5))
    rom = replace_bytes(rom, metatile_source.rom_offset,
        string.char(0, 1, 2, 3, 0, 0, 3, 2, 1, 0, 0, 0, 4, 0, 0, 0, 0, 0))
    rom = replace_bytes(rom, graphics_offset,
        string.rep("\0", 16) .. string.rep(string.char(0xFF, 0), 8)
        .. string.rep(string.char(0, 0xFF), 8)
        .. string.rep(string.char(0xFF, 0xFF), 8) .. tile_bytes)
    local art, art_error = Map00Art.decode(rom, collision)
    assert(art and not art_error and art.rooms == rooms and art.metatile_count == 3
        and #art.metatiles == 3 and #art.metatiles[1] == 256)
    for y = 0, 15 do
        for x = 0, 15 do
            local expected = math.floor(y / 8) * 2 + math.floor(x / 8)
            assert(art.metatiles[1][y * 16 + x + 1] == expected)
            assert(art.metatiles[2][y * 16 + x + 1] == 3 - expected)
        end
    end
    assert(art.metatiles[3][1] == 1 and art.metatiles[3][8] == 2
        and art.metatiles[3][2] == 0)
    assert(not art.rom and not art.raw_bytes and not art.graphics_bytes)

    -- A pointer below $4000 selects bank $0c with $4000 added to its CPU address.
    local bank_c_rom = replace_bytes(rom, Collision.MAP_HEADER_OFFSET, string.char(0, 1))
    bank_c_rom = replace_bytes(bank_c_rom, 0x0C * 0x4000 + 0x100,
        rom:sub(graphics_offset + 1, graphics_offset + 5 * 16))
    local bank_c_art = assert(Map00Art.decode(bank_c_rom, collision))
    assert(bank_c_art.metatiles[1][9] == 1 and bank_c_art.metatiles[1][129] == 2)

    expect_failure("", collision, "header")
    expect_failure(rom, {}, "collision")
    expect_failure(rom:sub(1, metatile_source.rom_offset + 17), collision, "metatile table")
    expect_failure(rom:sub(1, graphics_offset + 15), collision, "graphics bank or the ROM")
    local mismatched = { metatile_attributes = collision.metatile_attributes, rooms = rooms,
        metatile_source = source(0x4200) }
    expect_failure(rom, mismatched, "disagrees")
    local crossing_source = source(0x7FFA)
    local crossing_collision = { metatile_attributes = { 0, 0 }, rooms = rooms,
        metatile_source = crossing_source }
    local crossing_rom = replace_bytes(rom, Collision.MAP_HEADER_OFFSET + 3,
        string.char(0xFA, 0x7F, 2))
    expect_failure(crossing_rom, crossing_collision, "source bank")
    local bad_graphics = replace_bytes(rom, Collision.MAP_HEADER_OFFSET, string.char(0, 0x80))
    expect_failure(bad_graphics, collision, "graphics pointer")
    local crossing_graphics = replace_bytes(rom, Collision.MAP_HEADER_OFFSET,
        string.char(0xF0, 0x7F))
    crossing_graphics = replace_bytes(crossing_graphics, metatile_source.rom_offset,
        string.char(1))
    expect_failure(crossing_graphics, collision, "graphics bank")

    if real_rom then
        local real_collision, collision_error = Collision.decode(real_rom)
        assert(real_collision, collision_error)
        local real_art, real_error = Map00Art.decode(real_rom, real_collision)
        assert(real_art, real_error)
        assert(real_art.rooms == real_collision.rooms
            and real_art.metatile_count == #real_collision.metatile_attributes
            and #real_art.metatiles == real_art.metatile_count)
        local colored = 0
        for _, pixels in ipairs(real_art.metatiles) do
            assert(#pixels == 256)
            for _, color in ipairs(pixels) do
                assert(color >= 0 and color <= 3 and color == math.floor(color))
                if color ~= 0 then colored = colored + 1 end
            end
        end
        assert(colored > 0)
        local player = assert(Player.decode_tile(real_rom, 0))
        local shared = assert(Tile2bpp.decode(real_rom, Player.PLAYER_GRAPHICS_OFFSET))
        for index = 1, 64 do assert(player.pixels[index] == shared[index]) end
        local rabite = assert(Npc.decode_actor_definition(real_rom, Npc.TARGET_ACTOR_ID))
        assert(Npc.decode_tile(rabite, 0))
        local projectile = assert(Projectile.decode_definition(real_rom, 0))
        if projectile.graphics.tile_count > 0 then
            assert(Projectile.decode_tile(projectile, 0))
        end
    end
    return true
end

return Selftest

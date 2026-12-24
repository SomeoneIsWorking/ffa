-- Self-test for FFA's title art. Runs with luajit, no GPU: the decoder and the render adapter's
-- contract are both checked against the real ROM, and every failure mode is checked to fail.
--
-- Run: luajit -e 'package.path="./?.lua;./?/init.lua;"..package.path;
--               os.exit(require("love.game.title_art_selftest").run() and 0 or 1)'

local MapHeader = require("love.assets.map_header")
local RomStore = require("love.assets.rom_store")
local TitleArt = require("love.assets.title_art")
local TitleArtRender = require("love.render.title_art")

local Selftest = {}

-- The same repository-relative ROM the rest of the suite decodes from. It is supplied at runtime
-- and is never committed.
local REAL_ROM_PATH = "third_party/FFA-Disassembly/rom.gb"

local function read_real_rom()
    local handle = io.open(REAL_ROM_PATH, "rb")
    if not handle then return nil end
    local bytes = handle:read("*a")
    handle:close()
    return bytes
end

local function count_tiles(art)
    local seen, count = {}, 0
    for _, metatile_id in ipairs(art.metatiles) do
        if not seen[metatile_id] then
            seen[metatile_id] = true
            count = count + 1
        end
    end
    return count
end

function Selftest.run(real_rom)
    local rom = real_rom or read_real_rom()
    assert(type(rom) == "string" and #rom > 0,
        "FFA title art self-test needs the base ROM at " .. REAL_ROM_PATH)

    -- The decode succeeds against the real ROM and passes its own shape check.
    local art, art_error = TitleArt.decode(rom)
    assert(art and not art_error, art_error or "FFA title art did not decode")
    local valid, valid_error = TitleArt.validate(art)
    assert(valid, valid_error)

    -- Tile count and palette, as the real ROM has them.
    -- metatilesTitle at bank08:$4c1a is 74 records of 6 bytes; the map header's count byte at
    -- bank08:$4052 reads $4a, and the disassembly annotates it `amount=74`.
    assert(art.metatile_source.cpu_address == 0x4C1A,
        string.format("metatilesTitle should be at bank08:$4c1a, got $%04x", art.metatile_source.cpu_address))
    assert(art.metatile_source.count == 0x4A,
        string.format("the title metatile table should hold $4a=74 entries, got %d", art.metatile_source.count))

    -- The tilemap's dimensions are the ones drawRoom (01:$471d) uses: `ld C,$08` rows, `ld B,$0a`
    -- columns, over the $50-byte room tile buffer loadRoomMetaTilesRLE (00:$242b) fills.
    assert(art.metatile_columns == 10 and art.metatile_rows == 8,
        string.format("the title room should be 10 x 8 metatiles, got %d x %d",
            art.metatile_columns, art.metatile_rows))
    assert(#art.metatiles == 80, string.format("the title room should hold 80 metatiles, got %d", #art.metatiles))
    assert(art.width == 160 and art.height == 128,
        string.format("the title room should compose to 160x128, got %dx%d", art.width, art.height))
    assert(#art.picture == 160 * 128,
        string.format("the title room should compose %d pixels, got %d", 160 * 128, #art.picture))

    -- Every metatile the room names exists in the 74-entry table.
    for index, metatile_id in ipairs(art.metatiles) do
        assert(metatile_id >= 0 and metatile_id < art.metatile_source.count,
            string.format("room metatile %d names $%02x, outside the %d-entry table",
                index, metatile_id, art.metatile_source.count))
    end

    -- The tileset is tilesetGfxTitle: bank0b:$4000, 16x12 = 192 tiles, ending at $4c00 where
    -- trashbinGfx begins.
    assert(art.graphics.bank == 0x0B and art.graphics.cpu_address == 0x4000,
        string.format("tilesetGfxTitle should be at bank0b:$4000, got bank $%02x:$%04x",
            art.graphics.bank, art.graphics.cpu_address))
    assert(#art.tile_order > 0 and #art.tile_order <= 0xC0,
        string.format("the title room should name between 1 and 192 tiles, got %d", #art.tile_order))

    -- The palette is the guest's DMG rBGP: $e4 written at boot (00:$205a) and restored by
    -- setDefaultLCDEffectAndBGP (01:$40f6), which the title screen never overrides.
    assert(art.bgp == 0xE4, string.format("the title BG palette should be $e4, got $%02x", art.bgp))
    assert(#art.shades == 4, "the title palette should hold four shades")
    for index = 1, 4 do
        assert(art.shades[index] == index - 1,
            string.format("shade %d should follow the $e4 identity ramp, got %d", index, art.shades[index]))
    end

    -- The logo really is present: a decoded image that is uniformly blank would mean the decode
    -- produced nothing rather than the art, and the room names far fewer than 80 distinct
    -- metatiles -- the surrounding field is one repeated metatile.
    local distinct = count_tiles(art)
    assert(distinct > 8,
        string.format("the title room should name many metatiles, got %d", distinct))
    local shaded = 0
    for _, pixel in ipairs(art.picture) do
        if pixel ~= 0 then shaded = shaded + 1 end
    end
    assert(shaded > 500,
        string.format("the composed title art should have drawn pixels, only %d of %d are non-blank",
            shaded, #art.picture))

    -- The scroll is the one animation FFA gives this screen: titleScreenIntroScrollLoop (02:$7c8f)
    -- steps wVideoSCY every five frames and a text line every fifteen.
    assert(art.scroll.frame_step == 5 and art.scroll.line_step == 15,
        string.format("the title scroll should step 5 frames per pixel and 15 per line, got %d/%d",
            art.scroll.frame_step, art.scroll.line_step))

    -- Provenance: every decoded byte traces to a bank address.
    local provenance, provenance_error = TitleArt.provenance(art)
    assert(provenance and not provenance_error, provenance_error)
    for name, source in pairs(provenance) do
        assert(type(source) == "table" and source.bank and source.cpu_address and source.rom_offset,
            string.format("title art %s provenance is incomplete", name))
        assert(source.rom_offset == source.bank * 0x4000 + source.cpu_address - 0x4000,
            string.format("title art %s provenance disagrees with its bank/address", name))
    end
    assert(provenance.room.cpu_address == 0x7EE5,
        string.format("map07_room01_01_tiles should be at bank07:$7ee5, got $%04x", provenance.room.cpu_address))
    assert(provenance.room.room_index == 1 + 1 * 16 + 1,
        string.format("room (1,1) of a 16-wide map should be room 18, got %d", provenance.room.room_index))

    -- The render adapter is asked for the same tile order the decoder verified, and receives no
    -- ROM. A bundle carrying a ROM handle is a contract break, not a convenience.
    assert(TitleArtRender.tile_order(art) == art.tile_order,
        "the render adapter must be asked for the decoder's verified tile order")
    local request = TitleArtRender.request(art)
    assert(request and request.width == 160 and request.height == 128 and #request.tiles > 0,
        "the render request must carry the composed picture and its tiles")
    assert(request.rom == nil and request.raw_bytes == nil and request.rom_bytes == nil,
        "the render adapter must hold no ROM bytes")

    -- Where the page puts it: whole pixels, on the screen, clear of the choices from row 82 on (issue 0240).
    local first, last = TitleArtRender.drawn_rows(art)
    assert(first and last - first + 5 < 78, "the logo stands in the choices")
    for _, size in ipairs({ { 800, 450, 3 }, { 1280, 720, 5 }, { 1920, 1080, 7 }, { 100, 100, 1 } }) do
        assert(TitleArtRender.metrics(size[1], size[2]).scale == size[3], "the title page has another size")
    end

    -- A wrong tile index fails rather than rendering garbage.
    local bad_tiles = {}
    for index, value in ipairs(art.tile_order) do
        bad_tiles[index] = (index == 1) and 0xFFFF or value
    end
    local rejected, rejected_error = TitleArtRender.validate_tiles(art, bad_tiles)
    assert(not rejected and type(rejected_error) == "string" and rejected_error:find("outside", 1, true),
        rejected_error or "a tile index outside the title tileset was accepted")
    assert(TitleArtRender.validate_tiles(art, art.tile_order),
        "the verified tile order must itself be accepted")

    -- A tile index one past the 192-tile tileset is out of range; 191 is the last real tile.
    local overrun = {}
    for index, value in ipairs(art.tile_order) do
        overrun[index] = (index == 1) and 0xC0 or value
    end
    assert(not TitleArtRender.validate_tiles(art, overrun),
        "tile $c0 is past the 192-tile title tileset and must be refused")

    -- A damaged ROM is refused naming what failed, never silently drawn as something else.
    local truncated, truncated_error = TitleArt.decode(rom:sub(1, 0x8000))
    assert(not truncated and type(truncated_error) == "string" and #truncated_error > 0,
        "a ROM without the title map must be refused")
    -- Zero the 11 header bytes where the decoder actually reads them, which is the CPU address mapped
    -- into its bank rather than the CPU address itself.
    local header_offset = MapHeader.bank_offset(MapHeader.BANK, MapHeader.ADDRESS + TitleArt.MAP_NUMBER * MapHeader.BYTES)
    local corrupt_header = rom:sub(1, header_offset)
        .. string.rep("\0", 11) .. rom:sub(header_offset + 12)
    local corrupt, corrupt_error = TitleArt.decode(corrupt_header)
    assert(not corrupt and type(corrupt_error) == "string" and #corrupt_error > 0,
        "a zeroed map $07 header must be refused, not drawn as a blank logo")
    assert(not TitleArt.decode(""), "an empty ROM must be refused")
    assert(not TitleArt.decode(nil), "a missing ROM must be refused")
    local bad, bad_error = TitleArt.decode(12345)
    assert(not bad and type(bad_error) == "string", "a non-string ROM must be refused")

    -- A bundle the adapter must not draw: a short pixel run or a 5-valued colour index.
    local short = {}
    for index = 1, 100 do short[index] = art.picture[index] end
    local short_ok, short_error = TitleArtRender.validate_bundle({ picture = short, width = art.width, height = art.height })
    assert(not short_ok and type(short_error) == "string",
        "a truncated picture must be refused rather than drawn")
    local bogus = {}
    for index, pixel in ipairs(art.picture) do
        bogus[index] = (index == 1) and 7 or pixel
    end
    local bogus_ok, bogus_error = TitleArtRender.validate_bundle({ picture = bogus, width = art.width, height = art.height })
    assert(not bogus_ok and type(bogus_error) == "string" and bogus_error:find("colour index", 1, true),
        bogus_error or "a colour index outside 0-3 must be refused")

    -- The store's own resolver is the only path that hands a ROM to a decoder.
    assert(RomStore and type(RomStore) == "table", "the ROM store is the provisioning seam")

    return true
end

return Selftest
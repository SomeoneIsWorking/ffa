-- FFA's title art: the crest and "FINAL FANTASY ADVENTURE" wordmark the player sees first.
--
-- The art is not a bespoke asset. It is one room of the game's own tile engine, loaded by
-- titleScreenInit (02:$7b6a):
--
--     ld   A, $07            ;; map $07 is the title map
--     ld   DE, $101          ;; room x=1, y=1
--     call loadMap
--     call drawRoom_trampoline
--
-- loadMap (00:$26dc) reads the 11-byte map header at mapHeader_00 + mapNumber * $0b. Map $07's
-- record is at bank08:$404d and decodes as:
--
--     00 40 | c0 | 1a 4c | 4a | 07 | b1 7b | 09 | 04
--     gfx      ^   metatiles ^  ^     ^       ^    ^
--             |   $4c1a   |  |     |       |    room grid
--             second      |  |     |       16 wide x 2 tall
--             header byte |  |     mapRoomPointers_07 at bank07:$7bb1
--                          |  0x4a = 74 metatiles (titleScreen is the only map with a
--                          |         metatile count below $80)
--                          room bank $07
--
-- The gfx word $4000 is the macro's relative encoding: MAP_HEADER asserts its graphics live in
-- bank $0b or $0c and stores `gfx - ($4000 * (BANK(gfx) - $0b))`, so $4000 in this header is
-- tilesetGfxTitle at bank0b:$4000 (src/bank0B_titlegfx_bossgfx.asm:11). Its `gfximg width=16
-- height=12` annotation is 192 tiles of 16 bytes = $0c00, which ends exactly at $4c00 where
-- trashbinGfx begins. So the title tileset is 192 tiles, tiles $00-$bf.
--
-- metatilesTitle (bank08:$4c1a) is 74 entries of 6 bytes: four tile indices, then two bytes the
-- room drawing code never reads. drawMetaTile (00:$051d) consumes only offsets 0-3; offsets 4-5
-- are collision, which is why they read $30/$f0/$00 here and must not be mistaken for a BG
-- palette selector.
--
-- The tilemap is map07_room01_01_tiles at bank07:$7ee5, RLE with a run length of 4 taken from
-- mapRoomPointers_07's header byte at $07:$7bb4 (wMapTileRLECount). It expands to the 10 x 8
-- metatile grid drawRoom (01:$471d) walks: `ld C,$08` rows outer, `ld B,$0a` columns inner. The
-- guest draws the room through a fixed 8-row window and scrolls it with wVideoSCY, which is what
-- the intro scroll animates.
--
-- The palette is the plain DMG background palette register. FFA is a DMG-only title with no CGB
-- palette RAM, so the four 2bpp colour indices resolve through rBGP. titleScreenInit leaves the
-- boot value in place (00:$205a writes $e4 at boot and no title-screen path rewrites it), and
-- setDefaultLCDEffectAndBGP (01:$40f3) restores $e4 after the intro scroll. $e4 is
-- %1110_0100, i.e. colour index n renders as DMG shade n. No invented colour ramp belongs here.
--
-- The animation is a scroll, not a tile swap. titleScreenIntroScrollLoop (02:$7c8f) increments
-- wVideoSCY once per introScrollCounter1 (five frames) and advances a line of `intoScrollText`
-- every wIntroScrollCounter2 (fifteen) frames, updating the LCD effect through
-- introScrollEffectUpdateLCDEffect (01:$40d8). The logo itself is static; only the window scrolls.

local Tile2bpp = require("love.assets.tile_2bpp")

local TitleArt = {}

TitleArt.BANK_BYTES = 0x4000
TitleArt.MAP_NUMBER = 0x07

-- bank08:$404d. loadMap multiplies the map number by $0b to index these records.
TitleArt.MAP_HEADER_BANK = 0x08
TitleArt.MAP_HEADER_ADDRESS = 0x404D
TitleArt.MAP_HEADER_BYTES = 0x0B

-- The title screen is room (1,1) of the 16 x 2 title map; DE = $0101 at 02:$7b6c.
TitleArt.ROOM_X = 1
TitleArt.ROOM_Y = 1

-- tilesetGfxTitle, per `;@gfximg name=title_end width=16 height=12` at
-- bank0B_titlegfx_bossgfx.asm:10: 192 tiles of 16 bytes = $0c00, ending exactly at $4c00 where
-- trashbinGfx begins.
TitleArt.TILE_COUNT = 16 * 12

-- wVideoBGP. 00:$205a programs $e4 at boot and setDefaultLCDEffectAndBGP (01:$40f6) restores the
-- same value after the intro scroll; the title screen never rewrites it. FFA is DMG-only, so this
-- register is the whole palette -- there is no per-room colour table to recover.
TitleArt.BGP = 0xE4

-- drawRoom's grid, not an assumption: 8 rows of 10 metatiles.
TitleArt.METATILE_COLUMNS = 10
TitleArt.METATILE_ROWS = 8
TitleArt.METATILE_BYTES = 6
TitleArt.METATILE_PIXELS = 16
TitleArt.ROOM_PIXEL_WIDTH = TitleArt.METATILE_COLUMNS * TitleArt.METATILE_PIXELS
TitleArt.ROOM_PIXEL_HEIGHT = TitleArt.METATILE_ROWS * TitleArt.METATILE_PIXELS

-- The intro scroll: line every 15 frames, one pixel every 5, 19 LCD-effect entries.
TitleArt.SCROLL_FRAME_STEP = 5
TitleArt.SCROLL_LINE_STEP = 15

-- Every address below is a bank+cpu pair from the disassembly, resolved to a ROM offset here.
local function bank_offset(bank, address)
    return bank * TitleArt.BANK_BYTES + address - 0x4000
end

local function failure(message)
    return nil, message
end

-- `u16` and `u8` take a zero-based ROM offset, the same convention bank_offset returns, so a
-- caller writes record offset n as u8(rom, base + n) and never has to remember that
-- string.byte is one-based.
local function u8(rom, offset)
    return rom:byte(offset + 1)
end

local function u16(rom, offset)
    local low, high = rom:byte(offset + 1, offset + 2)
    if not high then return nil end
    return low + high * 0x100
end

local function valid_pointer(address)
    return type(address) == "number" and address == math.floor(address)
        and address >= 0x4000 and address < 0x8000
end

-- MAP_HEADER asserts its graphics live in bank $0b or $0c and stores
-- `gfx - ($4000 * (BANK(gfx) - $0b))`. A stored word below $4000 therefore means bank $0c with
-- $4000 added to its CPU address; at or above $4000 it is the bank $0b address as written.
-- tilesetGfxTitle is at $4000, so it lands in bank $0b.
local function resolve_graphics(rom, word)
    if not word or word < 0 or word > 0xFFFF then return failure("map $07 graphics word is not a byte pair") end
    if word < 0x4000 then
        return { bank = 0x0C, cpu_address = word + 0x4000 }
    end
    return { bank = 0x0B, cpu_address = word }
end

-- The room pointer table at bank07:$7bb1 opens with the encoding type, the RLE run length
-- (wMapTileRLECount), and the grid's height and width in rooms. loadMap (00:$2723) reads those four
-- bytes in that order, and the title map's read $00 $04 $02 $10: plain tiles, run of four,
-- two rows of sixteen rooms.
local function read_room_table_header(rom, table_offset)
    local encoding = u8(rom, table_offset)
    local run = u8(rom, table_offset + 1)
    local height = u8(rom, table_offset + 2)
    local width = u8(rom, table_offset + 3)
    if not encoding or not run or not height or not width then
        return failure("map $07 room pointer table header is truncated")
    end
    if encoding ~= 0 then
        return failure(string.format("map $07 uses room encoding $%02x, which this decoder does not implement",
            encoding))
    end
    if run == 0 or run > 0x7F then
        return failure(string.format("map $07 RLE run length $%02x is not a positive byte", run))
    end
    if height == 0 or width == 0 then
        return failure(string.format("map $07 grid is %dx%d rooms", width, height))
    end
    return { encoding = encoding, run = run, height = height, width = width }
end

-- The room stream is RLE until the grid is full: a byte with bit 7 set carries its low seven bits
-- repeated wMapTileRLECount times, otherwise it is one literal metatile. loadRoomMetaTilesRLE
-- (00:$242b) reads exactly that.
local function decode_room_tiles(rom, cursor, bank, run, metatile_count)
    local tiles = {}
    local bank_end = (bank + 1) * TitleArt.BANK_BYTES
    local limit = TitleArt.METATILE_COLUMNS * TitleArt.METATILE_ROWS
    while #tiles < limit do
        local value = u8(rom, cursor)
        if not value then
            return failure(string.format("map $07 room stream ends after %d of %d metatiles", #tiles, limit))
        end
        cursor = cursor + 1
        if cursor > bank_end or cursor > #rom then
            return failure("map $07 room stream runs past bank $07")
        end
        local count = value >= 0x80 and run or 1
        value = value % 0x80
        if value >= metatile_count then
            return failure(string.format("map $07 room names metatile $%02x outside its $%02x-entry table",
                value, metatile_count))
        end
        for _ = 1, count do
            if #tiles == limit then break end
            tiles[#tiles + 1] = value
        end
    end
    return tiles
end

-- Compose the room: each metatile is four 8x8 tiles in reading order (TL, TR, BL, BR), which is
-- the order drawMetaTile copies them at 00:$052f-$0562.
local function compose_room(rom, graphics_offset, metatile_offset, bank, room_tiles)
    local pixels = {}
    for cell, metatile_id in ipairs(room_tiles) do
        local entry = metatile_offset + metatile_id * TitleArt.METATILE_BYTES
        local cell_x = ((cell - 1) % TitleArt.METATILE_COLUMNS) * TitleArt.METATILE_PIXELS
        local cell_y = math.floor((cell - 1) / TitleArt.METATILE_COLUMNS) * TitleArt.METATILE_PIXELS
        for quadrant = 0, 3 do
            local tile_id = u8(rom, entry + quadrant)
            if not tile_id then
                return failure(string.format("map $07 metatile $%02x is truncated", metatile_id))
            end
            local tile, err = Tile2bpp.decode(rom, graphics_offset + tile_id * Tile2bpp.TILE_BYTES)
            if not tile then
                return failure(string.format("map $07 metatile $%02x tile $%02x: %s", metatile_id, tile_id, err))
            end
            local origin_x = cell_x + (quadrant % 2) * 8
            local origin_y = cell_y + math.floor(quadrant / 2) * 8
            for row = 0, 7 do
                for column = 0, 7 do
                    pixels[(origin_y + row) * TitleArt.ROOM_PIXEL_WIDTH + origin_x + column + 1] =
                        tile[row * 8 + column + 1]
                end
            end
        end
    end
    return pixels
end

-- The raw 2bpp tile indices the room references, in source order, so the render layer can be asked
-- for exactly the tile order the guest draws rather than re-deriving it from the composed image.
local function collect_tile_order(rom, metatile_offset, room_tiles)
    local order, seen = {}, {}
    for _, metatile_id in ipairs(room_tiles) do
        for quadrant = 0, 3 do
            local tile_id = u8(rom, metatile_offset + metatile_id * TitleArt.METATILE_BYTES + quadrant)
            if not seen[tile_id] then
                seen[tile_id] = true
                order[#order + 1] = tile_id
            end
        end
    end
    return order
end

-- Every tile of the title tileset, in source tile order. The guest allocates this tileset
-- first-use, so a source tile index is not a VRAM slot; keeping the source order here means the
-- render layer indexes by tile the way the metatile table does.
local function decode_tileset(rom, offset, bank)
    local tiles, bank_end = {}, (bank + 1) * TitleArt.BANK_BYTES
    for index = 0, TitleArt.TILE_COUNT - 1 do
        local at = offset + index * Tile2bpp.TILE_BYTES
        if at + Tile2bpp.TILE_BYTES > bank_end or at + Tile2bpp.TILE_BYTES > #rom then
            return failure(string.format("tilesetGfxTitle tile $%02x exceeds bank $%02x or the ROM",
                index, bank))
        end
        local pixels, err = Tile2bpp.decode(rom, at)
        if not pixels then
            return failure(string.format("tilesetGfxTitle tile $%02x: %s", index, err))
        end
        tiles[index + 1] = pixels
    end
    return tiles
end

-- The DMG shade each 2bpp colour index renders as, read out of the rBGP byte the guest programs.
-- BGP packs two bits per index, index 0 in the low pair, so the shift is the index's own width.
TitleArt.shade_ramp = function()
    local shades = {}
    for index = 0, 3 do
        shades[index + 1] = math.floor(TitleArt.BGP / 2 ^ (index * 2)) % 4
    end
    return shades
end

-- Read the map $07 header and resolve every pointer the title art needs. Nothing here is assumed:
-- each field is taken from the ROM and cross-checked against the address the disassembly names.
function TitleArt.header(rom)
    if type(rom) ~= "string" or #rom < TitleArt.MAP_HEADER_BANK * TitleArt.BANK_BYTES + 0x4000 then
        return failure("map $07 header is outside the ROM")
    end
    local header = bank_offset(TitleArt.MAP_HEADER_BANK, TitleArt.MAP_HEADER_ADDRESS)
    if header + TitleArt.MAP_HEADER_BYTES > #rom then
        return failure("map $07 header is truncated")
    end
    -- The MAP_HEADER record, one field at a time. Every offset is the record offset named by the
    -- MAP_HEADER macro in src/include/macros.inc: gfx word, a byte the engine ignores, the
    -- metatile table, its count, the room bank, and the room pointer table.
    local graphics_word = u16(rom, header)
    local graphics, graphics_error = resolve_graphics(rom, graphics_word)
    if not graphics then return nil, graphics_error end
    local metatile_address = u16(rom, header + 3)
    local metatile_count = u8(rom, header + 5)
    local room_bank = u8(rom, header + 6)
    local room_pointer = u16(rom, header + 7)
    if not valid_pointer(graphics.cpu_address) or not valid_pointer(metatile_address)
        or not metatile_count or metatile_count == 0 or not room_bank
        or not valid_pointer(room_pointer) then
        return failure("map $07 header is malformed")
    end
    return {
        graphics = { word = graphics_word, bank = graphics.bank, cpu_address = graphics.cpu_address,
            rom_offset = bank_offset(graphics.bank, graphics.cpu_address) },
        metatiles = { bank = TitleArt.MAP_HEADER_BANK, cpu_address = metatile_address, count = metatile_count,
            rom_offset = bank_offset(TitleArt.MAP_HEADER_BANK, metatile_address) },
        rooms = { bank = room_bank, cpu_address = room_pointer,
            rom_offset = bank_offset(room_bank, room_pointer) },
        header_source = { bank = TitleArt.MAP_HEADER_BANK, cpu_address = TitleArt.MAP_HEADER_ADDRESS,
            rom_offset = header },
    }
end

-- Decode the whole title screen. Returns a plain Lua bundle: composed colour-index pixels, the
-- metatile grid, the palette the guest programs, and the scroll cadence. No ROM handle escapes.
function TitleArt.decode(rom)
    local header, header_error = TitleArt.header(rom)
    if not header then return failure(header_error) end
    local metatile_end = header.metatiles.rom_offset + header.metatiles.count * TitleArt.METATILE_BYTES
    if metatile_end > (TitleArt.MAP_HEADER_BANK + 1) * TitleArt.BANK_BYTES or metatile_end > #rom then
        return failure(string.format("map $07 metatile table of %d entries at bank $08:$%04x exceeds the bank or ROM",
            header.metatiles.count, header.metatiles.cpu_address))
    end

    local table_offset = header.rooms.rom_offset
    local grid, grid_error = read_room_table_header(rom, table_offset)
    if not grid then return failure(grid_error) end
    if grid.width * grid.height ~= 0x20 then
        return failure(string.format("map $07 holds %d rooms, not the $20 its table length implies",
            grid.width * grid.height))
    end
    -- Two words per room, script then tiles; room (1,1) is index 1 + 1 * width.
    local room_index = TitleArt.ROOM_X + TitleArt.ROOM_Y * grid.width
    local room_pointer_offset = table_offset + 4 + room_index * 4 + 2
    local room_address = u16(rom, room_pointer_offset)
    if not valid_pointer(room_address) then
        return failure(string.format("map $07 room (%d,%d) tile pointer $%04x is outside bank $%02x",
            TitleArt.ROOM_X, TitleArt.ROOM_Y, room_address or -1, header.rooms.bank))
    end
    local room_cursor = bank_offset(header.rooms.bank, room_address)
    local room_tiles, room_error = decode_room_tiles(rom, room_cursor, header.rooms.bank, grid.run,
        header.metatiles.count)
    if not room_tiles then return failure(room_error) end

    local graphics_end = (header.graphics.bank + 1) * TitleArt.BANK_BYTES
    local pixels, compose_error = compose_room(rom, header.graphics.rom_offset,
        header.metatiles.rom_offset, header.rooms.bank, room_tiles)
    if not pixels then return failure(compose_error) end
    if header.graphics.rom_offset > graphics_end then
        return failure("map $07 graphics bank is out of range")
    end
    for _, tile_id in ipairs(collect_tile_order(rom, header.metatiles.rom_offset, room_tiles)) do
        local end_offset = header.graphics.rom_offset + (tile_id + 1) * Tile2bpp.TILE_BYTES
        if end_offset > graphics_end or end_offset > #rom then
            return failure(string.format("map $07 tile $%02x exceeds its graphics bank or the ROM", tile_id))
        end
    end

    local tile_order = collect_tile_order(rom, header.metatiles.rom_offset, room_tiles)
    -- decode_tileset is range-checked inside; a failure here must refuse, not yield an empty table.
    local tileset, tileset_error = decode_tileset(rom, header.graphics.rom_offset, header.graphics.bank)
    if not tileset then return failure(tileset_error) end
    return {
        -- The composed room in source pixel order, one 2bpp colour index per guest pixel.
        picture = pixels,
        width = TitleArt.ROOM_PIXEL_WIDTH,
        height = TitleArt.ROOM_PIXEL_HEIGHT,
        metatiles = room_tiles,
        metatile_columns = TitleArt.METATILE_COLUMNS,
        metatile_rows = TitleArt.METATILE_ROWS,
        -- The tile indices the room names, in the order drawMetaTile walks them, so the render
        -- layer is asked for the guest's tile order rather than re-deriving one.
        tile_order = tile_order,
        -- Every tile of tilesetGfxTitle in source order, so a wrong index can be refused instead
        -- of drawn. 16x12 metatiles of 4 tiles = 192, per the gfximg annotation at
        -- bank0B_titlegfx_bossgfx.asm:10 and the $0c00 span to trashbinGfx at $4c00.
        tileset = tileset,
        -- The DMG shade each colour index renders as. 00:$205a programs $e4 at boot and
        -- setDefaultLCDEffectAndBGP (01:$40f6) restores it; no title-screen path rewrites rBGP.
        -- $e4 is %1110_0100, the identity ramp, so shade N is colour index N.
        shades = TitleArt.shade_ramp(),
        bgp = TitleArt.BGP,
        scroll = { frame_step = TitleArt.SCROLL_FRAME_STEP, line_step = TitleArt.SCROLL_LINE_STEP },
        graphics = header.graphics,
        metatile_source = header.metatiles,
        room_source = { bank = header.rooms.bank, cpu_address = room_address, rom_offset = room_cursor,
            metatile_index = room_index },
        header_source = header.header_source,
    }
end

-- The shape the render layer depends on. Kept next to decode so the two cannot drift.
function TitleArt.validate(art)
    if type(art) ~= "table" then return false, "FFA title art bundle is missing" end
    if art.width ~= TitleArt.ROOM_PIXEL_WIDTH or art.height ~= TitleArt.ROOM_PIXEL_HEIGHT then
        return false, "FFA title art is not the guest's 160x128 room"
    end
    if type(art.picture) ~= "table"
        or #art.picture ~= TitleArt.ROOM_PIXEL_WIDTH * TitleArt.ROOM_PIXEL_HEIGHT then
        return false, "FFA title art pixel count is invalid"
    end
    for index, pixel in ipairs(art.picture) do
        if type(pixel) ~= "number" or pixel ~= math.floor(pixel) or pixel < 0 or pixel > 3 then
            return false, string.format("FFA title art pixel %d is not a 2bpp colour index", index)
        end
    end
    local metatiles = TitleArt.METATILE_COLUMNS * TitleArt.METATILE_ROWS
    if type(art.metatiles) ~= "table" or #art.metatiles ~= metatiles then
        return false, "FFA title art metatile grid is not the guest's 10 x 8"
    end
    for index, metatile_id in ipairs(art.metatiles) do
        if type(metatile_id) ~= "number" or metatile_id ~= math.floor(metatile_id) or metatile_id < 0 then
            return false, string.format("FFA title art metatile %d is invalid", index)
        end
    end
    -- The palette is the guest's own ramp: $e4 is the identity, so shade N is colour index N.
    if art.bgp ~= TitleArt.BGP then
        return false, string.format("FFA title art palette should be $%02x, got $%s",
            TitleArt.BGP, tostring(art.bgp))
    end
    local shades = art.shades
    if type(shades) ~= "table" or #shades ~= 4 then
        return false, "FFA title art palette is not the four DMG shades"
    end
    for index, shade in ipairs(shades) do
        if shade ~= index - 1 then
            return false, "FFA title art palette does not follow the guest's rBGP"
        end
    end
    if type(art.tileset) ~= "table" or #art.tileset ~= TitleArt.TILE_COUNT then
        return false, string.format("FFA title art holds %s tiles, not the tileset's %d",
            tostring(art.tileset and #art.tileset), TitleArt.TILE_COUNT)
    end
    if type(art.tile_order) ~= "table" or #art.tile_order == 0 then
        return false, "FFA title art carries no verified tile order"
    end
    for index, tile_id in ipairs(art.tile_order) do
        if type(tile_id) ~= "number" or tile_id ~= math.floor(tile_id)
            or tile_id < 0 or tile_id >= #art.tileset then
            return false, string.format("FFA title art tile order %d names tile $%s, outside its %d tiles",
                index, tostring(tile_id), #art.tileset)
        end
    end
    if type(art.scroll) ~= "table" or type(art.scroll.frame_step) ~= "number"
        or type(art.scroll.line_step) ~= "number" then
        return false, "FFA title art scroll cadence is missing"
    end
    return true
end

-- The exact bank/address each decoded piece came from, for the diagnostic and the selftest.
function TitleArt.provenance(art)
    if type(art) ~= "table" then return failure("FFA title art bundle is missing") end
    return {
        header = art.header_source, graphics = art.graphics,
        metatiles = art.metatile_source, room = art.room_source,
    }
end

return TitleArt
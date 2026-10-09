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
-- love/assets/map_header.lua reads map $07's header (tilesetGfxTitle at bank0b:$4000, the 74-entry
-- metatilesTitle at bank08:$4c1a, a 16 x 2 RLE room table at bank07:$7bb1) and
-- love/assets/map_collision.lua expands room (1,1), map07_room01_01_tiles at bank07:$7ee5, into the
-- 10 x 8 metatile grid drawRoom (01:$471d) walks. Metatile bytes 4-5 are collision, not a palette.
-- The guest draws the room through a fixed 8-row window and scrolls it with wVideoSCY.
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

local MapCollision = require("love.assets.map_collision")
local MapHeader = require("love.assets.map_header")
local Tile2bpp = require("love.assets.tile_2bpp")

local TitleArt = {}

TitleArt.MAP_NUMBER = 0x07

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
TitleArt.METATILE_COLUMNS = MapCollision.ROOM_METATILE_WIDTH
TitleArt.METATILE_ROWS = MapCollision.ROOM_METATILE_HEIGHT
TitleArt.METATILE_PIXELS = 16
TitleArt.ROOM_PIXEL_WIDTH = TitleArt.METATILE_COLUMNS * TitleArt.METATILE_PIXELS
TitleArt.ROOM_PIXEL_HEIGHT = TitleArt.METATILE_ROWS * TitleArt.METATILE_PIXELS

-- The intro scroll: line every 15 frames, one pixel every 5, 19 LCD-effect entries.
TitleArt.SCROLL_FRAME_STEP = 5
TitleArt.SCROLL_LINE_STEP = 15

local BANK_BYTES = 0x4000

local function failure(message)
    return nil, message
end

local function u8(rom, offset)
    return rom:byte(offset + 1)
end

-- Compose the room: each metatile is four 8x8 tiles in reading order (TL, TR, BL, BR), which is
-- the order drawMetaTile copies them at 00:$052f-$0562.
local function compose_room(rom, graphics_offset, metatile_offset, room_tiles)
    local pixels = {}
    for cell, metatile_id in ipairs(room_tiles) do
        local entry = metatile_offset + metatile_id * MapHeader.METATILE_BYTES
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
            local tile_id = u8(rom, metatile_offset + metatile_id * MapHeader.METATILE_BYTES + quadrant)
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
    local tiles, bank_end = {}, (bank + 1) * BANK_BYTES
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
-- Decode the whole title screen through loadMap's own header and room decode. Returns a plain Lua
-- bundle: composed colour-index pixels, the metatile grid, the palette the guest programs, and the
-- scroll cadence. No ROM handle escapes.
function TitleArt.decode(rom)
    local header, header_error = MapHeader.decode(rom, TitleArt.MAP_NUMBER)
    if not header then return failure(header_error) end
    local entry, entry_error = MapHeader.room_entry(rom, header, TitleArt.ROOM_X, TitleArt.ROOM_Y)
    if not entry then return failure(entry_error) end
    local room_tiles, room_error = MapCollision.room_tiles(rom, header, TitleArt.ROOM_X, TitleArt.ROOM_Y)
    if not room_tiles then return failure(room_error) end
    local graphics_end = (header.graphics.bank + 1) * BANK_BYTES
    local tile_order = collect_tile_order(rom, header.metatiles.rom_offset, room_tiles)
    for _, tile_id in ipairs(tile_order) do
        local end_offset = header.graphics.rom_offset + (tile_id + 1) * Tile2bpp.TILE_BYTES
        if end_offset > graphics_end or end_offset > #rom then
            return failure(string.format("map $07 tile $%02x exceeds its graphics bank or the ROM", tile_id))
        end
    end
    local pixels, compose_error = compose_room(rom, header.graphics.rom_offset, header.metatiles.rom_offset,
        room_tiles)
    if not pixels then return failure(compose_error) end
    local tileset, tileset_error = decode_tileset(rom, header.graphics.rom_offset, header.graphics.bank)
    if not tileset then return failure(tileset_error) end
    local room_source = entry.tiles
    room_source.room_index = MapHeader.room_index(header, TitleArt.ROOM_X, TitleArt.ROOM_Y)
    return {
        -- The composed room in source pixel order, one 2bpp colour index per guest pixel.
        picture = pixels,
        width = TitleArt.ROOM_PIXEL_WIDTH,
        height = TitleArt.ROOM_PIXEL_HEIGHT,
        metatiles = room_tiles,
        metatile_columns = TitleArt.METATILE_COLUMNS,
        metatile_rows = TitleArt.METATILE_ROWS,
        -- The tile indices the room names, in the order drawMetaTile walks them.
        tile_order = tile_order,
        -- Every tile of tilesetGfxTitle in source order, so a wrong index can be refused instead
        -- of drawn.
        tileset = tileset,
        -- $e4 is %1110_0100, the identity ramp, so shade N is colour index N.
        shades = TitleArt.shade_ramp(),
        bgp = TitleArt.BGP,
        scroll = { frame_step = TitleArt.SCROLL_FRAME_STEP, line_step = TitleArt.SCROLL_LINE_STEP },
        graphics = header.graphics,
        metatile_source = header.metatiles,
        room_source = room_source,
        header_source = header.source,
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
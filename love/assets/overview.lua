-- FFA's map screen: a room of the title map $07 for each guest map (loadFixedMinimap 01:4252). The land's is a
-- whole picture; a templated map's is an empty sheet on which every room the player has seen is drawn with
-- its ways out (drawMinimap 00:0DE6).
local MapArt = require("love.assets.map_art")
local MapCollision = require("love.assets.map_collision")
local MapHeader = require("love.assets.map_header")
local Tile2bpp = require("love.assets.tile_2bpp")

local Overview = {}
Overview.SHEET_MAP, Overview.WIDTH, Overview.HEIGHT = 0x07, 160, 128
-- drawMinimapRoomTile 00:0E2E: the tile of a room without ways out, and where room (0,0) is drawn, in 8px tiles.
Overview.ROOM_TILE, Overview.ROOMS_X, Overview.ROOMS_Y, Overview.ROOMS_ACROSS = 0x11, 6, 4, 8
-- minimapFlashingMarkerInit 01:42F8: the marker's tile in tilesetGfxOutdoor.
Overview.MARKER_BANK, Overview.MARKER_ADDRESS = 0x0C, 0x4260

-- scriptOpCodeCheckIfCanOpenMap 00:0D5F, and the title map itself.
Overview.WITHOUT = { [0x01] = true, [0x07] = true, [0x0E] = true, [0x0F] = true }

local function blit(picture, tile, left, top)
    for index = 0, 63 do
        picture[(top + math.floor(index / 8)) * Overview.WIDTH + left + index % 8 + 1] = tile[index + 1]
    end
end

-- 00:0E1E: a way out where the door byte's bit 1 is clear, east in bit 0, then west, north and south.
function Overview.ways_out(doors)
    local mask = 0
    for index = 1, MapHeader.DOOR_COUNT do
        if math.floor(doors[index] / 2) % 2 == 0 then mask = mask + 2 ^ (index - 1) end
    end
    return mask
end

-- One room of the title map as colour indices, and what a script needs to change one of its metatiles.
function Overview.room_picture(rom, room)
    local sheets, sheets_error = MapHeader.decode(rom, Overview.SHEET_MAP)
    if not sheets then return nil, sheets_error end
    -- Only the one room: map $07 also has rooms that are no pictures at all.
    local tiles, tiles_error = MapCollision.room_tiles(rom, sheets, room.x, room.z)
    if not tiles then return nil, tiles_error end
    local art, art_error = MapArt.decode(rom, { map = Overview.SHEET_MAP, header = sheets, width = sheets.width,
        height = sheets.height, metatile_attributes = {}, rooms = {} })
    if not art then return nil, art_error end
    local picture = { pixels = {}, width = Overview.WIDTH, height = Overview.HEIGHT, metatiles = art.metatiles,
        sheets = sheets }
    for cell, metatile in ipairs(tiles) do
        Overview.set_metatile(picture, (cell - 1) % 10, math.floor((cell - 1) / 10), metatile)
    end
    return picture
end

function Overview.set_metatile(picture, column, row, metatile)
    local pixels = picture.metatiles[metatile + 1]
    if not pixels then return false end
    for index = 0, 255 do
        picture.pixels[(row * 16 + math.floor(index / 16)) * Overview.WIDTH + column * 16 + index % 16 + 1] = pixels[index + 1]
    end
    return true
end

-- The picture of `map` (one of the ROM's) with the player in `room`: colour indices, and the marker's tile and
-- place. `visited(room)` answers for the templated maps.
function Overview.picture(rom, map, room, visited)
    if Overview.WITHOUT[map] then return nil, string.format("map $%02x has no overview", map) end
    local sheet, sheet_error = Overview.room_picture(rom, { x = map, z = 0 })
    if not sheet then return nil, sheet_error end
    local picture, sheets = sheet.pixels, sheet.sheets
    local header, header_error = MapHeader.decode(rom, map)
    if not header then return nil, header_error end
    -- 01:42DC: the marker's object position less the picture's own 8 and 16.
    local marker_x, marker_y = room.x + 2, room.z
    if header.encoding == MapHeader.ENCODING_TEMPLATED then
        marker_x, marker_y = room.x + Overview.ROOMS_X, room.z + Overview.ROOMS_Y
        for z = 0, math.min(header.height, Overview.ROOMS_ACROSS) - 1 do
            for x = 0, math.min(header.width, Overview.ROOMS_ACROSS) - 1 do
                if visited({ x = x, z = z }) then
                    local doors = assert(MapHeader.door_bytes(rom, header, assert(MapHeader.room_entry(rom, header, x, z))))
                    local tile = Overview.ROOM_TILE + Overview.ways_out(doors)
                    blit(picture, assert(Tile2bpp.decode(rom, sheets.graphics.rom_offset
                        + tile * Tile2bpp.TILE_BYTES)), (x + Overview.ROOMS_X) * 8, (z + Overview.ROOMS_Y) * 8)
                end
            end
        end
    end
    return { pixels = picture, width = Overview.WIDTH, height = Overview.HEIGHT,
        marker = { tile = assert(Tile2bpp.decode(rom, MapHeader.bank_offset(Overview.MARKER_BANK, Overview.MARKER_ADDRESS))),
            x = marker_x * 8, y = marker_y * 8 } }
end

return Overview

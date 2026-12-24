-- What each picture ($xx metatile) of FFA's two indoor tilesets shows: the castle set of maps $02-$06 and the cave set of
-- maps $08-$0D. The room kit (love/render/kit.lua) models the thing a live tile names, so what a story, a key or a
-- weapon changes in a room is seen to change.
local KitTiles = {}

local function set(kinds)
    local tiles = {}
    for kind, list in pairs(kinds) do
        for id in list:gmatch("%x%x") do
            assert(not tiles[tonumber(id, 16)], "picture $" .. id .. " shows two things")
            tiles[tonumber(id, 16)] = kind
        end
    end
    return tiles
end

-- Both sets draw a room's four ways out, and most of its walls, alike.
local OPEN, SHUT = "03 14 20 25 30 35 52 53", "12 13 21 24 31 34 42 43"

KitTiles.castle = set({
    wall = "04 05 06 10 15 28 40 45 50 51 54 55 60 61", open = OPEN, shut = SHUT,
    floor = "00 3a 3c 4a 6b", stairs_down = "02", stairs_up = "11", water = "07 08", chasm = "09 47", grating = "3d",
    statue_top = "0b", statue = "1b", pillar_top = "0c", pillar = "1c", pot = "1a 2b", stool = "0d", ["table"] = "1d",
    bed = "0f", bedfoot = "1f 3f", brazier = "16", counter = "17 18 19 4f 62", crate = "26",
    throne_top = "0e 3e", throne = "1e", throne_top_left = "5c", throne_top_right = "5d", throne_left = "5a", throne_right = "5b",
    sparks = "22 23", spikes = "27", obelisk = "37", plate = "29 65", fence = "2a", haze = "2c 2d", post = "2e", diamond = "2f",
    tablet = "32", tablet_left = "56", tablet_right = "57", hole = "33", carpet = "36 0a", border = "38", steps = "39", fir = "3b 5e", stump = "01",
    rubble = "41", coffin = "44", coffin_lid = "6a", block = "46", circle_nw = "48", circle_ne = "49", circle_sw = "4d 58", circle_se = "4e 59",
    icicles = "4b 4c 5f", rune = "63 66 67 68 69", orb = "64",
})

KitTiles.cave = set({
    wall = "01 04 05 08 0a 10 15 16 17 1b 37 3b 40 45 48 4a 50 51 54 55", open = OPEN .. " 6c 6d 6e 6f 71 72", shut = SHUT,
    floor = "00 06 3f 76 77 78", sand = "28", stairs_down = "02", stairs_up = "11", chasm = "07 3e 79 7a", hole = "33",
    water = "09 0b", idol_top = "0c", idol = "1c", stool = "0d", ["table"] = "1d", throne_top = "0e", throne = "1e",
    bed = "0f", bedfoot = "1f", crate = "18", straw = "19", lever = "1a 73", lava = "22 23", haze = "26 27", bridge_across = "29", bridge_down = "2b",
    pot = "2a 6b", boulder = "2c 6a", counter = "2d 2e 2f 74", plate = "32 4e 75", bones = "41", blossoms = "44", bigleaf = "47",
    rail = "36 38 39 3a 3c 3d 46 49 4b 4c 4d 60 61 62 63 64 65 66 67 68 69 70", outcrop = "4f 5f", fang = "5a", pebbles = "5b", creeper = "5c",
    steps = "5d", post = "5e", ice = "56 57 58 59",
})

-- A map's set, or nil for a map that has rooms of its own design only.
function KitTiles.of(map)
    if map >= 0x02 and map <= 0x06 then return KitTiles.castle end
    if map >= 0x08 and map <= 0x0D then return KitTiles.cave end
end

-- Whether a doorway tile stands open: its low byte is $08, which only the door's own state lets through (00:19bc).
function KitTiles.passage(tiles, id)
    return tiles[id] == "open"
end

return KitTiles

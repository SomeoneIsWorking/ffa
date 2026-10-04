local StatusPalette = require("love.render.status_palette")

local TerrainArtGeometry = {}

local METATILE_PIXELS = 16
local ATLAS_COLUMNS = 16
local ROOM_WIDTH, ROOM_HEIGHT, MAP_WIDTH = 10, 8, 16
local function slot(id)
    local x = (id % ATLAS_COLUMNS) * METATILE_PIXELS
    local y = math.floor(id / ATLAS_COLUMNS) * METATILE_PIXELS
    return x, y
end

local function source_metatile(art, x, z)
    assert(x == math.floor(x) and z == math.floor(z) and x >= 0 and z >= 0,
        "authored ground cell is outside the source grid")
    local room_x, room_z = math.floor(x / ROOM_WIDTH), math.floor(z / ROOM_HEIGHT)
    assert(room_x < MAP_WIDTH and room_z < MAP_WIDTH, "authored ground cell is outside map $00")
    local room = assert(art.rooms[room_z * MAP_WIDTH + room_x + 1], "source room art is missing")
    local cell = (z % ROOM_HEIGHT) * ROOM_WIDTH + (x % ROOM_WIDTH) + 1
    local id = assert(room[cell], "source room metatile is missing")
    assert(id >= 0 and id < art.metatile_count and art.metatiles[id + 1],
        "source room names an undecoded metatile")
    return id
end

local function vertex(x, y, z, u, v)
    return { x, y, z, u, v, 1, 1, 1, 1 }
end

local function cell_top(vertices, cell, id, atlas_width, atlas_height)
    local atlas_x, atlas_y = slot(id)
    local u0, v0 = atlas_x / atlas_width, atlas_y / atlas_height
    local u1 = (atlas_x + METATILE_PIXELS) / atlas_width
    local v1 = (atlas_y + METATILE_PIXELS) / atlas_height
    local x, y, z = cell.x, cell.level, cell.z
    local a = vertex(x, y, z, u0, v0)
    local b = vertex(x + 1, y, z, u1, v0)
    local c = vertex(x + 1, y, z + 1, u1, v1)
    local d = vertex(x, y, z + 1, u0, v1)
    vertices[#vertices + 1] = a
    vertices[#vertices + 1] = b
    vertices[#vertices + 1] = c
    vertices[#vertices + 1] = a
    vertices[#vertices + 1] = c
    vertices[#vertices + 1] = d
end

function TerrainArtGeometry.build(world, art)
    assert(type(art) == "table" and type(art.metatiles) == "table"
        and type(art.rooms) == "table" and type(art.metatile_count) == "number"
        and art.metatile_count >= 1 and art.metatile_count <= 256,
        "map $00 art bundle is malformed")
    local atlas_width = ATLAS_COLUMNS * METATILE_PIXELS
    local atlas_height = math.ceil(art.metatile_count / ATLAS_COLUMNS) * METATILE_PIXELS
    local atlas_pixels = {}
    for id = 0, art.metatile_count - 1 do
        local pixels = assert(art.metatiles[id + 1], "source metatile pixels are missing")
        assert(#pixels == METATILE_PIXELS * METATILE_PIXELS, "source metatile is not 16x16")
        local atlas_x, atlas_y = slot(id)
        for pixel = 0, METATILE_PIXELS * METATILE_PIXELS - 1 do
            local value = pixels[pixel + 1]
            assert(type(value) == "number" and value == math.floor(value)
                and value >= 0 and value <= 3, "source metatile palette index is invalid")
            local x = atlas_x + pixel % METATILE_PIXELS
            local y = atlas_y + math.floor(pixel / METATILE_PIXELS)
            atlas_pixels[y * atlas_width + x + 1] = value
        end
    end
    local vertices = {}
    for _, cell in ipairs(world.cells) do
        cell_top(vertices, cell, source_metatile(art, cell.x, cell.z), atlas_width, atlas_height)
    end
    assert(#vertices > 0, "authored ground has no source-art cells")
    return { vertices = vertices, atlas_pixels = atlas_pixels,
        atlas_width = atlas_width, atlas_height = atlas_height, face_count = #vertices / 6 }
end

-- One colour per atlas pixel, resolved through the surface's shade table. The terrain art is drawn
-- from the BG tilemap, so this is where bank00 setDarkGraphicEffect's BGP $3f reaches it: resolving
-- here rather than inside the GPU adapter keeps one colour path and lets the transition be checked
-- without a graphics device. A nil table resolves to the base ramp.
function TerrainArtGeometry.atlas_colors(geometry, colors)
    local resolved = {}
    for y = 0, geometry.atlas_height - 1 do
        for x = 0, geometry.atlas_width - 1 do
            local pixel = y * geometry.atlas_width + x + 1
            local color, color_error = StatusPalette.resolve(colors, geometry.atlas_pixels[pixel] or 0)
            assert(color, color_error)
            resolved[pixel] = color
        end
    end
    return resolved
end

return TerrainArtGeometry

-- FFA's pixels on every terrain surface. One atlas holds the map's metatiles as colour numbers plus
-- one base slot; colours are resolved per slot through the scene's palette (love/render/status_palette
-- resolve on the ramp love/render/colour_scheme gives the slot).
--
-- Painting rules (paint=front and top= extended to terrain):
-- * a cell's top shows the cell's own metatile;
-- * a side shows the metatile of the cell it bounds (the higher one), one metatile per world unit,
--   its first row at the top edge and repeated downward, clipped where the side ends;
-- * the diorama base band is the base slot, a flat colour number in the base palette.
-- Sides are drawn with every shade one step darker than tops, which keeps them in the ramp.
local MapArt = require("love.assets.map_art")
local StatusPalette = require("love.render.status_palette")
local TerrainGeometry = require("love.render.terrain_geometry")

local TerrainArtGeometry = {}

local METATILE_PIXELS = 16
local ATLAS_COLUMNS = 16
local ROOM_WIDTH, ROOM_HEIGHT = 10, 8
-- The colour number the base slot is filled with.
TerrainArtGeometry.BASE_COLOUR_NUMBER = 2

local function slot(id)
    local x = (id % ATLAS_COLUMNS) * METATILE_PIXELS
    local y = math.floor(id / ATLAS_COLUMNS) * METATILE_PIXELS
    return x, y
end

function TerrainArtGeometry.source_metatile(art, x, z)
    assert(x == math.floor(x) and z == math.floor(z) and x >= 0 and z >= 0,
        "authored ground cell is outside the source grid")
    local room = assert(MapArt.room(art, math.floor(x / ROOM_WIDTH), math.floor(z / ROOM_HEIGHT)),
        "authored ground cell is outside the map's source room art")
    local cell = (z % ROOM_HEIGHT) * ROOM_WIDTH + (x % ROOM_WIDTH) + 1
    local id = assert(room[cell], "source room metatile is missing")
    assert(id >= 0 and id < art.metatile_count and art.metatiles[id + 1],
        "source room names an undecoded metatile")
    return id
end

local function vertex(position, u, v)
    return { position[1], position[2], position[3], u, v, 1, 1, 1, 1 }
end

-- A quad whose corners a b c d (bottom-left, bottom-right, top-right, top-left) show the slot's
-- region from (u0, v0) at the top-left to (u1, v1), in metatile fractions.
local function textured_quad(vertices, geometry, id, corners, u0, v0, u1, v1)
    local atlas_x, atlas_y = slot(id)
    local function u(fraction) return (atlas_x + fraction * METATILE_PIXELS) / geometry.atlas_width end
    local function v(fraction) return (atlas_y + fraction * METATILE_PIXELS) / geometry.atlas_height end
    local a = vertex(corners[1], u(u0), v(v1))
    local b = vertex(corners[2], u(u1), v(v1))
    local c = vertex(corners[3], u(u1), v(v0))
    local d = vertex(corners[4], u(u0), v(v0))
    vertices[#vertices + 1] = a
    vertices[#vertices + 1] = b
    vertices[#vertices + 1] = c
    vertices[#vertices + 1] = a
    vertices[#vertices + 1] = c
    vertices[#vertices + 1] = d
end

local function cell_top(vertices, geometry, cell, id)
    local x, y, z = cell.x, cell.level, cell.z
    -- Seen from above, the metatile's top row lies north.
    textured_quad(vertices, geometry, id, { { x, y, z + 1 }, { x + 1, y, z + 1 }, { x + 1, y, z }, { x, y, z } },
        0, 0, 1, 1)
end

-- One metatile per world unit from the top edge down; the last band shows only the rows it covers.
local function painted_side(vertices, geometry, surface, id)
    local top = surface.y1
    while top > surface.y0 do
        local bottom = math.max(surface.y0, top - 1)
        local band = { facing = surface.facing, x0 = surface.x0, x1 = surface.x1, z0 = surface.z0,
            z1 = surface.z1, y0 = bottom, y1 = top }
        local a, b, c, d = TerrainGeometry.side_corners(band)
        textured_quad(vertices, geometry, id, { a, b, c, d }, 0, 0, 1, top - bottom)
        top = bottom
    end
end

-- `surfaces` comes from TerrainGeometry.surfaces. Tops and sides are separate meshes so each draws
-- with its own shade table.
function TerrainArtGeometry.build(world, art, surfaces)
    assert(type(art) == "table" and type(art.metatiles) == "table"
        and type(art.rooms) == "table" and type(art.metatile_count) == "number"
        and art.metatile_count >= 1 and art.metatile_count <= 255
        and type(art.attributes) == "table", "map art bundle is malformed")
    local base_slot = art.metatile_count
    local atlas_width = ATLAS_COLUMNS * METATILE_PIXELS
    local atlas_height = math.ceil((base_slot + 1) / ATLAS_COLUMNS) * METATILE_PIXELS
    local atlas_pixels, atlas_slots = {}, {}
    local function fill(id, value_at)
        local atlas_x, atlas_y = slot(id)
        for pixel = 0, METATILE_PIXELS * METATILE_PIXELS - 1 do
            local value = value_at(pixel)
            assert(type(value) == "number" and value == math.floor(value)
                and value >= 0 and value <= 3, "source metatile palette index is invalid")
            local index = (atlas_y + math.floor(pixel / METATILE_PIXELS)) * atlas_width + atlas_x
                + pixel % METATILE_PIXELS + 1
            atlas_pixels[index], atlas_slots[index] = value, id
        end
    end
    for id = 0, art.metatile_count - 1 do
        local pixels = assert(art.metatiles[id + 1], "source metatile pixels are missing")
        assert(#pixels == METATILE_PIXELS * METATILE_PIXELS, "source metatile is not 16x16")
        fill(id, function(pixel) return pixels[pixel + 1] end)
    end
    fill(base_slot, function() return TerrainArtGeometry.BASE_COLOUR_NUMBER end)
    local geometry = { map = art.map, attributes = art.attributes, base_slot = base_slot,
        atlas_pixels = atlas_pixels, atlas_slots = atlas_slots,
        atlas_width = atlas_width, atlas_height = atlas_height }
    local tops, sides = {}, {}
    for _, cell in ipairs(surfaces.tops) do
        cell_top(tops, geometry, cell, TerrainArtGeometry.source_metatile(art, cell.x, cell.z))
    end
    for _, surface in ipairs(surfaces.sides) do
        painted_side(sides, geometry, surface, TerrainArtGeometry.source_metatile(art, surface.cell.x, surface.cell.z))
    end
    for _, surface in ipairs(surfaces.base) do
        local a, b, c, d = TerrainGeometry.side_corners(surface)
        textured_quad(sides, geometry, base_slot, { a, b, c, d }, 0, 0, 1, 1)
    end
    assert(#tops > 0, "authored ground has no source-art cells")
    geometry.tops, geometry.sides = tops, sides
    geometry.face_count = (#tops + #sides) / 6
    return geometry
end

-- Every shade one step darker, the shade table side faces draw with.
function TerrainArtGeometry.side_shades(shades)
    local darker = {}
    for index, shade in ipairs(shades) do darker[index] = math.min(StatusPalette.SHADE_COUNT - 1, shade + 1) end
    return darker
end

-- One colour per atlas pixel: the slot's ramp from `ramp_for(slot)` under the surface's shade table.
-- Resolving here keeps one colour path and lets the result be checked without a graphics device.
function TerrainArtGeometry.atlas_colors(geometry, shades, ramp_for)
    local resolved, by_slot = {}, {}
    for pixel = 1, geometry.atlas_width * geometry.atlas_height do
        local id = geometry.atlas_slots[pixel]
        if id then
            local colors = by_slot[id]
            if not colors then
                colors = StatusPalette.colors(ramp_for(id), shades)
                by_slot[id] = colors
            end
            local color, color_error = StatusPalette.resolve(colors, geometry.atlas_pixels[pixel])
            resolved[pixel] = assert(color, color_error)
        else
            resolved[pixel] = false
        end
    end
    return resolved
end

return TerrainArtGeometry

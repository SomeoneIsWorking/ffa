-- FFA's pixels on every terrain surface. One atlas holds the map's metatiles as colour numbers plus
-- one base slot; colours are resolved per slot through the scene's palette (love/render/status_palette
-- resolve on the ramp love/render/colour_scheme gives the slot).
--
-- Which picture each surface shows is love/render/terrain_pictures.lua's rule; the diorama base is the
-- base slot, a flat colour number in the base palette. A one-pixel contour in the darkest colour lines
-- every top edge above a drop, as FFA outlines its ledges. Sides are drawn with every shade one step
-- darker than tops, which keeps them in the ramp.
local MapArt = require("love.assets.map_art")
local StatusPalette = require("love.render.status_palette")
local TerrainGeometry = require("love.render.terrain_geometry")

local TerrainArtGeometry = {}

local METATILE_PIXELS = 16
local ATLAS_COLUMNS = 16
local ROOM_WIDTH, ROOM_HEIGHT = 10, 8
-- The colour number the base slot is filled with.
TerrainArtGeometry.BASE_COLOUR_NUMBER = 2
TerrainArtGeometry.CONTOUR_COLOUR_NUMBER = 3
-- Lifts the contour off its top so the two never fight for depth.
local CONTOUR_LIFT = 1 / 256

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

local function piece_top(vertices, geometry, piece, id)
    local x0, x1, z0, z1, y = piece.x0, piece.x1, piece.z0, piece.z1, piece.level
    local cell_x, cell_z = piece.cell.x, piece.cell.z
    -- Seen from above, the metatile's top row lies north.
    textured_quad(vertices, geometry, id, { { x0, y, z1 }, { x1, y, z1 }, { x1, y, z0 }, { x0, y, z0 } },
        x0 - cell_x, z0 - cell_z, x1 - cell_x, z1 - cell_z)
end

-- The contour along the top edge of a side, one game pixel deep into its cell's top.
local function contour(vertices, geometry, surface)
    local width = 1 / METATILE_PIXELS
    local y = surface.y1 + CONTOUR_LIFT
    local x0, x1, z0, z1 = surface.x0, surface.x1, surface.z0, surface.z1
    if surface.facing == "north" then z1 = z0 + width
    elseif surface.facing == "south" then z0 = z1 - width
    elseif surface.facing == "west" then x1 = x0 + width
    else x0 = x1 - width end
    textured_quad(vertices, geometry, geometry.contour_slot, { { x0, y, z1 }, { x1, y, z1 }, { x1, y, z0 }, { x0, y, z0 } },
        0, 0, 1, 1)
end

local function painted_side(vertices, geometry, surface, bands)
    for _, band in ipairs(bands) do
        local a, b, c, d = TerrainGeometry.side_corners({ facing = surface.facing, x0 = surface.x0,
            x1 = surface.x1, z0 = surface.z0, z1 = surface.z1, y0 = band.y0, y1 = band.y1 })
        textured_quad(vertices, geometry, band.id, { a, b, c, d }, surface.u0 or 0, band.v0, surface.u1 or 1, band.v1)
    end
end

-- The map's metatiles as colour numbers in one atlas, then the base and contour slots, then one slot per
-- `cutouts` metatile whose background is transparent, then one per `lightened` metatile a shade lighter, then one per
-- `lifted` metatile ({ [id] = the picture behind it }) holding only what it draws over that. `atlas_slots` names each pixel's slot, false where
-- it is transparent.
function TerrainArtGeometry.atlas(art, cutouts, lightened, lifted)
    assert(type(art) == "table" and type(art.metatiles) == "table"
        and type(art.rooms) == "table" and type(art.metatile_count) == "number"
        and art.metatile_count >= 1 and art.metatile_count <= 255
        and type(art.attributes) == "table", "map art bundle is malformed")
    local base_slot = art.metatile_count
    local contour_slot = base_slot + 1
    local lifted_ids = {}
    for id in pairs(lifted or {}) do lifted_ids[#lifted_ids + 1] = id end
    table.sort(lifted_ids)
    local light_base = contour_slot + #(cutouts or {})
    local lifted_base = light_base + #(lightened or {})
    local last_slot = lifted_base + #lifted_ids
    local atlas_width = ATLAS_COLUMNS * METATILE_PIXELS
    local atlas_height = math.ceil((last_slot + 1) / ATLAS_COLUMNS) * METATILE_PIXELS
    local atlas_pixels, atlas_slots = {}, {}
    local function fill(id, value_at)
        local atlas_x, atlas_y = slot(id)
        for pixel = 0, METATILE_PIXELS * METATILE_PIXELS - 1 do
            local value = value_at(pixel)
            local index = (atlas_y + math.floor(pixel / METATILE_PIXELS)) * atlas_width + atlas_x
                + pixel % METATILE_PIXELS + 1
            if value then
                assert(type(value) == "number" and value == math.floor(value)
                    and value >= 0 and value <= 3, "source metatile palette index is invalid")
                atlas_pixels[index], atlas_slots[index] = value, id
            else
                atlas_pixels[index], atlas_slots[index] = 0, false
            end
        end
    end
    for id = 0, art.metatile_count - 1 do
        local pixels = assert(art.metatiles[id + 1], "source metatile pixels are missing")
        assert(#pixels == METATILE_PIXELS * METATILE_PIXELS, "source metatile is not 16x16")
        fill(id, function(pixel) return pixels[pixel + 1] end)
    end
    fill(base_slot, function() return TerrainArtGeometry.BASE_COLOUR_NUMBER end)
    fill(contour_slot, function() return TerrainArtGeometry.CONTOUR_COLOUR_NUMBER end)
    local cutout_slots = {}
    for index, id in ipairs(cutouts or {}) do
        local pixels = assert(art.metatiles[id + 1], "cutout metatile is missing")
        local background = TerrainArtGeometry.background(pixels)
        cutout_slots[id] = contour_slot + index
        fill(cutout_slots[id], function(pixel) return not background[pixel] and pixels[pixel + 1] end)
    end
    local light_slots = {}
    for index, id in ipairs(lightened or {}) do
        local pixels = assert(art.metatiles[id + 1], "lightened metatile is missing")
        light_slots[id] = light_base + index
        fill(light_slots[id], function(pixel) return math.max(0, pixels[pixel + 1] - 1) end)
    end
    for index, id in ipairs(lifted_ids) do
        local pixels, behind = art.metatiles[id + 1], art.metatiles[lifted[id] + 1]
        cutout_slots[id] = lifted_base + index
        fill(cutout_slots[id], function(pixel) return TerrainArtGeometry.differs(pixels, behind, pixel) and pixels[pixel + 1] end)
    end
    return { map = art.map, attributes = art.attributes, light_slots = light_slots, base_slot = base_slot, contour_slot = contour_slot,
        cutout_slots = cutout_slots, atlas_pixels = atlas_pixels, atlas_slots = atlas_slots,
        atlas_width = atlas_width, atlas_height = atlas_height }
end

-- Whether a pixel is drawn over the picture behind it: it differs from it, or most round it do.
function TerrainArtGeometry.differs(pixels, behind, pixel)
    local x, y, count = pixel % METATILE_PIXELS, math.floor(pixel / METATILE_PIXELS), 0
    if pixels[pixel + 1] ~= behind[pixel + 1] then return true end
    for dy = -1, 1 do
        for dx = -1, 1 do
            local at = ((y + dy) % METATILE_PIXELS) * METATILE_PIXELS + (x + dx) % METATILE_PIXELS + 1
            if pixels[at] ~= behind[at] then count = count + 1 end
        end
    end
    return count >= 5
end

-- The lightest pixels of a metatile joined to its edge: the ground FFA draws round a standing plant.
function TerrainArtGeometry.background(pixels)
    local found, queue = {}, {}
    local function visit(x, y)
        if x < 0 or y < 0 or x >= METATILE_PIXELS or y >= METATILE_PIXELS then return end
        local pixel = y * METATILE_PIXELS + x
        if found[pixel] or pixels[pixel + 1] ~= 0 then return end
        found[pixel] = true
        queue[#queue + 1] = { x, y }
    end
    for edge = 0, METATILE_PIXELS - 1 do
        visit(edge, 0); visit(edge, METATILE_PIXELS - 1); visit(0, edge); visit(METATILE_PIXELS - 1, edge)
    end
    local index = 1
    while queue[index] do
        local x, y = queue[index][1], queue[index][2]
        visit(x + 1, y); visit(x - 1, y); visit(x, y + 1); visit(x, y - 1)
        index = index + 1
    end
    return found
end

-- The atlas position of a point in a slot's picture, both in metatile fractions.
function TerrainArtGeometry.uv(geometry, id, u, v)
    local atlas_x, atlas_y = slot(id)
    return (atlas_x + u * METATILE_PIXELS) / geometry.atlas_width, (atlas_y + v * METATILE_PIXELS) / geometry.atlas_height
end

-- `surfaces` comes from TerrainGeometry.surfaces and `pictures` is a love/render/terrain_pictures.lua.
-- Tops and sides are separate meshes so each draws with its own shade table.
function TerrainArtGeometry.build(world, art, surfaces, pictures)
    local geometry = TerrainArtGeometry.atlas(art)
    local base_slot = geometry.base_slot
    local tops, sides = {}, {}
    for _, piece in ipairs(surfaces.tops) do
        piece_top(tops, geometry, piece, pictures:top(piece.picture))
    end
    for _, surface in ipairs(surfaces.sides) do
        painted_side(sides, geometry, surface, pictures:side(surface, base_slot))
        if not surface.edge then contour(tops, geometry, surface) end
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

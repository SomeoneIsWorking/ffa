-- The colour of a prop voxel face under the scene's palette: paint=tile takes the game pixel above the
-- voxel's column, paint=game the voxel's own colour number, paint=own the file's literal colour.
-- Both game paints resolve through the ramp of the AoM class of the picture under the column (or the
-- entry's own `class`, for a model), tops on the BG shade table and sides one shade darker, exactly as
-- the terrain's faces do. `classes` is love/render/picture_classes.lua's class per metatile.
local StatusPalette = require("love.render.status_palette")
local TerrainArtGeometry = require("love.render.terrain_art_geometry")

local PropPaint = {}

local METATILE_PIXELS = 16

function PropPaint.new(art, scheme, shades, classes)
    local side_shades = TerrainArtGeometry.side_shades(shades)
    return function(entry, voxel, column_x, column_z, top)
        if entry.paint == "own" then
            return assert(entry.model.palette[voxel.color], "authored voxel palette index is missing")
        end
        local cell_x, cell_z = math.floor(column_x), math.floor(column_z)
        -- A model is built on cell (0,0) and drawn elsewhere, so only its own class can colour it.
        assert(not entry.class or entry.paint == "game", "a model with its own class paints its colour numbers")
        local id = not entry.class and TerrainArtGeometry.source_metatile(art, cell_x, cell_z)
        local colors = StatusPalette.colors(scheme:class_ramp(art.map, entry.class or classes[id]),
            top and shades or side_shades)
        local number
        if entry.paint == "game" then
            number = voxel.color - 1
        else
            local px = math.floor((column_x - cell_x) * METATILE_PIXELS + 0.5) % METATILE_PIXELS
            local pz = math.floor((column_z - cell_z) * METATILE_PIXELS + 0.5) % METATILE_PIXELS
            number = art.metatiles[id + 1][pz * METATILE_PIXELS + px + 1]
        end
        local color, color_error = StatusPalette.resolve(colors, number)
        return assert(color, color_error)
    end
end

return PropPaint

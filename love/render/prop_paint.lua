-- The colour of a prop voxel face under the scene's palette: paint=tile takes the game pixel above the
-- voxel's column, paint=game the voxel's own colour number, paint=own the file's literal colour.
-- Both game paints resolve through the ramp of the metatile under the column (or the entry's own
-- `metatile`, for a model standing in for one), tops on the BG shade table and sides one shade darker,
-- exactly as the terrain's faces do.
local StatusPalette = require("love.render.status_palette")
local TerrainArtGeometry = require("love.render.terrain_art_geometry")

local PropPaint = {}

local METATILE_PIXELS = 16

function PropPaint.new(art, scheme, shades)
    local side_shades = TerrainArtGeometry.side_shades(shades)
    return function(entry, voxel, column_x, column_z, top)
        if entry.paint == "own" then
            return assert(entry.model.palette[voxel.color], "authored voxel palette index is missing")
        end
        local cell_x, cell_z = math.floor(column_x), math.floor(column_z)
        local id = entry.metatile or TerrainArtGeometry.source_metatile(art, cell_x, cell_z)
        local colors = StatusPalette.colors(scheme:metatile_ramp(art.map, id, art.attributes[id + 1]),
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

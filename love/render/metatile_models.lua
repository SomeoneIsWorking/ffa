-- The voxel models standing on cells whose picture is a model (love/world/metatile_kinds.lua): trees
-- and bushes. Each model and metatile pair is one mesh built on cell (0,0), drawn once per cell at the
-- cell's own level; a model is painted through the metatile it stands for.
local TerrainArtGeometry = require("love.render.terrain_art_geometry")

local MetatileModels = {}

-- { { entry = prop entry, origins = { { x, y, z }... } }... } in first-seen order.
function MetatileModels.groups(world, art, kinds)
    local groups, by_metatile = {}, {}
    for _, cell in ipairs(world.cells) do
        local id = TerrainArtGeometry.source_metatile(art, cell.x, cell.z)
        if kinds:role(art.map, id, art.attributes[id + 1]) == "model" then
            local group = by_metatile[id]
            if not group then
                local model = kinds:model(art.map, id)
                group = { entry = { model = model.voxels, paint = model.paint, metatile = id,
                    position = { x = 0.5, y = 0, z = 0.5 } }, origins = {} }
                by_metatile[id] = group
                groups[#groups + 1] = group
            end
            group.origins[#group.origins + 1] = { x = cell.x, y = cell.level, z = cell.z }
        end
    end
    return groups
end

return MetatileModels

-- The voxel trees standing where AoM has a tree (a cell whose AoM top is `tree`, tools/aom_surfaces.py),
-- one mesh built on cell (0,0) and drawn at each such cell's level in the tree palette.
local SurfaceModels = {}

SurfaceModels.CLASS = "tree"

-- { { entry = prop entry, origins = { { x, y, z }... } } }; `tree` is the parsed .vox WorldMaps.TREE names.
function SurfaceModels.groups(world, tree)
    local origins = {}
    for _, cell in ipairs(world.cells) do
        if cell.top == SurfaceModels.CLASS then
            origins[#origins + 1] = { x = cell.x, y = cell.level, z = cell.z }
        end
    end
    if #origins == 0 then return {} end
    return { { entry = { model = tree, paint = "game", class = SurfaceModels.CLASS,
        position = { x = 0.5, y = 0, z = 0.5 } }, origins = origins } }
end

return SurfaceModels

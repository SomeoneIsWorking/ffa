-- What each FFA metatile picture shows, learned from AoM: the `seen` class (tools/aom_surfaces.py)
-- the map's authored cells give most often where the picture is drawn, ties to the first by name. A
-- picture no authored cell shows has no class.
local TerrainArtGeometry = require("love.render.terrain_art_geometry")

local PictureClasses = {}

-- `house-face` -> `house`.
function PictureClasses.base(class)
    return (class:gsub("%-face$", ""))
end

-- { [metatile id] = seen class }.
function PictureClasses.of(world, art)
    local counts = {}
    for _, cell in ipairs(world.cells) do
        if cell.seen then
            local id = TerrainArtGeometry.source_metatile(art, cell.x, cell.z)
            counts[id] = counts[id] or {}
            counts[id][cell.seen] = (counts[id][cell.seen] or 0) + 1
        end
    end
    local classes = {}
    for id, by_class in pairs(counts) do
        local best, best_count
        for class, count in pairs(by_class) do
            if not best_count or count > best_count or (count == best_count and class < best) then
                best, best_count = class, count
            end
        end
        classes[id] = best
    end
    return classes
end

return PictureClasses

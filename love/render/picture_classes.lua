-- What each FFA metatile picture shows, learned from AoM where the map's authored cells draw it
-- (tools/aom_surfaces.py's `top` and `seen` per cell): its class is the AoM surface shown there most
-- often, counting the cell's top and what FFA's camera sees, and it is upright (`rock-face`,
-- `house-face`) when the camera most often sees that same surface upright there. A picture no
-- authored cell shows has no class. The map's face picture of a class is the upright picture of that
-- class seen most often among those lying on that class: FFA's cliff art for rock, a house front for
-- house; a water picture AoM sees a bank wall through is not a rock face. The map's dominant face is
-- the face picture of the class most of its cells' faces are.
local TerrainArtGeometry = require("love.render.terrain_art_geometry")

local PictureClasses = {}

local FACE = "-face"
-- Classes that stand on a cell rather than being its ground (tools/aom_surfaces.py OBJECTS).
PictureClasses.OBJECTS = { tree = true, bush = true, boulder = true, house = true, fixture = true }

-- `house-face` -> `house`.
function PictureClasses.base(class)
    return (class:gsub("%-face$", ""))
end

function PictureClasses.upright(class)
    return class:sub(-#FACE) == FACE
end

-- The class with the most votes, ties to the first by name.
local function majority(votes)
    local best, best_count
    for class, count in pairs(votes) do
        if not best_count or count > best_count or (count == best_count and class < best) then
            best, best_count = class, count
        end
    end
    return best
end

local function vote(votes, class, count)
    votes[class] = (votes[class] or 0) + (count or 1)
end

-- { [id] = { shown = votes by base class, seen = votes by seen class, top = votes by top class } }.
local function tallies(world, art)
    local by_id = {}
    for _, cell in ipairs(world.cells) do
        local id = TerrainArtGeometry.source_metatile(art, cell.x, cell.z)
        if cell.seen or cell.top then
            local tally = by_id[id] or { shown = {}, seen = {}, top = {} }
            by_id[id] = tally
            if cell.seen then
                vote(tally.seen, cell.seen)
                vote(tally.shown, PictureClasses.base(cell.seen))
            end
            if cell.top then
                vote(tally.shown, cell.top)
                vote(tally.top, cell.top)
            end
        end
    end
    return by_id
end

-- { [metatile id] = class }.
function PictureClasses.of(world, art)
    local classes = {}
    for id, tally in pairs(tallies(world, art)) do
        local shown, seen = majority(tally.shown), majority(tally.seen)
        classes[id] = seen == shown .. FACE and seen or shown
    end
    return classes
end

-- { [class] = metatile id }: the map's face picture of each class.
function PictureClasses.faces(world, art, classes)
    local best = {}
    for id, tally in pairs(tallies(world, art)) do
        local class = classes[id]
        if class and PictureClasses.upright(class) and majority(tally.top) == PictureClasses.base(class) then
            local count = tally.seen[class] or 0
            local current = best[class]
            if not current or count > current.count or (count == current.count and id < current.id) then
                best[class] = { id = id, count = count }
            end
        end
    end
    local faces, by_face = {}, {}
    for class, entry in pairs(best) do faces[PictureClasses.base(class)] = entry.id end
    for _, cell in ipairs(world.cells) do
        if cell.face then vote(by_face, cell.face) end
    end
    local dominant = majority(by_face)
    faces.dominant = dominant and faces[dominant] or nil
    return faces
end

-- { [class] = metatile id }: the map's ground picture of each class, the flat picture of that class
-- FFA draws most often on cells whose AoM top is the class.
function PictureClasses.grounds(world, art, classes)
    local counts = {}
    for _, cell in ipairs(world.cells) do
        local id = TerrainArtGeometry.source_metatile(art, cell.x, cell.z)
        if cell.top and classes[id] == cell.top then
            counts[cell.top] = counts[cell.top] or {}
            vote(counts[cell.top], id)
        end
    end
    local grounds = {}
    for class, votes in pairs(counts) do
        local best, best_count
        for id, count in pairs(votes) do
            if not best_count or count > best_count or (count == best_count and id < best) then
                best, best_count = id, count
            end
        end
        grounds[class] = best
    end
    return grounds
end

-- A climb rising more than a level per cell is a vine or ladder (AoM's climb channel); a walkable
-- slope rises at most one.
function PictureClasses.steep(climb)
    local run = math.abs(climb.end_x - climb.start_x) + math.abs(climb.end_z - climb.start_z)
    return climb.top - climb.bottom > math.max(run, 1)
end

-- The map's climb picture (the vine): the picture FFA draws most often along its steep climbs' guest
-- paths that is none of the map's ground or face pictures; nil when there is none.
function PictureClasses.climb(world, art, faces, grounds)
    local plain = {}
    for _, id in pairs(faces) do plain[id] = true end
    for _, id in pairs(grounds) do plain[id] = true end
    local votes, counted = {}, {}
    local steps = 8
    for _, climb in ipairs(world.climbs or {}) do
        for step = 0, PictureClasses.steep(climb) and steps or -1 do
            local x = math.floor(climb.start_x + (climb.end_x - climb.start_x) * step / steps)
            local z = math.floor(climb.start_z + (climb.end_z - climb.start_z) * step / steps)
            local at = x * 65536 + z
            local id = TerrainArtGeometry.source_metatile(art, x, z)
            if not counted[at] and not plain[id] then
                counted[at] = true
                vote(votes, id)
            end
        end
    end
    local best, best_count
    for id, count in pairs(votes) do
        if not best_count or count > best_count or (count == best_count and id < best) then
            best, best_count = id, count
        end
    end
    return best
end

return PictureClasses

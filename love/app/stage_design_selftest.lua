-- The hand-designed places, the overworld, the towns and the rooms, against FFA itself, for every room their stage files claim: the walked ground is
-- FFA's collision, every step FFA allows is a step here and moves the player no farther than a step should in
-- 3D, FFA's plants stand where FFA draws them, and the sheets leave no gap between them. A stage file's
-- `decided` record lets one picture cell differ, with its reason. It prints every difference, by sheet, then fails.
local Activation = require("love.app.room_story_activation_selftest")
local Stage = require("love.world.stage")
local StageRecords = require("love.world.stage_records")
local TerrainArtGeometry = require("love.render.terrain_art_geometry")
local TileMutation = require("love.game.room_tile_mutation")
local WorldMapInstall = require("love.app.world_map_install")

local Selftest = {}

-- A step of one picture cell may move the player this far in the world: a cell across and an eighth's slack.
local STEP = 1.3
-- A gap between two sheets is at most this wide; wider empty land is a room nobody has designed yet.
local GAP = 6
-- FFA's two pictures of a room's way out: solid in the metatile table, walked as the room's door stands open.
local DOORWAY = { [0x52] = true, [0x53] = true }
-- Differences printed for each sheet.
local SHOWN = 60

-- The hand-designed places of every map: the overworld, each town, each room.
local function places(app)
    local found = {}
    for _, map in ipairs(app.world_maps.order) do
        local entry = app.world_maps:entry(map)
        for _, stage in ipairs(entry.world.stages or {}) do
            -- FFA's tiles alone say where one walks in a dungeon room (love/app/dungeon_selftest.lua).
            if not stage.kit then found[#found + 1] = { entry = entry, stage = stage } end
        end
    end
    assert(#found > 0, "there is no hand-designed place")
    return found
end

function Selftest.differences(entry, stage)
    local world, art, words = entry.world, entry.room_art_runtime:current(), entry.collision.metatile_attributes
    local found, compared, decided = {}, 0, 0
    local kinds = {}
    -- A town has pictures of its own, so its file says which of them are plants.
    for kind, tile in pairs((stage.apart or stage.indoors) and stage.drawn or StageRecords.PLANTS) do
        if kind ~= "entrance" then kinds[tile] = kind end
    end
    local function differ(sheet, ...)
        found[#found + 1] = string.format("[%s] ", sheet) .. string.format(...)
    end
    local function picture(x, row) return TerrainArtGeometry.source_metatile(art, x, row) end
    local function open(x, row) return TileMutation.open_land(words[picture(x, row) + 1]) end
    local function claimed(x, row) return stage:has_room(math.floor(x / 10), math.floor(row / 8)) end
    local function place(x, row)
        local position = { x = x + 0.5, z = row + 0.5 }
        position.y = world:ground_at(position)
        return position.y and position
    end
    -- Bridges and trails stretch FFA's rows over more ground.
    local function bridged(x, row)
        local walked = stage.walk[Stage.key(x, row)]
        return walked and (walked.bridge or walked.trail)
    end
    -- A town house's door opens at the touch, from the step before it.
    local doors = {}
    for _, thing in ipairs(stage.town) do
        if thing.door then doors[Stage.key(thing.door, thing.z - thing.area.row)] = true end
    end
    local rooms = {}
    for _, room in pairs(stage.rooms) do rooms[#rooms + 1] = room end
    table.sort(rooms, function(a, b) return a.z < b.z or a.z == b.z and a.x < b.x end)
    for _, room in ipairs(rooms) do
        for row = room.z * 8, room.z * 8 + 7 do
            for x = room.x * 10, room.x * 10 + 9 do
                local own = stage.decided[Stage.key(x, row)]
                local here, sheet = place(x, row), room.sheet.name
                compared = compared + 1
                if own then
                    decided = decided + 1
                elseif not (stage.indoors and DOORWAY[picture(x, row)]) and open(x, row) ~= (here ~= nil or doors[Stage.key(x, row)] or false) then
                    differ(sheet, "picture cell %d,%d ($%02x) is %s in FFA but %s here", x, row, picture(x, row),
                        open(x, row) and "open" or "solid", here and "walked" or "not")
                end
                local kind = kinds[picture(x, row)]
                local plant = stage:plant_at(x, row)
                if kind and not own and not (plant and plant.kind == kind) then
                    differ(sheet, "FFA's %s at picture cell %d,%d does not stand here", kind, x, row)
                elseif plant and not kind and not plant.tile and plant.kind ~= "entrance" and plant.shut ~= picture(x, row) then
                    differ(sheet, "the %s at picture cell %d,%d is not in FFA's picture ($%02x) and never shows", plant.kind, x, row, picture(x, row))
                end
                for _, beside in ipairs({ { x + 1, row }, { x, row + 1 } }) do
                    local there = here and claimed(beside[1], beside[2]) and place(beside[1], beside[2])
                    if there and not own and not stage.decided[Stage.key(beside[1], beside[2])] then
                        local from, to = stage:lift(here), stage:lift(there)
                        local moved = math.sqrt((from.x - to.x) ^ 2 + (from.y - to.y) ^ 2 + (from.z - to.z) ^ 2)
                        if not world:floor_for_step(here, there) then
                            differ(sheet, "FFA walks from picture cell %d,%d to %d,%d; here a drop of %g with no climb stops the player", x, row,
                                beside[1], beside[2], math.abs(here.y - there.y))
                        elseif moved > STEP and not bridged(x, row) and not bridged(beside[1], beside[2]) then
                            differ(sheet, "the step from picture cell %d,%d to %d,%d moves the player %.1f cells", x, row, beside[1], beside[2], moved)
                        end
                    end
                end
            end
        end
    end
    -- A trail carries the walker from ground to ground without a jump.
    for _, trail in ipairs(stage.trails) do
        local last
        for step = -8, 16 * trail.rows + 8 do
            local position = { x = trail.x + 0.5, z = trail.row + step / 16 }
            position.y = world:ground_at(position)
            local at = position.y and stage:lift(position)
            if at and last and math.abs(at.y - last.y) + math.abs(at.z - last.z) > 0.6 then
                differ("trail", "the walker jumps at %g,%g", position.x, position.z)
            end
            last = at
        end
    end
    -- Gaps: runs of nothing between two pieces of ground, down a column or along a row.
    local function gaps(outer0, outer1, inner0, inner1, cell_at, name)
        for outer = outer0, outer1 do
            local last
            for inner = inner0, inner1 do
                local cell = cell_at(outer, inner)
                if cell then
                    if last and inner - last > 1 and inner - last <= GAP + 1 then
                        differ(cell.sheet.name, "world cells %s have no ground", name(outer, last + 1, inner - 1))
                    end
                    last = inner
                end
            end
        end
    end
    gaps(stage.x0, stage.x1 - 1, stage.z0, stage.z1 - 1, function(x, z) return stage.cells[Stage.key(x, z)] end,
        function(x, from, to) return string.format("x %d, z %d-%d", x, from, to) end)
    gaps(stage.z0, stage.z1 - 1, stage.x0, stage.x1 - 1, function(z, x) return stage.cells[Stage.key(x, z)] end,
        function(z, from, to) return string.format("x %d-%d, z %d", from, to, z) end)
    return found, compared, decided
end

function Selftest.run(filesystem, rom)
    local app = Activation.new_session(filesystem, rom)
    local shown, count = {}, 0
    for _, place in ipairs(places(app)) do
        WorldMapInstall.install(app, place.entry)
        local found, compared, decided = Selftest.differences(place.entry, place.stage)
        for _, line in ipairs(found) do
            local sheet = line:match("^%[(.-)%]")
            shown[sheet] = (shown[sheet] or 0) + 1
            if shown[sheet] <= SHOWN then print(line) end
        end
        count = count + #found
        print(string.format("map $%02x %s: %d picture cells walk as FFA's do, %d of them decided otherwise", place.entry.map,
            (place.stage.apart or place.stage.indoors) and place.stage.sheets[1].name or "designed overworld", compared, decided))
    end
    assert(count == 0, string.format("the designed places differ from FFA in %d places", count))
    return true
end

return Selftest

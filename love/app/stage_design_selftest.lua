-- The hand-designed overworld against FFA itself, for every room its stage files claim: the walked ground is
-- FFA's collision, every step FFA allows is a step here and moves the player no farther than a step should in
-- 3D, FFA's plants stand where FFA draws them, and the sheets leave no gap between them. A stage file's
-- `decided` record lets one picture cell differ, with its reason. It prints every difference, by sheet, then fails.
local Activation = require("love.app.room_story_activation_selftest")
local Stage = require("love.world.stage")
local StageRecords = require("love.world.stage_records")
local TerrainArtGeometry = require("love.render.terrain_art_geometry")
local TileMutation = require("love.game.room_tile_mutation")

local Selftest = {}

local OVERWORLD = 0x00
-- A step of one picture cell may move the player this far in the world: a cell across and an eighth's slack.
local STEP = 1.2
-- A gap between two sheets is at most this wide; wider empty land is a room nobody has designed yet.
local GAP = 6
-- Differences printed for each sheet.
local SHOWN = 60

local function overworld(app)
    for _, stage in ipairs(app.world.stages) do
        if stage.map == OVERWORLD and not stage.indoors then return stage end
    end
    error("the overworld has no hand-designed stage")
end

function Selftest.differences(app, stage)
    local art, words = app.room_art_runtime:current(), app.map_collision.metatile_attributes
    local found, compared, decided = {}, 0, 0
    local kinds = {}
    for kind, tile in pairs(StageRecords.PLANTS) do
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
        position.y = app.world:ground_at(position)
        return position.y and position
    end
    -- Bridges and trails stretch FFA's rows over more ground.
    local function bridged(x, row)
        local walked = stage.walk[Stage.key(x, row)]
        return walked and (walked.bridge or walked.trail)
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
                elseif open(x, row) ~= (here ~= nil) then
                    differ(sheet, "picture cell %d,%d ($%02x) is %s in FFA but %s here", x, row, picture(x, row),
                        open(x, row) and "open" or "solid", here and "walked" or "not")
                end
                local kind = kinds[picture(x, row)]
                local plant = stage:plant_at(x, row)
                if kind and not own and not (plant and plant.kind == kind) then
                    differ(sheet, "FFA's %s at picture cell %d,%d does not stand here", kind, x, row)
                elseif plant and not kind and plant.kind ~= "entrance" then
                    differ(sheet, "the %s at picture cell %d,%d is not in FFA's picture ($%02x) and never shows", plant.kind, x, row, picture(x, row))
                end
                for _, beside in ipairs({ { x + 1, row }, { x, row + 1 } }) do
                    local there = here and claimed(beside[1], beside[2]) and place(beside[1], beside[2])
                    if there and not own and not stage.decided[Stage.key(beside[1], beside[2])] then
                        local from, to = stage:lift(here), stage:lift(there)
                        local moved = math.sqrt((from.x - to.x) ^ 2 + (from.y - to.y) ^ 2 + (from.z - to.z) ^ 2)
                        if not app.world:floor_for_step(here, there) then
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
        for step = -8, 24 do
            local position = { x = trail.x + 0.5, z = trail.row + step / 16 }
            position.y = app.world:ground_at(position)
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
    local found, compared, decided = Selftest.differences(app, overworld(app))
    local shown = {}
    for _, line in ipairs(found) do
        local sheet = line:match("^%[(.-)%]")
        shown[sheet] = (shown[sheet] or 0) + 1
        if shown[sheet] <= SHOWN then print(line) end
    end
    assert(#found == 0, string.format("the designed overworld differs from FFA in %d places", #found))
    print(string.format("designed overworld: %d picture cells walk as FFA's do, %d of them decided otherwise", compared, decided))
    return true
end

return Selftest

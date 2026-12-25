-- The records of a stage file (data/diorama/stages/*.stage). Each function reads one record into a sheet: one
-- file's own area letters, plan and colours, over the cells and lists it shares with the other sheets of its
-- place (love/world/stage.lua).
local StageRecords = {}

-- How far steps with no depth of their own still run out from their ledge.
local LEAST_RUN = 1 / 8
-- How high a footbridge's logs lie over its banks.
local FOOTBRIDGE_DECK = 0.14
-- The corners a wedge may name, as signs: east is +x, south is +z.
local CORNERS = { nw = { -1, -1 }, ne = { 1, -1 }, sw = { -1, 1 }, se = { 1, 1 } }
StageRecords.CORNERS = CORNERS
local AREA_KINDS = { walk = true, water = true, rock = true }
-- What stands on a cell of its own, and FFA's picture ($xx metatile of map $00) that shows it there.
StageRecords.PLANTS = { tree = 0x37, fellable = 0x7F, bush = 0x36, crystal = 0x46, tusks = 0x48, palm = 0x47, deadwood = 0x35, drift = 0x3D, mound = 0x3E,
    marshleaf = 0x45, shell = 0x1B, boulder = 0x3B,
    post = 0x4E, palisade = 0x4F, entrance = 0x7C }
-- Those FFA has no picture of.
StageRecords.INVENTED_PLANTS = { "snowpine", "snag", "hedge" }
-- A plan cell another sheet holds, or nobody does yet.
local ELSEWHERE = "."

local function key(x, z)
    return tonumber(z) * 65536 + tonumber(x)
end
StageRecords.key = key

local function picture(token, where)
    return assert(tonumber(token:match("^%$(%x%x)$") or "", 16), where .. ": " .. token .. " is not a $xx picture")
end

local Parser = {}

function Parser.stage(stage, row, where)
    local options = {}
    for index = 3, #row do
        local name, value = row[index]:match("^(%l+)=(%S+)$")
        assert(name, where .. ": malformed option " .. row[index])
        options[name] = value
    end
    stage.name, stage.map = row[2], assert(tonumber(options.map, 16), where .. ": stage needs map=")
    stage.indoors, stage.apart, stage.colours_of = options.indoors == "1", options.apart == "1", options.colours
    stage.gloom, stage.lava = options.gloom == "1", options.lava == "1"
    for part in options.rooms:gmatch("[^+]+") do
        local x0, z0, x1, z1 = part:match("^(%d+),(%d+):(%d+),(%d+)$")
        for room_z = assert(tonumber(z0), where .. ": malformed rooms " .. part), tonumber(z1) do
            for room_x = tonumber(x0), tonumber(x1) do
                local at = key(room_x, room_z)
                assert(not stage.rooms[at], where .. ": room " .. room_x .. "," .. room_z .. " is another sheet's")
                stage.rooms[at] = { x = room_x, z = room_z, sheet = stage.sheet }
            end
        end
    end
    local x, z = options.origin:match("^(-?%d+),(-?%d+)$")
    stage.x0, stage.z0 = tonumber(x), tonumber(z)
    stage.z1 = stage.z0
end

-- One level of ground. Sheets that meet on the same ground declare it alike: one name is one area.
function Parser.area(stage, row, where)
    local options = {}
    for index = 8, #row do
        local name, value = row[index]:match("^(%l+)=(%S+)$")
        assert(name == "face" or name == "growth", where .. ": malformed area option " .. row[index])
        options[name] = value
    end
    local face = options.face
    assert(#row >= 7 and #row[2] == 1 and row[2] ~= ELSEWHERE and not stage.areas[row[2]] and AREA_KINDS[row[7]],
        where .. ": area needs a new letter, name, level, picture, row and kind")
    local area = { name = row[3], level = assert(tonumber(row[4])), top = picture(row[5], where),
        row = tonumber(row[6]), kind = row[7], face = face and picture(face, where), growth = options.growth }
    assert((area.kind == "walk") == (area.row ~= nil), where .. ": exactly the walked areas have a picture row")
    local named = stage.named[area.name]
    if named then
        for _, field in ipairs({ "level", "top", "row", "kind", "face", "growth" }) do
            assert(named[field] == area[field], where .. ": another sheet's " .. area.name .. " has another " .. field)
        end
    end
    stage.named[area.name] = named or area
    stage.areas[row[2]] = stage.named[area.name]
end

function Parser.plan(stage, row, where)
    assert(#row == 3 and tonumber(row[2]) == stage.z1, where .. ": plan rows go south one at a time")
    stage.width = stage.width or #row[3]
    assert(#row[3] == stage.width, where .. ": plan row has another width")
    for index = 1, stage.width do
        local letter = row[3]:sub(index, index)
        if letter ~= ELSEWHERE then
            local at = key(stage.x0 + index - 1, stage.z1)
            assert(not stage.cells[at], where .. ": column " .. stage.x0 + index - 1 .. " is another sheet's ground")
            stage.cells[at] = { area = assert(stage.areas[letter], where .. ": unknown area " .. letter), sheet = stage.sheet }
        end
    end
    stage.z1 = stage.z1 + 1
end

-- Cells cut corner to corner: x z corner LETTER, any number of them.
function Parser.wedge(stage, row, where)
    assert(#row > 1 and #row % 4 == 1, where .. ": wedges are x z corner LETTER")
    for index = 2, #row, 4 do
        local cell = assert(stage.cells[key(row[index], row[index + 1])], where .. ": wedge is off the plan")
        local corner, cut = row[index + 2], stage.areas[row[index + 3]]
        assert(CORNERS[corner] and cut and not cell.corner, where .. ": malformed wedge")
        assert(cut ~= cell.area, where .. ": wedge cuts an area from itself")
        cell.corner, cell.cut = corner, cut
    end
end

-- A climb hangs on the south face of (x, z). Stairs may run out from it by whole cells (`depth=N`), over unwalked ground; the
-- picture rows then still count the drop. A `slope` is plain ground that falls evenly over its `depth` cells, where FFA draws no
-- stairs: its picture rows are the drop's and the ground's it runs over. A vine may be drawn longer or shorter than its drop
-- (`tiles=N`), and `depth` is then the ground from its foot to where walking begins, which its last picture row crosses.
function Parser.climb(stage, row, where)
    local x, z = tonumber(row[3]), tonumber(row[4])
    local top, bottom = assert(stage.areas[row[5]], where), assert(stage.areas[row[6]], where)
    local options = { depth = 0 }
    for index = 7, #row do
        local name, value = row[index]:match("^(%l+)=(%d+)$")
        assert(name == "depth" or name == "tiles", where .. ": malformed climb")
        options[name] = tonumber(value)
    end
    local depth, vine = options.depth, row[2] == "vine"
    local climb = { kind = row[2], x = x, z = z, top = top, bottom = bottom, depth = depth,
        run = math.max(depth, LEAST_RUN), first_row = z - top.row + 1, last_row = z + depth - bottom.row }
    assert(vine or climb.kind == "stairs" or climb.kind == "slope" and depth > 0, where .. ": unknown climb " .. climb.kind)
    assert(vine or not options.tiles, where .. ": only a vine has tiles of its own")
    assert(stage:area_at(x, z) == top and stage:area_at(x, z + 1 + depth) == bottom,
        where .. ": climb does not stand between its two areas")
    for step = 1, depth do
        local reached = vine and bottom.level or top.level - (top.level - bottom.level) * step / depth
        assert(stage:area_at(x, z + step).level <= reached, where .. ": rock lies on the climb at " .. x .. "," .. z + step)
    end
    climb.rows = climb.last_row - climb.first_row + 1
    local rows = options.tiles or top.level - bottom.level + (climb.kind == "slope" and depth or 0)
    assert(climb.rows == rows, where .. ": climb's picture rows are not its drop")
    stage.climbs[#stage.climbs + 1] = climb
end

-- A bridge over water, climbing from its north bank to its south one: `rows` of FFA's picture stretched over
-- the cells of water it crosses.
function Parser.bridge(stage, row, where)
    local x, z0, z1 = tonumber(row[2]), tonumber(row[3]), tonumber(row[4]) + 1
    local bridge = { x = x, z0 = z0, z1 = z1, north = assert(stage.areas[row[5]], where), south = assert(stage.areas[row[6]], where),
        row = tonumber(row[7]), rows = tonumber((row[8] or "rows=1"):match("^rows=(%d+)$")), kind = "bridge" }
    assert(stage:area_at(x, z0 - 1) == bridge.north and stage:area_at(x, z1) == bridge.south, where .. ": the bridge ends on other ground")
    assert(z0 - bridge.north.row == bridge.row and z1 - bridge.south.row == bridge.row + bridge.rows,
        where .. ": the bridge's banks are not beside its picture row")
    stage.bridges[#stage.bridges + 1] = bridge
end

-- One picture row of a path, or `rows=N` of them, laid over the world cells z0..z1 between grounds whose picture rows lie apart:
-- columns, first row, cells, and the grounds at the path's north and south ends. The plan draws its steps, as unwalked ground.
function Parser.trail(stage, row, where)
    local x0, x1, z0, z1 = tonumber(row[2]), tonumber(row[3]), tonumber(row[5]), tonumber(row[6]) + 1
    local north, south = assert(stage.areas[row[7]], where), assert(stage.areas[row[8]], where)
    local rows = tonumber((row[9] or "rows=1"):match("^rows=(%d+)$"))
    for x = x0, x1 do
        for z = z0, z1 - 1 do
            local area = stage:area_at(x, z)
            assert(area and area.kind == "rock", where .. ": the trail crosses no ground of its own at " .. x .. "," .. z)
        end
        stage.trails[#stage.trails + 1] = { x = x, row = tonumber(row[4]), rows = rows, z0 = z0, z1 = z1, north = north, south = south }
    end
end

-- A gangway from a cliff's top to a lower bank: a timber stair down to `landing`, then planks on ropes over the water.
-- FFA draws it as planks all the way, `rows` picture rows long.
function Parser.gangway(stage, row, where)
    local x, z0, z1 = tonumber(row[2]), tonumber(row[3]), tonumber(row[4]) + 1
    local bridge = { kind = "gangway", x = x, z0 = z0, z1 = z1, north = assert(stage.areas[row[5]], where), south = assert(stage.areas[row[6]], where),
        row = tonumber(row[7]), rows = tonumber(row[8]:match("^rows=(%d+)$")), landing = tonumber(row[9]:match("^landing=(%S+)$")) }
    assert(stage:area_at(x, z0 - 1) == bridge.north and stage:area_at(x, z1) == bridge.south, where .. ": the gangway ends on other ground")
    assert(z0 - bridge.north.row == bridge.row and z1 - bridge.south.row == bridge.row + bridge.rows,
        where .. ": the gangway's banks are not beside its picture rows")
    stage.bridges[#stage.bridges + 1] = bridge
end

-- A log bridge over water from bank to bank along one row, both banks on one level; a jetty has one bank
-- and ends over the water.
-- Its far end may lie on the next sheet's ground.
function Parser.footbridge(stage, row, where)
    local x0, x1, z, area = tonumber(row[2]), tonumber(row[3]), tonumber(row[4]), assert(stage.areas[row[5]], where)
    local bridge = { x0 = x0, x1 = x1, z = z, area = area, deck = FOOTBRIDGE_DECK }
    assert(row[6] == nil or row[6] == "jetty", where .. ": unknown footbridge " .. tostring(row[6]))
    -- The end of a jetty that lies over the water.
    bridge.jetty = row[6] and (stage:area_at(x0 - 1, z) == area and "east" or "west")
    for x = x0 - (bridge.jetty == "west" and 0 or 1), x1 + (bridge.jetty == "east" and 0 or 1) do
        local under = stage:area_at(x, z)
        local bank = x < x0 or x > x1
        local fits = not under or not bank and under.kind == "water"
            or bank and under.kind == "walk" and under.level == area.level and under.row == area.row
        assert(fits, where .. ": the footbridge does not cross water at " .. x)
        if not bank then stage.raised[key(x, z)] = bridge.deck end
    end
    stage.footbridges[#stage.footbridges + 1] = bridge
end

-- A drawbridge let down from a castle's gate: its cells x0..x1, z0..z1 lie over the moat, and it slopes evenly from the
-- quay north of it to the bank south of it, a low step for each row.
function Parser.drawbridge(stage, row, where)
    local bridge = { kind = "drawbridge", x0 = tonumber(row[2]), x1 = tonumber(row[3]), z0 = tonumber(row[4]), z1 = tonumber(row[5]) + 1,
        north = assert(stage.areas[row[6]], where), south = assert(stage.areas[row[7]], where) }
    bridge.x = bridge.x0
    function bridge:height(z)
        return self.north.level + (self.south.level - self.north.level) * (z - self.z0) / (self.z1 - self.z0)
    end
    assert(bridge.north.row == bridge.south.row, where .. ": the drawbridge's banks have another picture row")
    for x = bridge.x0, bridge.x1 do
        assert(stage:area_at(x, bridge.z0 - 1) == bridge.north and stage:area_at(x, bridge.z1) == bridge.south, where .. ": the drawbridge ends on other ground")
        for z = bridge.z0, bridge.z1 - 1 do assert(stage:area_at(x, z).kind == "water", where .. ": the drawbridge crosses no water") end
    end
    stage.moats[#stage.moats + 1] = bridge
end

-- Coping stones along the southern edge of a quay: x0 x1 z.
function Parser.coping(stage, row, where)
    local coping = { kind = "coping", x = tonumber(row[2]), x1 = tonumber(row[3]), z = tonumber(row[4]) }
    coping.y = assert(stage:area_at(coping.x, coping.z), where .. ": the coping is off the plan").level
    stage.moats[#stage.moats + 1] = coping
end

-- Trees much older or younger than the wood round them: x z size, on a tree already planted.
function Parser.grown(stage, row, where)
    assert(#row % 3 == 1, where .. ": grown trees are x z size")
    for index = 2, #row, 3 do
        local x, z, grown = tonumber(row[index]), tonumber(row[index + 1]), nil
        for _, plant in ipairs(stage.plants) do
            if plant.x == x and plant.z == z and plant.kind == "tree" then grown = plant end
        end
        assert(grown, where .. ": no tree stands at " .. x .. "," .. z).size = tonumber(row[index + 2])
    end
end

-- A cave mouth in the south face of (x, z), or of `width=N` cells from x on, or with a `skull` over it. FFA enters it by touching its picture.
-- One `behind=$xx` is plain rock as long as FFA draws that tile there.
function Parser.cave(stage, row, where)
    local cave = { x = tonumber(row[2]), z = tonumber(row[3]), skull = row[4] == "skull", width = 1 }
    cave.behind = row[4] and row[4]:match("^behind=") and picture(row[4]:sub(8), where)
    if row[4] and not cave.skull and not cave.behind then cave.width = assert(tonumber(row[4]:match("^width=(%d)$")), where .. ": malformed cave") end
    local rock, before = stage:area_at(cave.x, cave.z), stage:area_at(cave.x, cave.z + 1)
    assert(rock and before and rock.level - before.level >= 1.5, where .. ": the cave has no cliff to open in")
    assert(not cave.skull or rock.level - before.level >= 4, where .. ": the cliff is too low for a skull")
    for x = cave.x, cave.x + cave.width - 1 do
        assert(stage:area_at(x, cave.z) == rock and stage:area_at(x, cave.z + 1) == before, where .. ": the cave's cliff is not one face")
    end
    cave.row = cave.behind and cave.z - before.row
    cave.top, cave.bottom, cave.flooded = rock.level, before.level, before.kind == "water"
    stage.caves[#stage.caves + 1] = cave
    if cave.skull then stage.skulls[#stage.skulls + 1] = cave end
end

-- A shut door in the south face of (x, z), in a frame of dressed stone. FFA enters it by touching its picture.
function Parser.vault(stage, row, where)
    local vault = { x = tonumber(row[2]), z = tonumber(row[3]) }
    local rock, before = stage:area_at(vault.x, vault.z), stage:area_at(vault.x, vault.z + 1)
    assert(rock and before and rock.level - before.level >= 2, where .. ": the vault has no cliff for its door")
    vault.y = before.level
    stage.vaults[#stage.vaults + 1] = vault
end

-- A level bridge from west to east, high over water: first and last cell across, z, and the ground at both ends.
function Parser.span(stage, row, where)
    local span = { kind = "span", x = tonumber(row[2]), x1 = tonumber(row[3]), z = tonumber(row[4]), area = assert(stage.areas[row[5]], where), rope = row[6] == "rope" }
    assert(stage:area_at(span.x - 1, span.z) == span.area and stage:area_at(span.x1 + 1, span.z) == span.area,
        where .. ": the span ends on other ground")
    for x = span.x, span.x1 do
        local under = stage:area_at(x, span.z)
        assert(under.kind == "water" or under.level <= span.area.level - 4, where .. ": the span crosses neither water nor a chasm")
    end
    span.y, span.water = span.area.level, stage:area_at(span.x, span.z).level
    stage.highland[#stage.highland + 1] = span
end

-- A strand of vine in the rock that nobody can climb: x and z of the cell on top, and the heights it hangs between.
function Parser.ivy(stage, row, where)
    local ivy = { kind = "ivy", x = tonumber(row[2]), z = tonumber(row[3]), top = { level = tonumber(row[4]) }, bottom = { level = tonumber(row[5]) } }
    local above, below = stage:area_at(ivy.x, ivy.z), stage:area_at(ivy.x, ivy.z + 1)
    assert(above and below and above.level >= ivy.top.level and below.level <= ivy.bottom.level, where .. ": the ivy hangs on no rock")
    stage.highland[#stage.highland + 1] = ivy
end

-- Beds of flowers, which the player walks through: x z of their cells.
function Parser.flowers(stage, row, where)
    assert(#row % 2 == 1, where .. ": flowers are x z pairs")
    for index = 2, #row, 2 do
        local x, z = tonumber(row[index]), tonumber(row[index + 1])
        local area = assert(stage:area_at(x, z), where .. ": flowers are off the plan")
        stage.highland[#stage.highland + 1] = { kind = "flowers", x = x, z = z, y = area.level }
    end
end

function Parser.fall(stage, row, where)
    local fall = { x0 = tonumber(row[2]), x1 = tonumber(row[3]), z = tonumber(row[4]),
        top = assert(stage.areas[row[5]], where), bottom = assert(stage.areas[row[6]], where) }
    for x = fall.x0, fall.x1 do
        assert(stage:area_at(x, fall.z) == fall.top and stage:area_at(x, fall.z + 1) == fall.bottom,
            where .. ": the water does not run from its source over this edge into its pool")
    end
    stage.falls[#stage.falls + 1] = fall
end

function Parser.shade(stage, row)
    for x = tonumber(row[2]), tonumber(row[3]) do stage.shaded[key(x, row[4])] = true end
end

function Parser.hut(stage, row, where)
    local hut = { x0 = tonumber(row[2]), x1 = tonumber(row[3]), z = tonumber(row[4]),
        area = assert(stage.areas[row[5]], where), door = tonumber(row[6]) }
    for x = hut.x0, hut.x1 do
        assert(stage:area_at(x, hut.z) == hut.area, where .. ": hut is not on its ground")
        assert(not stage:area_at(x, hut.z - 1) or stage:area_at(x, hut.z - 1).level == hut.area.level,
            where .. ": the hut's back half is not on level ground")
        stage.blocked[key(x, hut.z)] = true
    end
    assert(stage:area_at(hut.door, hut.z + 1) == hut.area, where .. ": the hut's door has no ground before it")
    stage.huts[#stage.huts + 1] = hut
end

-- A castle: x0..x1 with its towers, z of its front wall's cell, ground, door x (`124-125` for a wide gate). `gate=open`
-- or `gate=shut` hangs a portcullis in place of the door, and an open one is walked into. `towers` and `depth` are in
-- cells, `wall` is its height, `style=palace` gives it domes and banners; the towers stand one cell before the wall.
function Parser.castle(stage, row, where)
    local door0, door1 = row[6]:match("^(%d+)%-?(%d*)$")
    local castle = { x0 = tonumber(row[2]), x1 = tonumber(row[3]), z = tonumber(row[4]), area = assert(stage.areas[row[5]], where),
        door0 = tonumber(door0), towers = 2, wall = 5, depth = 3 }
    castle.door1 = tonumber(door1) or castle.door0
    for index = 7, #row do
        local name, value = row[index]:match("^(%l+)=(%S+)$")
        assert(name == "gate" and (value == "open" or value == "shut") or name == "style" and value == "palace"
            or (name == "towers" or name == "wall" or name == "depth" or name == "bell") and tonumber(value),
            where .. ": malformed castle option " .. row[index])
        castle[name] = tonumber(value) or value
    end
    assert(castle.x0 + castle.towers <= castle.door0 and castle.door0 <= castle.door1 and castle.door1 <= castle.x1 - castle.towers,
        where .. ": the castle's door is not in the wall between its towers")
    for x = castle.x0, castle.x1 do
        local tower = x < castle.x0 + castle.towers or x > castle.x1 - castle.towers
        for z = castle.z - castle.depth + 1, castle.z + (tower and 1 or 0) do
            local area = assert(stage:area_at(x, z), where .. ": castle is off the plan")
            assert(area.level == castle.area.level, where .. ": the castle is not on level ground")
            local passage = castle.gate == "open" and z == castle.z and x >= castle.door0 and x <= castle.door1
            if not passage then stage.blocked[key(x, z)] = true end
        end
    end
    stage.castles[#stage.castles + 1] = castle
end

-- Boulders: x z size, where nobody walks.
function Parser.stone(stage, row, where)
    assert(#row % 3 == 1, where .. ": stones are x z size")
    for index = 2, #row, 3 do
        local x, z = tonumber(row[index]), tonumber(row[index + 1])
        local area = assert(stage:area_at(math.floor(x), math.floor(z)), where .. ": stone is off the plan")
        assert(area.kind ~= "walk", where .. ": stone lies where the player walks")
        stage.stones[#stage.stones + 1] = { x = x, z = z, y = area.level, size = tonumber(row[index + 2]) }
    end
end

-- What lies on the sands (love/render/stage_sands.lua), x z of its cells: whether the player walks through it.
local SANDS = { ripples = true, shells = true, bones = true, driftwood = false, obelisk = false, pit = true }
for kind, walked in pairs(SANDS) do
    Parser[kind] = function(stage, row, where)
        assert(#row % 2 == 1, where .. ": " .. kind .. " are x z pairs")
        for index = 2, #row, 2 do
            local x, z = tonumber(row[index]), tonumber(row[index + 1])
            local area = assert(stage:area_at(x, z), where .. ": " .. kind .. " is off the plan")
            assert(area.kind ~= "water" and (walked or area.kind ~= "walk"), where .. ": " .. kind .. " lies on " .. area.name)
            stage.sands[#stage.sands + 1] = { kind = kind, x = x, z = z, y = area.level }
        end
    end
end

-- Standing water in a marsh, which the player wades through: x z of its middle, and how far it reaches across and down.
function Parser.pool(stage, row, where)
    assert(#row % 4 == 1, where .. ": pools are x z width length")
    for index = 2, #row, 4 do
        local pool = { kind = "pool", x = tonumber(row[index]), z = tonumber(row[index + 1]), width = tonumber(row[index + 2]), length = tonumber(row[index + 3]) }
        pool.y = assert(stage:area_at(math.floor(pool.x), math.floor(pool.z)), where .. ": pool is off the plan").level
        stage.pools[#stage.pools + 1] = pool
    end
end

-- Banks of vapour in a chasm: x z size, and how far over its floor.
function Parser.vapour(stage, row, where)
    assert(#row % 4 == 1, where .. ": vapours are x z size over")
    for index = 2, #row, 4 do
        local x, z = tonumber(row[index]), tonumber(row[index + 1])
        local area = assert(stage:area_at(math.floor(x), math.floor(z)), where .. ": vapour is off the plan")
        assert(area.kind ~= "walk", where .. ": vapour lies where the player walks")
        stage.vapours[#stage.vapours + 1] = { x = x, z = z, y = area.level + tonumber(row[index + 3]), size = tonumber(row[index + 2]) }
    end
end

-- A room's furniture: kind, x and z of its north-west cell, its size in cells, and with `on=H` that FFA lets
-- the player stand on it, H high. `shut=$xx,$xx` makes a door of it, that the player walks through while its FFA tiles are not those.
function Parser.thing(stage, row, where)
    local thing = { kind = row[2], x = tonumber(row[3]), z = tonumber(row[4]), width = tonumber(row[5]), length = tonumber(row[6]),
        on = row[7] and tonumber(row[7]:match("^on=(%S+)$")) }
    if row[7] and not thing.on then
        local first, second = row[7]:match("^shut=%$(%x%x),%$(%x%x)$")
        assert(first and thing.width == 2 and thing.length == 1, where .. ": malformed on= or shut=")
        thing.shut = { tonumber(first, 16), tonumber(second, 16) }
    end
    for z = thing.z, thing.z + thing.length - 1 do
        for x = thing.x, thing.x + thing.width - 1 do
            local area = assert(stage:area_at(x, z), where .. ": thing is off the plan")
            thing.y = area.level
            if thing.on then stage.raised[key(x, z)] = thing.on else stage.blocked[key(x, z)] = true end
        end
    end
    stage.things[#stage.things + 1] = thing
end

-- A room's walls, `plaster` or `log`, and the far one's height. The plan's rock cells are where they stand, and draw
-- nothing of their own.
function Parser.walls(stage, row, where)
    assert(stage.indoors and (row[2] == "plaster" or row[2] == "log"), where .. ": walls are a room's, plaster or log")
    local height = assert(tonumber(row[3]), where)
    stage.walls[1] = { kind = row[2], height = height, x = stage.x0, z = stage.z0, x1 = stage.x1 - 1, z1 = stage.z1 - 1, y1 = height }
end

-- A village seen from the world: houses smaller than the hero, a well and small trees on unwalked ground.
local function small(stage, kind, x, z, where)
    local area = assert(stage:area_at(math.floor(x), math.floor(z)), where .. ": it is off the plan")
    assert(area.kind ~= "walk", where .. ": a village's " .. kind .. " stands where the player walks")
    local thing = { kind = kind, x = x, z = z, y = area.level }
    stage.village[#stage.village + 1] = thing
    return thing
end

function Parser.house(stage, row, where)
    local house = small(stage, "house", tonumber(row[2]), tonumber(row[3]), where)
    house.width, house.wall, house.roof, house.sign = tonumber(row[4]), tonumber(row[5]), tonumber(row[6]), row[7]
end

function Parser.well(stage, row, where)
    small(stage, "well", tonumber(row[2]), tonumber(row[3]), where)
end

function Parser.sapling(stage, row, where)
    assert(#row % 3 == 1, where .. ": saplings are x z size")
    for index = 2, #row, 3 do
        small(stage, "sapling", tonumber(row[index]), tonumber(row[index + 1]), where).size = tonumber(row[index + 2])
    end
end

-- A town's house: x0..x1, z of its front wall's cell, ground, and door x or `-`. `sign=$xx` stands the picture FFA draws
-- there over the door; `storeys` and `depth`, in cells, are its size; `gables` lists the cells that have one, `-` for none.
function Parser.townhouse(stage, row, where)
    local house = { kind = "townhouse", x0 = tonumber(row[2]), x1 = tonumber(row[3]), z = tonumber(row[4]),
        area = assert(stage.areas[row[5]], where), door = tonumber(row[6]), storeys = 1, depth = 3 }
    house.gables = { house.x0, house.x1 }
    for index = 7, #row do
        local name, value = row[index]:match("^(%l+)=(%S+)$")
        if name == "sign" then house.sign = picture(value, where)
        elseif name == "storeys" or name == "depth" then house[name] = assert(tonumber(value), where)
        elseif name == "gables" then
            house.gables = {}
            for x in value:gmatch("%d+") do house.gables[#house.gables + 1] = tonumber(x) end
        else error(where .. ": unknown option " .. row[index]) end
    end
    assert(house.sign == nil or house.door, where .. ": a sign hangs over a door")
    for z = house.z - house.depth + 1, house.z do
        for x = house.x0, house.x1 do
            assert(stage:area_at(x, z) == house.area, where .. ": the house is not on its ground")
            stage.blocked[key(x, z)], stage.housed[key(x, z)] = true, house.storeys
        end
    end
    assert(not house.door or stage:area_at(house.door, house.z + 1), where .. ": the house's door has no ground before it")
    stage.town[#stage.town + 1] = house
end

-- A closed barrel, and the stone well of a town, each on a cell of its own.
for _, kind in ipairs({ "barrel", "townwell" }) do
    Parser[kind] = function(stage, row, where)
        local x, z = tonumber(row[2]), tonumber(row[3])
        local area = assert(stage:area_at(x, z), where .. ": the " .. kind .. " is off the plan")
        stage.blocked[key(x, z)] = true
        stage.town[#stage.town + 1] = { kind = kind, x = x, z = z, y = area.level }
    end
end

-- The picture this place's map draws a plant with, where it is not the overworld's.
function Parser.drawn(stage, row, where)
    assert(Parser[row[2]], where .. ": no plant is called " .. tostring(row[2]))
    stage.drawn[row[2]] = picture(row[3], where)
end

function Parser.colour(stage, row, where)
    for index = 3, #row do stage.sheet.colours[picture(row[index], where)] = row[2] end
end

-- A picture cell (x row) where the design leaves FFA on purpose, and why.
function Parser.decided(stage, row, where)
    assert(#row > 3, where .. ": a decision needs its reason")
    stage.decided[key(row[2], row[3])] = table.concat(row, " ", 4)
end

-- A picture cell (x row) drawn with another of FFA's tiles, and why: a way that stands for one the design gives up.
function Parser.clearing(stage, row, where)
    assert(#row > 4, where .. ": a clearing needs its tile and its reason")
    stage.clearings[key(row[2], row[3])] = picture(row[4], where)
end

local function plants(kind)
    return function(stage, row, where)
        assert(#row % 2 == 1, where .. ": plants are x z pairs")
        for index = 2, #row, 2 do
            local x, z = tonumber(row[index]), tonumber(row[index + 1])
            local area = assert(stage:area_at(x, z), where .. ": plant is off the plan")
            assert(area.top == 0x00 or area.top == 0x25 or area.top == 0x05 or area.kind == "walk", where .. ": plant stands on " .. area.name)
            -- `row` is the plant's own picture row; an invented plant off the walked ground has none.
            stage.plants[#stage.plants + 1] = { kind = kind, x = x, z = z, y = area.level,
                row = area.row and z - area.row,
                -- In a wild wood they do not stand in rows.
                stray = area.growth == "bracken" and 0.44 or nil }
        end
    end
end
for kind in pairs(StageRecords.PLANTS) do Parser[kind] = plants(kind) end
for _, kind in ipairs(StageRecords.INVENTED_PLANTS) do Parser[kind] = plants(kind) end
for kind, read in pairs(require("love.world.stage_records_heights")) do Parser[kind] = read end

require("love.world.stage_records_works")(Parser, key, picture)
require("love.world.stage_masonry").register(Parser)

StageRecords.read = Parser

return StageRecords

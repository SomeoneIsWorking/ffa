-- The hand-designed hillside (data/diorama/stages/00-hillside.stage) walked in the shipping App: from the
-- New Game spawn the player climbs FFA's route of vines to the hut's door, every ledge is reached, the
-- 3D place of the player never jumps, the hut's door leads into Bogard's house and back, and FFA's own collision agrees with the walked ground.
local Activation = require("love.app.room_story_activation_selftest")
local Reach = require("love.game.navigation_reach")
local RoomFlow = require("love.app.room_flow")
local TileMutation = require("love.game.room_tile_mutation")
local TerrainArtGeometry = require("love.render.terrain_art_geometry")

local Selftest = {}

-- The areas the south meadow leads to, in the order of FFA's vines, and those only the desert leads to.
local CLIMBED = { "meadow", "long", "small", "upper", "middle", "landing", "hut", "front", "far" }
local HIGH = "desert"
-- The top of the stairs inside these rooms; the terrace they climb to is in room (6,2).
local STAIRS = { x = 65.5, z = 24.5 }
local HUT_DOOR = { x = 67.5, z = 36 }
-- FFA walks these picture cells and the design does not, or the reverse; each is a decision.
local DECIDED = {
    ["62,26"] = "the desert's notch is an angled corner", ["67,35"] = "the hut's door is its front",
    ["75,36"] = "ledge ends without a rock spur", ["70,37"] = "ledge ends without a rock spur",
    ["74,37"] = "ledge ends without a rock spur", ["76,41"] = "ledge ends without a rock spur",
}

-- FFA's open ground behind the palisade holds the village's houses; nothing leads into it.
for x = 81, 88 do
    if x ~= 84 then DECIDED[x .. ",56"] = "a house of the village" end
end

local function area_names(stage, seen)
    local names = {}
    for _, node in pairs(seen) do
        local position = node.position
        local walked = stage.walk[stage.key(math.floor(position.x), math.floor(position.z))]
        if walked and stage:covers(position) and not walked.climb then names[walked.area.name] = true end
    end
    return names
end

local function check_collision(app, stage)
    local art, words = app.room_art_runtime:current(), app.map_collision.metatile_attributes
    local compared, decided = 0, 0
    for row = stage.rooms.z0 * 8, stage.rooms.z1 * 8 + 7 do
        for x = stage.rooms.x0 * 10, stage.rooms.x1 * 10 + 9 do
            local open = TileMutation.open_land(words[TerrainArtGeometry.source_metatile(art, x, row) + 1])
            local walked = app.world:ground_at({ x = x + 0.5, z = row + 0.5 }) ~= nil
            assert(open == walked or DECIDED[x .. "," .. row], string.format(
                "picture cell (%d,%d) is %s in FFA but %s here", x, row, open and "open" or "solid",
                walked and "walked" or "blocked"))
            compared, decided = compared + 1, decided + (open ~= walked and 1 or 0)
        end
    end
    return compared, decided
end

local function walk(app, stage, seen, target)
    local cursor, directions = assert(seen[Reach.key(target)] and Reach.key(target), "the hut's door is not reached"), {}
    while seen[cursor].from do
        table.insert(directions, 1, seen[cursor].direction)
        cursor = seen[cursor].from
    end
    local last = assert(stage:lift(app.simulation.position))
    local climbed = 0
    for _, direction in ipairs(directions) do
        for _ = 1, Reach.LATTICE_TICKS do
            assert(app.simulation:tick({ [direction] = true }), "the searched path refused a step")
            assert(RoomFlow.activate(app, false).ok)
            local at = assert(stage:lift(app.simulation.position), "the walk left the 3D place")
            local moved = math.abs(at.x - last.x) + math.abs(at.y - last.y) + math.abs(at.z - last.z)
            assert(moved <= 3 / 16, string.format("the player jumps %g at (%g,%g)", moved,
                app.simulation.position.x, app.simulation.position.z))
            climbed = climbed + math.max(0, at.y - last.y)
            last = at
        end
    end
    return #directions, climbed
end

-- The hut's door leads into Bogard's house (data/diorama/stages/06-bogards-house.stage) and back out.
local function visit_house(app)
    local function hold(button, ticks, map)
        if button then app.input:keypressed(button) end
        for _ = 1, ticks do app:update(app.FIXED_STEP_SECONDS) end
        if button then app.input:keyreleased(button) end
        assert(app.room_session.location.map == map, string.format("holding %s leads to map $%02X, not $%02X",
            tostring(button), app.room_session.location.map, map))
    end
    hold("up", 100, 0x06)
    local house = assert(app.world:stage_at(app.simulation.position), "Bogard's house is not a designed place")
    assert(house:lift(app.simulation.position), "the player stands outside Bogard's house")
    assert(#app.room_session.current.actors == 1, "Bogard is not at home")
    hold("down", 60, 0x00)
    hold(nil, 60, 0x00)
    assert(app.world:stage_at(app.simulation.position):lift(app.simulation.position), "leaving the house leaves the hillside")
end

-- The bridge carries the player from the low bank to the meadow without a jump at either end.
local function cross_bridge(app, stage, seen)
    local bridge = assert(stage.bridges[1])
    assert(seen[Reach.key({ x = bridge.x, z = bridge.row + 1.5 })], "the spawn does not cross the bridge")
    local last
    for step = -8, 24 do
        local position = { x = bridge.x + 0.5, z = bridge.row + step / 16 }
        position.y = assert(app.world:ground_at(position), "the way over the bridge has a hole")
        local at = assert(stage:lift(position))
        assert(not last or math.abs(at.y - last.y) + math.abs(at.z - last.z) < 0.5, "the player jumps on the bridge at row " .. position.z)
        last = at
    end
end

function Selftest.run(filesystem, rom)
    local app = Activation.new_session(filesystem, rom)
    local stage = assert(app.world:stage_at(app.simulation.position), "the New Game spawn is not on the hillside")
    local compared, decided = check_collision(app, stage)
    local seen = Reach.search(app.world, app.prop_collision, app.simulation.position)
    local names = area_names(stage, seen)
    for _, name in ipairs(CLIMBED) do assert(names[name], "the spawn does not reach the " .. name) end
    assert(not names[HIGH], "the spawn walks up to the desert, which FFA reaches only from the north")
    local desert = { x = 70.5, z = 28.5 }
    desert.y = assert(app.world:floor_at(desert))
    assert(Reach.search(app.world, app.prop_collision, desert)[Reach.key(STAIRS)], "the desert does not reach the stairs' top")
    local steps, climbed = walk(app, stage, seen, { x = HUT_DOOR.x - 0.5, z = HUT_DOOR.z + 0.5 })
    cross_bridge(app, stage, seen)
    visit_house(app)
    print(string.format("hillside: %d picture cells agree with FFA's collision (%d decided otherwise); %d half-cell "
        .. "steps and %.0f levels of vine lead from the spawn to the hut; every ledge is reached; "
        .. "Bogard's house is entered and left", compared, decided, steps, climbed))
    return true
end

return Selftest

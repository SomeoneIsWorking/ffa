-- The feet rule (issue 0184): a position is its feet in AoM's frame and feet on a row edge stand on
-- both rows of their room. FFA tests an object's lower 8px row, which at every 8px-aligned position is
-- one of those rows; the samples below are player walk probes read from the SameBoy oracle.
local Terrain = require("love.world.terrain")

local Selftest = {}

local function world_of(rooms)
    local files, names = {}, {}
    for name, rows in pairs(rooms) do
        local lines = {}
        for z, row in ipairs(rows) do lines[#lines + 1] = string.format("level-row %d  %s", z - 1, row) end
        files["root/" .. name] = table.concat(lines, "\n") .. "\n"
        names[#names + 1] = name
    end
    return Terrain.from_filesystem({
        read = function(_, path) return assert(files[path], "missing fixture " .. path) end,
        exists = function(_, path) return files[path] ~= nil end,
        list = function() return names end,
    }, "root", 0x00)
end

local OPEN = "0 0 0 0 0 0 0 0 0 0"
local WALL = "x1 x1 x1 x1 x1 x1 x1 x1 x1 x1"

-- Player probes at checkObjectTileCollisions 00:18C7 (after its inc D), with the object's raw Y/X
-- read at 00:067F: the 8px row D and left column E the guest tests before an 8px move.
local ORACLE_PROBES = {
    { y = 112, x = 32, d = 12, e = 3, dy = -8, dx = 0 },
    { y = 104, x = 32, d = 11, e = 3, dy = -8, dx = 0 },
    { y = 96, x = 80, d = 12, e = 9, dy = 8, dx = 0 },
    { y = 104, x = 80, d = 13, e = 9, dy = 8, dx = 0 },
    { y = 112, x = 80, d = 13, e = 10, dy = 0, dx = 8 },
    { y = 56, x = 136, d = 6, e = 17, dy = 0, dx = 8 },
    { y = 112, x = 136, d = 13, e = 15, dy = 0, dx = -8 },
    { y = 56, x = 136, d = 6, e = 15, dy = 0, dx = -8 },
}

-- The metatile FFA probes for an 8px move is a cell the feet stand on once the move is made.
local function check_oracle_probes()
    local world = world_of({ ["00-00-00.terrain"] = { OPEN, OPEN, OPEN, OPEN, OPEN, OPEN, OPEN, OPEN } })
    for _, probe in ipairs(ORACLE_PROBES) do
        local lower_row = math.floor(probe.y / 8) - 1
        assert(probe.d == lower_row + probe.dy / 8
            and probe.e == math.floor(probe.x / 8) - 1 + probe.dx / 8,
            "the oracle's probe is the lower 8px row and left column shifted by the move")
        local feet = { x = (probe.x + probe.dx) / 16, z = (probe.y + probe.dy) / 16 }
        local row, columns = math.floor(probe.d / 2), { [math.floor(probe.e / 2)] = true,
            [math.floor((probe.e + 1) / 2)] = true }
        local found = false
        for _, cell in ipairs(world:feet_cells(feet)) do
            found = found or (cell.z == row and columns[cell.x] == true)
        end
        assert(found, string.format("FFA's probe of (%d,%d) is not a cell the feet stand on", probe.x, probe.y))
    end
end

function Selftest.run()
    check_oracle_probes()
    -- 0D(0,7)'s arrival: script_039c lands the feet on the south wall row's edge, y 112.
    local south_wall = world_of({ ["00-00-00.terrain"] = { OPEN, OPEN, OPEN, OPEN, OPEN, OPEN, OPEN, WALL } })
    local arrival = { x = 8.5, y = 0, z = 7 }
    assert(south_wall:ground_at(arrival) == 0
        and south_wall:floor_for_step(arrival, { x = 8.5, y = 0, z = 6.9375 }) == 0
        and south_wall:floor_for_step(arrival, { x = 8.5, y = 0, z = 7.0625 }) == nil,
        "feet on the south wall's edge stand on the row north of it and walk north only")
    -- A house door: FFA's touch fires with the feet on the wall's edge, y 48 below door row 2.
    local door = world_of({ ["00-00-00.terrain"] = { OPEN, OPEN, WALL, OPEN, OPEN, OPEN, OPEN, OPEN } })
    assert(door:floor_for_step({ x = 7.5, y = 0, z = 3.0625 }, { x = 7.5, y = 0, z = 3 }) == 0
        and door:floor_for_step({ x = 7.5, y = 0, z = 3 }, { x = 7.5, y = 0, z = 2.9375 }) == nil,
        "feet reach the north wall's edge and no further")
    -- Feet on an edge do not cut the corner between two ground cells that share only a corner.
    local corner = world_of({ ["00-00-00.terrain"] = { OPEN, OPEN, OPEN, OPEN, OPEN, OPEN,
        "0 0 0 0 x0 0 0 0 0 0", "0 0 0 x0 0 0 0 0 0 0" } })
    assert(corner:floor_for_step({ x = 4, y = 0, z = 7 }, { x = 3.9375, y = 0, z = 7 }) == nil
        and corner:floor_for_step({ x = 4, y = 0, z = 7.0625 }, { x = 4, y = 0, z = 7 }) == 0,
        "a step along an edge keeps to ground joined to the cell it leaves")
    -- A room seam is y 0 of the room below; its feet stand only on that room's rows.
    local seam = world_of({ ["00-00-00.terrain"] = { OPEN, OPEN, OPEN, OPEN, OPEN, OPEN, OPEN, OPEN },
        ["00-00-01.terrain"] = { WALL, OPEN, OPEN, OPEN, OPEN, OPEN, OPEN, OPEN } })
    assert(seam:ground_at({ x = 1.5, z = 8 }) == nil and seam:ground_at({ x = 1.5, z = 7.9375 }) == 0,
        "feet on a room seam stand in the room below")
    print(string.format("terrain occupancy: %d SameBoy walk probes land on the feet's cells; south-wall "
        .. "arrival, north-wall door edge, no corner cut, room seam", #ORACLE_PROBES))
    return true
end

return Selftest

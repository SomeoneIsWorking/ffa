local AttackCollision = require("love.game.attack_object_tile_collision")
local Terrain = require("love.world.terrain")

local Selftest = {}

-- Room (7,5) at level 0; local cell (3,3) is the token under test.
local function world(blocked_token)
    local rows = {}
    for z = 0, 7 do
        local cells = {}
        for x = 0, 9 do cells[#cells + 1] = (x == 3 and z == 3) and blocked_token or "0" end
        rows[#rows + 1] = "level-row " .. z .. " " .. table.concat(cells, " ")
    end
    local files = {
        ["fixture/00-07-05.terrain"] = table.concat(rows, "\n") .. "\n",
    }
    return Terrain.from_filesystem({
        read = function(_, path) return assert(files[path], path) end,
        exists = function(_, path) return files[path] ~= nil end,
        list = function() return { "00-07-05.terrain" } end,
    }, "fixture", 0x00)
end

-- Room tiles whose 8px tile (6,7) -- metatile (3,3) -- carries `word`; every other tile is open land.
local function room_tiles(word, writes)
    return {
        attribute = function(_, tile_x, tile_y) return (tile_x == 6 and tile_y == 7) and word or 0x0530 end,
        set_tile = function(room, command)
            writes[#writes + 1] = { room = room, command = command }
            return { ok = true }
        end,
    }
end

local function launch(animation_type, step, special)
    return { animation_type = animation_type, step = step or 1, special = special == true, facing = 0 }
end

-- attackTile 01:51E1 through the probe: the Mattock (type $46) clears a class-2 rock, the sword does not.
local function check_attack_tiles(anchor)
    local writes = {}
    local rocks = AttackCollision.new(world("0"), nil, room_tiles(0x0502, writes))
    local swung = rocks:probe(0x48, { x = 48, y = 64 }, anchor, launch(0x01))
    assert(swung.ok and swung.allowed and swung.attack_class == 2 and #writes == 0,
        "the sword's animation type 1 leaves a Mattock rock alone")
    local dug = rocks:probe(0x48, { x = 48, y = 64 }, anchor, launch(0x46))
    assert(dug.ok and dug.allowed and #writes == 1 and writes[1].command.tile == 0
        and writes[1].command.x == 3 and writes[1].command.y == 3 and writes[1].room.x == 7 and writes[1].room.z == 5,
        "the Mattock's type $46 writes metatile 0 over the rock's metatile (3,3)")
    -- attackTileChain 01:5214: only the chain ($3), and only three records out, four with a full Will bar.
    local function chain(animation_type, step, special)
        return AttackCollision.new(world("0"), nil, room_tiles(0x0501, writes)):probe(0x48, { x = 48, y = 64 }, anchor,
            launch(animation_type, step, special))
    end
    assert(chain(0x03, 3).pull and not chain(0x03, 2).pull and not chain(0x01, 3).pull)
    assert(chain(0x03, 4, true).pull and not chain(0x03, 3, true).pull)
    local script = AttackCollision.new(world("0"), nil, room_tiles(0x0507, writes)):probe(0x48, { x = 48, y = 64 },
        anchor, launch(0x01))
    assert(script.ok and script.script.index == 0x0B and script.script.collision_flags == 0x48)
    local unmapped = AttackCollision.new(world("0"), nil):preflight(0x48, { x = 48, y = 64 }, anchor)
    assert(not unmapped.ok, "an attack object's class needs the room tiles")
end

-- checkTileCollision 00:1936-1956: Ice (mode 2, $5A) flies over a stump, which bit 8 marks, and dies at the tree.
local function check_shots(anchor)
    local function flies(word)
        local verdict = AttackCollision.new(world("x0"), nil, room_tiles(word, {})):preflight(0x5A, { x = 48, y = 64 }, anchor)
        assert(verdict.ok, verdict.error)
        return verdict.allowed
    end
    assert(flies(0x0500), "a spell does not pass the stump of a tree")
    assert(not flies(0x0404) and not flies(0x0000), "a spell passes a tree or a wall")
end

function Selftest.run()
    local anchor = { x = 72, y = 0, z = 43 }
    check_attack_tiles(anchor)
    check_shots(anchor)
    -- Runtime (48,64) probes source tile (6,7), the authored cell (73.5, 43.5).
    local open = AttackCollision.new(world("0"), nil, room_tiles(0x0530, {}))
    local placed = open:preflight(0x4A, { x = 48, y = 64 }, anchor)
    assert(placed.ok and placed.allowed and placed.reason == "authored_ground"
        and placed.source_tile.x == 6 and placed.source_tile.y == 7
        and placed.authored_probe.x == 73.5 and placed.authored_probe.z == 43.5)

    local walled = AttackCollision.new(world("x0"), nil, room_tiles(0x0404, {}))
    local refused = walled:preflight(0x4A, { x = 48, y = 64 }, anchor)
    assert(refused.ok and not refused.allowed and refused.reason == "authored_ground",
        "an attack object must stop at authored blocked ground even on the level it shares")
    local free = walled:preflight(0x48, { x = 48, y = 64 }, anchor)
    assert(free.ok and free.allowed and free.reason == "no_collision_mode")
    local never = AttackCollision.new(world("0"), nil, room_tiles(0x0530, {})):preflight(0x4E, { x = 48, y = 64 }, anchor)
    assert(never.ok and not never.allowed and never.reason == "blocked_collision_mode")

    local propped = AttackCollision.new(world("0"), {
        blocks_step = function(_, position, floor) return position.x == 73.5 and floor == 0 end,
    }, room_tiles(0x0404, {}))
    local behind_prop = propped:preflight(0x4A, { x = 48, y = 64 }, anchor)
    assert(behind_prop.ok and not behind_prop.allowed, "authored props stop an attack object")
    return true
end

return Selftest

-- Passive respawn through the shipping App in the start area (7,5), an ordinary area: a dead enemy
-- returns at its own spawn point only once the player is RESPAWN_DISTANCE away (issue 0159).
local App = require("love.app")
local Activation = require("love.app.room_story_activation_selftest")
local Respawn = require("love.game.room_passive_respawn")

local Selftest = {}

local START = { x = 7, z = 5 }

local function tick(app)
    app:update(App.FIXED_STEP_SECONDS)
end

local function in_start(app, position)
    local room = app.world:room_position(position)
    return room and room.x == START.x and room.z == START.z
end

-- A floor position in the start area whose distance to every point satisfies accept.
local function floor_where(app, points, accept)
    for z = START.z * 8, START.z * 8 + 7.5, 0.5 do
        for x = START.x * 10, START.x * 10 + 9.5, 0.5 do
            local position = { x = x, z = z }
            position.y = app.world:floor_at(position)
            local fits = position.y ~= nil and in_start(app, position)
            for _, point in ipairs(points) do
                fits = fits and accept(Respawn.distance(point, position))
            end
            if fits then return position end
        end
    end
    error("the start area has no authored floor at the wanted distance from its spawn points")
end

local function kill(targets)
    for _, target in ipairs(targets) do
        target.pending_damage, target.damage_timer, target.behavior_delay = 0x8000 + target.current_hp, 1, 1
    end
end

-- The runtime's target list is the lifecycle's entry list: one entry and one actor per live record.
local function assert_registered(app)
    local seen = {}
    for _, target in ipairs(app.npc_runtime.targets) do
        assert(not seen[target], "a live enemy appears twice in the runtime")
        seen[target] = true
    end
    assert(app.npc_runtime.targets == app.room_npc_lifecycle.entries
        and #app.npc_runtime.actors == #app.npc_runtime.targets)
end

local function snapshot(bytes)
    return table.concat(bytes, ",")
end

function Selftest.run(filesystem, rom)
    local app = Activation.new_session(filesystem, rom)
    local session = app.room_session
    assert(session.active_room.x == START.x and session.active_room.z == START.z)
    assert(not Respawn.is_quest_area(session:record(START)), "the start area is an ordinary area")
    local points = session.current.respawn.points
    assert(#points == #app.targets and #points > 0 and session.census.living == #points)
    local near = floor_where(app, points, function(distance) return distance < Respawn.RESPAWN_DISTANCE end)
    local far = floor_where(app, { points[1] }, function(distance) return distance >= Respawn.RESPAWN_DISTANCE end)

    app.simulation.position = near
    local first = points[1].occupant
    kill({ first })
    tick(app)
    assert(first.active == false and points[1].occupant == first and session.census.living == #points - 1,
        "the enemy dies through the damage path")
    for _ = 1, 30 do tick(app) end
    assert(points[1].occupant == first and session.census.living == #points - 1,
        "a dead enemy stays dead while the player is near its spawn point")

    app.simulation.position = far
    tick(app)
    local back = points[1].occupant
    local spawn = points[1].request.position_xz
    assert(back ~= first and back.active ~= false and back.actor_id == first.actor_id
        and back.position.x == spawn.x and back.position.z == spawn.z
        and back.position.y == app.world:floor_at(spawn) and session.census.living == #points,
        "the enemy returns at its own spawn point once the player is far from it")
    assert_registered(app)
    for _ = 1, 30 do tick(app) end
    assert(points[1].occupant == back and session.census.living == #points, "one respawn per death")

    app.simulation.position = near
    kill(app.targets)
    tick(app)
    assert(session.census.living == 0 and session.history.bytes[1] == 0x80 and session.history.bytes[2] == 0x75
        and app.room_story_session == nil, "the last kill marks the ordinary area cleared and runs nothing")
    local cleared = snapshot(session.history.bytes)
    for _, point in ipairs(points) do
        app.simulation.position = floor_where(app, { point },
            function(distance) return distance >= Respawn.RESPAWN_DISTANCE end)
        tick(app)
    end
    assert(session.census.living == #points and snapshot(session.history.bytes) == cleared,
        "a refill raises the living count and leaves the cleared history alone")
    assert_registered(app)
    app.simulation.position = near
    kill(app.targets)
    tick(app)
    assert(session.census.living == 0 and snapshot(session.history.bytes) == cleared
        and app.room_story_session == nil, "a second drop to zero changes nothing")
    print(string.format("passive respawn: (7,5) refills %d spawn points at >= %d units, none while near; "
        .. "a second clear leaves the history and stories alone", #points, Respawn.RESPAWN_DISTANCE))
    return true
end

return Selftest

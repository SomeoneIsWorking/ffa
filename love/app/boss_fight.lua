-- The live boss of the room: love/game/boss_runtime.lua's guest bytes put in the authored world, what it
-- shoots, starts and leaves behind, and the objects a weapon, a spell or the player can touch.
-- One fight at a time, as wBossFirstObjectID has it; leaving the room ends it (bossClearStatsObjects 04:4425).
local Assets = require("love.assets.boss")
local BossRuntime = require("love.game.boss_runtime")

local BossFight = {}

-- A boss walks in from past the picture's edges on wrapping bytes: this far on, a byte is before the left
-- or the top edge rather than past the right or the bottom one.
BossFight.WRAP_X, BossFight.WRAP_Y = 208, 176
BossFight.VIEW_X, BossFight.VIEW_Y = 168, 144

local function failure(message)
    return { ok = false, error = message }
end

-- Where a part's raw bytes lie in the picture: signed pixels from the room's corner.
function BossFight.pixels(part)
    return part.x > BossFight.WRAP_X and part.x - 0x100 or part.x,
        part.y > BossFight.WRAP_Y and part.y - 0x100 or part.y
end

local function place_part(app, fight, part)
    local x, y = BossFight.pixels(part)
    part.out_of_view = x <= 0 or x >= BossFight.VIEW_X or y <= 0 or y > BossFight.VIEW_Y
    local position = { x = fight.room.x * 10 + x / 16, z = fight.room.z * 8 + y / 16 }
    -- FFA's boss crosses its flat picture; over a wall or a step it keeps the level it came from.
    position.y = app.world:floor_at(position) or part.position and part.position.y or app.simulation.position.y
    part.position = position
end

function BossFight.place(app)
    for _, part in ipairs(app.boss_fight.runtime.parts) do
        if part.active then place_part(app, app.boss_fight, part) end
    end
end

local function hooks(app, fight)
    return {
        -- spawnProjectile 09:4239: from the tile nearest the part, the way the part faces.
        spawn_projectile = function(part)
            local x, y = BossFight.pixels(part)
            local source = { x = math.floor((x + 4) / 8) * 8, y = math.floor((y + 4) / 8) * 8 }
            local position = app.world:position_from_source(fight.room, source)
            if not position then return end
            local spawned = app.projectile_runtime:spawn({ position = position, direction = part.direction,
                owner_object_id = part.object_id, owner = part,
                projectile_type = fight.runtime.definition.projectile_type }, app.simulation.position)
            assert(spawned.ok, spawned.error)
        end,
        start_script = function(index, direction) fight.script = { index = index, direction = direction } end,
        sound = function(request) assert(app.audio_session:sound_effect(request)) end,
    }
end

-- spawnBoss 04:42F7. An object the table has no room for is never made.
function BossFight.spawn(app, boss_id)
    local definition, definition_error = Assets.decode(app.rom_bytes, boss_id)
    if not definition then return failure(definition_error) end
    local room = app.room_session.active_room
    if not room then return failure(string.format("boss %d has no authored room to fight in", boss_id)) end
    BossFight.clear(app)
    local fight = { map = app.room_session.location.map, room = { x = room.x, z = room.z },
        lifecycle = app.room_npc_lifecycle }
    fight.runtime = BossRuntime.new(definition, app.random_state, hooks(app, fight))
    for _, part in ipairs(fight.runtime.parts) do
        part.object_id = fight.lifecycle.slots:allocate_object()
        part.active, part.current_hp = part.object_id ~= nil, 1
    end
    app.boss_fight = fight
    BossFight.place(app)
    return { ok = true, boss_id = boss_id }
end

function BossFight.clear(app)
    local fight = app.boss_fight
    if not fight then return end
    for _, part in ipairs(fight.runtime.parts) do
        if part.object_id then fight.lifecycle.slots:release_object(part.object_id) end
    end
    app.boss_fight = nil
end

-- A room other than the fight's ends it; the same room populated again keeps it.
function BossFight.enter_room(app, room)
    local fight = app.boss_fight
    if fight and not (room and app.room_session.location.map == fight.map and room.x == fight.room.x and room.z == fight.room.z) then
        BossFight.clear(app)
    end
end

-- The room's objects with the boss's among them: every one, for a projectile that follows its owner, or
-- only those a blow lands on.
function BossFight.objects(app, hittable_only)
    local fight = app.boss_fight
    if not fight or hittable_only and not fight.runtime:hittable() then return app.targets end
    local objects = {}
    for _, target in ipairs(app.targets) do objects[#objects + 1] = target end
    for _, part in ipairs(fight.runtime.parts) do
        if part.active then objects[#objects + 1] = part end
    end
    return objects
end

return BossFight

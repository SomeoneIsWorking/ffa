-- The shots of the teaser (tools/film_teaser.py). A beat is the length of a step of the title theme's bar.
local BEAT = 0.7032
local ORIGINALS = "env-assets/compare/rooms/original/"

local function between(from, to) return function(second) return math.max(0, math.min(1, (second - from) / (to - from))) end end
local function gone(from, to) local through = between(from, to) return function(second) return 1 - through(second) end end

-- FFA's own picture of Topple, seen from straight above, that rises into the village as the camera comes down.
local function rising(name, colour)
    return { name = name, colour = colour, scene = "place-0e-15-5-10", empty = true, seconds = 13 * BEAT, from = { x = 15, y = 0, z = 4 }, tall = 0.7,
        picture = { path = ORIGINALS .. "0E-1-0.png", x = 10, z = 0, alpha = gone(4 * BEAT, 6.5 * BEAT), dark = gone(4 * BEAT, 6.5 * BEAT) },
        camera = { { at = 0, width = 15.2, tilt = 32, z = 0.16 }, { at = 3.5 * BEAT, width = 14.8, tilt = 32, z = 0.16 },
            { at = 8.5 * BEAT, width = 14, tilt = 0, y = 0.8, z = -0.4 }, { at = 13 * BEAT, width = 17, x = -4, tilt = 0, y = 0.8, z = 1 } } }
end

local function glide(name, scene, beats, from, to, more)
    from.at, to.at = 0, beats * BEAT
    local shot = { name = name, scene = scene, seconds = beats * BEAT, camera = { from, to }, even = true, empty = true, tall = 0.62 }
    for key, value in pairs(more or {}) do shot[key] = value end
    return shot
end

-- The game played while it is filmed: `keys` is { second, key, seconds held }, `boss` a boss put into the room, `spell` what
-- the hero casts.
local function played(name, scene, beats, from, to, keys, more)
    local press, release = {}, {}
    local function add(list, frame, key) list[frame] = list[frame] or {} table.insert(list[frame], key) end
    for _, key in ipairs(keys) do
        local frame = math.floor(key[1] * 60) + 1
        add(press, frame, key[2])
        add(release, frame + math.max(2, math.floor((key[3] or 0.08) * 60)), key[2])
    end
    local shot = glide(name, scene, beats, from, to, { empty = false, live = true, press = press, release = release })
    shot.prepare = function(app)
        if more.boss then
            local spawned = require("love.app.boss_fight").spawn(app, more.boss)
            assert(spawned.ok, spawned.error)
        end
        require("love.app.room_story_activation_selftest").unharmed(app)
        if more.spell then app.inventory.equipped_magic_id, app.player_mana.current_mana = 0x80 + more.spell, 99 end
        app.simulation.facing = more.facing or "north"
        for _ = 1, (more.before or 0) * 60 do app:update(app.FIXED_STEP_SECONDS) end
    end
    return shot
end

-- The story's player fights the room's monsters while it is filmed.
local function fought(name, scene, beats, from, to, wait, tall)
    local shot = glide(name, scene, beats, from, to, { empty = false, live = true, bot = wait, tall = tall })
    shot.prepare = function(app)
        app.inventory:give_equipment(5)
        require("love.app.room_story_activation_selftest").unharmed(app)
    end
    return shot
end

return {
    rising("rise-gb", "gb"), rising("rise", "colour"),
    glide("hill", "view-70-43-20", 6, { width = 25, x = 0, z = 1 }, { width = 17, x = -3.5, z = -3 }),
    glide("falls", "place-0f-5-44-20", 5, { width = 23, z = 1 }, { width = 17, z = -1 }),
    glide("town-gb", "place-0e-15-58-26", 6, { width = 22, x = -5 }, { width = 22, x = 3 }, { colour = "gb" }),
    glide("town", "place-0e-15-58-26", 6, { width = 22, x = -5 }, { width = 22, x = 3 }),
    glide("jadd", "place-0e-15-36-20", 5, { width = 20, x = -3 }, { width = 18, x = 3 }),
    glide("vault", "place-0f-15-28-20", 5, { width = 20, x = -2, z = -1 }, { width = 17, x = 2, z = 1 }),
    glide("hearth", "place-03-37-42-6", 4, { width = 5, x = -3, z = -1.3 }, { width = 3.8, x = -2.8, z = -1.5 }, { tall = 0.8 }),
    glide("viaduct", "place-0f-24-36-20", 5, { width = 21, x = -4 }, { width = 21, x = 3 }),
    glide("ship", "place-0e-45-12-24", 5, { width = 28, x = -5 }, { width = 28, x = 4 }),
    glide("tree", "place-0f-55-7-18", 4.7, { width = 14, z = -1.5 }, { width = 24.5, z = -6.8, x = 1.2 }),
    glide("cliff", "place-0f-55-54-22", 5, { width = 22, z = 2 }, { width = 18, z = -2 }),
    played("dragon", "place-01-5-6-14", 6, { width = 15, z = -2 }, { width = 12, z = -2 }, { { 0.6, "v" }, { 2.4, "v" } }, { boss = 20, spell = 8, before = 1.5 }),
    played("kary", "place-01-5-6-14", 6, { width = 15, z = -2 }, { width = 12, z = -2 }, { { 0.6, "v" }, { 2.4, "v" } }, { boss = 14, spell = 5, before = 1.5 }),
    fought("fight", "place-0c-15-44-14", 5, { width = 11, x = 0.4, z = -1.2 }, { width = 9.5, x = 1.6, z = -1.8 }, 40, 0.55),
    fought("fight-deck", "place-0e-25-12-14", 6, { width = 15 }, { width = 13, x = 1.5, z = -0.5 }, 40),
}

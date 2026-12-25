-- The blows and deaths of creatures and bosses, seen by watching them from tick to tick: what was struck flashes, shakes and throws
-- sparks, and what falls goes to pieces where it stood. No figure loses a part of itself on the way, as FFA's do: the hero never blinks out
-- of sight, and a dying boss stands whole in its last living pose until it bursts. It changes nothing in the fight. Drawn by love/render/diorama.lua with
-- love/render/spell_light.lua (the sparks) and love/render/shatter.lua (the pieces).
local DamageReaction = require("love.game.damage_reaction")

local BlowEffects = {}
BlowEffects.__index = BlowEffects

-- How long each shows, in ticks; a struck figure is white for FLASH of them and shakes for SHAKE.
BlowEffects.HIT, BlowEffects.DEATH, BlowEffects.FLASH, BlowEffects.SHAKE = 14, 54, 5, 12
-- A dying boss bursts here and there this often.
BlowEffects.BURST_EVERY = 7
-- It turns white with every third burst, and shakes harder until this many ticks have gone.
BlowEffects.WORST = 150
-- An untouchable hero pales and comes back, this many ticks each.
BlowEffects.PALE = 6
local HERO = "hero"
-- A struck creature faces the blow and is driven the other way.
local WAYS = { [1] = { -1, 0 }, [2] = { 1, 0 }, [4] = { 0, 1 }, [8] = { 0, -1 } }

function BlowEffects.new()
    return setmetatable({ clock = 0, events = {}, struck = {}, timers = {}, seen = {} }, BlowEffects)
end

function BlowEffects:_event(kind, item, way, life)
    local at = item.position
    if not at or item.out_of_view then return end
    self.events[#self.events + 1] = { kind = kind, born = self.clock, life = life, position = { x = at.x, y = at.y, z = at.z },
        pose = item.pose, item = item, way = way or { 0, 0 }, boss = item.boss ~= nil }
end

-- `way` is where the blow drives it.
function BlowEffects:_hit(item, way)
    self.struck[item] = self.clock
    self:_event("hit", item, way, BlowEffects.HIT)
end

-- A blow throws the hero away from what struck; a spike only hurts.
local THROWN = { east = { 1, 0 }, west = { -1, 0 }, north = { 0, -1 }, south = { 0, 1 } }
function BlowEffects:_hero(app)
    local timer = app.player_hurt and app.player_hurt.timer or 0
    if timer > (self.hero_timer or 0) then
        self.struck[HERO] = self.clock
        self:_event("hit", app.simulation, THROWN[app.player_hurt.thrown], BlowEffects.HIT)
    end
    self.hero_timer, self.guarded = timer, timer > 0 and self.clock or nil
end

function BlowEffects:_creatures(app)
    for _, target in ipairs(self.seen) do
        if target.active == false and target.current_hp == 0 and self.timers[target] then
            self:_event("death", target, WAYS[self.ways[target]], BlowEffects.DEATH)
            self.timers[target], self.struck[target] = nil, nil
        end
    end
    local seen, ways = {}, {}
    for _, target in ipairs(app.targets) do
        if target.active ~= false and (target.current_hp or 0) > 0 then
            local timer = target.damage_timer or 0
            if timer > (self.timers[target] or 0) and timer >= DamageReaction.REVERSE_THRESHOLD then
                self:_hit(target, WAYS[(target.direction or 0) % 0x10])
            end
            self.timers[target] = timer
            seen[#seen + 1] = target
            ways[target] = timer > 0 and self.ways and self.ways[target] or (target.direction or 0) % 0x10
        end
    end
    self.seen, self.ways = seen, ways
end

-- What a boss looks like now, kept for when it dies.
local KEPT = { "boss", "index", "object_id", "pose", "position", "x", "y", "active", "out_of_view" }
local function likeness(boss, kept)
    kept = kept and kept.runtime == boss and kept or { runtime = boss, definition = boss.definition, parts = {} }
    for index, part in ipairs(boss.parts) do
        local copy = kept.parts[index] or { falls = true }
        for _, field in ipairs(KEPT) do copy[field] = part[field] end
        kept.parts[index] = copy
    end
    return kept
end

-- The dying boss as it is shown, for the boss's own runtime; nothing while it lives.
function BlowEffects:shown_boss(runtime)
    return self.falling and self.falling.runtime == runtime and self.falling or runtime
end

function BlowEffects:_fall(boss)
    local falling = self.falling
    if falling.runtime ~= boss or boss.gone then
        for _, part in ipairs(falling.runtime.gone and falling.parts or {}) do
            if part.active and part.pose then self:_event("death", part, nil, BlowEffects.DEATH) end
        end
        self.falling, self.likeness = nil, nil
        return
    end
    local age = self.clock - falling.since
    if age % BlowEffects.BURST_EVERY == 0 then
        local burst = age / BlowEffects.BURST_EVERY
        for try = 0, #falling.parts - 1 do
            local part = falling.parts[(burst * 5 + try) % #falling.parts + 1]
            if part.active and part.pose and not part.out_of_view then self:_event("burst", part, nil, 26) break end
        end
        if burst % 3 == 0 then falling.lit = self.clock end
    end
end

function BlowEffects:_boss(app)
    local boss = app.boss_fight and app.boss_fight.runtime
    if self.falling then self:_fall(boss) end
    if not boss or boss.gone then return end
    if boss.dead then
        if not self.falling and self.likeness and self.likeness.runtime == boss then
            self.falling, self.likeness.since = self.likeness, self.clock
        end
        return
    end
    self.likeness = likeness(boss, self.likeness)
    if boss.iframes > (self.boss_frames or 0) then
        local struck
        for _, part in ipairs(boss.parts) do
            if part.active and (not struck or part.object_id == app.attack_runtime.last_hit_target) then struck = part end
        end
        for _, part in ipairs(boss.parts) do self.struck[part] = self.clock end
        if struck then self:_hit(struck) end
    end
    self.boss_frames = boss.iframes
end

-- After a gameplay tick: what happened in it.
function BlowEffects:tick(app)
    self:_creatures(app)
    self:_boss(app)
    self:_hero(app)
end

-- Every tick, a script's too, so that nothing hangs in the air while someone speaks.
function BlowEffects:advance()
    self.clock = self.clock + 1
    for index = #self.events, 1, -1 do
        if self.clock - self.events[index].born >= self.events[index].life then table.remove(self.events, index) end
    end
    for item, since in pairs(self.struck) do if self.clock - since > BlowEffects.SHAKE then self.struck[item] = nil end end
end

-- Whether a boss is just now flying to pieces.
function BlowEffects:scattering()
    for _, event in ipairs(self.events) do
        if event.kind == "death" and event.boss then return true end
    end
    return false
end

-- How a struck figure stands: whether it is white now, and how far aside it shakes, in world units.
function BlowEffects:reeling(item)
    local falling = self.falling
    if falling and item.falls then
        local age, side = self.clock - falling.since, math.floor(self.clock / 2) % 2 == 0 and 1 or -1
        return self.clock - (falling.lit or -99) < BlowEffects.FLASH, side * (0.5 + 2 * math.min(age / BlowEffects.WORST, 1)) / 16
    end
    local since = self.struck[item]
    if not since then return false, 0 end
    local age = self.clock - since
    return age < BlowEffects.FLASH, (math.floor(age / 2) % 2 == 0 and 1 or -1) * (1 - age / BlowEffects.SHAKE) * 1.6 / 16
end

-- The same for the hero, and whether they are pale: nothing can touch them just now.
function BlowEffects:hero()
    local white, aside = false, 0
    if self.struck[HERO] then white, aside = self:reeling(HERO) end
    return white, aside, self.guarded ~= nil and self.clock - self.guarded <= 1 and math.floor(self.clock / BlowEffects.PALE) % 2 == 0
end

return BlowEffects

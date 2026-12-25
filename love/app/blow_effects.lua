-- The blows and deaths of creatures and bosses, seen by watching them from tick to tick: what was struck flashes, shakes and throws
-- sparks, and what falls goes to pieces where it stood. It changes nothing in the fight. Drawn by love/render/diorama.lua with
-- love/render/spell_light.lua (the sparks) and love/render/shatter.lua (the pieces).
local DamageReaction = require("love.game.damage_reaction")

local BlowEffects = {}
BlowEffects.__index = BlowEffects

-- How long each shows, in ticks; a struck figure is white for FLASH of them and shakes for SHAKE.
BlowEffects.HIT, BlowEffects.DEATH, BlowEffects.FLASH, BlowEffects.SHAKE = 14, 54, 5, 12
-- A dying boss bursts here and there this often.
BlowEffects.BURST_EVERY = 7
-- A struck creature faces the blow and is driven the other way.
local WAYS = { [1] = { -1, 0 }, [2] = { 1, 0 }, [4] = { 0, 1 }, [8] = { 0, -1 } }

function BlowEffects.new()
    return setmetatable({ clock = 0, events = {}, struck = {}, timers = {}, seen = {} }, BlowEffects)
end

function BlowEffects:_event(kind, item, way, life)
    local at = item.position
    if not at or item.out_of_view then return end
    self.events[#self.events + 1] = { kind = kind, born = self.clock, life = life, position = { x = at.x, y = at.y, z = at.z },
        pose = item.pose, way = way or { 0, 0 }, boss = item.boss ~= nil }
end

-- `way` is where the blow drives it.
function BlowEffects:_hit(item, way)
    self.struck[item] = self.clock
    self:_event("hit", item, way, BlowEffects.HIT)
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

function BlowEffects:_boss(app)
    local boss = app.boss_fight and app.boss_fight.runtime
    local before = self.boss
    if before and before ~= boss and before.gone then
        for _, part in ipairs(before.parts) do
            if part.pose then self:_event("death", part, nil, BlowEffects.DEATH) end
        end
    end
    self.boss = boss
    if not boss then return end
    if boss.iframes > (self.boss_frames or 0) then
        local struck
        for _, part in ipairs(boss.parts) do
            if part.active and (not struck or part.object_id == app.attack_runtime.last_hit_target) then struck = part end
        end
        for _, part in ipairs(boss.parts) do self.struck[part] = self.clock end
        if struck then self:_hit(struck) end
    end
    self.boss_frames = boss.iframes
    if boss.dead and self.clock % BlowEffects.BURST_EVERY == 0 then
        local part = boss.parts[(self.clock * 5 / BlowEffects.BURST_EVERY) % #boss.parts + 1]
        if part.active then self:_event("burst", part, nil, 26) end
    end
end

function BlowEffects:tick(app)
    self.clock = self.clock + 1
    for index = #self.events, 1, -1 do
        if self.clock - self.events[index].born >= self.events[index].life then table.remove(self.events, index) end
    end
    for item, since in pairs(self.struck) do if self.clock - since > BlowEffects.SHAKE then self.struck[item] = nil end end
    self:_creatures(app)
    self:_boss(app)
end

-- How a struck figure stands: whether it is white now, and how far aside it shakes, in world units.
function BlowEffects:reeling(item)
    local since = self.struck[item]
    if not since then return false, 0 end
    local age = self.clock - since
    return age < BlowEffects.FLASH, (math.floor(age / 2) % 2 == 0 and 1 or -1) * (1 - age / BlowEffects.SHAKE) * 1.6 / 16
end

return BlowEffects

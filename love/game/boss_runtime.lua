-- One live boss, as bank $04 runs it (bossUpdate 00:04AA, bossRunLogic 04:4090): the head walks its
-- pattern tree, the body objects stand where the current step puts them, a hit is held for the flicker and
-- then taken, and the last hit starts the death keyframes. Positions are the guest's raw object bytes,
-- which wrap; the App puts them in the authored world (love/app/boss_fight.lua).
local Assets = require("love.assets.boss")

local BossRuntime = {}
BossRuntime.__index = BossRuntime

BossRuntime.IFRAMES, BossRuntime.HIT_SFX, BossRuntime.IMMUNE_SFX = 0x18, 0x0D, 0x15
BossRuntime.SCRIPT_COLLISION_FLAGS = 0x20
-- wBossCurrentHeadYX: Megapede's trail, thirty-two places its links walk one behind the other.
BossRuntime.TRAIL_LENGTH = 32
-- createObject's place until the first move.
BossRuntime.UNPLACED = 0xFE
local DIRECTION_INDEX = { [1] = 0, [2] = 1, [4] = 2, [8] = 3 }

-- rollBossHP 04:4334: sixteen times the row's byte, up to a seventeenth part less at random.
function BossRuntime.roll_hp(hp_roll, random_byte)
    return math.floor(hp_roll * (256 - math.floor(random_byte / 16)) * 16 / 256)
end

-- `hooks`: spawn_projectile(part), start_script(index, direction), sound(request).
function BossRuntime.new(definition, random, hooks)
    local boss = setmetatable({ definition = definition, random = random, hooks = hooks, parts = {}, trail = {},
        hp = BossRuntime.roll_hp(definition.hp_roll, random:next_byte()), dead = false, gone = false,
        iframes = 0, pending_damage = nil, timer = 1, pattern_step = 0, patterns = definition.entrance,
        keyframes = nil, keyframe_step = 0, passes = 1, actions = nil, bodies = nil, step = 0 }, BossRuntime)
    for index = 1, definition.object_count do
        boss.parts[index] = { boss = boss, stats = definition.stats[index], index = index, trail_index = 0,
            collision_flags = definition.stats[index].collision_flags, x = BossRuntime.UNPLACED,
            y = BossRuntime.UNPLACED, direction = 1, frame = 0, active = true }
    end
    boss.trail[0] = { x = BossRuntime.UNPLACED, y = BossRuntime.UNPLACED }
    boss:_choose_pattern()
    boss:_next_pass()
    return boss
end

-- setBossCurrentHeadYX 04:4188 writes the head's place at the head record's own trail index.
function BossRuntime:_set_head(x, y)
    self.trail[self.parts[1].trail_index] = { x = x % 0x100, y = y % 0x100 }
end

-- bossChoosePattern 04:425F. A dead boss has no next pattern: it is gone.
function BossRuntime:_choose_pattern()
    if self.dead then
        self:_finish()
        return false
    end
    local pattern = self.patterns[self.pattern_step + 1]
    if not pattern then
        self.patterns, self.pattern_step = self.definition.attack, 0
        pattern = self.patterns[1]
    end
    self:_set_head(pattern.x, pattern.y)
    self.keyframes, self.keyframe_step = pattern.choices[self.random:next_byte() % 4], 0
    self.pattern_step = self.pattern_step + 1
    return true
end

-- bossNextHeadAction 04:4209: another pass over the same actions, or the next keyframe.
function BossRuntime:_next_pass()
    self.passes = (self.passes - 1) % 0x100
    if self.passes == 0 then
        if not self.keyframes[self.keyframe_step + 1] and not self:_choose_pattern() then return false end
        local keyframe = self.keyframes[self.keyframe_step + 1]
        self.keyframe_step = self.keyframe_step + 1
        self.passes, self.actions, self.bodies = keyframe.passes, keyframe.actions, keyframe.bodies
    end
    self.step = 0
    return true
end

-- bossDoHeadAction 04:419E for one object: its action's side effect, and the head's place it is set from.
function BossRuntime:_act(part, action)
    if action.type == Assets.PROJECTILE and self.definition.projectile_type ~= Assets.NO_PROJECTILE then
        self.hooks.spawn_projectile(part)
    elseif action.type == Assets.SCRIPT then
        self.hooks.start_script(self.definition.defeat_script_index, action.direction)
    end
    local place = self.trail[part.trail_index]
    if action.type == Assets.TRAIL then part.trail_index = (part.trail_index + 1) % BossRuntime.TRAIL_LENGTH end
    return place or { x = 0, y = 0 }
end

local function pose_part(part, action, x, y)
    part.x, part.y, part.direction, part.frame = x % 0x100, y % 0x100, action.direction, action.frame
    part.pose = part.boss.definition.pose(action.frame, DIRECTION_INDEX[action.direction])
end

function BossRuntime:_run_logic()
    self.timer = self.definition.speed
    local action = self.actions[self.step + 1]
    if not action then
        if not self:_next_pass() then return end
        action = self.actions[1]
    end
    local head = self.parts[1]
    local from = self:_act(head, action)
    local x, y = from.x + action.dx, from.y + action.dy
    self:_set_head(x, y)
    pose_part(head, action, x, y)
    for index, body in ipairs(self.bodies[self.step + 1]) do
        local part = self.parts[index + 1]
        local place = self:_act(part, body)
        pose_part(part, body, place.x + body.dx, place.y + body.dy)
    end
    self.step = self.step + 1
end

-- processBossDeath 04:4575: experience and money, each with up to an eighth more at random.
function BossRuntime:_finish()
    local function reward(value)
        return value + math.floor(math.floor(value * self.random:next_byte() / 0x100) / 8)
    end
    self.gone = true
    for _, part in ipairs(self.parts) do part.active = false end
    self.rewards = { experience = reward(self.definition.experience), money = reward(self.definition.money) }
end

-- bossUpdate 00:04AA, once a gameplay tick.
function BossRuntime:tick()
    if self.gone then return end
    if self.iframes > 0 then
        self.iframes = self.iframes - 1
        if self.iframes == 0 and self.pending_damage then self:_take_damage() end
    end
    self.timer = (self.timer - 1) % 0x100
    if self.timer == 0 then self:_run_logic() end
end

-- wVideoOBP1 swaps while bit 3 of the flicker is set (00:04BA).
function BossRuntime:flickers()
    return math.floor(self.iframes / 8) % 2 == 1
end

function BossRuntime:hittable()
    return not self.gone and self.iframes == 0
end

-- processHitBoss 04:4728.
function BossRuntime:hit(damage)
    self.pending_damage, self.iframes = damage, BossRuntime.IFRAMES
    self.hooks.sound(BossRuntime.HIT_SFX)
end

-- The end of a spell's impact spends its damage before the flicker does (01:5C8A).
function BossRuntime:spend_damage()
    if not self.gone and self.pending_damage then self:_take_damage() end
end

function BossRuntime:refuse_hit()
    self.hooks.sound(BossRuntime.IMMUNE_SFX)
end

-- bossTakeDamage 04:45FA; bossKilled 04:45C9 starts the death keyframes from where the head stands.
function BossRuntime:_take_damage()
    local damage = self.pending_damage
    self.pending_damage = nil
    if damage == 0 or self.dead then return end
    if self.hp > damage then
        self.hp = self.hp - damage
        return
    end
    self.hp, self.dead = 0, true
    local head = self.parts[1]
    self:_set_head(head.x, head.y)
    self.keyframes, self.keyframe_step, self.passes, self.timer = self.definition.death, 0, 1, 1
    self:_next_pass()
end

return BossRuntime

-- What a spell leaves in the air behind it, and how long each of its pictures has shown: kept by the gameplay tick, so it stands still
-- when the game does. love/render/spell_light.lua draws it. The spell is known by the frame its attack object shows (types $08..$0F
-- and the follow-ups $10 on): Cure, Heal, Mute, Sleep, Fire, Ice, Lightning, Nuke.
local AttackView = require("love.app.attack_view")

local SpellSparks = {}
SpellSparks.__index = SpellSparks

-- A spark is left every EVERY ticks and lasts LIFE; $80 on are frames a script makes.
SpellSparks.EVERY, SpellSparks.LIFE = 2, 34
local FIRST, SCRIPTED = 8, 0x80

function SpellSparks.new()
    return setmetatable({ clock = 0, sparks = {}, stages = {} }, SpellSparks)
end

-- The spell of an attack frame, 1 to 8, and which of its frames it is, from 0.
function SpellSparks.spell_of(frame_type)
    local kind = frame_type and frame_type < SCRIPTED and frame_type % 0x10 - FIRST + 1 or 0
    if kind < 1 then return nil end
    return kind, math.floor(frame_type / 0x10)
end

function SpellSparks:tick(app)
    self.clock = self.clock + 1
    while self.sparks[1] and self.clock - self.sparks[1].born > SpellSparks.LIFE do table.remove(self.sparks, 1) end
    for _, slot in pairs(app.attack_runtime.slots) do
        local frame_type = slot.active and slot.definition and slot.definition.animation_type
        local spell, stage = SpellSparks.spell_of(frame_type)
        if spell then
            local seen = self.stages[slot]
            local at = AttackView.place(app, slot)
            if not seen or seen.type ~= frame_type or self.clock - seen.last > 1 then
                seen = { type = frame_type, since = self.clock, heading = 0 }
                self.stages[slot] = seen
            elseif at and seen.x and (at.position.x ~= seen.x or at.position.z ~= seen.z) then
                -- The way it flies on the screen, whose rows run down.
                seen.heading = math.atan2(seen.z - at.position.z, at.position.x - seen.x)
            end
            seen.last = self.clock
            if at then
                seen.x, seen.z = at.position.x, at.position.z
                if self.clock % SpellSparks.EVERY == 0 and not at.out_of_view and AttackView.pose(slot) then
                    self.sparks[#self.sparks + 1] = { position = at.position, held = at.held, born = self.clock, spell = spell, stage = stage }
                end
            end
        end
    end
end

-- What the renderer asks of a slot: its spell, the frame, its age in seconds and its heading; nil for a weapon's.
function SpellSparks:view(slot)
    local spell, stage = SpellSparks.spell_of(slot.definition and slot.definition.animation_type)
    if not spell then return nil end
    local seen = self.stages[slot]
    return { spell = spell, stage = stage, age = seen and (self.clock - seen.since) / 60 or 0, heading = seen and seen.heading or 0,
        seed = slot.slot * 0.137 }
end

return SpellSparks

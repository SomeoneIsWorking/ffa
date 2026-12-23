-- scriptOpCodeCreateEffect ($BA, bank00 $0eb2): a two-state jumptable on wScriptOpCounter.
-- specialEffectInit ($0ece) creates the anchor object and launches the effect frame into the
-- player's seven-slot attack table; specialEffectAnimate ($0eef) runs one dispatcher pass per frame
-- and, on the first pass with no survivor, destroys the anchor and lets the script advance.
local Coordinates = require("love.game.room_spawn_coordinates")

local SpecialEffect = {}
SpecialEffect.__index = SpecialEffect

local function failure(message)
    return { ok = false, error = message }
end

-- `attack_runtime` is the one attack table the player also uses (createSpecialEffect starts with
-- playerAttackDestroy). `frame_source(type)` decodes attackFrames[type]; `room` is the active room.
function SpecialEffect.new(attack_runtime, frame_source, room)
    return setmetatable({ attack_runtime = attack_runtime, frame_source = frame_source, room = room,
        anchor = nil, passes = 0 }, SpecialEffect)
end

-- specialEffectInit: operands A = effect frame, E = tile column, D = tile row.
function SpecialEffect:start(command)
    if self.anchor then return failure("a room story special effect is already running") end
    if type(self.attack_runtime) ~= "table" or type(self.frame_source) ~= "function" then
        return failure("room story special effect has no attack table or frame source")
    end
    -- createObject $0aae-$0abb converts the tile operands with the same offsets as a spawn.
    local placed = Coordinates.to_authored(self.room, { x = command.x, y = command.y })
    if not placed.ok then return placed end
    local anchor = { x = placed.runtime_tile.x * 8, y = placed.runtime_tile.y * 8 }
    local launched = self.attack_runtime:begin_special_effect(command.effect, anchor, self.frame_source)
    if not launched.ok then return launched end
    self.anchor, self.passes = anchor, 0
    return { ok = true, complete = false, anchor = anchor, slot = launched.slot }
end

-- specialEffectAnimate: `ret NZ` at $0ef4 keeps the script on this opcode while any slot survives.
function SpecialEffect:tick()
    if not self.anchor then return failure("no room story special effect is running") end
    local pass = self.attack_runtime:dispatch_pass(nil, 0, true)
    if not pass.ok then
        return failure("special effect pass failed: " .. tostring(self.attack_runtime.last_error))
    end
    self.passes = self.passes + 1
    if pass.survivors > 0 then
        return { ok = true, complete = false, survivors = pass.survivors, passes = self.passes }
    end
    -- $0efa destroyObject on the anchor.
    self.anchor = nil
    return { ok = true, complete = true, passes = self.passes }
end

function SpecialEffect:is_active()
    return self.anchor ~= nil
end

return SpecialEffect

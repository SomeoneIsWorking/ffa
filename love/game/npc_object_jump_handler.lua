local NpcObjectJump = require("love.game.npc_object_jump")

local Handler = {}
Handler.FIRST = 0x64
Handler.LAST = 0x7F

local SECONDARY_792F = {} -- taken out of the history: it was the ROM's
local SECONDARY_7941 = {} -- taken out of the history: it was the ROM's
local SECONDARY_795A = {} -- taken out of the history: it was the ROM's

-- The jumper's height in pixels after a dispatch. The guest has no height: it takes the secondary profile from the
-- object's Y, so position.z holds it and the drawing gives it back (love/render/diorama.lua).
function Handler.height_after(height, result)
    if result.movement ~= "object_jump_handler" then return nil end
    return (height or 0) + result.rise
end

local function failure(message)
    return { ok = false, error = message }
end

local function secondary_profile(profile_index)
    local low = profile_index % 0x20
    if low >= 4 and low <= 7 then
        return SECONDARY_792F
    elseif low >= 8 and low <= 15 then
        return SECONDARY_7941
    end
    return SECONDARY_795A
end

function Handler.is_action(action)
    return type(action) == "number" and action == math.floor(action)
        and action >= Handler.FIRST and action <= Handler.LAST
end

-- The height one phase adds, nil when the profile holds no more.
function Handler.rise(action, phase)
    local value = secondary_profile(action - 0x20)[phase + 1]
    return value ~= 0x80 and value or nil
end

function Handler.dispatch(action, phase, direction, position, floor_query, context)
    if not Handler.is_action(action) then
        return failure("NPC action is not one of the ported $64-$7f objectJumpHandler actions")
    end
    if type(phase) ~= "number" or phase ~= math.floor(phase) or phase < 0 then
        return failure("NPC objectJumpHandler phase must be non-negative")
    end
    local result = NpcObjectJump.fly(action, phase, direction, position, floor_query, context,
        Handler.rise(action, phase) or 0)
    if result.movement == "object_jump" then result.movement = "object_jump_handler" end
    return result
end

return Handler

-- The host's seams for love/game/script_npc_movement.lua.
--
-- The movement owner needs four things from the running product, and each one already exists
-- somewhere else in this codebase; this module is where the two are named together, once, instead of
-- in the room-story bootstrap:
--
--   * the live NPC actors, keyed by the guest's runtime record. love/game/npc_runtime.lua already
--     builds one love/game/npc_actor.lua per target, and love/game/room_object_slots.lua already
--     allocates the guest's eight runtime records, so a target's own runtime_slot is the key and the
--     lookup is an index, not a search.
--   * checkForFollower's question: is object 7 -- runtime record 0 -- the mounted follower? The
--     guest answers it from that record's collision flags, so this is that same test, asked of the
--     live record rather than reimplemented.
--   * the authored floor under a step and the room-local source pixels of a position, which is what
--     love/game/npc_actor.lua gives its own action dispatch, so a script-moved NPC and a
--     behaviour-moved NPC are asked the same questions.
local Movement = require("love.game.script_npc_movement")

local Wiring = {}

-- checkForFollower (bank00 00:28C2) reads object 7's collision flags and compares their high nibble
-- with $D0. `$D0` is the mounted follower's class: $90 is an enemy and $10 an item, so no other record
-- answers yes. The flags are the live NPC owner's, which is why this is a predicate over them and not
-- a form name.
function Wiring.follower_present(runtime)
    local actors = runtime and runtime.actors or nil
    local actor = actors and actors[1] or nil
    local flags = actor and actor.entry and actor.entry.collision_flags or nil
    if type(flags) ~= "number" then return false end
    return flags - flags % 0x10 == 0xD0
end

function Wiring.from_room(app, current)
    local runtime = app.npc_runtime
    if not runtime or type(runtime.actors) ~= "table" then
        return nil, "room story NPC movement has no NPC runtime owner"
    end
    local world = app.world
    if not world or type(world.floor_for_step) ~= "function"
        or type(world.source_pixel_position) ~= "function" then
        return nil, "room story NPC movement has no authored world"
    end
    local obstruction = runtime.obstruction
    local owner, owner_error = Movement.new(
        function(index)
            return runtime.actors[index + 1]
        end,
        function() return Wiring.follower_present(runtime) end,
        function(from, destination)
            local floor = world:floor_for_step(from, destination)
            if floor ~= nil and obstruction and type(obstruction.blocks_step) == "function"
                and obstruction:blocks_step(destination, floor) then
                return nil
            end
            return floor
        end,
        function(position) return world:source_pixel_position(position) end)
    if not owner then return nil, owner_error or "room story NPC movement could not be composed" end
    return owner
end

return Wiring

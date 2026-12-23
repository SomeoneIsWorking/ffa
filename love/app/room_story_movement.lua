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
local PlayerPlacement = require("love.app.player_placement")
local Playfield = require("love.game.playfield")
local Movement = require("love.game.script_npc_movement")
local Walkability = require("love.world.walkability")

local Wiring = {}

-- The live actor holding a runtime record. The runtime's list is packed, so after a death a record's
-- number is no longer its place in the list; an entry built without records keeps its list order.
function Wiring.actor_at(runtime, record)
    for index, actor in ipairs(runtime.actors) do
        local entry = actor.entry
        if (entry.runtime_slot or index - 1) == record and entry.active ~= false then return actor end
    end
    return nil
end

-- checkForFollower (bank00 00:28C2) reads object 7's collision flags and compares their high nibble
-- with $D0. `$D0` is the mounted follower's class: $90 is an enemy and $10 an item, so no other record
-- answers yes. The flags are the live NPC owner's, which is why this is a predicate over them and not
-- a form name.
function Wiring.follower_present(runtime)
    local actor = runtime and runtime.actors and Wiring.actor_at(runtime, 0) or nil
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
        function(index) return Wiring.actor_at(runtime, index) end,
        function() return Wiring.follower_present(runtime) end,
        Walkability.step_query(world, obstruction),
        function(position) return Playfield.source_of(world, position) end,
        -- destroyNPC 03:4348 frees the record and its object.
        function(actor)
            local released = current.lifecycle:release_source_actor(actor.entry.object_id)
            if not released.ok then return released end
            return runtime:retire_defeated_source(actor.entry.object_id)
        end,
        function(actor, source)
            local position, out_of_view = PlayerPlacement.locate(world, current.room, source)
            if not position then
                return { ok = false, error = string.format("script NPC set-position (%d,%d) has no authored floor",
                    source.x, source.y) }
            end
            actor.entry.position, actor.entry.y, actor.entry.out_of_view = position, position.y, out_of_view
            return { ok = true }
        end)
    if not owner then return nil, owner_error or "room story NPC movement could not be composed" end
    return owner
end

return Wiring

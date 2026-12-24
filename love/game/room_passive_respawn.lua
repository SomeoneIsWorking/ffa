-- Port enhancement, not guest behaviour (issue 0159): in an ordinary area each dead activation spawn
-- returns at its own spawn point once the player is RESPAWN_DISTANCE away. Quest areas never refill.
local Scripts = require("love.assets.room_scripts")
local Roster = require("love.game.room_npc_roster")

local Respawn = {}
Respawn.__index = Respawn
-- World units (one 16px metatile each), Euclidean on x/z.
Respawn.RESPAWN_DISTANCE = 6

local function failure(message)
    return { ok = false, error = message }
end

-- An area whose all-enemies-defeated script does something is a quest area.
function Respawn.is_quest_area(record)
    return Scripts.runs_story(record.all_enemies_defeated_story)
end

-- requests[i] is the spawn request the area's activation placed as entries[i].
function Respawn.new(record, requests, entries, lifecycle, npc_assets, world)
    if type(record) ~= "table" or type(requests) ~= "table" or type(entries) ~= "table"
        or #requests ~= #entries or not lifecycle or type(lifecycle.add_source_actor) ~= "function"
        or type(npc_assets) ~= "table" or not world or type(world.floor_at) ~= "function" then
        return nil, "passive respawn requires the area record, its activation requests and entries, lifecycle, NPC assets and world"
    end
    local points = {}
    if not Respawn.is_quest_area(record) then
        for index, request in ipairs(requests) do
            points[index] = { request = request, occupant = entries[index] }
        end
    end
    return setmetatable({ points = points, lifecycle = lifecycle, npc_assets = npc_assets, world = world },
        Respawn)
end

-- The points of the same area's earlier entry script, which $EC ran again.
function Respawn:adopt(earlier)
    for _, point in ipairs(earlier.points) do self.points[#self.points + 1] = point end
end

function Respawn.distance(point, player_position)
    local dx, dz = point.request.position_xz.x - player_position.x, point.request.position_xz.z - player_position.z
    return math.sqrt(dx * dx + dz * dz)
end

-- A point waits while its occupant lives, the player is near, or no object record is free.
function Respawn:tick(player_position, npc_runtime)
    local respawned = {}
    for _, point in ipairs(self.points) do
        if point.occupant.active == false and Respawn.distance(point, player_position) >= Respawn.RESPAWN_DISTANCE
            and self.lifecycle:can_add_source_actor() then
            local source_entry, source_error = Roster.source_entry(self.world, point.request,
                self.npc_assets.definitions and self.npc_assets.definitions[point.request.npc_type])
            if not source_entry then return failure(source_error) end
            local created = self.lifecycle:add_source_actor(self.npc_assets, source_entry)
            if not created.ok then return created end
            local attached = npc_runtime:attach_actor(created.entry)
            if not attached.ok then return attached end
            point.occupant = created.entry
            respawned[#respawned + 1] = created.entry
        end
    end
    return { ok = true, respawned = respawned }
end

return Respawn

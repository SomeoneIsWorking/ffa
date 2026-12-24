-- destroyNPC 03:4382-$43A4: an enemy that dies, or an object a blow killed (class $1x while it blinks), runs the script of its
-- NPC data. For most that script is empty. The secret walls' unseen keepers open their wall with it (NPC_INV_OPEN_*, scripts
-- 01FA-01FD), and the desert cave's stone and Amanda tell their part of the story.
local RoomTouch = require("love.app.room_touch")
local Scripts = require("love.assets.room_scripts")

local NpcDeathScript = {}

local ENEMY, STRUCK = 0x90, 0x10

-- `deaths` are NpcRuntime:tick's. A script that starts while one runs is dropped, as runScriptByIndex 00:31AD does;
-- one that starts in the same tick only holds it up.
function NpcDeathScript.queue(app, deaths)
    for _, death in ipairs(deaths) do
        local class = death.collision_flags - death.collision_flags % 0x10
        if death.script_index and (class == ENEMY or class == STRUCK) then
            local story, story_error = Scripts.story_for_index(app.rom_bytes, death.script_index)
            assert(story, story_error)
            if Scripts.runs_story(story) then
                RoomTouch.queue(app, story, { player_facing = death.direction % 0x10, collision_flags = death.collision_flags }, true)
            end
        end
    end
end

return NpcDeathScript

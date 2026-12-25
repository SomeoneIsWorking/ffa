-- FFA's opening: New Game runs script $0003 (titleScreenIntroScrollEnd 02:7CD8), which asks for the two
-- names and puts the hero in the arena of map $01 before Jackal. Without that room the session starts
-- where the authored world does (data/diorama/native-start.txt).
local RoomFlow = require("love.app.room_flow")
local Scripts = require("love.assets.room_scripts")

local Opening = {}

Opening.SCRIPT_INDEX = 0x0003
Opening.ARENA = { map = 0x01, room = { x = 4, z = 7 } }

-- The middle of the arena, nil if it has no ground there.
function Opening.middle(world)
    local place = { x = Opening.ARENA.room.x * 10 + 5, z = Opening.ARENA.room.z * 8 + 4 }
    place.y = world:floor_at(place)
    return place.y and place or nil
end

function Opening.available(app)
    return not app.skips_opening and app.room_session:authors(Opening.ARENA)
end

function Opening.start(app)
    local story, story_error = Scripts.story_for_index(app.rom_bytes, Opening.SCRIPT_INDEX)
    if not story then return { ok = false, error = story_error } end
    -- Nothing is shown behind the naming screen until the first room is loaded (love/app/room_load.lua).
    app.curtain = true
    return RoomFlow.start_story(app, app.room_session.current, story)
end

return Opening

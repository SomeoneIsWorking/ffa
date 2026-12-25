-- The part of a save that says how the player stood there: both names (wBoyName, wGirlName), the player's form, the
-- song and the two metatiles under the player (getGraphicsAndMusicState 02:7735). A load runs them back as the script
-- loadSRAMCreateInitScript 02:7A7F writes: the room, the song, the two tiles, the door the player stands in, the
-- companion the script flags name (02:73B2), the form, and then the room's own script.
local Door = require("love.game.room_door")
local Follower = require("love.app.follower")
local MapArt = require("love.assets.map_art")
local PlayerForm = require("love.game.player_form")
local RoomTileMutation = require("love.game.room_tile_mutation")

local SaveResume = {}

local function flag_byte(progression, index)
    return progression.script_flags[index + 1]
end

-- .followerInitArgs 02:7406 gives $9C the companion's number: the first set of flag byte $0A's bits 6-0, then
-- $0B's bit 7, which flag byte $04's bit 6 splits in two.
function SaveResume.companion(progression)
    local flags = flag_byte(progression, 0x0A) * 2 % 0x100 + math.floor(flag_byte(progression, 0x0B) / 0x80)
    if flags == 0 then return nil end
    for number = 1, 7 do
        if math.floor(flags / 2 ^ (8 - number)) % 2 == 1 then return number end
    end
    return math.floor(flag_byte(progression, 0x04) / 0x40) % 2 == 1 and 8 or 9
end

-- The two metatile cells under the player, 02:775A: those of its lower 8px row.
function SaveResume.cells_under(app)
    local source = app.world:source_pixel_position(app.simulation.position)
    if not source then return nil end
    local tile = Door.nearest_tile(source)
    local row = math.floor((tile.d + 1) / 2)
    if row > 7 or tile.e > 18 then return nil end
    return { { x = math.floor(tile.e / 2), y = row }, { x = math.floor((tile.e + 1) / 2), y = row } }
end

local function metatile_at(app, room, cell)
    local tiles = app.room_art_runtime and MapArt.room(app.room_art_runtime:current(), room.x, room.z)
    return tiles and tiles[cell.y * 10 + cell.x + 1]
end

function SaveResume.capture(app)
    local names = app.message_controller and app.message_controller.names or {}
    local simulation = app.simulation
    local riding = simulation.form == PlayerForm.NORMAL and simulation.script_pose == "minecart"
    local resume = { form = riding and PlayerForm.MINECART or simulation.form,
        music = app.audio_session and app.audio_session.song or nil,
        hero = names.hero, heroine = names.heroine }
    local room, cells = app.room_session and app.room_session.active_room, SaveResume.cells_under(app)
    if room and cells then
        local left, right = metatile_at(app, room, cells[1]), metatile_at(app, room, cells[2])
        resume.tiles = left and right and { left, right } or nil
    end
    return resume
end

-- Before the room is entered: the names, the form it is entered in, and the companion to bring along.
function SaveResume.prepare(app, snapshot)
    local resume = snapshot.resume or {}
    app.message_controller:set_names(resume.hero, resume.heroine)
    local simulation = app.simulation
    -- 02:73F7 turns the saved form into its script operation; 4 becomes $A3, the minecart.
    local riding = resume.form == PlayerForm.MINECART
    simulation.form = not riding and resume.form or PlayerForm.NORMAL
    simulation.script_pose = riding and "minecart" or nil
    simulation.speed = simulation.form == PlayerForm.NORMAL and 1 or 2
    simulation.out_of_view = false
    return Follower.rejoin(app, SaveResume.companion(snapshot.progression))
end

-- In the entered room, before its doorway is looked at.
function SaveResume.finish(app, snapshot)
    app.inventory:combine_items()
    local resume, room = snapshot.resume or {}, app.room_session.active_room
    if resume.music then assert(app.audio_session:music_request(resume.music)) end
    local cells = resume.tiles and room and SaveResume.cells_under(app)
    for index, cell in ipairs(cells or {}) do
        if metatile_at(app, room, cell) ~= resume.tiles[index] then
            local changed = RoomTileMutation.apply(app.room_art_runtime, app.map_collision.metatile_attributes,
                app.world, room, { tile = resume.tiles[index], x = cell.x, y = cell.y })
            if not changed.ok then return changed end
        end
    end
    if app.simulation.form ~= PlayerForm.NORMAL then Follower.hide(app) end
    return { ok = true }
end

return SaveResume

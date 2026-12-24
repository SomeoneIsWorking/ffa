-- Takes one picture of every room of our game, each room framed whole as the Game Boy shows it. tools/compare_rooms.py drives it and
-- puts the original's rooms beside them (plan 0196).
local Live = require("tools.story.live")
local Activation = require("love.app.room_story_activation_selftest")
local RomSource = require("love.assets.rom_source")
local RoomLoad = require("love.app.room_load")
local Settings = require("love.app.settings")

local Album = {}
Album.__index = Album

Album.WIDTH, Album.HEIGHT = 800, 640
-- A room is 10 cells by 8; outdoors the rest shows what it borders on.
Album.OUTDOORS_ACROSS, Album.INDOORS_ACROSS = 13, 10.4
local COLUMNS, ROWS, SETTLE = 10, 8, 2

function Album.from_arguments(arguments)
    local folder = Live.value(arguments, "--album")
    if not folder then return nil end
    return setmetatable({ folder = folder, rom_path = assert(Live.value(arguments, "--live-rom")),
        colour_mode = Live.value(arguments, "--live-colour") or "colour", at = 0, frames = 0 }, Album)
end

-- The cells of a room, the middle first.
local function cells()
    local list = {}
    for row = 0, ROWS - 1 do
        for column = 0, COLUMNS - 1 do list[#list + 1] = { column, row, math.abs(column - 4.5) + math.abs(row - 4) } end
    end
    table.sort(list, function(a, b)
        if a[3] ~= b[3] then return a[3] < b[3] end
        return a[2] * COLUMNS + a[1] < b[2] * COLUMNS + b[1]
    end)
    return list
end
local CELLS = cells()

function Album:begin()
    local rom = RomSource.read_path(self.rom_path)
    assert(rom.ok, rom.error)
    local app = Activation.new_session(nil, rom.bytes)
    Activation.finish_story(app)
    app.settings = Settings.load(Settings.memory_store("colour_mode " .. self.colour_mode .. "\n"))
    self.app = app
end

function Album:stage()
    assert(love.window.setMode(Album.WIDTH, Album.HEIGHT, { depth = true, vsync = 0 }))
    self.rooms = {}
    for map, x, z in assert(io.open(self.folder .. "/rooms.txt")):read("*a"):gmatch("(%x%x) (%d+) (%d+)") do
        self.rooms[#self.rooms + 1] = { map = tonumber(map, 16), x = tonumber(x), z = tonumber(z) }
    end
    self:begin()
    return self.app
end

-- The hero is in the room, as near its middle as there is ground, but not in its picture.
function Album:enter(room)
    local app, why = self.app, nil
    for _, cell in ipairs(CELLS) do
        local ok, loaded = pcall(RoomLoad.place, app, { map = room.map, room_x = room.x, room_y = room.z,
            tile_x = cell[1] * 2, tile_y = cell[2] * 2 })
        if ok and loaded.ok and loaded.offstage then return false, "no room of ours" end
        if ok and loaded.ok then
            app.simulation.out_of_view = true
            -- Our land is longer than FFA's picture of it wherever a cliff stands upright: the hero's own place says by how much.
            local at = app.simulation.position
            local lifted = app.world:stage_at(at):lift(at)
            local across = app.world:kit_at(math.floor(at.x), math.floor(at.z)) and Album.INDOORS_ACROSS or Album.OUTDOORS_ACROSS
            app.whole_view = { x = room.x * COLUMNS + COLUMNS / 2 + lifted.x - at.x, y = lifted.y,
                z = room.z * ROWS + ROWS / 2 + lifted.z - at.z,
                width = across, height = across * Album.HEIGHT / Album.WIDTH }
            return true
        end
        why = ok and loaded.error or loaded
    end
    return false, why
end

function Album:update()
    if self.entered then return end
    repeat
        self.at = self.at + 1
        local room = self.rooms[self.at]
        if not room then love.event.quit(0) return end
        room.name = string.format("%02X-%d-%d", room.map, room.x, room.z)
        local ok, why = self:enter(room)
        if not ok then print(room.name .. "\tnone\t" .. tostring(why):gsub("\n.*", "")) end
        self.entered = ok
    until self.entered
    self.frames = 0
end

function Album:after_draw()
    self.frames = self.frames + 1
    if self.frames ~= SETTLE then return end
    local path = self.folder .. "/" .. self.rooms[self.at].name .. ".png"
    love.graphics.captureScreenshot(function(image)
        local file = assert(io.open(path, "wb"))
        assert(file:write(image:encode("png"):getString()))
        file:close()
        image:release()
        self.entered = false
    end)
end

return Album

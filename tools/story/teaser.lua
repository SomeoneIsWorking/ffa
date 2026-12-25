-- Films shots of the shipping App for a trailer: a scene (love/app/render_capture.lua), a camera that glides between keyframes and no
-- menus or numbers. Each picture is a sixtieth of a second of the game's time, however long it takes to draw. tools/film_teaser.py
-- drives it; the shots stand in a Lua file it is given.
local AudioSession = require("love.game.audio_session")
local AudioSink = require("love.game.audio_sink")
local CameraLean = require("love.app.camera_lean")
local Live = require("tools.story.live")
local Projection = require("love.render.projection")
local RenderCapture = require("love.app.render_capture")
local RomSource = require("love.assets.rom_source")
local Settings = require("love.app.settings")

local Teaser = {}
Teaser.__index = Teaser

local FPS, SETTLE = 60, 3
local ENCODE = "ffmpeg -v error -y -f rawvideo -pix_fmt rgba -s %dx%d -r %d -i - -vf scale=%d:%d:flags=area -c:v libx264 -preset fast "
    .. "-crf 12 -pix_fmt yuv420p -threads 4 '%s'"
-- FFA's picture laid on the floor, its four greys in the scene's four shades.
local PICTURE = [[
extern vec4 shades[4];
vec4 effect(vec4 color, Image picture, vec2 at, vec2 screen)
{
    int dark = 3 - int(floor(Texel(picture, at).r * 3.0 + 0.5));
    return vec4(shades[dark].rgb, color.a);
}
]]

-- `--teaser SHOTS.lua --teaser-out FOLDER --teaser-size WxH [--teaser-only NAME,NAME] [--teaser-stills]`. The film is half the size of
-- what is drawn. A still is a shot's first, middle and last picture,
-- or one of nine where the game is played.
function Teaser.from_arguments(arguments)
    local width, height = Live.value(arguments, "--teaser-size"):match("^(%d+)x(%d+)$")
    local only, shots = Live.value(arguments, "--teaser-only"), {}
    for _, shot in ipairs(assert(loadfile(Live.value(arguments, "--teaser")))()) do
        if not only or ("," .. only .. ","):find("," .. shot.name .. ",", 1, true) then shots[#shots + 1] = shot end
    end
    assert(shots[1], "no such shot")
    local stills = false
    for _, argument in ipairs(arguments) do stills = stills or argument == "--teaser-stills" end
    return setmetatable({ shots = shots, at = 1, width = tonumber(width), height = tonumber(height), stills = stills,
        folder = Live.value(arguments, "--teaser-out"), rom_path = Live.value(arguments, "--live-rom") }, Teaser)
end

local function ease(t) return t * t * t * (t * (6 * t - 15) + 10) end

-- The camera at a second of the shot: { at, x, y, z, width, tilt, yaw } keyframes, x, y and z from the scene's place (or the
-- shot's `from`), tilt and yaw in degrees.
function Teaser:camera(second)
    local keys = self.shot.camera
    local from, to = keys[1], keys[#keys]
    for index = 1, #keys - 1 do if second >= keys[index].at then from, to = keys[index], keys[index + 1] end end
    if second >= keys[#keys].at then from = to end
    local share = from == to and 0 or (second - from.at) / (to.at - from.at)
    if not self.shot.even then share = ease(share) end
    local function value(name, default) local a = from[name] or default return a + ((to[name] or default) - a) * share end
    local tall = self.height > self.width and self.shot.tall or 1
    local wide = value("width", 15) * tall
    local view = { x = self.place.x + value("x", 0), y = self.place.y + value("y", 0), z = self.place.z + value("z", 0),
        width = wide, height = wide * self.height / self.width, blur = not self.shot.sharp }
    return view, { yaw = math.rad(value("yaw", 0)), pitch = math.rad(value("tilt", 0)) }
end

function Teaser:stage()
    self.shot = self.shots[self.at]
    local shot = self.shot
    local rom = RomSource.read_path(self.rom_path)
    assert(rom.ok, rom.error)
    self.clock = 0
    love.timer.getTime = function()
        self.asked = (self.asked or 0) + 1
        return 500 + self.clock + self.asked * 1e-7
    end
    -- A sound made on this thread, where it can be written down.
    local plain = AudioSession.new
    AudioSession.new = function(options)
        options.apart, options.sink = nil, assert(AudioSink.new({ device = self:recorder() }))
        return plain(options)
    end
    local app = assert(RenderCapture.scene(shot.scene), "unknown scene " .. shot.scene)(rom.bytes)
    AudioSession.new = plain
    -- A place for itself, without those who walk in it.
    if shot.empty then app.actors, app.targets = {}, {} end
    if shot.prepare then shot.prepare(app) end
    self.bot = shot.bot and Teaser.fighter(app, shot.bot)
    assert(love.window.setMode(self.width, self.height, { depth = true, vsync = 0 }))
    app.settings = Settings.load(Settings.memory_store("colour_mode " .. (shot.colour or "colour") .. "\n"))
    local centre = shot.from or app.world:stage_at(app.simulation.position):lift(app.simulation.position)
    self.app, self.place, self.frame, self.frames = app, centre, -SETTLE, math.floor(shot.seconds * FPS + 0.5)
    self:look()
    return app
end

-- What the room's entry script puts there, for a place reached without walking in.
function Teaser.people_the_room(app)
    if #app.targets > 0 then return end
    local peopled = app.room_session:run_room_script(app.simulation.position)
    assert(peopled.ok, peopled.error)
    assert(require("love.app.room_area").install(app, peopled.current).ok)
end

-- The story's player fights what is in the room, a tick each time it is asked; `wait` ticks go by first.
function Teaser.fighter(app, wait)
    Teaser.people_the_room(app)
    local player = require("tools.story.player").new(app)
    for _ = 1, wait do player:tick() end
    local tick = player.tick
    player.tick = function(own, ...) tick(own, ...) coroutine.yield() end
    return coroutine.wrap(function()
        player:fight()
        while true do player:tick() end
    end)
end

function Teaser:look()
    self.clock = math.max(0, self.frame) / FPS
    self.asked = 0
    local view, lean = self:camera(self.clock)
    self.app.whole_view, self.app.camera_lean = view, CameraLean.fixed(lean.yaw, lean.pitch)
    self.lean = lean
end

-- What the game plays while it is filmed goes beside the film instead of to the loudspeaker.
function Teaser:recorder()
    local path = self.folder .. "/" .. self.shot.name .. ".pcm"
    local file = assert(io.open(path, "wb"))
    local sound = { path = path, file = file }
    self.sound = sound
    local function nothing() return { ok = true } end
    return { reason = function() return "" end, enqueue = nothing, free_buffer_count = function() return 8 end, is_playing = function() return true end,
        set_volume = nothing, stop = nothing, release = nothing,
        queue = function(_, data)
            if (self.frame or 0) > 0 and sound.file then
                sound.form = string.format("-f s16le -ar %d -ac %d", data:getSampleRate(), data:getChannelCount())
                file:write(data:getString())
            end
            return { ok = true, queued = 1 }
        end }
end

function Teaser:finish()
    if self.pipe then self.pipe:close() self.pipe = nil end
    if self.sound then
        self.sound.file:close()
        self.sound.file = nil
        local film = self.folder .. "/" .. self.shot.name
        if self.sound.form and not self.stills then
            assert(os.execute(string.format("ffmpeg -v error -y -i '%s.mp4' %s -i '%s' -c:v copy -c:a aac -b:a 160k -shortest '%s-sound.mp4' && mv '%s-sound.mp4' '%s.mp4'",
                film, self.sound.form, self.sound.path, film, film, film)))
        end
        os.remove(self.sound.path)
        self.sound = nil
    end
    print(self.shot.name)
    self.at = self.at + 1
    -- The last one is still drawn once more before the program ends.
    if self.at > #self.shots then self.over = true love.event.quit(0) return end
    self.app:release()
    self.next_app = self:stage()
end

function Teaser:update()
    if self.over or self.taking then return end
    if self.frame >= self.frames then self:finish() return end
    if self.frame > 0 and self.shot.live then
        for _, key in ipairs((self.shot.press or {})[self.frame] or {}) do self.app:keypressed(key) end
        for _, key in ipairs((self.shot.release or {})[self.frame] or {}) do self.app.input:keyreleased(key) end
        if self.shot.each then self.shot.each(self.app, self.frame) end
        if self.bot then self.bot() else self.app:update(1 / FPS) end
    end
    self:look()
end

-- The original's picture of the room where the room lies, `alpha` strong at this second.
function Teaser:lay_picture()
    local picture = self.shot.picture
    local alpha = picture and picture.alpha(self.clock) or 0
    if alpha <= 0 then return end
    if not self.picture_shader then self.picture_shader = love.graphics.newShader(PICTURE) end
    if self.picture_path ~= picture.path then
        local file = assert(io.open(picture.path, "rb"))
        self.picture_image = love.graphics.newImage(love.filesystem.newFileData(file:read("*a"), "picture.png"))
        file:close()
        self.picture_image:setFilter("nearest", "nearest")
        self.picture_path = picture.path
    end
    local view = self.app.whole_view
    local projection = Projection.new(view, self.width, self.height, 100, view, self.lean)
    local corners = {}
    for index, at in ipairs({ { 0, 0 }, { 1, 0 }, { 1, 1 }, { 0, 1 } }) do
        local x, y = projection:screen({ x = picture.x + at[1] * 10, y = 0, z = picture.z + at[2] * 8 })
        corners[index] = { x, y, at[1], at[2] }
    end
    local ramp = self.app:colour_scheme():base_ramp()
    if picture.ramp then ramp = picture.ramp end
    self.picture_shader:send("shades", ramp[1], ramp[2], ramp[3], ramp[4])
    love.graphics.setShader(self.picture_shader)
    -- Round the picture is nothing: a dark screen.
    love.graphics.setColor(1, 1, 1, alpha)
    local mesh = love.graphics.newMesh(corners, "fan", "stream")
    mesh:setTexture(self.picture_image)
    love.graphics.draw(mesh)
    love.graphics.setShader()
    love.graphics.setColor(0, 0, 0, picture.dark and picture.dark(self.clock) or 0)
    local left, top, right, bottom = corners[1][1], corners[1][2], corners[3][1], corners[3][2]
    love.graphics.rectangle("fill", 0, 0, self.width, top)
    love.graphics.rectangle("fill", 0, bottom, self.width, self.height - bottom)
    love.graphics.rectangle("fill", 0, top, left, bottom - top)
    love.graphics.rectangle("fill", right, top, self.width - right, bottom - top)
    love.graphics.setColor(1, 1, 1, 1)
    mesh:release()
end

function Teaser:after_draw()
    if self.over then return end
    self:lay_picture()
    local frame, wanted = self.frame, self.frame >= 0
    self.frame = frame + 1
    if self.stills then
        local step = (self.frames - 1) / ((self.shot.live and 9 or 3) - 1)
        wanted = frame >= 0 and math.floor(frame / step) > math.floor((frame - 1) / step)
    end
    if not wanted then return end
    self.taking = true
    love.graphics.captureScreenshot(function(image)
        local path = self.folder .. "/" .. self.shot.name
        if self.stills then
            local file = assert(io.open(string.format("%s-%04d.png", path, frame), "wb"))
            file:write(image:encode("png"):getString())
            file:close()
        else
            if not self.pipe then
                self.pipe = assert(io.popen(ENCODE:format(self.width, self.height, FPS, self.width / 2, self.height / 2, path .. ".mp4"), "w"))
            end
            self.pipe:write(image:getString())
        end
        image:release()
        self.taking = nil
    end)
end

return Teaser

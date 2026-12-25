-- The sound of love/game/audio.lua made by a thread of its own (love/game/sound_hand.lua), so that no frame of the game waits for
-- it. It takes the same requests, and one frame of sound is still ordered by each of the game's steps.
local ApuProgram = require("love.assets.apu_program")
local MusicProgram = require("love.assets.music_program")

local SoundApart = {}
SoundApart.__index = SoundApart

function SoundApart.new(rom, source)
    local self = setmetatable({ orders = love.thread.newChannel(), thread = love.thread.newThread("love/game/sound_hand.lua") }, SoundApart)
    self.thread:start(self.orders, source, rom)
    return self
end

function SoundApart:request(id)
    if id < ApuProgram.REQUEST_FIRST_ID or id > ApuProgram.REQUEST_COUNT then return nil, "no such sound" end
    self.orders:push({ what = "effect", id = id })
    return { ok = true, queued = id }
end

function SoundApart:music_request(id)
    if id > MusicProgram.REQUEST_COUNT then return nil, "no such song" end
    self.orders:push({ what = "music", id = id })
    return { ok = true, queued = id }
end

function SoundApart:sample(name, volume) self.orders:push({ what = "sample", name = name, volume = volume }) end

function SoundApart:advance()
    local problem = self.thread:getError()
    assert(not problem, problem)
    self.orders:push({ what = "tick" })
    return { ok = true }
end

-- The thread hands its samples to the device itself.
function SoundApart:pull() return { ok = true, samples = {}, remaining = 0 } end

function SoundApart:release()
    self.orders:clear()
    self.orders:push({ stop = true })
    self.thread:wait()
end

return SoundApart

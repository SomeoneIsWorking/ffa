-- The thread that love/game/sound_apart.lua gives the sound to: a session of its own, which plays into the source the game's
-- session made. The volume stays the game's.
local orders, source, rom = ...
require("love.audio")
require("love.data")
require("love.filesystem")
require("love.sound")

local AudioSession = require("love.game.audio_session")
local AudioSink = require("love.game.audio_sink")
local GameFiles = require("love.app.game_files")

local session = AudioSession.new({ rom = rom, filesystem = GameFiles.new(), sink = AudioSink.new({ device = AudioSink.device_over(source) }) })
local ORDER = {
    tick = function() assert(session:tick()) end,
    effect = function(order) assert(session:sound_effect(order.id)) end,
    music = function(order) assert(session:music_request(order.id)) end,
    sample = function(order)
        session.sink.volume = order.volume
        session:sample(order.name)
    end,
}
for order in function() return orders:demand() end do
    if order.stop then break end
    ORDER[order.what](order)
end

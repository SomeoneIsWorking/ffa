-- The host playback device for the product's decoded DMG PCM.
--
-- love/game/audio.lua renders a source sound request into integer samples at
-- DmgSynth.SAMPLE_RATE. This module is the only place in the product that touches love.audio:
-- everything above it deals in the integers love/game/dmg_synth.lua produces, and everything the
-- host engine needs is behind the device boundary documented below.
--
-- The maintained fork is an OpenAL LÖVE 12.0, so playback is love.audio, not love.sound. A
-- queueable source is the shape a per-frame synthesiser stream needs: love.audio.newQueueableSource
-- takes (sample_rate, bit_depth, channel_count, buffer_count), buffers are handed to it with
-- :queue(), and :getFreeBufferCount() reports the room left in it. love.sound contributes only the
-- sample buffer, love.sound.newSoundData(sample_count, sample_rate, bit_depth, channel_count) --
-- sample count first.
--
-- love.audio exists only once the engine has an audio backend. The windowless engine smoke the
-- verification gate runs passes --headless with SDL_AUDIODRIVER=invalid, and there love.audio is
-- nil while love.sound.newSoundData still works. So this module constructs and ticks with no
-- device at all, and says so in its state instead of reporting a sound that was never played.
--
-- Two host conventions are honoured rather than assumed away. SoundData:setSample takes a
-- normalized float, not the raw integer, and its channel argument is one-based -- the mix is mono,
-- because dmg_synth sums the DMG's channels into one signal -- so the device divides each sample by
-- its own full_scale and writes channel 1. A device that refuses a buffer, or whose queue is full,
-- is recorded as an undelivered buffer rather than dropped silently.

local DmgSynth = require("love.game.dmg_synth")

local AudioSink = {}
AudioSink.__index = AudioSink

-- "open" means the host device took samples. "no_device" means it could not, and the state
-- carries the reason; no other value claims playback.
AudioSink.OPEN = "open"
AudioSink.NO_DEVICE = "no_device"
AudioSink.DEFAULT_VOLUME = 1.0

local function failure(message)
    return nil, message
end

local function is_volume(value)
    return type(value) == "number" and value >= 0 and value <= 1
end

local function whole(value)
    return type(value) == "number" and value == math.floor(value)
end

-- The device boundary. A device answers:
--   device:reason()            -> "" when it can play, otherwise why it cannot
--   device:enqueue(samples)    -> { ok = true, queued = n } | { ok = false, reason = text }
--   device:free_buffer_count() -> a whole number, or nil when the backend reports no bound
--   device:is_playing()        -> boolean, best effort
--   device:set_volume(volume)  -> { ok = true } | { ok = false, reason = text }
--   device:stop()
--   device:release()
-- AudioSink.love_device is the shipping one; AudioSink.null_device is the no-host fallback.
local NullDevice = {}
NullDevice.__index = NullDevice

-- A sink with no host audio backend at all. It refuses every buffer with the reason it has, so
-- the caller learns that nothing was played instead of counting a silent success.
function AudioSink.null_device(reason)
    return setmetatable({ why = reason or "no host audio backend" }, NullDevice)
end

function NullDevice:reason()
    return self.why
end

function NullDevice:enqueue()
    return { ok = false, reason = self.why }
end

function NullDevice:free_buffer_count()
    return nil
end

function NullDevice:is_playing()
    return false
end

function NullDevice:set_volume()
    return { ok = false, reason = self.why }
end

function NullDevice:stop()
end

function NullDevice:release()
end

local LoveDevice = {}
LoveDevice.__index = LoveDevice

-- A constructor that returns nothing usable is a device that cannot play. The host hands back
-- userdata; a stand-in handed in for a test may be a table, so both are accepted and everything
-- else is refused.
local function is_handle(value)
    local kind = type(value)
    return kind == "userdata" or kind == "table"
end

local function host_audio()
    if type(love) ~= "table" or type(love.audio) ~= "table" then
        return nil, "love.audio is absent, so the process has no audio device"
    end
    if type(love.sound) ~= "table" or type(love.sound.newSoundData) ~= "function" then
        return nil, "love.sound.newSoundData is absent, so no sample buffer can be built"
    end
    return love.audio
end

-- The host queueable source. Construction cannot fail: every engine call is guarded, so a build
-- without audio produces a null device carrying the engine's own message.
function AudioSink.love_device(options)
    options = options or {}
    local sample_rate = options.sample_rate or DmgSynth.SAMPLE_RATE
    local full_scale = options.full_scale or DmgSynth.MAX_SAMPLE
    local bit_depth = options.bit_depth or 16
    local channels = options.channels or 1
    local buffer_count = options.buffer_count or 8
    if not whole(sample_rate) or sample_rate < 1 or not whole(full_scale) or full_scale < 1 then
        return AudioSink.null_device("the audio device needs a whole positive sample rate and full scale")
    end
    if not whole(buffer_count) or buffer_count < 1 then
        return AudioSink.null_device("the audio device needs a whole positive buffer count")
    end
    local audio, audio_error = host_audio()
    if audio == nil then return AudioSink.null_device(audio_error) end
    if type(audio.newQueueableSource) ~= "function" then
        return AudioSink.null_device("love.audio has no newQueueableSource")
    end
    local opened, source = pcall(audio.newQueueableSource, sample_rate, bit_depth, channels, buffer_count)
    if not opened or not is_handle(source) then
        return AudioSink.null_device("the audio device refused a queueable source: "
            .. tostring(source))
    end
    return setmetatable({
        source = source, sample_rate = sample_rate, full_scale = full_scale,
        bit_depth = bit_depth, channels = channels, why = "",
    }, LoveDevice)
end

-- A device for another thread than the one that opened it: it plays into that one's source and leaves the volume alone.
function AudioSink.device_over(source)
    return setmetatable({ source = source, sample_rate = DmgSynth.SAMPLE_RATE, full_scale = DmgSynth.MAX_SAMPLE, bit_depth = 16, channels = 1,
        why = "", set_volume = function() return { ok = true } end }, LoveDevice)
end

function LoveDevice:reason()
    return self.why
end

-- getFreeBufferCount is a whole number on this backend, but a named-buffer backend answers with a
-- table. Both are read here, and a backend that reports neither is treated as unbounded rather
-- than as full.
local function free_buffer_count(source)
    if type(source.getFreeBufferCount) ~= "function" then return nil end
    local ok, count = pcall(source.getFreeBufferCount, source)
    if not ok then return nil end
    if type(count) == "table" then return #count end
    if whole(count) then return count end
    return nil
end

function LoveDevice:free_buffer_count()
    return free_buffer_count(self.source)
end

function LoveDevice:is_playing()
    if type(self.source.isPlaying) ~= "function" then return false end
    local ok, playing = pcall(self.source.isPlaying, self.source)
    return ok and playing == true
end

function LoveDevice:enqueue(samples)
    local count = #samples
    if count == 0 then return { ok = true, queued = 0 } end
    local free = self:free_buffer_count()
    if free == 0 then
        return { ok = false, reason = "the audio device's queue has no free buffer" }
    end
    local built, data = pcall(love.sound.newSoundData, count, self.sample_rate, self.bit_depth, self.channels)
    if not built or not is_handle(data) then
        self.why = "the audio device could not build a sample buffer: " .. tostring(data)
        return { ok = false, reason = self.why }
    end
    for index = 1, count do
        -- setSample's channel argument is one-based and its value is normalized, so a mono mix
        -- writes channel 1 and the integer headroom is divided, not clamped.
        data:setSample(index - 1, self.channels, samples[index] / self.full_scale)
    end
    return self:queue(data)
end

-- The engine's own sound data, as it is.
function LoveDevice:queue(data)
    if self:free_buffer_count() == 0 then return { ok = false, reason = "the audio device's queue has no free buffer" } end
    local queued, queue_error = pcall(self.source.queue, self.source, data)
    if not queued then
        self.why = "the audio device refused a queued buffer: " .. tostring(queue_error)
        return { ok = false, reason = self.why }
    end
    self:_keep_playing()
    return { ok = true, queued = 1 }
end

-- A queueable source is silent until it is played, and stops once its queue drains. Play it as
-- soon as it holds something, so a rendered frame is heard rather than buffered forever.
function LoveDevice:_keep_playing()
    if type(self.source.isPlaying) == "function" then
        local ok, playing = pcall(self.source.isPlaying, self.source)
        if ok and playing == true then return end
    end
    if type(self.source.play) == "function" then
        pcall(self.source.play, self.source)
    end
end

function LoveDevice:one_shot(samples, rate, volume)
    local data = love.sound.newSoundData(#samples, rate, 16, 1)
    for index, sample in ipairs(samples) do data:setSample(index - 1, sample) end
    local source = love.audio.newSource(data)
    source:setVolume(volume)
    return source:play()
end

function LoveDevice:set_volume(volume)
    if type(self.source.setVolume) ~= "function" then return { ok = true } end
    local ok, applied = pcall(self.source.setVolume, self.source, volume)
    if not ok then
        return { ok = false, reason = "the audio device refused volume " .. tostring(volume) }
    end
    return { ok = true }
end

function LoveDevice:stop()
    if type(self.source.stop) == "function" then
        pcall(self.source.stop, self.source)
    end
end

function LoveDevice:release()
    self:stop()
    if type(self.source.release) == "function" then
        pcall(self.source.release, self.source)
    end
    self.source = nil
end

-- The sink. It holds the device, the volume the session owns, and the honest counters of what the
-- device actually took. Constructing never fails on a missing device: the sink exists so the rest
-- of the product has one place to ask.
function AudioSink.new(options)
    options = options or {}
    if options.device ~= nil and type(options.device) ~= "table" then
        return failure("audio sink needs a device boundary table")
    end
    local volume = options.volume or AudioSink.DEFAULT_VOLUME
    if not is_volume(volume) then
        return failure("audio sink volume must be a number between 0 and 1")
    end
    local sink = setmetatable({
        device = options.device or AudioSink.love_device(options),
        volume = volume,
        muted = options.muted == true,
        delivered_buffers = 0,
        delivered_samples = 0,
        undelivered_buffers = 0,
        undelivered_samples = 0,
        shed_buffers = 0,
        last_reason = "",
    }, AudioSink)
    sink:_apply_volume()
    return sink
end

function AudioSink:is_open()
    return self.device:reason() == ""
end

function AudioSink:reason()
    return self.device:reason()
end

-- Hand one rendered chunk to the device. The result always says how many samples were delivered
-- and how many were not, so a caller can tell a played sound from a rendered-but-silent one.
function AudioSink:feed(samples)
    if type(samples) ~= "table" then
        return failure("audio sink feeds a table of integer samples")
    end
    local count = #samples
    if count == 0 then
        return { ok = true, delivered = 0, undelivered = 0, reason = "" }
    end
    local queued = self.device:enqueue(samples)
    if queued == nil or queued.ok == false then
        local reason = type(queued) == "table" and queued.reason
            or "the audio device refused the buffer"
        self.undelivered_buffers = self.undelivered_buffers + 1
        self.undelivered_samples = self.undelivered_samples + count
        self.shed_buffers = self.shed_buffers + 1
        self.last_reason = reason
        return { ok = false, delivered = 0, undelivered = count, reason = reason }
    end
    self.delivered_buffers = self.delivered_buffers + (queued.queued or 1)
    self.delivered_samples = self.delivered_samples + count
    self.last_reason = ""
    return { ok = true, delivered = count, undelivered = 0, reason = "" }
end

-- Plays samples from -1 to 1 over whatever else sounds; false without a device or when muted.
function AudioSink:one_shot(samples, rate)
    if self.muted or not self:is_open() or not self.device.one_shot then return false end
    return self.device:one_shot(samples, rate, self.volume)
end

function AudioSink:set_volume(volume)
    if not is_volume(volume) then
        return failure("audio sink volume must be a number between 0 and 1")
    end
    self.volume = volume
    return self:_apply_volume()
end

function AudioSink:set_muted(muted)
    self.muted = muted == true
    return self:_apply_volume()
end

function AudioSink:_apply_volume()
    local applied = self.device:set_volume(self.muted and 0 or self.volume)
    if applied ~= nil and applied.ok == false then
        self.last_reason = applied.reason or ""
        return { ok = false, error = self.last_reason }
    end
    return { ok = true }
end

-- The tick is where the session observes the device. It is safe with no device, and it reports
-- that rather than a silent success.
function AudioSink:tick()
    return self:state()
end

function AudioSink:state()
    local reason = self.device:reason()
    return {
        device = reason == "" and AudioSink.OPEN or AudioSink.NO_DEVICE,
        reason = reason,
        playing = reason == "" and self.device:is_playing() or false,
        free_buffers = reason == "" and self.device:free_buffer_count() or nil,
        volume = self.volume,
        muted = self.muted,
        delivered_buffers = self.delivered_buffers,
        delivered_samples = self.delivered_samples,
        undelivered_buffers = self.undelivered_buffers,
        undelivered_samples = self.undelivered_samples,
        shed_buffers = self.shed_buffers,
        last_reason = self.last_reason,
    }
end

function AudioSink:stop()
    self.device:stop()
    return { ok = true }
end

function AudioSink:release()
    self.device:release()
    self.device = AudioSink.null_device("the audio device was released with the session")
    return { ok = true }
end

return AudioSink

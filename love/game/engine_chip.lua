-- The engine's own Game Boy sound chip (LÖVE fork, src/modules/sound/GameBoyChip.cpp) behind the words of love/game/dmg_synth.lua,
-- whose Lua chip is what it is checked against (love/game/engine_chip_selftest.lua) and what plays where there is no engine.
-- Its frames come as the engine's sound data, ready for the device.
local EngineChip = {}
EngineChip.__index = EngineChip

local Channel = {}
Channel.__index = Channel
-- The chip's channel, and how far our register numbers, from 1, are from its NRx0 to NRx4: the noise's three begin at NR42.
local CHANNELS = { square = { 1, -1 }, square2 = { 2, -1 }, wave = { 3, -1 }, noise = { 4, 1 } }

function EngineChip.available() return type(love) == "table" and love.sound ~= nil and love.sound.newGameBoyChip ~= nil end

function EngineChip.new()
    local self = setmetatable({ chip = love.sound.newGameBoyChip(), frames = {} }, EngineChip)
    for name, place in pairs(CHANNELS) do self[name] = setmetatable({ chip = self.chip, number = place[1], from = place[2], nr = {} }, Channel) end
    return self
end

function Channel:write_register(index, value)
    self.nr[index] = value
    self.chip:write(self.number, index + self.from, value)
    return { ok = true }
end

function Channel:write_wave_ram(offset, value)
    self.chip:writeWave(offset, value)
    return { ok = true }
end

local function write_all(channel, registers)
    for index = 1, #registers do channel:write_register(index, registers[index]) end
    return { ok = true }
end

function EngineChip:write_square(registers) return write_all(self.square, registers) end

function EngineChip:write_noise(registers, trigger)
    write_all(self.noise, registers)
    return trigger and self.noise:write_register(3, trigger) or { ok = true }
end

function EngineChip:write_pan(value) self.chip:setPan(value) end
function EngineChip:is_quiet() return self.chip:isQuiet() end
function EngineChip:advance_frame() self.frames[#self.frames + 1] = self.chip:advance() end

-- What was made since the last call.
function EngineChip:take_frames()
    local frames = self.frames
    self.frames = {}
    return frames
end

-- The sound data goes to the device whole; there are no samples to hand out one by one.
function EngineChip:take_samples() return {} end

return EngineChip

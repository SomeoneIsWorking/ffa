-- FFA's channel-1 register restore: soundEffectRestoreChannel1.
--
-- This module owns that one routine and nothing else. It is a port of
-- third_party/FFA-Disassembly/src/bank0F_soundengine.asm, which scripts/build-rom.sh proves is
-- byte-identical to the supplied ROM. soundEffectPlayStep calls it at the channel-1 program
-- terminator (0f:4982), and the routine is ten straight-line instructions:
--
--   0f:414e  ldh [rNR10], $00     the sweep register is silenced, never restored
--   0f:4150  ld A, [wMusicNR11DutyCycleChannel1]           ($00:c124) -> rNR11
--   0f:4155  ld A, [wMusicNR12DefaultVolumeChannel1]       ($00:c128) -> rNR12
--   0f:415a  ld A, [wSoundsMusicRestorePitchChannel1]      ($00:c1c9) -> rNR13
--   0f:415f  ld A, [wSoundsMusicRestorePitchChannel1.high] ($00:c1ca) -> rNR14
--   0f:4164  ld A, [wMusicStereoPanChannel1]              ($00:c12a) -> E
--   0f:4168  ld A, [rNR51]
--   0f:416a  and A, $ee           the sound effect's own channel-1 pan bits are dropped
--   0f:416c  or A, E              ... and the music's channel-1 pan byte is ORed in whole
--   0f:416d  ldh [rNR51], A
--
-- So the routine restores five registers, silences a sixth and merges a seventh. Its inputs are
-- WRAM bytes the music engine owns and nothing else writes: wMusicNR12DefaultVolumeChannel1 is
-- read at 0f:4155 and never written anywhere in the ROM (musicInitChannels is the only writer, by
-- copying musicChannelInitData's fourteenth byte), and wSoundsMusicRestorePitchChannel1 is
-- written only by the channel-1 rest note at 0f:4529 and 0f:4530, which is why the disassembly's
-- own comment calls it the "rest pitch ... too high to be heard".
--
-- The snapshot the routine reads is produced by love/game/music_voice.lua out of the music
-- engine's own state, and the register writes are applied by whichever owner holds a channel-1
-- renderer. Neither restates the rule; both call Channel1Restore.apply().

local Channel1Restore = {}

-- rNR10..rNR14, in the order 0f:414e..0f:4162 write them. A sound effect's own play instruction
-- writes the same five registers in the same order (0f:49a8 `.copyLoop`), which is why the two
-- paths can share one synthesiser write shape.
Channel1Restore.REGISTER_ADDRESSES = { 0xFF10, 0xFF11, 0xFF12, 0xFF13, 0xFF14 }

-- 0f:414e: xor A, A / ldh [rNR10], A. The sweep register is zeroed, not restored.
Channel1Restore.SWEEP_VALUE = 0x00

-- 0f:4168..0f:416d: rNR51 = (rNR51 & $ee) | wMusicStereoPanChannel1. $ee clears bits 0 and 4,
-- which are the sound effect's own channel-1 pan bits (0f:49b0 sets both with `or A, $11`).
Channel1Restore.PAN_REGISTER = 0xFF25
Channel1Restore.PAN_CHANNEL_1_CLEAR_MASK = 0xEE

-- The WRAM the routine reads, with the 0f: address of each read. Order is the source's: NR11,
-- NR12, NR13, NR14, then the pan byte.
Channel1Restore.WRAM_SOURCES = {
    { name = "wMusicNR11DutyCycleChannel1", cpu_address = 0xC124, address = 0xFF11 },
    { name = "wMusicNR12DefaultVolumeChannel1", cpu_address = 0xC128, address = 0xFF12 },
    { name = "wSoundsMusicRestorePitchChannel1", cpu_address = 0xC1C9, address = 0xFF13 },
    { name = "wSoundsMusicRestorePitchChannel1.high", cpu_address = 0xC1CA, address = 0xFF14 },
    { name = "wMusicStereoPanChannel1", cpu_address = 0xC12A, address = Channel1Restore.PAN_REGISTER },
}

local function failure(message)
    return nil, message
end

local function is_byte(value)
    return type(value) == "number" and value == math.floor(value) and value >= 0 and value <= 0xFF
end

-- Eight-bit band: mask the low eight bits of `value` with `mask`, both plain non-negative
-- integers, the way 0f:416a does. love/game/dmg_synth.lua's band() is the same sixteen-bit rule.
local function band(value, mask)
    local result, bit, remaining, remaining_mask = 0, 1, value, mask
    for _ = 0, 7 do
        if remaining % 2 == 1 and remaining_mask % 2 == 1 then result = result + bit end
        remaining = math.floor(remaining / 2)
        remaining_mask = math.floor(remaining_mask / 2)
        bit = bit * 2
    end
    return result
end

-- Eight-bit bor: set every bit `mask` names. 0f:416c ORs the whole of E, not a masked selection
-- of it, so this does not mask E first.
local function bor(value, mask)
    local result, bit, remaining, remaining_mask = 0, 1, value, mask
    for _ = 0, 7 do
        if remaining % 2 == 1 or remaining_mask % 2 == 1 then result = result + bit end
        remaining = math.floor(remaining / 2)
        remaining_mask = math.floor(remaining_mask / 2)
        bit = bit * 2
    end
    return result
end

-- The snapshot love/game/music_voice.lua publishes: the five WRAM bytes 0f:414d reads, plus the
-- rNR51 value 0f:4168 reads before merging. `nr51` is the music engine's own tracked rNR51,
-- which initSoundEngineReal seeds with $ff at 0f:4072 and musicOpCodeSetChannel1StereoPan
-- rewrites at 0f:465c. `published` is how a caller tells a snapshot the music leg actually owns
-- from one nobody has written.
-- Nothing in the ROM writes rNR51 outside the music engine's pan opcodes and the sound effect's own
-- two play instructions (0f:49b0 `or A, $11` for channel 1 and 0f:4a05 `or A, $88` for channel 4),
-- and this product models neither of those, so `nr51` is the register the music engine tracks. The
-- restore's $ee mask removes bits 0 and 4, which is the whole of the sound effect's channel-1 write,
-- so that half cannot change what is merged. The channel-4 write sets bits 3 and 7, which the mask
-- keeps: in the guest a sound effect's channel 4 would still be panned after its terminator, and
-- this product does not carry that. The divergence is in the pan register only, which no
-- synthesiser here reads.
Channel1Restore.SNAPSHOT_FIELDS = {
    "duty", "volume", "pitch_low", "pitch_high", "stereo_pan", "nr51",
}

-- Turn one snapshot into the routine's register writes. This is the whole rule; no caller
-- restates it, and a snapshot missing a byte is refused rather than filled with a default.
function Channel1Restore.apply(snapshot)
    if type(snapshot) ~= "table" then
        return failure("soundEffectRestoreChannel1 (0f:414d) needs the music engine's channel-1"
            .. " WRAM snapshot, not " .. type(snapshot))
    end
    for _, field in ipairs(Channel1Restore.SNAPSHOT_FIELDS) do
        if not is_byte(snapshot[field]) then
            return failure(string.format(
                "soundEffectRestoreChannel1 (0f:414d) cannot restore %s = %s; the music engine's"
                .. " channel-1 state has no byte there",
                field, tostring(snapshot[field])))
        end
    end
    local registers = {
        Channel1Restore.SWEEP_VALUE, -- 0f:414e rNR10
        snapshot.duty, -- 0f:4150 rNR11
        snapshot.volume, -- 0f:4155 rNR12
        snapshot.pitch_low, -- 0f:415a rNR13
        snapshot.pitch_high, -- 0f:415f rNR14
    }
    local pan = bor(band(snapshot.nr51, Channel1Restore.PAN_CHANNEL_1_CLEAR_MASK), snapshot.stereo_pan)
    return {
        registers = registers,
        stereo_pan = pan,
        sources = Channel1Restore.WRAM_SOURCES,
    }
end

return Channel1Restore
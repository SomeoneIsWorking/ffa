-- The curves FFA's monsters, thrown companions and the jumping hero move by, read from the player's ROM: how far each
-- phase of a leap goes, how high it rises, and how long the cadenced and melee moves wait. The movement code keeps none
-- of them itself; whoever has the ROM loads them once, before anything moves.
local Tables = {}

-- Bank 01: data_01_776f points at the movement profiles, data_01_78ef at the height profiles; $80 ends either.
local MOVES, HEIGHTS, ENDS = 0x776F, 0x78EF, 0x80
local PROFILES = { { 0x00, 0x1F }, { 0x24, 0x5F } }
local HEIGHT_COUNT = 0x20
-- Bank 03: the delays of actions $90-$9f (data_03_52b4) and the pose states of $b0-$bf (03:$53b7).
local BANK_3 = 0x8000
local DELAYS, DELAY_COUNT = BANK_3 + 0x52B4, 68
local POSES, POSE_COUNT = BANK_3 + 0x53B7, 35
local LONGEST = 0x100

local loaded

local function signed(value) return value > 0x7F and value - 0x100 or value end

local function word(rom, address) return rom:byte(address + 1) + rom:byte(address + 2) * 0x100 end

local function bytes(rom, address, count) return { rom:byte(address + 1, address + count) } end

local function moves(rom, address)
    local profile = {}
    for phase = 0, LONGEST do
        local x = rom:byte(address + phase * 2 + 1)
        if x == ENDS then
            profile[phase + 1] = { terminal = true }
            return profile
        end
        profile[phase + 1] = { x = signed(x), z = signed(rom:byte(address + phase * 2 + 2)) }
    end
    error(string.format("the movement profile at 01:$%04x has no end", address))
end

local function heights(rom, address)
    local profile = {}
    for phase = 0, LONGEST do
        local rise = rom:byte(address + phase + 1)
        if rise == ENDS then return profile end
        profile[phase + 1] = signed(rise)
    end
    error(string.format("the height profile at 01:$%04x has no end", address))
end

function Tables.decode(rom)
    assert(type(rom) == "string" and #rom >= POSES + POSE_COUNT, "the ROM is too short for the movement tables")
    local decoded = { profiles = {}, heights = {}, delays = bytes(rom, DELAYS, DELAY_COUNT), poses = bytes(rom, POSES, POSE_COUNT) }
    for _, range in ipairs(PROFILES) do
        for index = range[1], range[2] do decoded.profiles[index] = moves(rom, word(rom, MOVES + index * 2)) end
    end
    -- Only the actions from $64 up rise, so the first four are not profiles.
    for index = 4, HEIGHT_COUNT - 1 do decoded.heights[index] = heights(rom, word(rom, HEIGHTS + index * 2)) end
    return decoded
end

function Tables.load(rom)
    loaded = Tables.decode(rom)
    return loaded
end

function Tables.current()
    return assert(loaded, "the movement tables are read from the player's ROM, which nobody has loaded yet")
end

return Tables

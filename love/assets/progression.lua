local ProgressionAssets = {}

ProgressionAssets.XP_TABLE_FILE_OFFSET = 0x20DD6
ProgressionAssets.XP_THRESHOLD_COUNT = 101
ProgressionAssets.XP_THRESHOLD_BYTES = 3
ProgressionAssets.XP_TERMINAL = 0x0FFFFF
ProgressionAssets.CHOICE_TABLE_FILE_OFFSET = 0x9CFE
ProgressionAssets.CHOICE_COUNT = 4
ProgressionAssets.STAT_COUNT = 4

local function failure(message)
    return { ok = false, error = message }
end

local function byte(rom, offset)
    return rom:byte(offset + 1)
end

function ProgressionAssets.decode(rom)
    local xp_end = ProgressionAssets.XP_TABLE_FILE_OFFSET
        + ProgressionAssets.XP_THRESHOLD_COUNT * ProgressionAssets.XP_THRESHOLD_BYTES
    local choices_end = ProgressionAssets.CHOICE_TABLE_FILE_OFFSET
        + ProgressionAssets.CHOICE_COUNT * ProgressionAssets.STAT_COUNT
    if type(rom) ~= "string" or math.max(xp_end, choices_end) > #rom then
        return failure(string.format("ROM has %d bytes; progression tables need bytes through $%x",
            type(rom) == "string" and #rom or 0, math.max(xp_end, choices_end) - 1))
    end
    local thresholds = {}
    for index = 0, ProgressionAssets.XP_THRESHOLD_COUNT - 1 do
        local offset = ProgressionAssets.XP_TABLE_FILE_OFFSET + index * 3
        thresholds[#thresholds + 1] = byte(rom, offset) * 0x10000 + byte(rom, offset + 1) * 0x100
            + byte(rom, offset + 2)
    end
    if thresholds[1] ~= 0 or thresholds[2] ~= 16 then
        return failure("FFA XP table must begin with thresholds 0 and 16")
    end
    for index = 2, #thresholds do
        if thresholds[index] <= thresholds[index - 1] then
            return failure("FFA XP threshold " .. (index - 1) .. " is not strictly increasing")
        end
    end
    if thresholds[#thresholds] ~= ProgressionAssets.XP_TERMINAL then
        return failure("FFA XP table terminal must be $0fffff")
    end
    local choices = {}
    for choice = 0, ProgressionAssets.CHOICE_COUNT - 1 do
        local row = {}
        local offset = ProgressionAssets.CHOICE_TABLE_FILE_OFFSET + choice * ProgressionAssets.STAT_COUNT
        local sum, minimum, maximum = 0, 0xFF, 0
        for stat = 0, ProgressionAssets.STAT_COUNT - 1 do
            local value = byte(rom, offset + stat)
            row[#row + 1], sum = value, sum + value
            minimum, maximum = math.min(minimum, value), math.max(maximum, value)
        end
        if sum ~= 4 or minimum ~= 0 or maximum ~= 2 then
            return failure("FFA growth choice " .. choice .. " has an invalid stat-delta shape")
        end
        choices[#choices + 1] = row
    end
    return { ok = true, thresholds = thresholds, choices = choices }
end

return ProgressionAssets

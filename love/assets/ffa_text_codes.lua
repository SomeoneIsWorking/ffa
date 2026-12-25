local Codes = {}

Codes.PUNCTUATION = { "'", ",", ".", "_", "-", "!", "?", ":", "/" }
Codes.ICON_NAMES = {
    "SHIELD", "HELM", "ARMOR", "SPEAR", "SWORD", "AXE", "SICKLE", "MSTAR",
    "WHIP", "POT", "KEY", "CANDY", "MATT", "BAG", "GEM", "SPEL",
}

local punctuation_codes, icon_tiles = {}, {}
for index, character in ipairs(Codes.PUNCTUATION) do punctuation_codes[character] = 0xED + index end
for index, name in ipairs(Codes.ICON_NAMES) do icon_tiles[name] = 0x1F + index end

function Codes.decode_direct(value)
    if type(value) ~= "number" or value ~= math.floor(value) then return nil end
    if value >= 0xB0 and value <= 0xB9 then return string.char(48 + value - 0xB0) end
    if value >= 0xBA and value <= 0xD3 then return string.char(65 + value - 0xBA) end
    if value >= 0xD4 and value <= 0xED then return string.char(97 + value - 0xD4) end
    if value >= 0xEE and value <= 0xF6 then return Codes.PUNCTUATION[value - 0xED] end
    if value == 0xFF then return " " end
    return nil
end

function Codes.encode_direct(character)
    if type(character) ~= "string" or #character ~= 1 then return nil end
    local value = character:byte()
    if value >= 48 and value <= 57 then return 0xB0 + value - 48 end
    if value >= 65 and value <= 90 then return 0xBA + value - 65 end
    if value >= 97 and value <= 122 then return 0xD4 + value - 97 end
    if character == " " then return 0xFF end
    return punctuation_codes[character]
end

function Codes.icon_tile(name)
    return icon_tiles[name]
end

-- The text byte that draws an item's icon.
function Codes.icon_text(name)
    return string.char(0x80 + assert(icon_tiles[name], "no icon " .. name))
end

-- The port's own words as FFA text; a line break is $1A.
function Codes.encode_lines(words)
    return (words:gsub(".", function(character)
        if character == "\n" then return "\x1A" end
        return string.char((assert(Codes.encode_direct(character), "no letter for " .. character)))
    end))
end

return Codes

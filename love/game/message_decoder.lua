local Decoder = {}

Decoder.DUAL_CHARACTER_PAIRS = {
    "e ", "ou", " t", "th", "yo", "d ", "s ", "er", "t ", "an", "he", "nd", "u.", " a", "ar", "in",
    "at", "is", "ea", "to", ". ", "__", "o ", " i", "re", "ed", "ll", "ha", "or", " s", " o", "te",
    " h", "us", " m", " w", "un", "st", "ow", "on", "it", " I", "n ", "as", "r ", "ve", "en", "ng",
    "of", " M", " f", "f ", "es", "Fo", "al", "y ", "a ", " y", "av", "I ", "hi", "le", "oo",
    "ro", " g", "e.", "Ma", "ma", "om", "l ", "el", "ur", " T", "  ", " W", "se", "'s", "E ",
    "li", " b", ", ", "u ", "wa", "il", "ut", "Th", "da", " c", "gh", "ca", "ai", "ir", "m ", "Le",
    "rd", "ig", "ul", "ht", "ba", " l", " G", "no", "ta", " H", "et", "we", " S", "e!", "wi", "HE",
    "ck", "nt",
}
Decoder.ICON_NAMES = {
    "SHIELD", "HELM", "ARMOR", "SPEAR", "SWORD", "AXE", "SICKLE", "MSTAR",
    "WHIP", "POT", "KEY", "CANDY", "MATT", "BAG", "GEM", "SPEL",
}
Decoder.CONTROL_NAMES = {
    [0x10] = "open_dialog", [0x11] = "close_dialog", [0x12] = "wait_input",
    [0x14] = "print_hero", [0x15] = "print_heroine", [0x1A] = "newline", [0x1B] = "clear_dialog",
}
Decoder.PUNCTUATION = { "'", ",", ".", "_", "-", "!", "?", ":", "/" }

local function failure(message)
    return { ok = false, error = message }
end

local function controls_has(controls, wanted)
    for _, value in ipairs(controls) do if value == wanted then return true end end
    return false
end

local function text_token(text, source_byte)
    return { ok = true, text = text, token = { kind = "text", text = text, source_byte = source_byte } }
end

local function glyph(value, source_byte)
    if value >= 0x20 and value < 0x70 then return text_token(Decoder.DUAL_CHARACTER_PAIRS[value - 0x1F], source_byte) end
    if value >= 0x80 and value < 0xA0 then return text_token(Decoder.DUAL_CHARACTER_PAIRS[value - 0x2F], source_byte) end
    if value >= 0xA0 and value < 0xB0 then
        local name = Decoder.ICON_NAMES[value - 0x9F]
        return { ok = true, text = "[" .. name .. "]", token = { kind = "icon", name = name, source_byte = source_byte } }
    end
    if value >= 0xB0 and value <= 0xB9 then return text_token(string.char(48 + value - 0xB0), source_byte) end
    if value >= 0xBA and value <= 0xD3 then return text_token(string.char(65 + value - 0xBA), source_byte) end
    if value >= 0xD4 and value <= 0xED then return text_token(string.char(97 + value - 0xD4), source_byte) end
    if value >= 0xEE and value <= 0xF6 then
        return text_token(Decoder.PUNCTUATION[value - 0xED], source_byte)
    end
    if value == 0xFF then return text_token(" ", source_byte) end
    return failure("unsupported FFA message byte $" .. string.format("%02x", value))
end

function Decoder.decode(bytes, hero_name, heroine_name)
    hero_name, heroine_name = hero_name or "BOY", heroine_name or "GIRL"
    if type(bytes) ~= "string" then return failure("FFA message bytes are missing") end
    if #bytes == 0 then return failure("FFA message bytes are empty") end
    if type(hero_name) ~= "string" or type(heroine_name) ~= "string"
        or hero_name == "" or heroine_name == "" then
        return failure("FFA message names must be non-empty strings")
    end
    local text, tokens, controls, pages, waits, wait_count = "", {}, {}, { "" }, { 0 }, 0
    for index = 1, #bytes do
        local value = bytes:byte(index)
        local control_name = Decoder.CONTROL_NAMES[value]
        if control_name then
            controls[#controls + 1] = control_name
            if control_name == "clear_dialog" then
                pages[#pages + 1], waits[#waits + 1] = "", 0
            elseif control_name == "wait_input" then
                waits[#waits] = waits[#waits] + 1
                wait_count = wait_count + 1
            elseif control_name == "newline" then
                text, pages[#pages] = text .. "\n", pages[#pages] .. "\n"
                tokens[#tokens + 1] = { kind = "text", text = "\n", source_byte = value }
            else
                local control_text = control_name == "print_hero" and hero_name
                    or control_name == "print_heroine" and heroine_name
                if control_text then
                    text, pages[#pages] = text .. control_text, pages[#pages] .. control_text
                    tokens[#tokens + 1] = { kind = "text", text = control_text, source_byte = value }
                end
            end
        else
            local decoded = glyph(value, value)
            if not decoded.ok then return failure(decoded.error .. " at offset " .. (index - 1)) end
            text, pages[#pages] = text .. decoded.text, pages[#pages] .. decoded.text
            tokens[#tokens + 1] = decoded.token
        end
    end
    return { ok = true, text = text, tokens = tokens, controls = controls,
        wait_count = wait_count,
        opens_dialog = controls_has(controls, "open_dialog"), closes_dialog = controls_has(controls, "close_dialog"),
        page_texts = pages, page_wait_counts = waits }
end

return Decoder

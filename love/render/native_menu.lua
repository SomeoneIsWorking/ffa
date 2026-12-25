-- The menus: the game's own, the shop's, the options and the title's list, in one of FFA's windows and its letters. `message` is a
-- refusal or result, `note` is standing state, and `hint` is what the current phase accepts; each is drawn only when its owner
-- supplies it, so a screen with a refusal does not lose its controls.
local Window = require("love.render.ffa_window")

local NativeMenuRender = {}

local DEFAULT_HINT = "Z SELECT   X CLOSE"
-- The least the window holds, that it does not jump from page to page, and the most letters a line of the screen has.
local COLUMNS, LINES, MOST = 34, 6, 46
-- Lines of choices stand one and a half letters apart.
local PITCH = 1.5

-- A hint as the hand at play knows it: the keys, or the buttons on the glass (`on_glass`).
function NativeMenuRender.hint(text)
    if not NativeMenuRender.on_glass then return text end
    return (text:gsub("%f[%w]Z%f[%W]", "A"):gsub("%f[%w]X%f[%W]", "B"):gsub("%f[%w]M%f[%W]", "MENU"):gsub("ARROWS", "PAD"))
end

-- What the window holds: its size in letters and every text's place in it. Pure, for the test.
function NativeMenuRender.layout(view)
    local columns, icons = COLUMNS, false
    for _, option in ipairs(view.options) do icons = icons or option.icon ~= nil end
    -- FFA's picture of a thing stands before its name; a page that has one keeps all its names in line.
    local start = icons and 4.5 or 3
    for _, option in ipairs(view.options) do
        columns = math.max(columns, math.ceil(#option.label + (option.value and #option.value + 2 or 0) + start + 2))
    end
    columns = math.min(columns, MOST)
    local inner, texts, pointer = columns - 4, {}, nil
    local function centred(text, row) texts[#texts + 1] = { text = text, x = (columns - #text) / 2, y = row } end
    if view.pages then
        -- All pages by name, the pointer at the open one.
        local letters = 0
        for _, page in ipairs(view.pages) do letters = letters + #page end
        local gap, x = (inner - letters) / #view.pages, 2
        for index, page in ipairs(view.pages) do
            texts[#texts + 1] = { text = page, x = x + gap / 2 + 0.5, y = 1.25 }
            if index == view.page then pointer = { x = x + gap / 2 - 0.75, y = 1.25 } end
            x = x + gap + #page
        end
    else centred(Window.writable(view.heading or view.page_title), 1.25) end
    local pointers, drawings = { pointer }, {}
    for index, option in ipairs(view.options) do
        local row = 3.5 + (index - 1) * PITCH
        if option.selected then pointers[#pointers + 1] = { x = 1.75, y = row } end
        if option.icon then drawings[#drawings + 1] = { icon = option.icon, x = 3, y = row } end
        texts[#texts + 1] = { text = Window.writable(option.label), x = start, y = row }
        if option.value then
            texts[#texts + 1] = { text = Window.writable(option.value), x = columns - 2 - #option.value, y = row }
        end
    end
    local row = 3.5 + math.max(LINES, #view.options) * PITCH + 0.5
    for _, footer in ipairs({ view.message or "", view.note or "", NativeMenuRender.hint(view.hint or DEFAULT_HINT) }) do
        if footer ~= "" then
            for _, line in ipairs(Window.wrap(footer, inner)) do centred(line, row) row = row + 1.25 end
        end
    end
    return { columns = columns, rows = math.ceil(row + 0.75), texts = texts, pointers = pointers, icons = drawings }
end

function NativeMenuRender.draw(view, width, height, font)
    if not view.open then return end
    assert(font, "a menu requires decoded FFA font tiles")
    local layout = NativeMenuRender.layout(view)
    local scale = math.max(1, math.floor(math.min(width / (MOST * 8), height / (20 * 8))))
    local size = 8 * scale
    local wide, high = layout.columns * size, layout.rows * size
    -- `at_side` leaves the picture beside the window in view.
    local left, top = view.at_side and size or math.floor((width - wide) / 2), math.floor((height - high) / 2)
    Window.frame(font, left, top, layout.columns, layout.rows, scale)
    for _, text in ipairs(layout.texts) do
        assert(font:draw_text(text.text, math.floor(left + text.x * size), math.floor(top + text.y * size), scale))
    end
    for _, drawing in ipairs(layout.icons) do
        assert(font:draw_text("[" .. drawing.icon .. "]", math.floor(left + drawing.x * size), math.floor(top + drawing.y * size), scale))
    end
    for _, pointer in ipairs(layout.pointers) do Window.pointer(font, left + pointer.x * size, top + pointer.y * size, scale) end
end

return NativeMenuRender

-- The buttons on a phone's or tablet's glass: a direction pad under the left thumb and the game's own buttons round the attack button
-- under the right one. A finger presses the key its button stands for (love/input.lua), so the game never knows of it. They come with
-- the first touch and step aside for a keyboard or a controller. love/render/touch_controls.lua draws them.
local TouchControls = {}
TouchControls.__index = TouchControls

-- The attack button's place from the right and the bottom, and the others' places from it, in units; `size` is a radius. In a menu or a
-- talk only the first two and the menu button stand there, as A and B.
TouchControls.BUTTONS = {
    { key = "z", glyph = "sword", x = 0, y = 0, size = 1.25, menu = "A" },
    { key = "x", glyph = "B", x = -2.6, y = 0.55, size = 0.9, menu = "B", only_menu = true },
    { key = "c", glyph = "bag", x = -2.6, y = 0.55, size = 0.9 },
    { key = "v", glyph = "spark", x = -2.0, y = -1.75, size = 0.9 },
    { key = "s", glyph = "pick", x = 0.25, y = -2.6, size = 0.9 },
    { key = "a", glyph = "sword", ring = true, x = -1.75, y = -4.1, size = 0.75 },
    { key = "d", glyph = "spark", ring = true, x = 0.35, y = -4.75, size = 0.75 },
}
local PAD = 2.3
-- A finger is thicker than a button's edge.
local REACH = 1.2
-- How far from the pad's middle a thumb must be, in units, and how far off a straight way it still goes diagonally.
local STILL, DIAGONAL = 0.45, 0.48

function TouchControls.new(shown)
    return setmetatable({ shown = shown or false, fingers = {}, held = {} }, TouchControls)
end

-- Every button's place in a frame of this size, inside `safe` { x, y, width, height }; `dpi` is how many pixels a hundred-and-sixtieth of an inch is.
function TouchControls.layout(width, height, safe, dpi, menus)
    safe = safe or { x = 0, y = 0, width = width, height = height }
    local unit = math.min(34 * dpi, safe.height * 0.085)
    local right, bottom = safe.x + safe.width, safe.y + safe.height
    local layout = { unit = unit, buttons = {}, pad = { x = safe.x + 3 * unit, y = bottom - 2.9 * unit, size = PAD * unit } }
    local function add(button, x, y)
        layout.buttons[#layout.buttons + 1] = { key = button.key, glyph = menus and button.menu or button.glyph, ring = button.ring, x = x, y = y, size = button.size * unit }
    end
    for _, button in ipairs(TouchControls.BUTTONS) do
        if menus and button.menu or not menus and not button.only_menu then
            add(button, right - 1.9 * unit + button.x * unit, bottom - 2.1 * unit + button.y * unit)
        end
    end
    add({ key = "m", glyph = "menu", size = 0.65 }, right - unit, safe.y + unit)
    add({ key = "escape", glyph = "gear", size = 0.65 }, safe.x + unit, safe.y + unit)
    return layout
end

-- The keys of the directions a thumb at (dx, dy) from the middle means.
function TouchControls.ways(dx, dy, unit)
    local far, ways = math.sqrt(dx * dx + dy * dy), {}
    if far < STILL * unit then return ways end
    if math.abs(dx) > math.abs(dy) * DIAGONAL then ways[dx > 0 and "right" or "left"] = true end
    if math.abs(dy) > math.abs(dx) * DIAGONAL then ways[dy > 0 and "down" or "up"] = true end
    return ways
end

-- Two fingers may hold one key: it is let go with the last.
function TouchControls:_hold(key, sink)
    self.held[key] = (self.held[key] or 0) + 1
    if self.held[key] == 1 then sink.press(key) end
end

function TouchControls:_let_go(key, sink)
    self.held[key] = self.held[key] - 1
    if self.held[key] == 0 then
        self.held[key] = nil
        sink.release(key)
    end
end

function TouchControls:_steer(finger, x, y, unit, sink)
    local ways = TouchControls.ways(x - finger.x, y - finger.y, unit)
    for key in pairs(finger.ways) do if not ways[key] then self:_let_go(key, sink) end end
    for key in pairs(ways) do if not finger.ways[key] then self:_hold(key, sink) end end
    finger.ways = ways
end

-- `sink` has press(key) and release(key). The touch that brings the buttons back presses none.
function TouchControls:pressed(id, x, y, layout, width, sink)
    if not self.shown then
        self.shown = true
        return
    end
    local nearest, best = nil, REACH
    for _, button in ipairs(layout.buttons) do
        local off = math.sqrt((x - button.x) ^ 2 + (y - button.y) ^ 2) / button.size
        if off < best then nearest, best = button, off end
    end
    if nearest then
        self.fingers[id] = { key = nearest.key }
        self:_hold(nearest.key, sink)
        return
    end
    local pad = layout.pad
    if math.sqrt((x - pad.x) ^ 2 + (y - pad.y) ^ 2) < pad.size * REACH then
        self.fingers[id] = { ways = {}, x = pad.x, y = pad.y }
    elseif x < width * 0.45 then
        -- Beside the pad, the pad is where the thumb comes down.
        self.fingers[id] = { ways = {}, x = x, y = y, away = true }
    else return end
    self:_steer(self.fingers[id], x, y, layout.unit, sink)
end

function TouchControls:moved(id, x, y, layout, sink)
    local finger = self.fingers[id]
    if finger and finger.ways then self:_steer(finger, x, y, layout.unit, sink) end
end

function TouchControls:released(id, sink)
    local finger = self.fingers[id]
    if not finger then return end
    self.fingers[id] = nil
    if finger.key then self:_let_go(finger.key, sink) end
    for key in pairs(finger.ways or {}) do self:_let_go(key, sink) end
end

-- Another hand plays: the fingers' keys are let go and the buttons leave.
function TouchControls:rest(sink)
    if not self.shown then return end
    for id in pairs(self.fingers) do self:released(id, sink) end
    self.shown = false
end

-- Where the pad stands now: under the thumb that came down beside it.
function TouchControls:pad(layout)
    for _, finger in pairs(self.fingers) do
        if finger.away then return { x = finger.x, y = finger.y, size = layout.pad.size } end
    end
    return layout.pad
end

return TouchControls

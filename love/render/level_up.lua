-- A new level in FFA's windows: "Level up!", then the four ways to grow over the status page, whose numbers show what the way
-- chosen brings. `hero` is what else the page tells: hp, max_hp, mp, max_mp, ap, dp, gp.
local Window = require("love.render.ffa_window")

local LevelUpRender = {}

local FANFARE_DIALOG = 0x21
local FANFARE = { x = 0, y = 0, width_delta = 19, height_delta = 7 }
local CHOICES = { x = 0, y = 0, width_delta = 19, height_delta = 5 }
local VITALS = { x = 0, y = 6, width_delta = 9, height_delta = 11 }
local STATS = { x = 10, y = 6, width_delta = 9, height_delta = 8 }
local MONEY = { x = 10, y = 15, width_delta = 9, height_delta = 2 }
local ANSWER = { x = 14, y = 0, width_delta = 5, height_delta = 5 }
local NAMES = { "Stamn", "Power", "Wisdm", "Will" }
local FIELDS = { "stamina", "power", "wisdom", "will" }

local function window(font, metrics, record)
    assert(Window.draw(font, record, 0, record.height_delta + 1, metrics))
end

local function write(font, metrics, record, text, column, row)
    local x, y = Window.position(record, metrics, column, row)
    love.graphics.setColor(1, 1, 1, 1)
    assert(font:draw_text(text, x, y, metrics.scale))
end

local function point(font, metrics, record, column, row)
    local x, y = Window.position(record, metrics, column, row)
    Window.pointer(font, x, y, metrics.scale)
end

local function draw_fanfare(view, metrics, font)
    local layers = view.window.layers or {}
    local layer = layers[#layers]
    local rows = layer and (view.window.phase == "opening" or view.window.phase == "closing") and layer.visible_row_count
        or FANFARE.height_delta + 1
    assert(Window.draw(font, FANFARE, 0, math.min(rows, FANFARE.height_delta + 1), metrics))
    if rows <= FANFARE.height_delta then return end
    write(font, metrics, FANFARE, "Level up!", 6, 2)
    write(font, metrics, FANFARE, "HP/MP recovered!", 2, 4)
end

local function draw_page(view, metrics, font, stats, hero)
    window(font, metrics, VITALS)
    for index, row in ipairs({ { "Lv", tostring(view.level) }, { "HP", hero.hp .. "/" .. hero.max_hp }, { "MP", hero.mp .. "/" .. hero.max_mp },
        { "AP", tostring(hero.ap) }, { "DP", tostring(hero.dp) } }) do
        write(font, metrics, VITALS, row[1], 1, index * 2 - 1)
        -- Hundreds of both take the line below.
        write(font, metrics, VITALS, row[2], 9 - #row[2], index * 2 - (#row[2] > 5 and 0 or 1))
    end
    window(font, metrics, STATS)
    for index, name in ipairs(NAMES) do
        local value = tostring((view.preview_stats or stats)[FIELDS[index]])
        write(font, metrics, STATS, name, 1, index * 2 - 1)
        write(font, metrics, STATS, value, 9 - #value, index * 2 - 1)
        if view.preview_stats and view.preview_stats[FIELDS[index]] > stats[FIELDS[index]] then
            point(font, metrics, STATS, 6, index * 2 - 1)
        end
    end
    window(font, metrics, MONEY)
    write(font, metrics, MONEY, hero.gp .. "GP", 7 - #tostring(hero.gp), 1)
end

function LevelUpRender.draw(view, width, height, font, stats, hero)
    if not view.active then return end
    assert(font, "the level-up windows require decoded FFA font tiles")
    local metrics = Window.metrics(width, height)
    if view.window.active_dialog == FANFARE_DIALOG then return draw_fanfare(view, metrics, font) end
    draw_page(view, metrics, font, stats, hero)
    window(font, metrics, CHOICES)
    if view.phase == "select" or view.phase == "confirm" then
        for index, name in ipairs(view.choices) do
            local column, row = 2 + (index - 1) % 2 * 9, 1 + math.floor((index - 1) / 2) * 2
            write(font, metrics, CHOICES, name, column, row)
            if index == view.cursor then point(font, metrics, CHOICES, column - 1, row) end
        end
        if view.phase == "confirm" then
            window(font, metrics, ANSWER)
            write(font, metrics, ANSWER, "Yes", 2, 1)
            write(font, metrics, ANSWER, "No", 2, 3)
            point(font, metrics, ANSWER, 1, view.confirm_yes and 1 or 3)
        end
    else
        write(font, metrics, CHOICES, view.phase == "post_status" and "Well grown!" or "Choose what grows.", 1, 2)
    end
end

return LevelUpRender

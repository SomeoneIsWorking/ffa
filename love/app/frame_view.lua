-- Draws one host frame from the App's state: the error panel, the ROM setup, the title screen, or the
-- session (diorama or offstage frame) under its HUD, status window, message, level-up, menu, shop and
-- story overlay. It reads state and mutates no gameplay owner.
local AttackView = require("love.app.attack_view")
local Diorama = require("love.render.diorama")
local StatusPalette = require("love.render.status_palette")
local LevelUpRender = require("love.render.level_up")
local NameEntryRender = require("love.render.name_entry")
local MapOverview = require("love.app.map_overview")
local MapOverviewRender = require("love.render.map_overview")
local MessageRender = require("love.render.message")
local MinimalHud = require("love.render.minimal_hud")
local NativeMenuRender = require("love.render.native_menu")
local Pace = require("love.app.pace")
local PictureRoom = require("love.app.picture_room")
local Opening = require("love.app.opening")
local OffstageRender = require("love.render.offstage")
local RomSetupRender = require("love.render.rom_setup")
local Shaders = require("love.render.shaders")
local StatusRender = require("love.render.status")
local TitleArtRender = require("love.render.title_art")
local TouchControlsRender = require("love.render.touch_controls")
local QuickWheelRender = require("love.render.quick_wheel")
local WorldMaps = require("love.world.world_maps")

local FrameView = {}
local minimal = MinimalHud.new()

-- Beside the gear where there are buttons on the glass.
local function draw_minimal(app, height)
    local left, top = love.window.getSafeArea()
    if app.glass.controls.shown then left = left + 2 * app.glass:layout().unit end
    local view, scheme = MinimalHud.view(app), app:colour_scheme()
    minimal:step(view, love.timer.getDelta(), app.player_menu:is_open() or app.shop_window:view().open == true)
    minimal:draw(view, left, top, height, app.hud_font, scheme:hud_ramp(), scheme.mode ~= "gb")
end

local function draw_title(app, width, height)
    local title = app.title_screen:view()
    local ramp = app:colour_scheme():hud_ramp()
    app.hud_font:set_colors(StatusPalette.base_colors(ramp))
    if title.art then
        if not app.title_art then app.title_art = assert(TitleArtRender.new(title.art)) end
        app.title_art:draw(title, width, height, app.hud_font, ramp)
    else
        -- A refused decode has the bare list, no other logo.
        love.graphics.clear(0.035, 0.047, 0.075, 1)
        NativeMenuRender.draw(title, width, height, app.hud_font)
    end
end

local function draw_session(app, width, height)
    local offstage = app.room_session and app.room_session:offstage()
    local effects = app.room_story_visual_effects
    local letterboxed = effects and effects.letterbox
    Diorama.rest()
    if offstage and app.picture_room then
        if PictureRoom.draw(app, width, height) then
            if letterboxed then effects:draw_letterbox(width, height) end
            if effects then effects:draw_overlay(width, height) end
            return
        end
    elseif offstage then
        OffstageRender.draw(offstage, width, height)
    elseif app.curtain or app.name_entry then
        love.graphics.clear(0, 0, 0, 1)
        -- The names are asked for before the arena shows.
        if app.name_entry then
            local arena = app.world_maps:entry(Opening.ARENA.map)
            local middle = arena and Opening.middle(arena.world)
            if middle then Diorama.prepare(arena.world, middle, arena.room_art_runtime:current(), app.world_maps:entry(WorldMaps.START_MAP).room_art_runtime.base,
                app.settings, width, height) end
        end
    else
        Diorama.draw(app.world, app.simulation, width, height, app.props, app.actors,
            app.projectile_runtime.projectiles, app.chests, app.room_art_runtime:current(),
            app.room_story_visual_effects, { scheme = app:colour_scheme(), settings = app.settings,
                tree = app.world_maps.tree, boss = app.boss_fight and app.boss_fight.runtime,
                attacks = AttackView.list(app), sparks = app.spell_sparks, blows = app.blow_effects, felling = app.tree_felling, view = app.whole_view, scale = not app.whole_view and Pace.scale(height) or 1,
                lean = app.settings:get("camera_lean") and app.camera_lean:angles() or nil,
                outdoor_art = app.world_maps:entry(WorldMaps.START_MAP).room_art_runtime.base })
    end
    if app.map_overview then
        MapOverviewRender.draw(app.map_overview.picture, MapOverview.marker_shown(app.map_overview),
            app:colour_scheme():hud_ramp(), width, height)
        if app.room_story_visual_effects then app.room_story_visual_effects:draw_overlay(width, height) end
        return
    end
    -- A capture of a whole place is the place alone.
    if app.whole_view then return end
    app.hud_font:set_colors(StatusPalette.base_colors(app:colour_scheme():hud_ramp()))
    if letterboxed then
        effects:draw_letterbox(width, height)
    elseif app.settings:get("hud") == "minimal" then
        draw_minimal(app, height)
    else
        local hud_drawn, hud_error = app.status_hud:draw({ hp = app.player_vitals.current_hp,
            mana = app.player_mana.current_mana, money = app.progression.money,
            will_charge = app.will_charge.charge }, width, height)
        assert(hud_drawn, hud_error)
    end
    StatusRender.draw(app.status_infliction:view(), width, height, app.hud_font)
    MessageRender.draw(app.message_controller:view(), width, height, app.hud_font, Diorama.hero_height())
    if app.level_up then
        LevelUpRender.draw(app.level_up:view(app.player_stats.values), width, height, app.hud_font, app.player_stats.values,
            { hp = app.player_vitals.current_hp, max_hp = app.player_vitals.max_hp, mp = app.player_mana.current_mana,
                max_mp = app.player_mana.max_mana, ap = app.player_combat.total_ap, dp = app.player_combat.total_dp,
                gp = app.progression.money })
    end
    NativeMenuRender.draw(app.player_menu:view(app.inventory.item_definitions, app.inventory.spell_definitions,
        app.inventory.equipment_definitions), width, height, app.hud_font)
    NativeMenuRender.draw(app.shop_window:view(), width, height, app.hud_font)
    QuickWheelRender.draw(app.quick_wheel:view(), width, height, app.hud_font)
    if app.curtain then
        love.graphics.setColor(0, 0, 0, 1)
        love.graphics.rectangle("fill", 0, 0, width, height)
    end
    if app.name_entry then NameEntryRender.draw(app.name_entry:view(), width, height, app.hud_font) end
    if app.room_story_visual_effects then
        if app.room_story_visual_effects then app.room_story_visual_effects:draw_overlay(width, height) end
    end
end

function FrameView.draw(app)
    local width, height = love.graphics.getDimensions()
    -- What the last frame drew last, a menu's text, would tint this one.
    love.graphics.setColor(1, 1, 1, 1)
    if app.error_message then
        love.graphics.clear(0.035, 0.047, 0.075, 1)
        love.graphics.setColor(1, 0.45, 0.4, 1)
        love.graphics.printf("The game could not be read:\n" .. tostring(app.error_message),
            32, height * 0.4, width - 64, "center")
        return
    end
    if not app.rom_ready then
        RomSetupRender.draw(app.rom_setup:view(), width, height)
        return
    end
    -- A hand on the glass has no Z and X.
    NativeMenuRender.on_glass = app.glass.controls.shown
    -- The title screen is the whole presentation until there is a session to draw, and the session
    -- cannot exist without a decision, so the gameplay view is unreachable from here.
    if not app.simulation then
        draw_title(app, width, height)
        Shaders.warm()
    else
        draw_session(app, width, height)
    end
    NativeMenuRender.draw(app.options_menu:view(app.settings), width, height, app.hud_font)
    if app.glass.controls.shown then TouchControlsRender.draw(app.glass.controls, (app.glass:layout())) end
end

return FrameView

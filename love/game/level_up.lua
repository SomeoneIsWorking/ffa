local Input = require("love.input")
local Latency = require("love.game.menu_dispatch_latency")
local PlayerStats = require("love.game.player_stats")
local LevelUpWindow = require("love.game.level_up_window")

local LevelUp = {}
LevelUp.__index = LevelUp
LevelUp.IDLE, LevelUp.PRE_STATUS, LevelUp.GROWTH_MESSAGE, LevelUp.SELECT, LevelUp.CONFIRM,
    LevelUp.POST_STATUS = "idle", "pre_status", "growth_message", "select", "confirm", "post_status"
LevelUp.CHOICE_NAMES = { "Power", "Wisdom", "Stamina", "Will" }
LevelUp.MAX_LEVEL, LevelUp.MAX_STAT, LevelUp.MAX_HP, LevelUp.MAX_MANA = 99, 0x63, 999, 99
-- startLevelUp (bank00 $3e6b) backs wMusic into wCurrentMusicLevelUpBackup and then issues
-- hCurrentMusic = $1c, the fanfare song, immediately before it writes wDialogType = $21. $1c is
-- inside the decoded request range (love/assets/music_program.lua REQUEST_FIRST_ID ..
-- REQUEST_COUNT), so the request is a real song rather than a refusal.
LevelUp.FANFARE_MUSIC_REQUEST = 0x1C

-- The dispatcher prompt each phase waits on. The route visits them in the guest's own input-stage
-- order, and each one owns the ticks between its window finishing printing and the tick its effect
-- runs: gameStateMenu runs one menu function per tick, so a prompt is not answered by the tick its
-- button went down on.
local PROMPT_OF_PHASE = {
    [LevelUp.PRE_STATUS] = "level_increment",
    [LevelUp.GROWTH_MESSAGE] = "growth_message",
    [LevelUp.SELECT] = "growth_preview",
    [LevelUp.CONFIRM] = "growth_confirm",
    [LevelUp.POST_STATUS] = "route_end",
}

local function failure(message)
    return { ok = false, blocks_gameplay = true, changed = false, error = message }
end

local function pressed(mask, bit)
    return math.floor(mask / bit) % 2 == 1
end

local function copy(values)
    local result = {}
    for key, value in pairs(values) do result[key] = value end
    return result
end

function LevelUp.new(progression, tables, music_request)
    if type(progression) ~= "table" or type(tables) ~= "table" or not tables.ok
        or #tables.thresholds ~= 101 or #tables.choices ~= 4 then
        return nil, "level-up requires decoded FFA progression tables"
    end
    if music_request ~= nil and type(music_request) ~= "function" then
        return nil, "level-up needs an injected set_music boundary, not " .. type(music_request)
    end
    for index = 2, #tables.thresholds do
        if type(tables.thresholds[index]) ~= "number" or tables.thresholds[index] <= tables.thresholds[index - 1] then
            return nil, "level-up thresholds must be strictly increasing"
        end
    end
    for _, row in ipairs(tables.choices) do
        if type(row) ~= "table" or #row ~= 4 then return nil, "level-up growth rows are malformed" end
    end
    return setmetatable({ progression = progression, thresholds = tables.thresholds,
        choices = tables.choices, music_request = music_request, phase = LevelUp.IDLE, cursor = 1,
        confirm_yes = true, preview_choice = nil, active = false, window = LevelUpWindow.new(),
        window_stage = nil, dispatch = nil }, LevelUp)
end

function LevelUp:is_active()
    return self.active
end

function LevelUp:is_past_fanfare()
    return not self.active or self.window.active_dialog == LevelUpWindow.STATUS_PAGE
end

function LevelUp:ready()
    return self.progression.level < LevelUp.MAX_LEVEL
        and self.progression.experience >= self.thresholds[self.progression.level + 1]
end

function LevelUp:handle(newly_pressed, stats, vitals, mana, stat_buff, refresh_totals)
    local valid = self:_validate_owners(stats, vitals, mana)
    if not valid.ok then return valid end
    if self.active and self.window_stage then return self:_tick_window() end
    if not self.active then
        if not self:ready() then return { ok = true, blocks_gameplay = false, changed = false } end
        if stat_buff then
            local cleared = stat_buff:clear(stats)
            if not cleared.ok then return failure(cleared.error) end
            if cleared.cleared then
                local refreshed = self:_refresh(refresh_totals)
                if not refreshed.ok then return refreshed end
            end
        end
        self.active, self.phase, self.cursor, self.confirm_yes, self.preview_choice = true,
            LevelUp.PRE_STATUS, 1, true, nil
        local opening = self.window:begin_status_chain(false)
        if not opening.ok then return failure(opening.error) end
        self.window_stage = "status"
        -- The guest issues hCurrentMusic = $1c here, before wDialogType = $21 opens the fanfare
        -- window this chain starts with. The boundary records and reports the request; a missing
        -- voice must not fail the level-up rule that issued it, the way ScriptEvents:_set_music
        -- treats a set_music operand.
        local fanfare = nil
        if self.music_request then
            fanfare = self.music_request(LevelUp.FANFARE_MUSIC_REQUEST)
            if type(fanfare) ~= "table" or not fanfare.ok then
                return failure("level-up fanfare set_music boundary refused request $1c")
            end
        end
        return { ok = true, blocks_gameplay = true, changed = true, started = true,
            level = self.progression.level, fanfare_music = fanfare }
    end
    if not self.dispatch then return failure("level-up has neither a window nor a prompt to run") end
    return self:_tick_dispatch(newly_pressed, stats, vitals, mana, refresh_totals)
end

function LevelUp:view(stats)
    local preview = self.preview_choice and self:_grown(stats, self.preview_choice) or nil
    return { active = self.active, phase = self.phase, level = self.progression.level,
        experience = self.progression.experience, next_experience = self.thresholds[self.progression.level + 1],
        cursor = self.cursor, confirm_yes = self.confirm_yes, choices = LevelUp.CHOICE_NAMES,
        preview_choice = self.preview_choice, preview_stats = preview,
        window = self.window:view(), window_stage = self.window_stage, prompt = self:prompt() }
end

-- The dispatcher prompt the route is waiting on, as the dispatcher itself reports it. This is the
-- guest's own readiness condition: whether wDialogType and wMenuStateCurrentFunction are the pair the
-- prompt waits on.
function LevelUp:prompt()
    return self.dispatch and self.dispatch:view() or nil
end

-- One menu tick of the prompt the phase is waiting on. It reports the effect the route must run, and
-- the route runs it on the tick the dispatcher's ladder names -- not on the tick the press arrived.
--
-- The selection and the confirmation are the only prompts with more than one button, and their other
-- presses are not on the ladder. The guest's cursor is moved by call_02_4aa2 ($4aa2), which writes
-- wSelectedMenuIndex ($4acc) and leaves wMenuStateCurrentFunction alone, and B backs out through the
-- same routine's other branch (`ld B,$05 / call setMenuStateCurrentFunction`, $4ade/$4ae0), which is
-- the press latch the selection prompt's own ladder starts on. So they are answered on the tick they
-- arrive, while the prompt is still waiting for A.
function LevelUp:_tick_dispatch(newly_pressed, stats, vitals, mana, refresh_totals)
    if not self.dispatch:is_accepted() and self.dispatch:is_ready() then
        local moved = self:_move_cursor(newly_pressed)
        if moved then return self:_blocked(true) end
        if self.phase == LevelUp.CONFIRM
            and (pressed(newly_pressed, Input.B)
                or (pressed(newly_pressed, Input.A) and not self.confirm_yes)) then
            return self:_withdraw_confirmation()
        end
    end
    local effect, draws_frame = self.dispatch:tick(pressed(newly_pressed, Input.A))
    if effect == nil then return self:_blocked(false) end
    local result = self:_run_effect(effect, stats, vitals, mana, refresh_totals)
    -- Some of the guest's openers call drawWindow in the same dispatcher tick that names the dialog,
    -- so the frame they open is drawn on this tick and not the next. The dispatcher entry says which.
    if draws_frame and result.ok and self.window_stage ~= nil then
        local drawn = self.window:tick()
        if not drawn.ok then return failure(drawn.error) end
    end
    return result
end

function LevelUp:_move_cursor(newly_pressed)
    if self.phase ~= LevelUp.SELECT and self.phase ~= LevelUp.CONFIRM then return false end
    if not pressed(newly_pressed, Input.UP) and not pressed(newly_pressed, Input.DOWN) then
        return false
    end
    if self.phase == LevelUp.SELECT then
        if pressed(newly_pressed, Input.UP) then
            self.cursor = (self.cursor - 2) % #LevelUp.CHOICE_NAMES + 1
        else
            self.cursor = self.cursor % #LevelUp.CHOICE_NAMES + 1
        end
        return true
    end
    self.confirm_yes = not self.confirm_yes
    return true
end

-- One dispatcher effect, run on the tick its ladder entry names.
function LevelUp:_run_effect(effect, stats, vitals, mana, refresh_totals)
    if effect == "level_increment" then
        if not self.progression:set_level(self.progression.level + 1).ok then
            return failure("level-up could not increment the level")
        end
        return self:_blocked(true)
    end
    if effect == "open_growth_message" then
        self.phase = LevelUp.GROWTH_MESSAGE
        return self:_open("growth_message", "begin_growth_message")
    end
    if effect == "open_growth_selection" then
        self.phase = LevelUp.SELECT
        return self:_open("growth_selection", "begin_growth_selection")
    end
    if effect == "open_growth_preview" then
        self.preview_choice, self.confirm_yes = self.cursor, true
        self.phase = LevelUp.CONFIRM
        return self:_open("growth_preview", "begin_growth_preview_refresh")
    end
    if effect == "commit_growth" then return self:_apply_growth(stats, vitals, mana, refresh_totals) end
    if effect == "open_post_growth_status" then
        return self:_open("status", "begin_status_chain", true)
    end
    if effect == "end_route" then return self:_finish_route() end
    return failure("level-up dispatcher ran an unknown effect " .. tostring(effect))
end

-- Open the window an effect names. The prompt is over once its effect has run, so the next prompt's
-- dispatcher starts when this window finishes printing.
function LevelUp:_open(stage, method, ...)
    local opened = self.window[method](self.window, ...)
    if not opened.ok then return failure(opened.error) end
    self.dispatch = nil
    self.window_stage = stage
    return self:_blocked(true)
end

-- call_02_4aa2 ($4aa2) backs the confirmation out of the growth round: with `bit 6, A` clear on
-- wWindowFlags it writes wSelectedMenuIndex ($4acc) and publishes $05 ($4ade/$4ae0), which is the
-- press latch the selection is waiting on again.
function LevelUp:_withdraw_confirmation()
    self.phase = LevelUp.SELECT
    self.preview_choice = nil
    return self:_open("confirmation_close", "begin_confirmation_close")
end

function LevelUp:_finish_route()
    local result = { ok = true, blocks_gameplay = true, changed = true, completed = true,
        level = self.progression.level, choice = self.preview_choice }
    self:_reset_idle()
    return result
end

function LevelUp:reset()
    self:_reset_idle()
end

function LevelUp:_apply_growth(stats, vitals, mana, refresh_totals)
    if type(refresh_totals) ~= "function" then return failure("level-up requires combat-total refresh") end
    local before_stats, before_vitals, before_mana = copy(stats), vitals:snapshot(), mana:snapshot()
    local grown = self:_grown(stats, self.preview_choice)
    local new_max_hp = math.min(math.floor(grown.stamina * grown.stamina / 10) + 19, LevelUp.MAX_HP)
    local new_max_mana = math.min(math.floor(grown.wisdom * 94 / 100) + 5, LevelUp.MAX_MANA)
    local stat_result = PlayerStats.new(grown)
    if not stat_result then return failure("level-up growth produced invalid stats") end
    for key, value in pairs(grown) do stats[key] = value end
    local hp_result = vitals:fill_to_max(new_max_hp)
    local mana_result = mana:fill_to_max(new_max_mana)
    if not hp_result.ok or not mana_result.ok then
        for key, value in pairs(before_stats) do stats[key] = value end
        vitals:restore(before_vitals)
        mana:restore_snapshot(before_mana)
        return failure("level-up resource recomputation was rejected")
    end
    local total_result = self:_refresh(refresh_totals)
    if not total_result.ok then
        for key, value in pairs(before_stats) do stats[key] = value end
        vitals:restore(before_vitals)
        mana:restore_snapshot(before_mana)
        return total_result
    end
    self.phase = LevelUp.POST_STATUS
    -- The post-growth status screen is not opened here: it is the next ladder entry, on the tick the
    -- dispatcher draws it, and the prompt keeps walking until then.
    return { ok = true, blocks_gameplay = true, changed = true, stats_applied = true,
        stats = copy(grown), max_hp = new_max_hp, max_mana = new_max_mana }
end

function LevelUp:_grown(stats, choice)
    local grown = copy(stats)
    local row = self.choices[choice]
    for index, name in ipairs(PlayerStats.NAMES) do
        grown[name] = math.min(stats[name] + row[index], LevelUp.MAX_STAT)
    end
    return grown
end

function LevelUp:_validate_owners(stats, vitals, mana)
    if type(stats) ~= "table" or not PlayerStats.new(stats) or not vitals or not mana then
        return failure("level-up requires valid stats, vitals, and mana owners")
    end
    return { ok = true }
end

function LevelUp:_refresh(refresh_totals)
    if type(refresh_totals) ~= "function" then return failure("level-up requires combat-total refresh") end
    local result = refresh_totals()
    if type(result) ~= "table" or not result.ok then return failure("level-up combat-total refresh failed") end
    return result
end

function LevelUp:_blocked(changed)
    return { ok = true, blocks_gameplay = true, changed = changed }
end

-- One menu tick of the window the route has open. When the window finishes, the prompt that waits on
-- it takes over: the confirmation's window hands over to the growth prompt, and every other window
-- hands over to the prompt its phase is waiting on.
function LevelUp:_tick_window()
    local result = self.window:tick()
    if not result.ok then return failure(result.error) end
    if not result.completed then return self:_blocked(result.changed) end
    if self.window_stage == "growth_preview" then
        local opened = self.window:begin_confirmation()
        if not opened.ok then return failure(opened.error) end
        self.window_stage = "confirmation"
        return self:_blocked(result.changed)
    end
    local prompt = PROMPT_OF_PHASE[self.phase]
    local dispatch, err = Latency.dispatch(prompt)
    if not dispatch then return failure(err) end
    self.dispatch, self.window_stage = dispatch, nil
    return self:_blocked(result.changed)
end

function LevelUp:_reset_idle()
    self.active, self.phase, self.cursor, self.confirm_yes, self.preview_choice = false, LevelUp.IDLE, 1, true, nil
    self.window:reset()
    self.window_stage, self.dispatch = nil, nil
end

return LevelUp

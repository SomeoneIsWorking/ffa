local Input = require("love.input")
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
        window_stage = nil }, LevelUp)
end

function LevelUp:is_active()
    return self.active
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
    if self.phase == LevelUp.PRE_STATUS then
        if not pressed(newly_pressed, Input.A) then return self:_blocked(false) end
        if not self.progression:set_level(self.progression.level + 1).ok then
            return failure("level-up could not increment the level")
        end
        self.phase = LevelUp.GROWTH_MESSAGE
        local opening = self.window:begin_growth_message()
        if not opening.ok then return failure(opening.error) end
        self.window_stage = "growth_message"
        return self:_blocked(true)
    end
    if self.phase == LevelUp.GROWTH_MESSAGE then
        if newly_pressed == 0 then return self:_blocked(false) end
        self.phase = LevelUp.SELECT
        local opening = self.window:begin_growth_selection()
        if not opening.ok then return failure(opening.error) end
        self.window_stage = "growth_selection"
        return self:_blocked(true)
    end
    if self.phase == LevelUp.SELECT then
        if pressed(newly_pressed, Input.UP) then
            self.cursor = (self.cursor - 2) % #LevelUp.CHOICE_NAMES + 1
            return self:_blocked(true)
        end
        if pressed(newly_pressed, Input.DOWN) then
            self.cursor = self.cursor % #LevelUp.CHOICE_NAMES + 1
            return self:_blocked(true)
        end
        if pressed(newly_pressed, Input.A) then
            self.preview_choice, self.confirm_yes = self.cursor, true
            self.phase = LevelUp.CONFIRM
            local refresh = self.window:begin_growth_preview_refresh()
            if not refresh.ok then return failure(refresh.error) end
            self.window_stage = "growth_preview"
            return self:_blocked(true)
        end
        return self:_blocked(false)
    end
    if self.phase == LevelUp.CONFIRM then
        if pressed(newly_pressed, Input.UP) or pressed(newly_pressed, Input.DOWN) then
            self.confirm_yes = not self.confirm_yes
            return self:_blocked(true)
        end
        if pressed(newly_pressed, Input.B) or (pressed(newly_pressed, Input.A) and not self.confirm_yes) then
            self.phase = LevelUp.SELECT
            self.preview_choice = nil
            local closing = self.window:begin_confirmation_close()
            if not closing.ok then return failure(closing.error) end
            self.window_stage = "confirmation_close"
            return self:_blocked(true)
        end
        if pressed(newly_pressed, Input.A) then return self:_apply_growth(stats, vitals, mana, refresh_totals) end
        return self:_blocked(false)
    end
    if self.phase == LevelUp.POST_STATUS then
        if pressed(newly_pressed, Input.A) then
            local result = { ok = true, blocks_gameplay = true, changed = true, completed = true,
                level = self.progression.level, choice = self.preview_choice }
            self:_reset_idle()
            return result
        end
        return self:_blocked(false)
    end
    return failure("level-up entered an unknown phase")
end

function LevelUp:view(stats)
    local preview = self.preview_choice and self:_grown(stats, self.preview_choice) or nil
    return { active = self.active, phase = self.phase, level = self.progression.level,
        experience = self.progression.experience, next_experience = self.thresholds[self.progression.level + 1],
        cursor = self.cursor, confirm_yes = self.confirm_yes, choices = LevelUp.CHOICE_NAMES,
        preview_choice = self.preview_choice, preview_stats = preview,
        window = self.window:view(), window_stage = self.window_stage }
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
    local opening = self.window:begin_status_chain(true)
    if not opening.ok then return failure(opening.error) end
    self.window_stage = "status"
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

function LevelUp:_tick_window()
    local result = self.window:tick()
    if not result.ok then return failure(result.error) end
    if result.completed then
        if self.window_stage == "growth_preview" then
            local opening = self.window:begin_confirmation()
            if not opening.ok then return failure(opening.error) end
            self.window_stage = "confirmation"
        else
            self.window_stage = nil
        end
    end
    return self:_blocked(result.changed)
end

function LevelUp:_reset_idle()
    self.active, self.phase, self.cursor, self.confirm_yes, self.preview_choice = false, LevelUp.IDLE, 1, true, nil
    self.window:reset()
    self.window_stage = nil
end

return LevelUp

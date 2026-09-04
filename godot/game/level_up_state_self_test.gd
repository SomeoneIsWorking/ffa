extends SceneTree

const InputFrame = preload("res://godot/game/input_frame.gd")
const LevelUp = preload("res://godot/game/level_up_state.gd")
const Mana = preload("res://godot/game/player_mana.gd")
const Progression = preload("res://godot/game/progression_state.gd")
const StatBuff = preload("res://godot/game/player_stat_buff.gd")
const Vitals = preload("res://godot/game/player_vitals.gd")

var _checks := 0
var _failures := 0
var _refresh_calls := 0

func _init() -> void:
	var progression: RefCounted = Progression.new(1, 9, 0)
	var created := LevelUp.create(progression, _tables())
	_check(created.ok, "level-up owner accepts decoded table-shaped inputs")
	if not created.ok:
		_finish()
		return
	var state: RefCounted = created.state
	var stats := {"stamina": 2, "power": 2, "wisdom": 2, "will": 2}
	var vitals: RefCounted = Vitals.new(1, 19)
	var mana: RefCounted = Mana.new(1, 6)
	_check(not state.handle_input(0, 0, stats, vitals, mana).blocks_gameplay,
		"XP below the indexed threshold leaves gameplay active")
	progression.add_experience(1)
	var stat_buff: RefCounted = StatBuff.new()
	_check(stat_buff.apply(stats, 0x0F, 0, 0).applied and stats.power == 17,
		"level-up fixture starts an active native stat buff")
	var started: Dictionary = state.handle_input(InputFrame.A, 0, stats, vitals, mana,
		stat_buff, Callable(self, "_refresh_fixture"))
	_check(started.started and started.level == 1 and started.stats_changed and state.active and
		stats.power == 2 and not stat_buff.active and _refresh_calls == 1 and
		state.phase == LevelUp.Phase.FANFARE_OPENING and state.fanfare_remaining_ticks == 0 and
		state.fanfare_window_view().visible_row_count == 0 and
		started.temporary_music_request == LevelUp.FANFARE_MUSIC_REQUEST,
		"crossing the threshold clears the source buff and starts dialog $21 before level increment")
	var setup: Dictionary = state.handle_input(InputFrame.A, 0, stats, vitals, mana)
	_check(not setup.changed and state.phase == LevelUp.Phase.FANFARE_OPENING and
		state.fanfare_window_view().visible_row_count == 0,
		"source dialog $21 setup consumes one tick without exposing a row")
	for expected_rows in range(1, LevelUp.FANFARE_OUTER_ROWS + 1):
		var row_tick: Dictionary = state.handle_input(InputFrame.A, 0, stats, vitals, mana)
		_check(row_tick.changed and state.fanfare_window_view().visible_row_count == expected_rows,
			"source dialog $21 opens row %d of %d" % [expected_rows, LevelUp.FANFARE_OUTER_ROWS])
	_check(state.phase == LevelUp.Phase.FANFARE_CONTENT and
		state.fanfare_window_view().visible_content_item_count == 1,
		"dialog $21 prints its first content item with the eighth frame row")
	for expected_items in range(2, LevelUp.FANFARE_CONTENT_ITEMS + 1):
		var content_tick: Dictionary = state.handle_input(InputFrame.A, 0, stats, vitals, mana)
		_check(content_tick.changed and
			state.fanfare_window_view().visible_content_item_count == expected_items,
			"source dialog $21 prints content item %d of %d" % [
				expected_items, LevelUp.FANFARE_CONTENT_ITEMS])
	_check(state.phase == LevelUp.Phase.FANFARE and state.fanfare_remaining_ticks == 0x96,
		"the source fanfare hold starts only after all three content items are printed")
	for _tick in LevelUp.FANFARE_DELAY_TICKS - 1:
		state.handle_input(InputFrame.A, 0, stats, vitals, mana)
	_check(state.phase == LevelUp.Phase.FANFARE and state.fanfare_remaining_ticks == 1,
		"level-up input remains blocked through the source fanfare's penultimate frame")
	state.handle_input(InputFrame.A, 0, stats, vitals, mana)
	_check(state.phase == LevelUp.Phase.FANFARE_CLOSING and state.fanfare_remaining_ticks == 0 and
		state.fanfare_window_view().visible_row_count == LevelUp.FANFARE_OUTER_ROWS,
		"the 150th source fanfare frame performs close setup without hiding a row")
	var restore_requested := false
	for expected_rows in range(LevelUp.FANFARE_OUTER_ROWS - 1, -1, -1):
		var restore_tick: Dictionary = state.handle_input(InputFrame.A, 0, stats, vitals, mana)
		restore_requested = restore_requested or bool(restore_tick.get("restore_music", false))
		_check(restore_tick.changed and state.fanfare_window_view().visible_row_count == expected_rows and
			state.fanfare_window_view().first_visible_row == LevelUp.FANFARE_OUTER_ROWS - expected_rows,
			"source dialog $21 restores top row %d before the lower suffix" %
				[LevelUp.FANFARE_OUTER_ROWS - expected_rows])
	_check(state.phase == LevelUp.Phase.PRE_LEVEL_STATUS_OPENING and progression.level == 1 and
		restore_requested,
		"fullscreen status opens after recovery restoration and before level increment")
	_advance_to_phase(state, LevelUp.Phase.PRE_LEVEL_STATUS, stats, vitals, mana)
	state.handle_input(0, 0, stats, vitals, mana)
	var advanced: Dictionary = state.handle_input(InputFrame.A, 0, stats, vitals, mana)
	_check(advanced.changed and progression.level == 2 and
		state.phase == LevelUp.Phase.GROWTH_MESSAGE_OPENING,
		"the first fullscreen status input increments the level before the growth message")
	_advance_to_phase(state, LevelUp.Phase.GROWTH_MESSAGE, stats, vitals, mana)
	state.handle_input(0, 0, stats, vitals, mana)
	_check(state.handle_input(InputFrame.B, 0, stats, vitals, mana).changed and
		state.phase == LevelUp.Phase.GROWTH_SELECTION_OPENING,
		"the source any-button gate replaces dialog $17 with growth dialog $18")
	_advance_to_phase(state, LevelUp.Phase.SELECT_GROWTH, stats, vitals, mana)
	state.handle_input(0, 0, stats, vitals, mana)
	_check(state.display_preview_stats(stats) == stats,
		"growth choices retain the committed status values until a choice is accepted")
	var previewed: Dictionary = state.handle_input(InputFrame.A, 0, stats, vitals, mana)
	_check(previewed.changed and state.phase == LevelUp.Phase.GROWTH_PREVIEW_REFRESH,
		"Power refreshes the source status preview before confirmation")
	_advance_to_phase(state, LevelUp.Phase.CONFIRM, stats, vitals, mana)
	var preview: Dictionary = state.preview(stats)
	_check(state.phase == LevelUp.Phase.CONFIRM and
		preview.stats == {"stamina": 3, "power": 4, "wisdom": 2, "will": 3} and
		preview.max_hp == 19 and preview.max_mana == 6 and
		state.display_preview_stats(stats) == preview.stats,
		"Power opens confirmation and previews the evidenced growth row and HP/MP formulas")
	state.handle_input(0, 0, stats, vitals, mana)
	var committed: Dictionary = state.handle_input(InputFrame.A, 0, stats, vitals, mana)
	_check(committed.changed and state.phase == LevelUp.Phase.POST_LEVEL_STATUS_OPENING and
		state.display_stats(stats) == preview.stats and vitals.current_hp == 19 and
		mana.current_mana == 6,
		"Yes commits the growth and begins the source post-growth status redraw")
	_advance_to_phase(state, LevelUp.Phase.POST_LEVEL_STATUS, stats, vitals, mana)
	state.handle_input(0, 0, stats, vitals, mana)
	var completed: Dictionary = state.handle_input(InputFrame.A, 0, stats, vitals, mana)
	_check(completed.completed and completed.choice_name == "Power" and
		completed.stats == preview.stats and vitals.current_hp == 19 and vitals.max_hp == 19 and
		mana.current_mana == 6 and mana.max_mana == 6 and completed.next_experience == 20,
		"the post-growth status input dismisses the modal with recomputed full HP/MP")
	var chained: Dictionary = state.handle_input(0, 0, completed.stats, vitals, mana)
	_check(not chained.blocks_gameplay,
		"an award below the following threshold does not fabricate a chained level")
	progression.add_experience(10)
	_check(state.handle_input(0, 5, completed.stats, vitals, mana).blocks_gameplay == false and
		progression.level == 2, "nonzero main game state defers an otherwise-ready level-up")
	_check(state.handle_input(0, 0, completed.stats, vitals, mana).started and
		progression.level == 2, "returning to normal state starts the next earned level before increment")
	for _tick in LevelUp.FANFARE_SEQUENCE_TICKS:
		state.handle_input(0, 0, completed.stats, vitals, mana)
	_advance_to_phase(state, LevelUp.Phase.PRE_LEVEL_STATUS, completed.stats, vitals, mana)
	state.handle_input(InputFrame.A, 0, completed.stats, vitals, mana)
	_advance_to_phase(state, LevelUp.Phase.GROWTH_MESSAGE, completed.stats, vitals, mana)
	state.handle_input(0, 0, completed.stats, vitals, mana)
	state.handle_input(InputFrame.A, 0, completed.stats, vitals, mana)
	_advance_to_phase(state, LevelUp.Phase.SELECT_GROWTH, completed.stats, vitals, mana)
	state.handle_input(0, 0, completed.stats, vitals, mana)
	state.handle_input(InputFrame.A, 0, completed.stats, vitals, mana)
	_advance_to_phase(state, LevelUp.Phase.CONFIRM, completed.stats, vitals, mana)
	state.handle_input(0, 0, completed.stats, vitals, mana)
	state.handle_input(InputFrame.DOWN, 0, completed.stats, vitals, mana)
	state.handle_input(0, 0, completed.stats, vitals, mana)
	_check(state.handle_input(InputFrame.A, 0, completed.stats, vitals, mana).changed and
		state.phase == LevelUp.Phase.CONFIRM_CLOSING and state.active,
		"No starts dialog $19 restoration without committing growth")
	_advance_to_phase(state, LevelUp.Phase.SELECT_GROWTH, completed.stats, vitals, mana)
	_check(progression.level == 3 and state.display_stats(completed.stats) == completed.stats,
		"restoring confirmation returns to the already-incremented growth selection")
	state.handle_input(0, 0, completed.stats, vitals, mana)
	state.handle_input(InputFrame.DOWN, 0, completed.stats, vitals, mana)
	_check(state.cursor == 1 and state.display_preview_stats(completed.stats) ==
		{"stamina": 4, "power": 6, "wisdom": 2, "will": 4},
		"moving after No retains the last rendered preview until the next choice is accepted")
	var before: Dictionary = progression.snapshot()
	var invalid: Dictionary = before.duplicate(true)
	invalid.script_flags[15] = 300
	_check(not progression.restore(invalid).ok and progression.snapshot() == before,
		"late snapshot validation failure leaves progression transactional")
	var capped_progression: RefCounted = Progression.new(98, Progression.MAX_EXPERIENCE, 0)
	var capped_state: RefCounted = LevelUp.create(capped_progression, _tables()).state
	var capped_stats := {"stamina": 99, "power": 99, "wisdom": 99, "will": 99}
	var capped_vitals: RefCounted = Vitals.new(1, 999)
	var capped_mana: RefCounted = Mana.new(1, 99)
	capped_state.handle_input(0, 0, capped_stats, capped_vitals, capped_mana)
	for _tick in LevelUp.FANFARE_SEQUENCE_TICKS:
		capped_state.handle_input(0, 0, capped_stats, capped_vitals, capped_mana)
	_advance_to_phase(capped_state, LevelUp.Phase.PRE_LEVEL_STATUS, capped_stats,
		capped_vitals, capped_mana)
	capped_state.handle_input(InputFrame.A, 0, capped_stats, capped_vitals, capped_mana)
	_advance_to_phase(capped_state, LevelUp.Phase.GROWTH_MESSAGE, capped_stats,
		capped_vitals, capped_mana)
	capped_state.handle_input(0, 0, capped_stats, capped_vitals, capped_mana)
	capped_state.handle_input(InputFrame.A, 0, capped_stats, capped_vitals, capped_mana)
	_advance_to_phase(capped_state, LevelUp.Phase.SELECT_GROWTH, capped_stats,
		capped_vitals, capped_mana)
	capped_state.handle_input(0, 0, capped_stats, capped_vitals, capped_mana)
	capped_state.handle_input(InputFrame.A, 0, capped_stats, capped_vitals, capped_mana)
	_advance_to_phase(capped_state, LevelUp.Phase.CONFIRM, capped_stats, capped_vitals, capped_mana)
	capped_state.handle_input(0, 0, capped_stats, capped_vitals, capped_mana)
	capped_state.handle_input(InputFrame.A, 0, capped_stats, capped_vitals, capped_mana)
	_advance_to_phase(capped_state, LevelUp.Phase.POST_LEVEL_STATUS, capped_stats,
		capped_vitals, capped_mana)
	capped_state.handle_input(0, 0, capped_stats, capped_vitals, capped_mana)
	var capped: Dictionary = capped_state.handle_input(InputFrame.A, 0, capped_stats,
		capped_vitals, capped_mana)
	_check(capped.completed and capped.level == 99 and capped.stats == capped_stats and
		capped.max_hp == 999 and capped.max_mana == 98,
		"level 99, stat 99, HP 999, and the integer Wisdom formula retain FFA's caps")
	_check(not capped_state.handle_input(0, 0, capped.stats, capped_vitals, capped_mana).blocks_gameplay,
		"maximum level cannot reopen the modal even at saturated XP")
	_finish()

func _advance_to_phase(state: RefCounted, target_phase: int, stats: Dictionary,
		vitals: RefCounted, mana: RefCounted) -> void:
	for _tick in 256:
		if state.phase == target_phase:
			return
		var result: Dictionary = state.handle_input(0, 0, stats, vitals, mana)
		if not result.ok:
			_check(false, "level-up transition failed before phase %d: %s" % [target_phase, result.error])
			return
	_check(false, "level-up transition did not reach phase %d in 256 ticks" % target_phase)

func _tables() -> Dictionary:
	var thresholds: Array[int] = []
	for level in 101:
		thresholds.append(level * 10)
	return {"ok": true, "thresholds": thresholds,
		"choices": [[1, 2, 0, 1], [1, 0, 2, 1], [2, 1, 0, 1], [1, 0, 1, 2]]}

func _finish() -> void:
	print("%d check(s) run, %d failed" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)

func _refresh_fixture() -> Dictionary:
	_refresh_calls += 1
	return {"ok": true}

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL  " + description)

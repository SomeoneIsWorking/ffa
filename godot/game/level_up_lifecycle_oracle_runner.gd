extends SceneTree

const InputFrame = preload("res://godot/game/input_frame.gd")
const LevelUpState = preload("res://godot/game/level_up_state.gd")

const SCHEMA := "ffa.level-up-lifecycle/v1"
const TICK_BUDGET := 512

var _output: FileAccess
var _sequence := 0
var _tick := 0

func _init() -> void:
	var output_path := _argument("--out")
	if output_path.is_empty():
		_fail("--out is required")
		return
	_output = FileAccess.open(output_path, FileAccess.WRITE)
	if _output == null:
		_fail("cannot write native level-up lifecycle trace %s" % output_path)
		return
	var game: Node = load("res://godot/game.tscn").instantiate()
	root.add_child(game)
	await process_frame
	var session: Node = game.get_node("Session")
	var startup: Dictionary = session.startup_status()
	if not startup.ok:
		_fail("production session startup failed: %s" % startup.get("error", "unknown"))
		return
	var initial_music: Dictionary = session.native_audio.request_music(7)
	if not initial_music.ok:
		_fail("production music 7 setup failed: %s" % initial_music.get("error", "unknown"))
		return
	_write({"record": "metadata", "schema": SCHEMA,
		"producer": "godot-native-level-up", "tick_budget": TICK_BUDGET})
	var reward: Dictionary = session.apply_native_script_event({"op": "give_xp", "amount": 16})
	if not reward.ok:
		_fail("production XP award failed: %s" % reward.get("error", "unknown"))
		return
	var before := _snapshot(session)
	session._fixed_tick(0)
	var saw_fanfare: bool = session.native_audio.current_music_request == 0x1c and \
		session.native_audio.last_music_buffer_peak > 0.0
	var after := _snapshot(session)
	_emit_changes(before, after)
	var tick := 1
	var armed_phase := -1
	var pressed_last_tick := false
	while tick < TICK_BUDGET and session._level_up.active:
		var phase: int = session._level_up.phase
		var interactive := phase in [session._level_up.Phase.PRE_LEVEL_STATUS,
			session._level_up.Phase.GROWTH_MESSAGE, session._level_up.Phase.SELECT_GROWTH,
			session._level_up.Phase.CONFIRM, session._level_up.Phase.POST_LEVEL_STATUS]
		var pressed := interactive and not pressed_last_tick and armed_phase == phase
		if interactive and armed_phase != phase:
			armed_phase = phase
		if pressed:
			armed_phase = -1
		before = after
		_tick = tick
		session._fixed_tick(InputFrame.A if pressed else 0)
		saw_fanfare = saw_fanfare or (session.native_audio.current_music_request == 0x1c and
			session.native_audio.last_music_buffer_peak > 0.0)
		after = _snapshot(session)
		_emit_changes(before, after)
		pressed_last_tick = pressed
		tick += 1
	if session._level_up.active:
		_fail("native level-up lifecycle scanned %d/%d ticks but completed 0 routes" %
			[tick, TICK_BUDGET])
		return
	if not saw_fanfare or session.native_audio.current_music_request != 7:
		_fail("native level-up music did not stream $1c and restore $07")
		return
	_write({"record": "complete", "ticks": tick, "events": _sequence,
		"level": session._progression.level, "stats": session._player_stats,
		"hp": session._player_vitals.current_hp, "max_hp": session._player_vitals.max_hp,
		"mana": session._player_mana.current_mana, "max_mana": session._player_mana.max_mana})
	_output.close()
	game.queue_free()
	print("native level-up lifecycle oracle: 1/1 routes, %d events" % _sequence)
	quit(0)

func _snapshot(session: Node) -> Dictionary:
	return {"active": session._level_up.active, "phase": session._level_up.phase,
		"level": session._progression.level, "stats": session._player_stats.duplicate(true),
		"hp": session._player_vitals.current_hp, "max_hp": session._player_vitals.max_hp,
		"mana": session._player_mana.current_mana, "max_mana": session._player_mana.max_mana,
		"fanfare": session._level_up.fanfare_window_view().duplicate(true),
		"fullscreen": session._level_up.fullscreen_window_view().duplicate(true)}

func _emit_changes(before: Dictionary, after: Dictionary) -> void:
	if int(after.level) != int(before.level):
		_event("level_increment", 0)
	if after.stats != before.stats:
		_event("growth_commit", 0)
	_emit_fanfare_changes(before, after)
	_emit_fullscreen_changes(before.fullscreen, after.fullscreen)
	if bool(before.active) and not bool(after.active):
		_event("complete", 0)

func _emit_fanfare_changes(before: Dictionary, after: Dictionary) -> void:
	if not bool(before.active) and bool(after.active):
		_event("frame_setup", 0x21)
	var before_view: Dictionary = before.fanfare
	var after_view: Dictionary = after.fanfare
	var before_rows := int(before_view.visible_row_count)
	var after_rows := int(after_view.visible_row_count)
	for _row in range(maxi(0, after_rows - before_rows)):
		_event("frame_row", 0x21)
	var before_content := int(before_view.visible_content_item_count)
	var after_content := int(after_view.visible_content_item_count)
	for _item in range(maxi(0, after_content - before_content)):
		_event("content_item", 0x21)
	if int(before.phase) != int(after.phase) and int(after.phase) == LevelUpState.Phase.FANFARE_CLOSING:
		_event("close_step", 0x21)
	for _row in range(maxi(0, before_rows - after_rows)):
		_event("close_step", 0x21)

func _emit_fullscreen_changes(before: Dictionary, after: Dictionary) -> void:
	var before_active := int(before.active_dialog)
	var after_active := int(after.active_dialog)
	var before_layers := _layers_by_dialog(before.layers)
	var after_layers := _layers_by_dialog(after.layers)
	var before_preview_items := int(before.preview_content_item_count)
	var after_preview_items := int(after.preview_content_item_count)
	if bool(after.preview_refresh):
		for _item in range(maxi(0, after_preview_items - before_preview_items)):
			_event("content_item", 0x12)
	for dialog_value: Variant in after_layers:
		var dialog := int(dialog_value)
		var layer: Dictionary = after_layers[dialog]
		var previous: Dictionary = before_layers.get(dialog, {})
		var before_rows := int(previous.get("visible_row_count", 0))
		var after_rows := int(layer.visible_row_count)
		for _row in range(maxi(0, after_rows - before_rows)):
			_event("frame_row", dialog)
		if dialog == 0x1A:
			continue
		var before_content := int(previous.get("visible_content_item_count", 0))
		var after_content := int(layer.visible_content_item_count)
		for _item in range(maxi(0, after_content - before_content)):
			_event("content_item", dialog)
	if after_active >= 0 and after_active != before_active and \
			not (bool(after.preview_refresh) and after_active == 0x12):
		_event("frame_setup", after_active)

func _layers_by_dialog(layers: Array) -> Dictionary:
	var result := {}
	for layer: Dictionary in layers:
		result[int(layer.dialog)] = layer
	return result

func _event(kind: String, dialog: int) -> void:
	_write({"record": "event", "sequence": _sequence, "tick": _tick,
		"kind": kind, "dialog": dialog})
	_sequence += 1

func _write(record: Dictionary) -> void:
	_output.store_line(JSON.stringify(record))

func _argument(name: String) -> String:
	var arguments := OS.get_cmdline_user_args()
	for index in range(arguments.size() - 1):
		if arguments[index] == name:
			return arguments[index + 1]
	return ""

func _fail(message: String) -> void:
	printerr("Godot level-up lifecycle oracle: %s" % message)
	if _output != null:
		_output.close()
	quit(1)

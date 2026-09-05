extends SceneTree

const InputFrame = preload("res://godot/game/input_frame.gd")
const RomSource = preload("res://godot/assets/ffa_rom_source.gd")
const SaveStore = preload("res://godot/game/native_save_store.gd")

const TEST_PATH_FORMAT := "user://ffa-native-startup-shell-selftest-%d.save"
const MISSING_ROM_PATH := "user://ffa-native-startup-shell-missing-rom.gb"

var _failures: Array[String] = []
var _checks: int = 0

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	_cleanup_saves()
	var invalid_file := FileAccess.open(TEST_PATH_FORMAT % 2, FileAccess.WRITE)
	if invalid_file != null:
		invalid_file.store_string("{}")
		invalid_file.close()
	var game: Node = load("res://godot/game.tscn").instantiate()
	game.save_path_format = TEST_PATH_FORMAT
	root.add_child(game)
	await process_frame
	var session: Node = game.get_node("Session")
	var entries: Array[Dictionary] = game._menu.entries()
	_check(session.startup_status().ok and session.process_mode == Node.PROCESS_MODE_DISABLED and
		session._player.tick_count == 0,
		"production scene initializes canonical state but holds simulation before startup choice")
	_check(entries.size() == 3 and String(entries[0].kind) == "new_game" and
		String(entries[1].state) == "empty" and String(entries[2].state) == "invalid",
		"production shell reports New Game plus both empty/invalid native-slot states: %s" %
		JSON.stringify(entries))
	_check(game.change_rom_button.visible and not game.rom_setup_overlay.visible,
		"a configured startup exposes ROM replacement without obscuring New Game and slots")
	game._show_rom_reselection()
	_check(game.rom_setup_overlay.visible and not game.startup_overlay.visible and
		game.rom_setup_overlay.quit_button.text == "Back",
		"Change ROM enters cancellable setup while preserving the active selection")
	game._cancel_rom_setup()
	_check(not game.rom_setup_overlay.visible and game.startup_overlay.visible and
		game.change_rom_button.visible,
		"cancelling ROM replacement returns to the unchanged startup menu")
	game.handle_startup_input(InputFrame.DOWN)
	game.handle_startup_input(0)
	var empty_result: Dictionary = game.handle_startup_input(InputFrame.A)
	_check(not empty_result.selected and not game._selection_pending and
		session.process_mode == Node.PROCESS_MODE_DISABLED and session._player.tick_count == 0,
		"empty startup slot is refused without advancing or enabling simulation")
	var saved_snapshot: Dictionary = session.native_snapshot().duplicate(true)
	saved_snapshot.vitals.current_hp = 7
	var saved: Dictionary = SaveStore.save_slot(1, saved_snapshot, TEST_PATH_FORMAT)
	game.handle_startup_input(0)
	game.refresh_slot_summaries()
	entries = game._menu.entries()
	_check(saved.ok and entries[1].available and entries[1].level == 1 and
		entries[1].current_hp == 7 and entries[1].max_hp == 19,
		"slot inspection exposes bounded progression/vitals from the checked native envelope")
	var load_result: Dictionary = game.handle_startup_input(InputFrame.A)
	_check(load_result.selected and load_result.command == {"operation": "load", "slot": 1} and
		session._player_vitals.current_hp == 7 and
		session.process_mode == Node.PROCESS_MODE_DISABLED,
		"startup load restores through the transactional controller while simulation remains held")
	var held_result: Dictionary = game.handle_startup_input(InputFrame.A)
	_check(held_result.waiting_for_release and not game._started and session._attack_runtime.active_attack == null,
		"held confirm input cannot enter gameplay or start an attack")
	var started: Dictionary = game.handle_startup_input(0)
	_check(started.started and game._started and not game.startup_overlay.visible and
		session.process_mode == Node.PROCESS_MODE_INHERIT and session._player.tick_count == 0 and
		session._attack_runtime.active_attack == null,
		"releasing controls enters the loaded session at tick zero without leaked input")
	game.queue_free()
	await process_frame

	var new_game_scene: Node = load("res://godot/game.tscn").instantiate()
	new_game_scene.save_path_format = TEST_PATH_FORMAT
	root.add_child(new_game_scene)
	await process_frame
	var new_game_session: Node = new_game_scene.get_node("Session")
	var new_game_result: Dictionary = new_game_scene.handle_startup_input(InputFrame.A)
	new_game_scene.handle_startup_input(InputFrame.A)
	new_game_scene.handle_startup_input(0)
	_check(new_game_result.selected and new_game_result.command == {"operation": "new_game"} and
		new_game_scene._started and new_game_session.process_mode == Node.PROCESS_MODE_INHERIT and
		new_game_session._player_vitals.current_hp == 19 and new_game_session._player.tick_count == 0 and
		new_game_session.native_audio.current_music_request == 1 and
		new_game_session._attack_runtime.active_attack == null,
		"production New Game path enters canonical state and source opening music only after confirm release")
	new_game_scene.queue_free()
	await process_frame

	var previous_rom_path := OS.get_environment(RomSource.ENV_KEY)
	OS.set_environment(RomSource.ENV_KEY, MISSING_ROM_PATH)
	var missing_rom_scene: Node = load("res://godot/game.tscn").instantiate()
	root.add_child(missing_rom_scene)
	await process_frame
	var missing_session: Node = missing_rom_scene.get_node("Session")
	_check(not missing_session.startup_status().ok and missing_rom_scene.rom_setup_overlay.visible and
		not missing_rom_scene.startup_overlay.visible,
		"missing configured ROM presents the in-product setup picker before New Game or load")
	missing_rom_scene.queue_free()
	OS.set_environment(RomSource.ENV_KEY, previous_rom_path)
	_cleanup_saves()
	for failure in _failures:
		push_error("FFA native-game-shell self-test: " + failure)
	if _failures.is_empty():
		print("FFA native-game-shell self-test: %d real-scene checks passed" % _checks)
	quit(1 if not _failures.is_empty() else 0)

func _cleanup_saves() -> void:
	for slot in range(1, SaveStore.SLOT_COUNT + 1):
		var path := TEST_PATH_FORMAT % slot
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(description)

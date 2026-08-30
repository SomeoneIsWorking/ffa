extends SceneTree

const RomSource = preload("res://godot/assets/ffa_rom_source.gd")
const ItemDecoder = preload("res://godot/assets/ffa_item_decoder.gd")
const NewGameState = preload("res://godot/game/new_game_state.gd")

func _init() -> void:
	var output_path := _argument("--out")
	if output_path.is_empty():
		_fail("--out is required")
		return
	var loaded := RomSource.load_base_rom()
	if not loaded.ok:
		_fail(String(loaded.error))
		return
	var tables := ItemDecoder.decode_tables(loaded.bytes)
	if not tables.ok:
		_fail(String(tables.error))
		return
	var state := NewGameState.create(tables.equipment)
	if not state.ok:
		_fail(String(state.error))
		return
	var projection := NewGameState.oracle_projection(state)
	var file := FileAccess.open(output_path, FileAccess.WRITE)
	if file == null:
		_fail("cannot write %s" % output_path)
		return
	file.store_line(JSON.stringify(projection))
	print("Godot new-game state oracle wrote %s" % output_path)
	quit(0)

func _argument(name: String) -> String:
	var arguments := OS.get_cmdline_user_args()
	for index in range(arguments.size() - 1):
		if arguments[index] == name:
			return arguments[index + 1]
	return ""

func _fail(message: String) -> void:
	printerr("Godot new-game state oracle: %s" % message)
	quit(1)

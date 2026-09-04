extends SceneTree

const Decoder = preload("res://godot/audio/ffa_apu_music_decoder.gd")
const Sequencer = preload("res://godot/audio/ffa_apu_music_sequencer.gd")
const RomSource = preload("res://godot/assets/ffa_rom_source.gd")
const SCHEMA := "ffa.music-register-frames/v1"
const FRAMES_PER_REQUEST := 240

func _init() -> void:
	var output_path := _argument_value("--out")
	if output_path.is_empty():
		_finish_with_error("--out is required")
		return
	var loaded := RomSource.load_base_rom()
	if not loaded.ok:
		_finish_with_error("could not load the FFA ROM: %s" % loaded.error)
		return
	var decoded := Decoder.decode(loaded.bytes)
	loaded.erase("bytes")
	if not decoded.ok:
		_finish_with_error("could not decode FFA music: %s" % decoded.error)
		return
	var file := FileAccess.open(output_path, FileAccess.WRITE)
	if file == null:
		_finish_with_error("could not open %s: %s" %
			[output_path, error_string(FileAccess.get_open_error())])
		return
	file.store_line(JSON.stringify({
		"record": "metadata",
		"schema": SCHEMA,
		"producer": "godot-native-music-sequencer",
		"rom_sha1": RomSource.BASE_ROM_SHA1,
		"declared_cases": Decoder.REQUEST_COUNT,
		"frames_per_case": FRAMES_PER_REQUEST,
	}))
	for request_id in range(1, Decoder.REQUEST_COUNT + 1):
		var sequencer := Sequencer.new()
		var error := sequencer.configure(decoded)
		if error.is_empty():
			error = sequencer.start(request_id)
		if not error.is_empty():
			file.close()
			_finish_with_error("music $%02x setup failed: %s" % [request_id, error])
			return
		for frame in FRAMES_PER_REQUEST:
			var result: Dictionary = sequencer.tick_frame()
			if not result.ok:
				file.close()
				_finish_with_error("music $%02x frame %d failed: %s" %
					[request_id, frame, result.error])
				return
			file.store_line(JSON.stringify({
				"record": "frame",
				"request_id": request_id,
				"frame": frame,
				"writes": result.writes,
			}))
	file.close()
	print("FFA native music register oracle: %d/%d requests, %d frames written to %s" %
		[Decoder.REQUEST_COUNT, Decoder.REQUEST_COUNT,
		Decoder.REQUEST_COUNT * FRAMES_PER_REQUEST, output_path])
	quit(0)

func _argument_value(name: String) -> String:
	var arguments := OS.get_cmdline_user_args()
	for index in arguments.size():
		if arguments[index] == name and index + 1 < arguments.size():
			return arguments[index + 1]
	return ""

func _finish_with_error(message: String) -> void:
	push_error("FFA native music register oracle: " + message)
	quit(1)

extends SceneTree

const RomSource = preload("res://godot/assets/ffa_rom_source.gd")
const PlayerDecoder = preload("res://godot/assets/ffa_player_decoder.gd")
const AttackFrameDecoder = preload("res://godot/assets/ffa_attack_frame_decoder.gd")
const PlayerBillboard = preload("res://godot/app/player_billboard.gd")

var _failures: Array[String] = []

func _init() -> void:
	_test_decoder_with_synthetic_bytes()
	_test_provisioning_rejects_synthetic_bytes()
	_test_real_rom_if_supplied()
	if _failures.is_empty():
		print("FFA Godot asset self-test: synthetic parser/decoder cases passed")
		if OS.get_environment(RomSource.ENV_KEY).strip_edges().is_empty():
			print("FFA Godot asset self-test: real ROM decode not attempted; provide a validated base ROM for that")
		else:
			print("FFA Godot asset self-test: supplied real ROM decode cases passed")
		quit(0)
	else:
		for failure in _failures:
			push_error("FFA Godot asset self-test: " + failure)
		quit(1)

func _test_decoder_with_synthetic_bytes() -> void:
	var required_size := maxi(
		PlayerDecoder.PLAYER_GRAPHICS_OFFSET + PlayerDecoder.PLAYER_TILE_COUNT * PlayerDecoder.TILE_BYTES,
		AttackFrameDecoder.SWORD_FRAME_OFFSET + AttackFrameDecoder.FRAME_BYTES)
	var bytes := PackedByteArray()
	bytes.resize(required_size)
	for index in bytes.size():
		bytes[index] = 0

	# Tile zero has a deliberately asymmetric bit pattern, making bit order and plane order observable.
	for row in PlayerDecoder.TILE_HEIGHT:
		bytes[PlayerDecoder.PLAYER_GRAPHICS_OFFSET + row * 2] = 0b10101010
		bytes[PlayerDecoder.PLAYER_GRAPHICS_OFFSET + row * 2 + 1] = 0b11001100
	var tile := PlayerDecoder.decode_tile(bytes, 0)
	_check(tile.ok, "synthetic 2bpp tile is accepted")
	if tile.ok:
		var expected := PackedByteArray([3, 2, 1, 0, 3, 2, 1, 0])
		_check(tile.pixels.slice(0, 8) == expected, "2bpp planes decode MSB-first into indices 0..3")

	var south_metasprite := PlayerDecoder.METASPRITE_TABLE_OFFSET + 3 * 3
	bytes[south_metasprite] = 0x12
	bytes[south_metasprite + 1] = 0x34
	bytes[south_metasprite + 2] = 0x56
	var south_tile_order := PlayerDecoder.TILE_ORDER_TABLE_OFFSET + 0x0C
	for destination in 4:
		bytes[south_tile_order + destination] = destination
	var pose := PlayerDecoder.decode_pose(bytes, 3, false)
	_check(pose.ok, "synthetic standing south pose is accepted")
	if pose.ok:
		_check(pose.source_tiles == [0, 1, 2, 3], "pose follows the evidenced tile-order table")
		_check(pose.metasprite.tile_left == 0x34 and pose.metasprite.tile_right == 0x56,
			"pose exposes the evidenced metasprite tile pair")

	var billboard := PlayerBillboard.new()
	var billboard_error: Error = billboard.load_from_rom(bytes)
	_check(billboard_error == OK, "player billboard consumes the decoded production pose")
	_check(billboard.texture != null, "player billboard creates a nearest-filtered texture")
	billboard.free()

	bytes[AttackFrameDecoder.SWORD_FRAME_OFFSET] = 0x04
	bytes[AttackFrameDecoder.SWORD_FRAME_OFFSET + 1] = 0x48
	bytes[AttackFrameDecoder.SWORD_FRAME_OFFSET + 2] = 0x02
	bytes[AttackFrameDecoder.SWORD_FRAME_OFFSET + 3] = 0x05
	bytes[AttackFrameDecoder.SWORD_FRAME_OFFSET + 4] = 0x0A
	var stream_offset := 0x7000
	var stream_pointer_table := AttackFrameDecoder.SWORD_FRAME_OFFSET + AttackFrameDecoder.FRAME_FIXED_BYTES
	for stream_index in AttackFrameDecoder.DIRECTIONAL_STREAM_COUNT:
		bytes[stream_pointer_table + stream_index * 2] = stream_offset & 0xFF
		bytes[stream_pointer_table + stream_index * 2 + 1] = stream_offset >> 8
	bytes[stream_offset - 1] = 0x91
	bytes[stream_offset] = 0x11
	bytes[stream_offset + 1] = 0x03
	bytes[stream_offset + 2] = 0x10
	bytes[stream_offset + 3] = 0x50
	bytes[stream_offset + 4] = 0x91
	bytes[stream_offset + 5] = 0xF6
	bytes[stream_offset + 6] = 0x0A
	bytes[stream_offset + 7] = 0x90
	bytes[stream_offset + 8] = 0x00
	var sword_frame := AttackFrameDecoder.decode_sword_frame(bytes)
	_check(sword_frame.ok, "synthetic sword attack frame is accepted")
	if sword_frame.ok:
		_check(sword_frame.speed_ticks == 4 and sword_frame.collision_flags == 0x48,
			"sword frame preserves its speed and collision class")
		_check(sword_frame.metasprite_row == 2 and sword_frame.object_id == 5,
			"sword frame preserves its metasprite row and attack object ID")
		_check(sword_frame.range_pixels == 10, "sword frame reads wAttackRange from header byte four")
		_check(sword_frame.stream_offsets.size() == AttackFrameDecoder.DIRECTIONAL_STREAM_COUNT and
			sword_frame.stream_offsets[0] == stream_offset,
			"sword frame decodes all directional stream pointers")
		var stream := AttackFrameDecoder.decode_stream(bytes, stream_offset)
		_check(stream.ok, "synthetic sword directional stream is accepted")
		if stream.ok:
			_check(stream.records.size() == 2 and stream.records[0].control == 0x91 and
				stream.records[0].source_y_offset == 3 and stream.records[0].source_x_offset == 16 and
				stream.records[1].source_y_offset == -10,
				"attack stream preserves controls and signed source offsets")

	var missing_tile := PlayerDecoder.decode_tile(bytes, PlayerDecoder.PLAYER_TILE_COUNT)
	_check(not missing_tile.ok, "decoder rejects a tile outside the evidenced player range")
	var invalid_direction := PlayerDecoder.decode_pose(bytes, 4, false)
	_check(not invalid_direction.ok, "decoder rejects an unknown player direction")
	bytes[south_tile_order] = 0xFF
	var suppressed_tile := PlayerDecoder.decode_pose(bytes, 3, false)
	_check(not suppressed_tile.ok, "decoder rejects a suppressed pose tile")

func _test_provisioning_rejects_synthetic_bytes() -> void:
	var bytes := PackedByteArray()
	bytes.resize(RomSource.BASE_ROM_SIZE)
	for index in bytes.size():
		bytes[index] = 0
	var validation := RomSource.validate_base_rom(bytes)
	_check(not validation.ok, "provisioning rejects a synthetic image as an unknown ROM")

func _test_real_rom_if_supplied() -> void:
	if OS.get_environment(RomSource.ENV_KEY).strip_edges().is_empty():
		return
	var loaded := RomSource.load_base_rom()
	_check(loaded.ok, "supplied real ROM passes provisioning before attack decoding")
	if not loaded.ok:
		return
	var frame := AttackFrameDecoder.decode_sword_frame(loaded.bytes)
	_check(frame.ok, "supplied real ROM contains the complete sword attack definition")
	if not frame.ok:
		return
	_check(frame.speed_ticks == 4 and frame.collision_flags == 0x48 and frame.metasprite_row == 2 and
			frame.object_id == 5 and frame.range_pixels == 10,
			"supplied sword header matches the rebuilt FFA attack contract")
	var south_stream := AttackFrameDecoder.decode_stream(loaded.bytes, frame.stream_offsets[7])
	_check(south_stream.ok and south_stream.records.size() > 0,
		"supplied real ROM contains the normal-standing-south sword stream")
	if south_stream.ok and south_stream.records.size() > 0:
		_check(south_stream.records[0].source_y_offset == -9 and
			south_stream.records[0].source_x_offset == -14,
			"supplied sword stream preserves its first source-space offset")

func _check(condition: bool, description: String) -> void:
	if not condition:
		_failures.append(description)

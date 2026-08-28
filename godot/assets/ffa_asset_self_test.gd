extends SceneTree

const RomSource = preload("res://godot/assets/ffa_rom_source.gd")
const PlayerDecoder = preload("res://godot/assets/ffa_player_decoder.gd")
const PlayerBillboard = preload("res://godot/app/player_billboard.gd")

var _failures: Array[String] = []

func _init() -> void:
	_test_decoder_with_synthetic_bytes()
	_test_provisioning_rejects_synthetic_bytes()
	if _failures.is_empty():
		print("FFA Godot asset self-test: synthetic parser/decoder cases passed")
		print("FFA Godot asset self-test: real ROM decode not attempted; provide a validated base ROM for that")
		quit(0)
	else:
		for failure in _failures:
			push_error("FFA Godot asset self-test: " + failure)
		quit(1)

func _test_decoder_with_synthetic_bytes() -> void:
	var required_size := PlayerDecoder.PLAYER_GRAPHICS_OFFSET + PlayerDecoder.PLAYER_TILE_COUNT * PlayerDecoder.TILE_BYTES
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

func _check(condition: bool, description: String) -> void:
	if not condition:
		_failures.append(description)

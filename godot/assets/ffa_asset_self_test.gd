extends SceneTree

const RomSource = preload("res://godot/assets/ffa_rom_source.gd")
const PlayerDecoder = preload("res://godot/assets/ffa_player_decoder.gd")
const AttackFrameDecoder = preload("res://godot/assets/ffa_attack_frame_decoder.gd")
const PlayerBillboard = preload("res://godot/app/player_billboard.gd")
const PlayerStatus = preload("res://godot/game/player_status.gd")

var _failures: Array[String] = []

class TestPlayer extends RefCounted:
	var facing := 3
	var walking := false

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
		maxi(AttackFrameDecoder.SWORD_FRAME_OFFSET + AttackFrameDecoder.FRAME_BYTES,
			AttackFrameDecoder.ITEM_ANIMATIONS_OFFSET + AttackFrameDecoder.PUBLIC_ITEM_OR_SPELL_COUNT))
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
	var moogle_animation := PlayerDecoder.animation_index(3, false, true)
	for walking in [false, true]:
		for direction in PlayerDecoder.DIRECTION_COUNT:
			var animation := PlayerDecoder.animation_index(direction, walking, true)
			var tile_order := PlayerDecoder.TILE_ORDER_TABLE_OFFSET + \
				((animation & 3) << 8) + (animation & 0xFC)
			for destination in 4:
				bytes[tile_order + destination] = PlayerDecoder.MOOGLE_TILE_FIRST + destination

	var pose_set := PlayerDecoder.decode_pose_set(bytes)
	_check(pose_set.ok and pose_set.poses.size() == PlayerDecoder.POSE_COUNT,
		"decoder emits every normal and Moogle direction/step pose")
	var billboard := PlayerBillboard.new()
	var billboard_error: Error = billboard.load_from_pose_set(pose_set)
	_check(billboard_error == OK, "player billboard consumes the complete decoded pose set")
	_check(billboard.texture != null, "player billboard creates a nearest-filtered texture")
	var normal_texture: Texture2D = billboard.texture
	var player := TestPlayer.new()
	billboard.present(Vector3.ZERO, player, PlayerStatus.DARK)
	var dark_image: Image = billboard.texture.get_image()
	var dark_index_three := dark_image.get_pixel(0, 0)
	var dark_index_two := dark_image.get_pixel(1, 0)
	var dark_index_one := dark_image.get_pixel(2, 0)
	var dark_index_zero := dark_image.get_pixel(3, 0)
	_check(billboard.current_dark and billboard.texture != normal_texture and
			dark_index_one == dark_index_two and
			dark_index_three.get_luminance() > dark_index_two.get_luminance() and
			is_zero_approx(dark_index_zero.a),
		"player billboard applies Dark's source OBP1 remap to all visible colour indices")
	billboard.present(Vector3.ZERO, player, 0)
	_check(not billboard.current_dark and billboard.texture == normal_texture,
		"clearing Dark restores the cached normal player texture")
	billboard.present(Vector3.ZERO, player, PlayerStatus.MOOGLE)
	_check(billboard.texture != normal_texture and billboard.current_animation == moogle_animation,
		"player billboard selects Moogle's exact standing-south animation")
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
	bytes[AttackFrameDecoder.ITEM_ANIMATIONS_OFFSET] = 0x08
	var animation_pointer := AttackFrameDecoder.ATTACK_FRAME_TABLE_OFFSET + 0x08 * 2
	bytes[animation_pointer] = AttackFrameDecoder.SWORD_FRAME_OFFSET & 0xFF
	bytes[animation_pointer + 1] = AttackFrameDecoder.SWORD_FRAME_OFFSET >> 8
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
		var program := AttackFrameDecoder.decode_program(bytes, stream_offset)
		_check(program.ok, "synthetic sword directional attack program is accepted")
		if program.ok:
			_check(program.records.size() == 2 and program.records[0].control == 0x91 and
				program.records[0].sprite_selector == 0x11 and program.records[0].source_y_offset == 3 and
				program.records[0].source_x_offset == 16 and program.records[1].source_y_offset == -10 and
				program.terminator_offset == stream_offset + 8 and program.terminator_control == 0x90,
				"attack program preserves source records and its zero-sprite terminator")
	var item_animations := AttackFrameDecoder.decode_item_animation_set(bytes)
	_check(item_animations.ok and item_animations.animation_types[1] == 0x08 and
		item_animations.frames.has(0x08),
		"item/spell animation table keeps public IDs while resolving their source frame pointers")
	for pattern_index in AttackFrameDecoder.FIRE_HOMING_PATTERN_COUNT:
		var pattern_offset := 0x6800 + pattern_index * 6
		var pattern_pointer := AttackFrameDecoder.FIRE_HOMING_PATTERN_TABLE_OFFSET + pattern_index * 2
		bytes[pattern_pointer] = pattern_offset & 0xff
		bytes[pattern_pointer + 1] = pattern_offset >> 8
		bytes[pattern_offset] = 6
		bytes[pattern_offset + 1] = pattern_index
		bytes[pattern_offset + 2] = 0
		bytes[pattern_offset + 3] = 0
	var fire_patterns := AttackFrameDecoder.decode_fire_homing_patterns(bytes)
	_check(fire_patterns.ok and fire_patterns.patterns.size() == 16 and
		fire_patterns.patterns[5].steps == [Vector2i(6, 5)] and
		AttackFrameDecoder.validate_fire_homing_patterns(fire_patterns).is_empty(),
		"Fire state-6 decoder retains all source E/D patterns and their $0000 terminators")
	bytes[stream_offset - 1] = 0x98
	var child_frame_offset := 0x6200
	var child_stream_offset := 0x6300
	for stream_index in AttackFrameDecoder.DIRECTIONAL_STREAM_COUNT:
		var child_pointer := child_frame_offset + AttackFrameDecoder.FRAME_FIXED_BYTES + stream_index * 2
		bytes[child_pointer] = child_stream_offset & 0xFF
		bytes[child_pointer + 1] = child_stream_offset >> 8
	bytes[child_frame_offset] = 4
	bytes[child_frame_offset + 1] = 0x48
	bytes[child_frame_offset + 3] = 5
	bytes[child_stream_offset - 1] = 0x90
	bytes[child_stream_offset] = 0x11
	bytes[child_stream_offset + 1] = 0
	bytes[child_stream_offset + 2] = 0
	bytes[child_stream_offset + 3] = 0x50
	bytes[child_stream_offset + 4] = 0
	var follow_up_pointer := AttackFrameDecoder.ATTACK_FRAME_TABLE_OFFSET + 0x18 * 2
	bytes[follow_up_pointer] = child_frame_offset & 0xFF
	bytes[follow_up_pointer + 1] = child_frame_offset >> 8
	var follow_up_animations := AttackFrameDecoder.decode_item_animation_set(bytes)
	_check(follow_up_animations.ok and follow_up_animations.frames.has(0x08) and
		follow_up_animations.frames.has(0x18),
		"a source control-bit follow-up frame is retained beside its selected parent")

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
	var south_program := AttackFrameDecoder.decode_program(loaded.bytes, frame.stream_offsets[7])
	_check(south_program.ok and south_program.records.size() > 0,
		"supplied real ROM contains the normal-standing-south sword attack program")
	if south_program.ok and south_program.records.size() > 0:
		_check(south_program.records[0].source_y_offset == -9 and
			south_program.records[0].source_x_offset == -14 and south_program.terminator_offset > 0,
			"supplied sword program preserves its first source-space offset and terminator")
	var item_animations := AttackFrameDecoder.decode_item_animation_set(loaded.bytes)
	_check(item_animations.ok and item_animations.animation_types[1] == 0x08 and
		item_animations.animation_types[5] == 0x0c and item_animations.animation_types[0x15] == 0x0f and
		item_animations.animation_types[0x17] == 0x0c and
		item_animations.frames.has(0x08) and item_animations.frames.has(0x0f),
		"supplied item/spell selections preserve Cure, Fire, and spell-book attack frame families")
	var poses := PlayerDecoder.decode_pose_set(loaded.bytes)
	var moogle_tiles_in_range: bool = bool(poses.ok)
	if poses.ok:
		for pose in poses.poses:
			if not bool(pose.moogle):
				continue
			for source_tile in pose.source_tiles:
				moogle_tiles_in_range = moogle_tiles_in_range and \
					int(source_tile) >= 0x9C and int(source_tile) <= 0xB3
	_check(poses.ok and poses.poses.size() == PlayerDecoder.POSE_COUNT and moogle_tiles_in_range,
		"supplied ROM exposes all eight Moogle poses inside gfxMoogle's 24-tile range")

func _check(condition: bool, description: String) -> void:
	if not condition:
		_failures.append(description)

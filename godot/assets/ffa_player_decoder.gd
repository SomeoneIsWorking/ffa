class_name FfaPlayerDecoder
extends RefCounted

## Production decoder for FFA's player presentation data.
##
## The constants and table walk mirror the existing native player presentation seam:
## bank 08:$5a40 (file offset $21a40) stores 16-byte Game Boy 2bpp tiles, while bank 01:$4752
## and bank 01:$475e select the metasprite and tile order. The caller is expected to pass bytes
## accepted by FfaRomSource.validate_base_rom; this class still bounds-checks every read.

const TILE_BYTES := 16
const TILE_WIDTH := 8
const TILE_HEIGHT := 8
const PLAYER_GRAPHICS_OFFSET := 0x21A40
const PLAYER_TILE_COUNT := 0xCC
const METASPRITE_TABLE_OFFSET := 0x4752
const TILE_ORDER_TABLE_OFFSET := 0x475E
const DIRECTION_COUNT := 4
const WALK_PHASE_COUNT := 2
const FORM_COUNT := 2
const POSE_COUNT := DIRECTION_COUNT * WALK_PHASE_COUNT * FORM_COUNT
const WALKING_ANIMATION_OFFSET := 0x10
const MOOGLE_ANIMATION_OFFSET := 0xC0
const MOOGLE_TILE_FIRST := 0x9C
const MOOGLE_TILE_LAST := 0xB3

static func decode_tile(rom: PackedByteArray, source_tile: int) -> Dictionary:
	if source_tile < 0 or source_tile >= PLAYER_TILE_COUNT:
		return _failure("player tile $%02x is outside $00..$%02x" % [source_tile, PLAYER_TILE_COUNT - 1])
	var source := PLAYER_GRAPHICS_OFFSET + source_tile * TILE_BYTES
	if source + TILE_BYTES > rom.size():
		return _failure("ROM has %d bytes; player tile $%02x needs bytes $%x..$%x" %
			[rom.size(), source_tile, source, source + TILE_BYTES - 1])

	var pixels := PackedByteArray()
	pixels.resize(TILE_WIDTH * TILE_HEIGHT)
	for row in TILE_HEIGHT:
		var low := rom[source + row * 2]
		var high := rom[source + row * 2 + 1]
		for column in TILE_WIDTH:
			var bit := 7 - column
			pixels[row * TILE_WIDTH + column] = ((high >> bit) & 1) * 2 + ((low >> bit) & 1)
	return {"ok": true, "pixels": pixels, "source_tile": source_tile, "rom_offset": source}

static func animation_index(direction: int, walking: bool, moogle: bool = false) -> int:
	if direction < 0 or direction >= DIRECTION_COUNT:
		return -1
	return direction * 4 + (WALKING_ANIMATION_OFFSET if walking else 0) + \
		(MOOGLE_ANIMATION_OFFSET if moogle else 0)

static func decode_pose(rom: PackedByteArray, direction: int, walking: bool,
		moogle: bool = false) -> Dictionary:
	var animation := animation_index(direction, walking, moogle)
	if animation < 0:
		return _failure("player direction %d is outside 0..3" % direction)
	var order := TILE_ORDER_TABLE_OFFSET + ((animation & 3) << 8) + (animation & 0xFC)
	if order + 4 > rom.size():
		return _failure("ROM has %d bytes; player tile-order entry needs bytes $%x..$%x" %
			[rom.size(), order, order + 3])

	var source_tiles: Array[int] = []
	var tiles: Array[PackedByteArray] = []
	for destination in 4:
		var source_tile: int = rom[order + destination]
		if source_tile == 0xFF:
			return _failure("player pose $%02x suppresses tile %d" % [animation, destination])
		var decoded := decode_tile(rom, source_tile)
		if not decoded.ok:
			return decoded
		source_tiles.append(source_tile)
		tiles.append(decoded.pixels)

	var metasprite := METASPRITE_TABLE_OFFSET + direction * 3
	if metasprite + 3 > rom.size():
		return _failure("ROM has %d bytes; player metasprite entry needs bytes $%x..$%x" %
			[rom.size(), metasprite, metasprite + 2])
	return {
		"ok": true,
		"direction": direction,
		"walking": walking,
		"moogle": moogle,
		"animation": animation,
		"tile_order_offset": order,
		"source_tiles": source_tiles,
		"tiles": tiles,
		"metasprite": {
			"rom_offset": metasprite,
			"attr_left": rom[metasprite],
			"attr_right": rom[metasprite],
			"tile_left": rom[metasprite + 1],
			"tile_right": rom[metasprite + 2],
		},
	}

static func decode_pose_set(rom: PackedByteArray) -> Dictionary:
	var poses: Array[Dictionary] = []
	for moogle in [false, true]:
		for walking in [false, true]:
			for direction in DIRECTION_COUNT:
				var pose := decode_pose(rom, direction, walking, moogle)
				if not pose.ok:
					return pose
				poses.append(pose)
	var pose_set := {"ok": true, "poses": poses}
	var validation_error := validate_pose_set(pose_set)
	return pose_set if validation_error.is_empty() else _failure(validation_error)

static func validate_pose_set(pose_set: Dictionary) -> String:
	var poses: Variant = pose_set.get("poses", [])
	if not pose_set.get("ok", false) or not poses is Array or poses.size() != POSE_COUNT:
		return "player pose set does not contain all %d poses" % POSE_COUNT
	var animations: Dictionary = {}
	for pose_value in poses:
		if not pose_value is Dictionary:
			return "player pose set contains a non-dictionary entry"
		var pose: Dictionary = pose_value
		var walking_value: Variant = pose.get("walking")
		var moogle_value: Variant = pose.get("moogle")
		if typeof(pose.get("direction")) != TYPE_INT or typeof(walking_value) != TYPE_BOOL or \
				typeof(moogle_value) != TYPE_BOOL:
			return "player pose identity is malformed"
		var direction := int(pose.direction)
		var expected_animation := animation_index(direction, walking_value, moogle_value)
		if expected_animation < 0 or typeof(pose.get("animation")) != TYPE_INT or \
				int(pose.animation) != expected_animation:
			return "player pose identity does not match its animation"
		if animations.has(expected_animation):
			return "player pose animation $%02x is duplicated" % expected_animation
		animations[expected_animation] = true
		var source_tiles: Variant = pose.get("source_tiles", [])
		var tiles: Variant = pose.get("tiles", [])
		if not source_tiles is Array or source_tiles.size() != 4 or \
				not tiles is Array or tiles.size() != 4:
			return "player pose $%02x does not contain four source and decoded tiles" % expected_animation
		for tile_index in 4:
			if typeof(source_tiles[tile_index]) != TYPE_INT:
				return "player pose $%02x source tile %d is malformed" % [expected_animation, tile_index]
			var source_tile := int(source_tiles[tile_index])
			if source_tile < 0 or source_tile >= PLAYER_TILE_COUNT:
				return "player pose $%02x source tile $%02x is outside the player graphics" % \
					[expected_animation, source_tile]
			if moogle_value and (source_tile < MOOGLE_TILE_FIRST or source_tile > MOOGLE_TILE_LAST):
				return "Moogle pose $%02x source tile $%02x is outside $%02x..$%02x" % \
					[expected_animation, source_tile, MOOGLE_TILE_FIRST, MOOGLE_TILE_LAST]
			if not tiles[tile_index] is PackedByteArray or tiles[tile_index].size() != 64:
				return "player pose $%02x decoded tile %d is malformed" % [expected_animation, tile_index]
			for color_index in tiles[tile_index]:
				if color_index > 3:
					return "player pose $%02x decoded tile %d has an invalid color" % \
						[expected_animation, tile_index]
	for moogle in [false, true]:
		for walking in [false, true]:
			for direction in DIRECTION_COUNT:
				var animation := animation_index(direction, walking, moogle)
				if not animations.has(animation):
					return "player pose animation $%02x is missing" % animation
	return ""

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}

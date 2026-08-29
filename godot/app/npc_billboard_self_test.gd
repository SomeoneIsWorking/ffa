extends SceneTree

const NpcBillboard = preload("res://godot/app/npc_billboard.gd")
const NpcDecoder = preload("res://godot/assets/ffa_npc_decoder.gd")

var _checks := 0
var _failures := 0

func _init() -> void:
	_test_oam_x_flip()
	print("NPC billboard self-test: %d check(s) run, %d failed" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)

func _test_oam_x_flip() -> void:
	var definition := NpcDecoder.decode_rabite_definition(_asymmetric_actor_rom())
	_check(definition.ok, "asymmetric NPC definition decodes through the production asset boundary")
	if not definition.ok:
		return
	var billboard := NpcBillboard.new()
	var error := billboard.load_from_definition(definition, 0)
	_check(error == OK and billboard.texture != null,
		"billboard renders the decoded X-flipped metasprite")
	if error != OK or billboard.texture == null:
		billboard.free()
		return
	var image: Image = billboard.texture.get_image()
	_check(_is_opaque(image, 7, 0) and _is_opaque(image, 14, 0),
		"OAM attr $20 mirrors each asymmetric 8x8 tile in table order")
	_check(not _is_opaque(image, 0, 0) and not _is_opaque(image, 9, 0),
		"X-flipped rendering does not leave the unflipped pixels behind")
	_check(not _is_opaque(image, 6, 0) and not _is_opaque(image, 15, 0),
		"X-flipped rendering does not flip the composed 16-pixel image")
	billboard.free()

func _asymmetric_actor_rom() -> PackedByteArray:
	var graphics_address := 0x4000
	var packed_graphics_pointer := 0x0000
	var graphics_offset := 0x08 * 0x4000 + (graphics_address - 0x4000)
	var graphics_bytes := 4 * NpcDecoder.GRAPHICS_TILE_BYTES
	var tile_order_offset := NpcDecoder.TILE_ORDER_BANK * 0x4000 + \
		(NpcDecoder.TILE_ORDER_CPU_ADDRESS - 0x4000)
	var metasprite_offset := NpcDecoder.METASPRITE_BANK * 0x4000 + \
		(NpcDecoder.METASPRITE_CPU_ADDRESS - 0x4000)
	var required_size := maxi(graphics_offset + graphics_bytes,
		NpcDecoder.NPC_TABLE_FILE_OFFSET + NpcDecoder.NPC_DATA_RECORD_COUNT * \
		NpcDecoder.NPC_DATA_RECORD_BYTES)
	required_size = maxi(required_size, metasprite_offset +
		NpcDecoder.METASPRITE_ENTRY_BYTES * NpcDecoder.METASPRITE_ENTRY_COUNT)
	required_size = maxi(required_size, tile_order_offset + 4)
	var bytes := PackedByteArray()
	bytes.resize(required_size)

	var record := NpcDecoder.TARGET_RECORD_FILE_OFFSET
	bytes[record + 0x02] = 0x40
	bytes[record + 0x03] = 0x02
	bytes[record + 0x04] = packed_graphics_pointer & 0xFF
	bytes[record + 0x05] = packed_graphics_pointer >> 8
	bytes[record + 0x06] = NpcDecoder.TILE_ORDER_CPU_ADDRESS & 0xFF
	bytes[record + 0x07] = NpcDecoder.TILE_ORDER_CPU_ADDRESS >> 8
	bytes[record + 0x08] = NpcDecoder.METASPRITE_CPU_ADDRESS & 0xFF
	bytes[record + 0x09] = NpcDecoder.METASPRITE_CPU_ADDRESS >> 8

	# Tile 0 has colour 1 only at its left edge; tile 1 has colour 2 at column 1.
	# The production 2bpp decoder must expose them at columns 7 and 6 after X-flip.
	bytes[graphics_offset] = 0x80
	bytes[graphics_offset + NpcDecoder.GRAPHICS_TILE_BYTES + 1] = 0x40
	bytes[tile_order_offset] = 0
	bytes[tile_order_offset + 2] = 1
	bytes[metasprite_offset] = NpcBillboard.OAM_X_FLIP
	bytes[metasprite_offset + 1] = 0x40
	bytes[metasprite_offset + 2] = 0x42
	return bytes

func _is_opaque(image: Image, x: int, y: int) -> bool:
	return image.get_pixel(x, y).a > 0.5

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL  " + description)

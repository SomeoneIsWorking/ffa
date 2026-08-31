class_name FfaFontDecoder
extends RefCounted

## Decoder for FFA's bank-$08 HUD assets. drawText stores each character as the source
## character code XOR $80, so the private bundle keeps the 96 eight-by-eight glyphs
## and the source status-bar tile block rather than host-authored substitutes.

const TILE_BYTES := 16
const TILE_WIDTH := 8
const TILE_HEIGHT := 8
const FONT_OFFSET := 0x22A00
const GLYPH_COUNT := 96
const FONT_BYTES := GLYPH_COUNT * TILE_BYTES
# InitPreIntEnable copies statusbar.bin followed by font.bin to VRAM `$8f00..$97ff`.
# The 96 font.bin tiles therefore occupy source tile IDs `$20..$7f`; `$30` is the
# first digit only because the first 16 tiles are item/equipment icons.
const FONT_TILE_BASE := 0x20
const STATUS_BAR_OFFSET := 0x22700
const STATUS_BAR_TILE_COUNT := 48
const STATUS_BAR_BYTES := STATUS_BAR_TILE_COUNT * TILE_BYTES

static func decode(rom: PackedByteArray) -> Dictionary:
	var required_end := maxi(FONT_OFFSET + FONT_BYTES, STATUS_BAR_OFFSET + STATUS_BAR_BYTES)
	if required_end > rom.size():
		return _failure("ROM has %d bytes; HUD assets need bytes $%x..$%x" %
			[rom.size(), mini(FONT_OFFSET, STATUS_BAR_OFFSET), required_end - 1])
	var glyphs := _decode_tiles(rom, FONT_OFFSET, GLYPH_COUNT)
	var status_bar_tiles := _decode_tiles(rom, STATUS_BAR_OFFSET, STATUS_BAR_TILE_COUNT)
	var result := {"ok": true, "source": {"bank": 0x08, "cpu_address": 0x6A00,
		"rom_offset": FONT_OFFSET}, "glyphs": glyphs,
		"status_bar": {"ok": true, "source": {"bank": 0x08, "cpu_address": 0x6700,
			"rom_offset": STATUS_BAR_OFFSET}, "tile_count": STATUS_BAR_TILE_COUNT,
		"tiles": status_bar_tiles}}
	var validation_error := validate(result)
	return result if validation_error.is_empty() else _failure(validation_error)

static func validate(font: Variant) -> String:
	if not font is Dictionary or not font.get("ok", false):
		return "font is missing"
	var glyphs: Variant = font.get("glyphs", [])
	if not glyphs is Array or glyphs.size() != GLYPH_COUNT:
		return "font does not contain %d glyphs" % GLYPH_COUNT
	for glyph_index in GLYPH_COUNT:
		if not glyphs[glyph_index] is PackedByteArray or glyphs[glyph_index].size() != 64:
			return "font glyph %d is not 64 pixels" % glyph_index
		for pixel in glyphs[glyph_index]:
			if pixel > 3:
				return "font glyph %d contains an invalid colour index" % glyph_index
	return validate_status_bar(font.get("status_bar", {}))

static func validate_status_bar(status_bar: Variant) -> String:
	if not status_bar is Dictionary or not status_bar.get("ok", false):
		return "font status-bar tile block is missing"
	var tiles: Variant = status_bar.get("tiles", [])
	if int(status_bar.get("tile_count", -1)) != STATUS_BAR_TILE_COUNT or \
			not tiles is Array or tiles.size() != STATUS_BAR_TILE_COUNT:
		return "font status-bar tile count is not %d" % STATUS_BAR_TILE_COUNT
	for tile_index in STATUS_BAR_TILE_COUNT:
		if not tiles[tile_index] is PackedByteArray or tiles[tile_index].size() != 64:
			return "font status-bar tile %d is not 64 pixels" % tile_index
		for pixel in tiles[tile_index]:
			if pixel > 3:
				return "font status-bar tile %d contains an invalid colour index" % tile_index
	return ""

static func _decode_tiles(rom: PackedByteArray, offset: int, tile_count: int) -> Array[PackedByteArray]:
	var tiles: Array[PackedByteArray] = []
	for tile_index in tile_count:
		var pixels := PackedByteArray()
		pixels.resize(TILE_WIDTH * TILE_HEIGHT)
		var source := offset + tile_index * TILE_BYTES
		for row in TILE_HEIGHT:
			var low := rom[source + row * 2]
			var high := rom[source + row * 2 + 1]
			for column in TILE_WIDTH:
				var bit := 7 - column
				pixels[row * TILE_WIDTH + column] = ((high >> bit) & 1) * 2 + ((low >> bit) & 1)
		tiles.append(pixels)
	return tiles

static func source_code(character: String) -> int:
	if character.is_empty():
		return -1
	var code := character.unicode_at(0)
	if code >= 48 and code <= 57:
		return 0xB0 + code - 48
	if code >= 65 and code <= 90:
		return 0xBA + code - 65
	if code >= 97 and code <= 122:
		return 0xD4 + code - 97
	var punctuation := {"'": 0xEE, ",": 0xEF, ".": 0xF0, "_": 0xF1, "-": 0xF2,
		"!": 0xF3, "?": 0xF4, ":": 0xF5, "/": 0xF6, " ": 0xFF}
	return int(punctuation.get(character, 0xF4))

static func glyph_index(character: String) -> int:
	var code := source_code(character)
	if code < 0 or code == 0xFF:
		return -1
	return font_tile_index(code ^ 0x80)

static func font_tile_index(tile_id: int) -> int:
	var index := tile_id - FONT_TILE_BASE
	return index if index >= 0 and index < GLYPH_COUNT else -1

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}

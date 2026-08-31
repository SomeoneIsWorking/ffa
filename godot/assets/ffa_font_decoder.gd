class_name FfaFontDecoder
extends RefCounted

## Decoder for FFA's bank-$08 HUD font. drawText stores each character as the source
## character code XOR $80, so the private bundle keeps the 96 eight-by-eight glyphs
## rather than a host-font substitute.

const TILE_BYTES := 16
const TILE_WIDTH := 8
const TILE_HEIGHT := 8
const FONT_OFFSET := 0x22A00
const GLYPH_COUNT := 96
const FONT_BYTES := GLYPH_COUNT * TILE_BYTES
const FONT_TILE_BASE := 0x30

static func decode(rom: PackedByteArray) -> Dictionary:
	if FONT_OFFSET + FONT_BYTES > rom.size():
		return _failure("ROM has %d bytes; font needs bytes $%x..$%x" %
			[rom.size(), FONT_OFFSET, FONT_OFFSET + FONT_BYTES - 1])
	var glyphs: Array[PackedByteArray] = []
	for glyph_index in GLYPH_COUNT:
		var pixels := PackedByteArray()
		pixels.resize(TILE_WIDTH * TILE_HEIGHT)
		var source := FONT_OFFSET + glyph_index * TILE_BYTES
		for row in TILE_HEIGHT:
			var low := rom[source + row * 2]
			var high := rom[source + row * 2 + 1]
			for column in TILE_WIDTH:
				var bit := 7 - column
				pixels[row * TILE_WIDTH + column] = ((high >> bit) & 1) * 2 + ((low >> bit) & 1)
		glyphs.append(pixels)
	var result := {"ok": true, "source": {"bank": 0x08, "cpu_address": 0x6A00,
		"rom_offset": FONT_OFFSET}, "glyphs": glyphs}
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
	return ""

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
	var tile := (code ^ 0x80) - FONT_TILE_BASE
	if tile < 0 or tile >= GLYPH_COUNT:
		return -1
	return tile

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}

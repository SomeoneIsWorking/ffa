extends SceneTree

const Decoder = preload("res://godot/assets/ffa_font_decoder.gd")
const NativeFont = preload("res://godot/app/native_ffa_font.gd")
const RomSource = preload("res://godot/assets/ffa_rom_source.gd")

var _checks := 0
var _failures: Array[String] = []

func _init() -> void:
	var synthetic := PackedByteArray()
	synthetic.resize(Decoder.FONT_OFFSET + Decoder.FONT_BYTES)
	# First glyph's first row is colour 3, then colour 2, then colour 1.
	synthetic[Decoder.FONT_OFFSET] = 0x81
	synthetic[Decoder.FONT_OFFSET + 1] = 0xC0
	var decoded := Decoder.decode(synthetic)
	_check(decoded.ok and decoded.glyphs.size() == Decoder.GLYPH_COUNT and
			decoded.glyphs[0][0] == 3 and decoded.glyphs[0][1] == 2 and
			decoded.glyphs[0][2] == 0 and decoded.glyphs[0][7] == 1,
		"font decoder expands Game Boy 2bpp rows into bounded palette indices")
	_check(Decoder.glyph_index("A") == ((0xBA ^ 0x80) - Decoder.FONT_TILE_BASE) and
			Decoder.glyph_index("0") == 16 and
			Decoder.glyph_index(" ") == -1,
		"font mapping preserves the source character-code XOR-$80 contract after 16 icon tiles")
	_check(Decoder.font_tile_index(0x20) == 0 and Decoder.font_tile_index(0x77) == 87 and
			Decoder.font_tile_index(0x7F) == 95 and Decoder.font_tile_index(0x1F) == -1,
		"font tile mapping retains source icons and the complete $77-$7f window frame")
	var status_bar_synthetic := PackedByteArray()
	status_bar_synthetic.resize(maxi(Decoder.FONT_OFFSET + Decoder.FONT_BYTES,
		Decoder.STATUS_BAR_OFFSET + Decoder.STATUS_BAR_BYTES))
	status_bar_synthetic[Decoder.STATUS_BAR_OFFSET] = 0x81
	status_bar_synthetic[Decoder.STATUS_BAR_OFFSET + 1] = 0xC0
	var decoded_status_bar := Decoder.decode(status_bar_synthetic)
	_check(decoded_status_bar.ok and decoded_status_bar.status_bar.tiles.size() == Decoder.STATUS_BAR_TILE_COUNT and
			decoded_status_bar.status_bar.tiles[0][0] == 3,
		"font decoder retains the 16x3 source status-bar tile block")
	var font := NativeFont.new()
	_check(font.configure(decoded) == "" and font.is_ready(),
		"native font accepts only a complete decoded glyph set")
	var source := RomSource.load_base_rom()
	if source.ok:
		var real := Decoder.decode(source.bytes)
		_check(real.ok and real.glyphs.size() == 96 and
			real.status_bar.tiles.size() == Decoder.STATUS_BAR_TILE_COUNT,
			"the supplied FFA ROM decodes all bank-$08 HUD glyphs and status-bar tiles")
	else:
		print("native font self-test: real ROM not configured; synthetic contract only")
	_finish()

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(description)

func _finish() -> void:
	for failure in _failures:
		push_error("FFA font self-test: " + failure)
	print("FFA font self-test: %d checks, %d failures" % [_checks, _failures.size()])
	quit(1 if not _failures.is_empty() else 0)

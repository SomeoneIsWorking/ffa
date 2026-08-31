class_name FfaMessageDecoder
extends RefCounted

## Decodes the FFA sMSG byte stream used by the native chest-script runner.  The table and control
## flow are sourced from bank00:$333d-$35e7 and bank00:$3f1d.  Presentation chooses how an icon
## token looks; this owner preserves the source-visible text and dialog controls without guessing
## at unrecognised bytes.

const DUAL_CHARACTER_PAIRS := [
	"e ", "ou", " t", "th", "yo", "d ", "s ", "er", "t ", "an", "he", "nd", "u.", " a", "ar", "in",
	"at", "is", "ea", "to", ". ", "__", "o ", " i", "re", "ed", "ll", "ha", "or", " s", " o", "te",
	" h", "us", " m", " w", "un", "st", "ow", "on", "it", " I", "n ", "as", "r ", "ve", "en", "ng",
	"of", " M", " f", "f ", "es", "Fo", "al", "y ", "a ", " y", "av", "I ", "hi", "le", "oo",
	"ro", " g", "e.", "Ma", "ma", "om", "l ", "el", "ur", " T", "  ", " W", "se", "'s", "E ",
	"li", " b", ", ", "u ", "wa", "il", "ut", "Th", "da", " c", "gh", "ca", "ai", "ir", "m ", "Le",
	"rd", "ig", "ul", "ht", "ba", " l", " G", "no", "ta", " H", "et", "we", " S", "e!", "wi", "HE",
	"ck", "nt",
]

const ICON_NAMES := [
	"SHIELD", "HELM", "ARMOR", "SPEAR", "SWORD", "AXE", "SICKLE", "MSTAR",
	"WHIP", "POT", "KEY", "CANDY", "MATT", "BAG", "GEM", "SPEL",
]

const CONTROL_OPEN_DIALOG := 0x10
const CONTROL_CLOSE_DIALOG := 0x11
const CONTROL_WAIT_INPUT := 0x12
const CONTROL_PRINT_HERO := 0x14
const CONTROL_PRINT_HEROINE := 0x15
const CONTROL_NEWLINE := 0x1A
const CONTROL_CLEAR := 0x1B

static func decode(bytes: Variant, hero_name: String = "BOY", heroine_name: String = "GIRL") -> Dictionary:
	if not bytes is PackedByteArray:
		return _failure("FFA message bytes are missing")
	if hero_name.is_empty() or heroine_name.is_empty():
		return _failure("FFA message decoder requires non-empty hero and heroine names")
	var text := ""
	var tokens: Array[Dictionary] = []
	var controls: Array[String] = []
	var page_texts: Array[String] = [""]
	var page_wait_counts: Array[int] = [0]
	for index in bytes.size():
		var value := int(bytes[index])
		var control := _decode_control(value, hero_name, heroine_name)
		if not control.is_empty():
			controls.append(String(control.op))
			if control.op == "clear_dialog":
				page_texts.append("")
				page_wait_counts.append(0)
				continue
			if control.op == "wait_input":
				page_wait_counts[page_wait_counts.size() - 1] += 1
			if control.has("text"):
				var control_text := String(control.text)
				text += control_text
				page_texts[page_texts.size() - 1] += control_text
				tokens.append({"kind": "text", "text": control_text, "source_byte": value})
			continue
		var glyph := _decode_glyph(value)
		if not glyph.ok:
			return _failure("FFA message byte $%02x at offset %d: %s" % [value, index, glyph.error])
		var glyph_text := String(glyph.text)
		text += glyph_text
		page_texts[page_texts.size() - 1] += glyph_text
		tokens.append(glyph.token)
	return {"ok": true, "text": text, "tokens": tokens, "controls": controls,
		"wait_count": controls.count("wait_input"), "opens_dialog": controls.has("open_dialog"),
		"closes_dialog": controls.has("close_dialog"), "page_texts": page_texts,
		"page_wait_counts": page_wait_counts}

static func _decode_control(value: int, hero_name: String, heroine_name: String) -> Dictionary:
	match value:
		CONTROL_OPEN_DIALOG:
			return {"op": "open_dialog"}
		CONTROL_CLOSE_DIALOG:
			return {"op": "close_dialog"}
		CONTROL_WAIT_INPUT:
			return {"op": "wait_input"}
		CONTROL_PRINT_HERO:
			return {"op": "print_hero", "text": hero_name}
		CONTROL_PRINT_HEROINE:
			return {"op": "print_heroine", "text": heroine_name}
		CONTROL_NEWLINE:
			return {"op": "newline", "text": "\n"}
		CONTROL_CLEAR:
			return {"op": "clear_dialog"}
		_:
			return {}

static func _decode_glyph(value: int) -> Dictionary:
	if value >= 0x20 and value < 0x70:
		return _text_token(DUAL_CHARACTER_PAIRS[value - 0x20], value)
	if value >= 0x80 and value < 0xA0:
		return _text_token(DUAL_CHARACTER_PAIRS[value - 0x10 - 0x20], value)
	if value >= 0xA0 and value < 0xB0:
		var icon_name: String = ICON_NAMES[value - 0xA0]
		return {"ok": true, "text": "[%s]" % icon_name,
			"token": {"kind": "icon", "name": icon_name, "source_byte": value}}
	if value >= 0xB0 and value <= 0xB9:
		return _text_token(char(48 + value - 0xB0), value)
	if value >= 0xBA and value <= 0xD3:
		return _text_token(char(65 + value - 0xBA), value)
	if value >= 0xD4 and value <= 0xED:
		return _text_token(char(97 + value - 0xD4), value)
	if value >= 0xEE and value <= 0xF6:
		return _text_token("',._-!?:/"[value - 0xEE], value)
	if value == 0xFF:
		return _text_token(" ", value)
	return _failure("unsupported control or glyph")

static func _text_token(text: String, source_byte: int) -> Dictionary:
	return {"ok": true, "text": text,
		"token": {"kind": "text", "text": text, "source_byte": source_byte}}

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}

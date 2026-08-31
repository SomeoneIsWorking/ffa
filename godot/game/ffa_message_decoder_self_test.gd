extends SceneTree

const Decoder = preload("res://godot/game/ffa_message_decoder.gd")

var _checks := 0
var _failures := 0

func _init() -> void:
	var chest_message := Decoder.decode(PackedByteArray([
		0x10, 0xBF, 0xE2, 0xE8, 0xE1, 0xD7, 0xFF, 0xA6, 0xCC, 0xDC, 0xD6, 0xDE, 0xDF, 0xD8,
		0xF3, 0x12, 0x11]))
	_check(chest_message.ok and chest_message.text == "Found [SICKLE]Sickle!" and
		chest_message.controls == ["open_dialog", "wait_input", "close_dialog"] and
		chest_message.wait_count == 1 and chest_message.tokens[6].kind == "icon" and
		chest_message.tokens[6].name == "SICKLE" and chest_message.page_texts == ["Found [SICKLE]Sickle!"] and
		chest_message.page_wait_counts == [1],
		"sMSG chest text preserves direct glyphs, icon tokens, and dialog controls")
	var cleared := Decoder.decode(PackedByteArray([
		0x10, 0xBF, 0xE2, 0xE8, 0xE1, 0xD7, 0x12, 0x1B, 0xBB, 0xC8, 0xD2, 0x12, 0x11]))
	_check(cleared.ok and cleared.text == "FoundBOY" and cleared.controls == [
		"open_dialog", "wait_input", "clear_dialog", "wait_input", "close_dialog"] and
		cleared.page_texts == ["Found", "BOY"] and cleared.page_wait_counts == [1, 1],
		"sMSG clear-dialog divides source text into separately acknowledged visible pages")
	var compressed := Decoder.decode(PackedByteArray([0x20, 0x80, 0x14, 0x1A, 0x15]), "Sora", "Fuji")
	_check(compressed.ok and compressed.text == "e , Sora\nFuji" and
		compressed.controls == ["print_hero", "newline", "print_heroine"],
		"sMSG resolves both source dual-character ranges and dynamic name controls")
	var unsupported := Decoder.decode(PackedByteArray([0x70]))
	_check(not unsupported.ok and "unsupported" in String(unsupported.error),
		"decoder refuses source bytes with no text-control implementation")
	print("FFA message decoder self-test: %d checks, %d failures" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL  " + description)

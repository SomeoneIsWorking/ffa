class_name FfaNativeMessageController
extends RefCounted

const MessageDecoder = preload("res://godot/game/ffa_message_decoder.gd")
const WindowTransition = preload("res://godot/game/ffa_window_transition.gd")
const TEXT_DELAY_TICKS := 5
const WINDOW_OUTER_ROWS := 8
const WINDOW_OPEN_TICKS := WINDOW_OUTER_ROWS + 1

## Owns the presentation boundary for a decoded sMSG. The chest-script runner advances only when
## this controller reports source-equivalent held-button acknowledgement at sWAIT_INPUT.

var validation_error := ""
var _overlay: Object
var _message: Dictionary = {}
var _page_texts: Array[String] = []
var _page_index := 0
var _revealed_character_count := 0
var _text_speed_timer := TEXT_DELAY_TICKS
var _active := false
var _closing := false
var _player_source_y := -1
var _window: RefCounted = WindowTransition.new(WINDOW_OUTER_ROWS)

func _init(overlay: Object) -> void:
	_overlay = overlay
	if _overlay == null or not _overlay.has_method("present"):
		validation_error = "native message controller requires a dialog overlay"

func begin(bytes: Variant, player_source_y: int) -> Dictionary:
	if not validation_error.is_empty():
		return _failure(validation_error)
	if _active:
		return _failure("native message controller already has an active dialog")
	if player_source_y < 0 or player_source_y > 0xFF:
		return _failure("native message player Y is outside the unsigned source-pixel range")
	var decoded := MessageDecoder.decode(bytes)
	if not decoded.ok:
		return decoded
	var pages := _validated_pages(decoded)
	if not pages.ok:
		return pages
	_message = decoded
	_page_texts.assign(pages.page_texts)
	_page_index = 0
	_revealed_character_count = 0
	_text_speed_timer = TEXT_DELAY_TICKS
	_player_source_y = player_source_y
	_active = true
	_closing = false
	_window.reset()
	var opened: Dictionary = _window.begin_open()
	if not opened.ok:
		reset()
		return opened
	_overlay.present(_visible_message(), true)
	return view()

## textCtrlCodeWaitInput reads the current held joypad byte, not only a newly-pressed bit.
func tick(held_buttons: int) -> Dictionary:
	if not _active:
		return view()
	if held_buttons < 0:
		return _failure("native message held-button mask is invalid")
	if _window.is_opening():
		var opening_tick: Dictionary = _window.tick()
		if not opening_tick.ok:
			return opening_tick
		_overlay.present(_visible_message(), true)
		return view()
	if _closing:
		var closing_tick: Dictionary = _window.tick()
		if not closing_tick.ok:
			return closing_tick
		if bool(closing_tick.closed):
			reset()
			return {"ok": true, "acknowledged": true, "blocks_gameplay": false}
		_overlay.present(_visible_message(), true)
		return view()
	if _revealed_character_count < _page_texts[_page_index].length():
		_text_speed_timer -= 1
		if _text_speed_timer == 0:
			_revealed_character_count += 1
			_text_speed_timer = TEXT_DELAY_TICKS
			_overlay.present(_visible_message(), true)
		return view()
	if held_buttons == 0:
		return view()
	_page_index += 1
	if _page_index < _page_texts.size():
		_revealed_character_count = 0
		_overlay.present(_visible_message(), true)
		return view()
	_closing = true
	var begun: Dictionary = _window.begin_close()
	if not begun.ok:
		return begun
	var setup: Dictionary = _window.tick()
	if not setup.ok:
		return setup
	_overlay.present(_visible_message(), true)
	return view()

func reset() -> void:
	_active = false
	_closing = false
	_message = {}
	_page_texts.clear()
	_page_index = 0
	_revealed_character_count = 0
	_text_speed_timer = TEXT_DELAY_TICKS
	_player_source_y = -1
	_window.reset()
	if _overlay != null:
		_overlay.present({}, false)

func is_active() -> bool:
	return _active

func view() -> Dictionary:
	var window_view: Dictionary = _window.view()
	return {"ok": validation_error.is_empty(), "blocks_gameplay": _active,
		"waiting": _active, "opening": _window.is_opening(), "closing": _closing,
		"message": _visible_message(), "page_index": _page_index,
		"page_count": _page_texts.size(), "awaiting_input": _awaiting_input(),
		"first_visible_row": int(window_view.first_visible_row),
		"visible_rows": int(window_view.visible_row_count)}

func _visible_message() -> Dictionary:
	if _message.is_empty() or _page_index >= _page_texts.size():
		return {}
	var visible_message := _message.duplicate(true)
	visible_message.text = _page_texts[_page_index].substr(0, _revealed_character_count)
	visible_message.page_index = _page_index
	visible_message.page_count = _page_texts.size()
	visible_message.awaiting_input = _awaiting_input()
	visible_message.player_source_y = _player_source_y
	var window_view: Dictionary = _window.view()
	visible_message.first_visible_row = int(window_view.first_visible_row)
	visible_message.visible_rows = int(window_view.visible_row_count)
	return visible_message

func _awaiting_input() -> bool:
	return _window.is_open() and not _closing and _is_page_complete()

func _is_page_complete() -> bool:
	return not _page_texts.is_empty() and _page_index < _page_texts.size() and \
		_revealed_character_count >= _page_texts[_page_index].length()

static func _validated_pages(decoded: Dictionary) -> Dictionary:
	if not bool(decoded.opens_dialog) or not bool(decoded.closes_dialog):
		return _failure("native chest message requires source open and close controls")
	var page_texts: Array = decoded.get("page_texts", [])
	var page_wait_counts: Array = decoded.get("page_wait_counts", [])
	if not page_texts is Array or not page_wait_counts is Array or page_texts.is_empty() or \
		page_texts.size() != page_wait_counts.size():
		return _failure("native chest message has no valid source dialog page sequence")
	var validated_page_texts: Array[String] = []
	for page_index in page_texts.size():
		var page_text: Variant = page_texts[page_index]
		var page_wait_count: Variant = page_wait_counts[page_index]
		if not page_text is String or not page_wait_count is int or int(page_wait_count) != 1:
			return _failure("native chest message page %d requires exactly one source wait-input" % page_index)
		validated_page_texts.append(String(page_text))
	return {"ok": true, "page_texts": validated_page_texts}

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}

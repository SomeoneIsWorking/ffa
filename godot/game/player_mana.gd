class_name FfaPlayerMana
extends RefCounted

## Native owner for FFA's current/max mana fields.

var current_mana: int:
	get:
		return _current_mana

var max_mana: int:
	get:
		return _max_mana

var _current_mana: int = 0
var _max_mana: int = 0
var validation_error: String = ""

func _init(initial_current_mana: int = 0, initial_max_mana: int = 0) -> void:
	if not _is_u16(initial_current_mana) or not _is_u16(initial_max_mana) or \
		initial_current_mana > initial_max_mana:
		validation_error = "player mana values must be ordered unsigned 16-bit values"
		return
	_current_mana = initial_current_mana
	_max_mana = initial_max_mana

func restore(amount: int) -> Dictionary:
	if not _is_u16(amount):
		return _failure("mana restore amount must be an unsigned 16-bit value")
	var previous_mana := _current_mana
	_current_mana = mini(_current_mana + amount, _max_mana)
	return {"ok": true, "amount": amount, "restored": _current_mana - previous_mana,
		"remaining_mana": _current_mana}

func set_current_mana(value: int) -> bool:
	if not _is_u16(value) or value > _max_mana:
		validation_error = "current mana must be an unsigned value no greater than max mana"
		return false
	_current_mana = value
	return true

func set_max_mana(value: int) -> bool:
	if not _is_u16(value) or value < _current_mana:
		validation_error = "max mana must be an unsigned value no less than current mana"
		return false
	_max_mana = value
	return true

func fill_to_max(value: int) -> bool:
	if not _is_u16(value):
		validation_error = "full mana value must be an unsigned 16-bit value"
		return false
	_max_mana = value
	_current_mana = value
	return true

func can_spend(amount: int) -> bool:
	return _is_u16(amount) and amount <= _current_mana

func spend(amount: int) -> bool:
	if not can_spend(amount):
		return false
	_current_mana -= amount
	return true

func _failure(message: String) -> Dictionary:
	validation_error = message
	return {"ok": false, "error": message}

static func _is_u16(value: int) -> bool:
	return value >= 0 and value <= 0xFFFF

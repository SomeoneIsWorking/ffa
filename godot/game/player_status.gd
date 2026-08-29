class_name FfaPlayerStatus
extends RefCounted

## Native owner for FFA's five-bit player status field.
##
## This slice owns the persistent flags and the documented healing-item clear
## operation. Status timers, damage ticks, graphics, and music remain separate.

const POISON: int = 1 << 0
const DARK: int = 1 << 1
const STONE: int = 1 << 2
const MOOGLE: int = 1 << 3
const FUJI_ASK: int = 1 << 4
const CLEARABLE_MASK: int = POISON | DARK | STONE | MOOGLE

var flags: int = 0
var validation_error: String = ""

func _init(initial_flags: int = 0) -> void:
	if not _is_u8(initial_flags):
		validation_error = "player status flags must be an unsigned 8-bit value"
		return
	flags = initial_flags

func apply(mask: int) -> bool:
	if not _is_u8(mask):
		validation_error = "status mask must be an unsigned 8-bit value"
		return false
	flags = (flags | mask) & 0xFF
	return true

func clear(mask: int) -> Dictionary:
	if not _is_u8(mask):
		return _failure("status mask must be an unsigned 8-bit value")
	var removed := flags & mask
	flags &= (~mask) & 0xFF
	return {"ok": true, "mask": mask, "removed": removed, "flags": flags}

func has(mask: int) -> bool:
	return _is_u8(mask) and (flags & mask) == mask

func _failure(message: String) -> Dictionary:
	validation_error = message
	return {"ok": false, "error": message}

static func _is_u8(value: int) -> bool:
	return value >= 0 and value <= 0xFF

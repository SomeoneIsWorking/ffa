class_name FfaAttackObjectScreenBounds
extends RefCounted

## Exact screen-coordinate removal predicate used by bank01 attackObjectFunction02.
##
## Player attack objects retain 8-bit runtime X/Y independently of the authored-world position:
## an object can cross an authored room edge before the source removes it. `wVideoWY` is the
## hardware Window Y register, not camera scroll; in ordinary play the status window begins at $80.

const GAMEPLAY_WINDOW_Y := 0x80
const WINDOW_HUD_INSET := 8
const RIGHT_REMOVAL_X := 0xa1

static func evaluate(runtime_position: Variant, window_y: Variant = GAMEPLAY_WINDOW_Y) -> Dictionary:
	if not runtime_position is Vector2i or runtime_position.x < 0 or runtime_position.x > 0xff or \
			runtime_position.y < 0 or runtime_position.y > 0xff:
		return _failure("attack-object screen bounds require unsigned 8-bit runtime coordinates")
	if not window_y is int or window_y < 0 or window_y > 0xff:
		return _failure("attack-object screen bounds require an unsigned 8-bit Window Y")
	var hud_boundary: int = (window_y + WINDOW_HUD_INSET) & 0xff
	return {"ok": true, "remove": runtime_position.x >= RIGHT_REMOVAL_X or runtime_position.y > hud_boundary,
		"hud_boundary": hud_boundary}

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}

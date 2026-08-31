class_name FfaFireSpellDispatch
extends RefCounted

const PlayerEffects = preload("res://godot/game/native_player_effects.gd")

## Owns Fire's spell-input transaction: spend its decoded mana through the effects owner, then
## start the corresponding decoded attack frame. The session retains UI/error presentation only.
static func dispatch(effects: Variant, runtime: Variant, animation_types: Dictionary,
		attack_frames: Dictionary, player: Variant, stats: Dictionary, npc_targets: Array) -> Dictionary:
	if effects == null or not effects.has_method("cast_equipped_spell"):
		return _failure("Fire spell dispatch requires the player-effects owner")
	if runtime == null or not runtime.has_method("start_spell"):
		return _failure("Fire spell dispatch requires the player attack runtime")
	var prepared: Dictionary = effects.cast_equipped_spell(stats, npc_targets)
	if not prepared.ok:
		return prepared
	if not bool(prepared.get("attack_spell", false)):
		return prepared
	var frame_type := int(animation_types.get(PlayerEffects.FIRE_SPELL_ID, 0))
	var started: Dictionary = runtime.start_spell(PlayerEffects.FIRE_SPELL_ID, frame_type, attack_frames, player,
		prepared)
	if not started.ok:
		return started
	prepared["attack_started"] = true
	return prepared

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}

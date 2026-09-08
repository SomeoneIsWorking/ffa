class_name FfaSpellAttackDispatch
extends RefCounted

## Owns the equipped offensive spell/item transaction: apply the decoded resource spend through
## the effects owner, then start the matching decoded attack-frame family. Non-offensive effects
## return from the effects owner and never enter the attack runtime.
static func dispatch_spell(effects: Variant, runtime: Variant, animation_types: Dictionary,
		attack_frames: Dictionary, player: Variant, stats: Dictionary, npc_targets: Array,
		resolve_hit: Callable) -> Dictionary:
	if effects == null or not effects.has_method("cast_equipped_spell"):
		return _failure("spell dispatch requires the player-effects owner")
	var prepared: Dictionary = effects.cast_equipped_spell(stats, npc_targets)
	return _start_attack_if_requested(prepared, runtime, animation_types, attack_frames, player, resolve_hit)

static func dispatch_item(effects: Variant, runtime: Variant, animation_types: Dictionary,
		attack_frames: Dictionary, player: Variant, stats: Dictionary, npc_targets: Array,
		resolve_hit: Callable, refresh_totals: Callable = Callable()) -> Dictionary:
	if effects == null or not effects.has_method("use_equipped_item"):
		return _failure("item dispatch requires the player-effects owner")
	var prepared: Dictionary = effects.use_equipped_item(stats, refresh_totals, npc_targets)
	return _start_attack_if_requested(prepared, runtime, animation_types, attack_frames, player, resolve_hit)

static func _start_attack_if_requested(prepared: Dictionary, runtime: Variant,
		animation_types: Dictionary, attack_frames: Dictionary, player: Variant, resolve_hit: Callable) -> Dictionary:
	if not prepared.ok or not bool(prepared.get("attack_spell", false)):
		return prepared
	if runtime == null or not runtime.has_method("start_spell"):
		return _failure("spell dispatch requires the player attack runtime")
	var public_id := int(prepared.get("spell_id", prepared.get("item_id", 0)))
	var frame_type := int(animation_types.get(public_id, 0))
	var started: Dictionary = runtime.start_spell(public_id, frame_type, attack_frames, player, prepared)
	if not started.ok:
		return started
	for probe in started.collision_probes:
		resolve_hit.call(probe)
	prepared["attack_started"] = true
	return prepared

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}

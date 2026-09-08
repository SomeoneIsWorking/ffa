class_name FfaNativeAttackStep
extends RefCounted

## Publishes launch and continuing attack results. Launch frames do not advance the executor
## again: doing so would consume two source records in one frame.
static func needs_advance(runtime: RefCounted, player: RefCounted) -> bool:
	return runtime != null and (runtime.is_active() or player.attack.main_state == player.attack.State.ATTACK)

static func advance(runtime: RefCounted, frames: Dictionary, player: RefCounted,
		floor_query: Callable, audio: Node, resolve_hit: Callable) -> Dictionary:
	var result: Dictionary = runtime.tick(frames, player, floor_query)
	if not result.ok:
		return result
	if result.has("sfx_request"):
		var presented: Dictionary = audio.request_sfx(int(result.sfx_request))
		if not presented.ok:
			return presented
	publish(result, player, resolve_hit)
	return result

## Launch and continuation share completion publication, not executor advancement. A blocked
## ordinary launch returns the player to normal in the same frame (gameStateNormal $4a60-$4a68).
static func publish(result: Dictionary, player: RefCounted, resolve_hit: Callable) -> void:
	for probe in result.collision_probes:
		resolve_hit.call(probe)
	if bool(result.completed):
		player.finish_attack_dispatch(false)

static func resolve_hit(runtime: RefCounted, probe: Dictionary, targets: Array[Dictionary],
		roster: RefCounted, weapon_inputs: Dictionary, random: RefCounted, audio: Node) -> Dictionary:
	var result: Dictionary = runtime.resolve_hit(probe, targets, roster, weapon_inputs, random)
	if not result.ok or not result.has("sfx_request"):
		return result
	var presented: Dictionary = audio.request_sfx(int(result.sfx_request))
	return result if presented.ok else presented

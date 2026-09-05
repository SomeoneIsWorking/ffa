class_name FfaNativeAttackStep
extends RefCounted

## Publishes one already-started attack update. Launch frames publish their initial probes
## separately: advancing the executor again would consume two source records in one frame.
static func advance(runtime: RefCounted, frames: Dictionary, player: RefCounted,
		floor_query: Callable, audio: Node, resolve_hit: Callable) -> Dictionary:
	var result: Dictionary = runtime.tick(frames, player, floor_query)
	if not result.ok:
		return result
	if result.has("sfx_request"):
		var presented: Dictionary = audio.request_sfx(int(result.sfx_request))
		if not presented.ok:
			return presented
	for probe in result.probes:
		resolve_hit.call(probe)
	if bool(result.completed):
		player.finish_attack_dispatch(false)
	return result

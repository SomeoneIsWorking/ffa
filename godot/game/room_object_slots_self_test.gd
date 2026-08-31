extends SceneTree

const Slots = preload("res://godot/game/room_object_slots.gd")

var _checks := 0
var _failures: Array[String] = []

func _init() -> void:
	var slots := Slots.new()
	var first: Dictionary = slots.allocate_npc()
	var second: Dictionary = slots.allocate_npc()
	_check(first.ok and first.object_id == 7 and first.runtime_slot == 0 and
		second.ok and second.object_id == 8 and second.runtime_slot == 1,
		"source allocation chooses the lowest free object and NPC-runtime records independently")
	var released: Dictionary = slots.release_npc(7)
	var replacement: Dictionary = slots.allocate_npc()
	_check(released.ok and released.runtime_slot == 0 and replacement.ok and
		replacement.object_id == 7 and replacement.runtime_slot == 0,
		"destroying an NPC makes both of its source records available to the next spawn")
	_check(slots.runtime_slot_for_object(8) == 1 and slots.active_object_ids() == [7, 8],
		"slot ownership exposes live source object identities without array-order inference")
	_check(not slots.release_npc(6).ok and not slots.release_npc(9).ok,
		"the allocator rejects reserved and non-live NPC object IDs")
	for _index in 6:
		_check(slots.allocate_npc().ok, "source allocator accepts each remaining NPC runtime slot")
	var exhausted: Dictionary = slots.allocate_npc()
	_check(not exhausted.ok and "runtime table" in String(exhausted.error),
		"a ninth NPC allocation fails after preserving the source object-allocation order")
	if _failures.is_empty():
		print("room object slots self-test: %d checks" % _checks)
		quit(0)
		return
	for failure in _failures:
		push_error("room object slots self-test: " + failure)
	quit(1)

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(description)

class_name FfaRoomObjectSlots
extends RefCounted

## Owns the room-local allocation relation between FFA's 20 object records and eight
## NPC-runtime records. `createObject` and `getNpcRuntimeDataByID($ff)` each scan their
## table from the lowest index, so their selected slots must be tracked independently.

const OBJECT_COUNT: int = 20
const RESERVED_OBJECT_COUNT: int = 7
const NPC_RUNTIME_SLOT_COUNT: int = 8
const EMPTY_OBJECT_ID: int = -1

var _object_in_use := PackedByteArray()
var _npc_object_ids := PackedInt32Array()

func _init() -> void:
	_object_in_use.resize(OBJECT_COUNT)
	for object_id in RESERVED_OBJECT_COUNT:
		_object_in_use[object_id] = 1
	_npc_object_ids.resize(NPC_RUNTIME_SLOT_COUNT)
	for runtime_slot in NPC_RUNTIME_SLOT_COUNT:
		_npc_object_ids[runtime_slot] = EMPTY_OBJECT_ID

func allocate_npc() -> Dictionary:
	var object_id := _first_free_object_id()
	if object_id < 0:
		return _failure("source object table has no free object record")
	_object_in_use[object_id] = 1
	var runtime_slot := _first_free_npc_runtime_slot()
	if runtime_slot < 0:
		return _failure("source NPC runtime table has no free record after object $%02x allocation; source object allocation remains occupied" % object_id)
	_npc_object_ids[runtime_slot] = object_id
	return {"ok": true, "object_id": object_id, "runtime_slot": runtime_slot}

func release_npc(object_id: int) -> Dictionary:
	if object_id < RESERVED_OBJECT_COUNT or object_id >= OBJECT_COUNT:
		return _failure("source NPC object ID $%02x is outside the allocatable object range" % object_id)
	var runtime_slot := _npc_object_ids.find(object_id)
	if runtime_slot < 0:
		return _failure("source NPC object $%02x has no live runtime record" % object_id)
	_npc_object_ids[runtime_slot] = EMPTY_OBJECT_ID
	_object_in_use[object_id] = 0
	return {"ok": true, "object_id": object_id, "runtime_slot": runtime_slot}

func runtime_slot_for_object(object_id: int) -> int:
	return _npc_object_ids.find(object_id)

func active_object_ids() -> Array[int]:
	var object_ids: Array[int] = []
	for object_id in range(RESERVED_OBJECT_COUNT, OBJECT_COUNT):
		if _object_in_use[object_id] != 0:
			object_ids.append(object_id)
	return object_ids

func _first_free_object_id() -> int:
	for object_id in range(OBJECT_COUNT):
		if _object_in_use[object_id] == 0:
			return object_id
	return -1

func _first_free_npc_runtime_slot() -> int:
	return _npc_object_ids.find(EMPTY_OBJECT_ID)

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}

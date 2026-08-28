class_name FfaInputFrame
extends RefCounted

## A sampled physical-input level and its edge bits.
##
## The bit positions match FFA's joypad byte for the buttons represented here:
## direction bits occupy the low nibble, A is bit 4, and B is bit 5.  Edge
## calculation belongs to FfaInputTracker; callers should not infer an edge
## from a held level themselves.
const RIGHT: int = 1 << 0
const LEFT: int = 1 << 1
const UP: int = 1 << 2
const DOWN: int = 1 << 3
const A: int = 1 << 4
const B: int = 1 << 5
const ITEM: int = 1 << 6
const MENU: int = 1 << 7
const SPELL: int = 1 << 8
const BUTTON_MASK: int = (1 << 9) - 1

enum Direction {
	NONE,
	EAST,
	WEST,
	NORTH,
	SOUTH,
}

var held_buttons: int
var newly_pressed_buttons: int

func _init(p_held_buttons: int = 0, p_newly_pressed_buttons: int = 0) -> void:
	held_buttons = p_held_buttons & BUTTON_MASK
	newly_pressed_buttons = p_newly_pressed_buttons & BUTTON_MASK

func is_held(mask: int) -> bool:
	return (held_buttons & mask) != 0

func has_attack_edge() -> bool:
	return (newly_pressed_buttons & (A | B)) != 0

## FFA's normal-state branch examines right, left, up, then down.  It does not
## normalize a diagonal, so the first held direction wins.
func direction_by_priority() -> int:
	if is_held(RIGHT):
		return Direction.EAST
	if is_held(LEFT):
		return Direction.WEST
	if is_held(UP):
		return Direction.NORTH
	if is_held(DOWN):
		return Direction.SOUTH
	return Direction.NONE

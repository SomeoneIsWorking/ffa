class_name FfaFixedStepDriver
extends RefCounted

## Measured Game Boy display cadence from src/game/timing.h.  The player state
## itself remains deterministic because callers supply exactly one input level
## to each fixed tick callback.
const STEP_SECONDS: float = 1.0 / 59.727500569606

var accumulator: float = 0.0
var tick_count: int = 0

func advance(delta_seconds: float, tick_callback: Callable) -> int:
	if delta_seconds < 0.0:
		push_error("FfaFixedStepDriver.advance does not accept negative delta")
		return 0
	if not tick_callback.is_valid():
		push_error("FfaFixedStepDriver.advance requires a valid tick callback")
		return 0

	accumulator += delta_seconds
	var due_ticks := int(floor(accumulator / STEP_SECONDS))
	for _tick in range(due_ticks):
		tick_callback.call()
		accumulator -= STEP_SECONDS
		tick_count += 1
	return due_ticks

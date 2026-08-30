---
id: I036
kind: instrument
status: trusted
created: 2026-08-30
---

## Instrument

godot/assets/ffa_asset_cache_self_test.gd + ./run.sh --provision

## Validated by

Real-ROM positive provisions and reloads the complete current bundle without source bytes; the
eleven-case self-test rejects wrong actor sets, non-numeric IDs, stale schema, one-byte outer and
payload checksum mutations, and a malformed envelope, then proves automatic rebuild.

## Known failure modes

The bundle intentionally contains only the production assets named by schema version 1 and the
current authored actor set. Passing does not imply that unported NPC types, effects, dialogue,
audio, or future tables are cached; adding one requires a schema change or an explicit compatible
extension plus a new denominator.

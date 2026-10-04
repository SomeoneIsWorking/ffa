---
id: 105
title: Default native roster did not exercise high NPC action families
status: resolved
symptom: The action families were supported, but the four authored Rabite/Goblin actors could not select either family
tags: native-game,actors,behavior,love,ffa
created: 2026-08-30
updated: 2026-10-04
state-items: S016
---

Root cause: `data/diorama/native-actors.txt` predated the two high-family ports and contained no
NPC_DATA type whose behavior selectors use rows `$12/$13` or `$16/$17`. The smallest source-backed
representative roster is Jellyfish `$14` plus Swampman `$15`; no NPC_DATA row reaches both families.

### Resolution (2026-08-30)
Resolved by adding source-backed Jellyfish `$14` and Swampman `$15` placements after correcting two
prerequisite root causes: spawn speed now comes from stat row `+0`, and `$5499` receives explicit
room-local source bytes while translating occupancy probes into the actor's authored room. Real-ROM
tests prove rows `$12/$16`, actions `$90/$b0`, speeds 9/10, allowed phase-zero advancement, and
collision-low-nibble clearing. The roster now converts authoritative gameplay position to local
bytes before the actor applies private `$80` toggles, preventing presentation offsets from wrapping
through a neighboring authored room. The prerequisite defects are recorded independently as issues
#107 and #108; the per-tile OAM X-flip correction is issue #106. Live action-by-action oracle parity
remains an S016/frontier gap.

## LÖVE product status (2026-09-30)

Room spawn columns now come from the source map-$00 setup/transaction owners, but no authored-room case is proven to select both high action families end to end.

The retired implementation went with the archived tree; the analysis above is kept because it describes FFA, not that host. `scripts/verify.py` (which runs `tools/check_structure.py`) is the gate over this entry, and `tools/re_frontier.py` is the gate over `docs/re-frontier.md`. This note previously cited two shared-harness tools by a repository-relative path; neither exists in this repository, so the citation named a gate that was never run here.

## Resolution (2026-10-04) — the roster already did; nothing could show it

**The roster logic was never the defect.** Room **(13,9)** — source map-$00 setup → spawn table 2,
columns 1 and 0 — selects `$15` (melee) and `$14` (cadence), and with the checked-in authored terrain the
real `RoomRoster.from_room` builds 2 actors reaching **both** high families. Room (4,5) reaches cadence
plus alternate. What was missing was any owner able to *show* it.

Added: `RoomRoster.selectable_families(entry, behavior_table)` reports a spawned actor's reachable
actions and their source families, **including unported ones by name**, and `NpcBehavior.candidate_actions`
derives the reachable set from the four NPC_DATA selector rows (`$40a7-$40b5`). The selftest walks all
256 source rooms in order, picks the first rostered room reaching two high families, and dispatches 18 of
its actors' high-family actions through the shipping owners. **No hand-written room or NPC type appears
in the gate.**

Scale, from the same census: the behaviour table's 960 action bytes all dispatch; of the 191 NPC_DATA
types, **20 reach a high family** (`$14`→cadence, `$15`→melee, `$38`/`$4c`/`$5a`/`$5c`→alternate).

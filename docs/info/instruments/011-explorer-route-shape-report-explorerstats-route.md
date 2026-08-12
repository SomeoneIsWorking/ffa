---
id: I011
kind: instrument
status: trusted
created: 2026-08-12
---

## Instrument

explorer route-shape report (ExplorerStats::route, --explore summary)

## Validated by

Run against BOTH classes on 20000 frames: dx.state reports 79% ping-pong over 100 transitions with 10 non-adjacent JUMPS (an oscillation); ffa.state reports 5 transitions over 5 distinct rooms, 20% ping-pong, 1 jump (a tour). It shows the other answer. Exists because rooms_seen/room_changes cannot tell a tour from a bounce and were the acceptance metric for five A/Bs in issue #41 — '6 distinct rooms, 101 room changes' was two rooms ping-ponging. Route list is uncapped: one entry per room change, and capping would cap the interesting case.

## Known failure modes

(none recorded yet)

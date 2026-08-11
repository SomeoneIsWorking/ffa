---
id: I005
kind: instrument
status: trusted
created: 2026-08-11
---

## Instrument

tools/collision_classes.py — how many metatiles reach each branch of the collision rule

## Validated by

Run against BOTH classes before being trusted. POSITIVE: --selftest feeds seven hand-built metatiles whose land and water fields are known and asserts the two half-tile branches and the open branch each count exactly 1 — it must produce a positive, and does (3/3). NEGATIVE: with no ROM reachable it prints 'READ NOTHING — this is not a result' and exits 2, rather than an all-zero histogram that would read like a ROM with no half-tile terrain; and a ROM that loads but decodes 0 metatiles is a hard error for the same reason. On the player's real image it reports 8 of 8 branches reached over 1864 metatiles, i.e. it can distinguish 'reached' from 'not reached' in both directions. Blind spot it states itself: it reads STATIC tables only, so a count is 'how many distinct metatiles take this branch', never how often the branch fires in play — tools/coverage.py is the tool for what has actually been walked.

## Known failure modes

(none recorded yet)

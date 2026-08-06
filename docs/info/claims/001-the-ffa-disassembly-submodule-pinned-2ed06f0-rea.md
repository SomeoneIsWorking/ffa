---
id: C001
kind: claim
status: holds
created: 2026-08-06
tags: disassembly,foundation
depends: scripts/build-rom.sh, third_party/FFA-Disassembly
---

## Claim

The FFA-Disassembly submodule (pinned 2ed06f0) reassembles to a ROM byte-identical to the player's Final Fantasy Adventure (USA) copy, so its 10,795 symbols and all address metadata describe exactly the ROM this project runs.

## Evidence

scripts/build-rom.sh from a clean submodule: rgbds 0.9.0 built from source, 'md5sum -c rom.gb.md5' OK, and 'cmp rom.gb <player ROM>' identical (sha1 8b93c55ee2660c60cf86dd70058f96ace98782c8). Gate run against BOTH classes: exits 0 on the real ROM, exits 1 with a diagnostic on a random 256 KiB file.

## What would falsify it

the submodule pin moves, rgbds changes version, or scripts/build-rom.sh stops reporting byte-equality (gate 2 SKIPPED is not a pass)

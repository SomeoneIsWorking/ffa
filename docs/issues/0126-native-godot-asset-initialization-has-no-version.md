---
id: 126
title: Native Godot asset initialization has no versioned private cache
status: resolved
symptom: The shipping Godot session reparses every required presentation and gameplay table from the selected ROM on each scene initialization, and no non-launching provisioning command produces a validated private cache.
tags: godot,assets,cache,provisioning,S016
created: 2026-08-30
updated: 2026-08-30
---

## Root cause

The session orchestrator directly owned the entire decoder sequence and passed raw ROM bytes into
the player billboard. There was no serializable asset-bundle owner, cache schema, integrity check,
or shared transactional private-file boundary.

## Required proof

Provision one versioned, source-identified private bundle through the production decoders; reject
corrupted, stale-schema, and wrong-actor-set files; load the same bundle without ROM bytes; make the
shipping session consume it; expose a non-launching provisioning path; and preserve the existing
real-ROM product tests and zero-argument launcher.

### Resolution (2026-08-30)

Extracted asset decoding from the 819-line session into `FfaAssetCache` and lowered the session
ratchet to 757. The versioned SHA-1/actor-set envelope checks its serialized payload, shares
transactional replacement with ROM selection/import, reloads without source bytes, and rebuilds
stale or corrupt caches. The eleven-case real-ROM cache self-test, all 50 configured Godot suites,
`./run.sh --provision`, and the zero-argument launcher path pass; exact PTY shutdown leaves no
project process. The complete repository gate also passes 52/52 CTests, 16/16 application checks,
all three live oracles with mutations rejected, and 57 aggregate Clang analysis units.

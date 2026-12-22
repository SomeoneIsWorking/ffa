---
id: 189
title: Host the game on SDL3 directly instead of LÖVE
status: planned
created: 2026-12-22
state_items: S017
---

## Request

2026-12-22: the user wondered whether the project should be on SDL3 rather than LÖVE. A maybe, not a decision.

## What is known

- The maintained LÖVE fork already links SDL3 for window and input (`liblove-12.0.so`).
- About 35,000 lines of shipping Lua hold the ported rules, dialogue, shops, saves and presentation. A
  C++/SDL3 tree of about 31,000 lines exists in `src/` as the development oracle, not the product.
- The hand-designed map (plan 0188) is a plain text file with no engine in it, so it moves unchanged.

## Order

The map is finished in LÖVE first; the user has been told so. Nothing here starts before they decide.

---
id: 5
title: SameBoy Core fails to compile: 'GB_gameboy_t has no member named printer/cheat_search_data'
status: resolved
symptom: Dozens of 'struct GB_gameboy_s has no member named X' errors building Core/*.c
tags: sameboy,build
created: 2026-08-06
updated: 2026-08-06
---

**Two separate causes, both about build flags:**

1. `GB_INTERNAL` must be defined for Core's own sources. Without it gb.h defines the *opaque* public `struct GB_gameboy_s` (a byte blob) instead of the real layout, so every field access fails. It must stay PRIVATE to the `sameboy_core` target — our C++ deliberately sees the opaque type, which is what keeps this a public-API integration.

2. `GB_DISABLE_CHEATS` / `GB_DISABLE_CHEAT_SEARCH` / `GB_DISABLE_TIMEKEEPING` remove struct fields but do NOT stop the corresponding .c files compiling. Upstream's Makefile drops those sources at the same time. Building Core with no disable flags at all keeps it in the configuration SameBoy actually tests.

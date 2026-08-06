---
id: 1
title: rgbds is not installed and there is no passwordless sudo
status: resolved
symptom: rgbasm/rgblink/rgbgfx not on PATH; 'dnf install rgbds' prompts for a password that a background session cannot answer
tags: build,toolchain,rgbds
created: 2026-08-06
updated: 2026-08-06
---

**Cause:** rgbds 0.9.0 is packaged for Fedora 44 but installing it needs root, and this machine has no passwordless sudo.

**Fix:** `scripts/build-rom.sh` builds rgbds v0.9.0 from source into `scratch/` when no system rgbds is on PATH. Build deps (bison, libpng 1.6) were already present. No root required.

**Do not** work around this by hand-editing the disassembly's Makefile or by skipping the md5 gate — the gate is the whole point.

---
id: 67
title: Live diorama stalls on synchronous GPU readback
status: resolved
symptom: The interactive diorama lags badly even when immutable world geometry is cached.
tags: performance,gpu,readback,diorama
created: 2026-08-22
updated: 2026-08-22
---

## Root cause

Every live frame allocated a GPU download buffer, submitted a texture copy, polled a fence to completion, copied 1024x576 RGBA to CPU, then uploaded those pixels through SDL_Renderer. The blocking fence serialized CPU and GPU once per frame; geometry caching could not remove that stall.

## Resolution

Headless verification keeps exact blocking readback. Live play uses three persistent transfer buffers and non-blocking fences, retires the newest completed image, and re-presents it when all slots are busy instead of waiting. A two-second unsignaled fence still latches device loss. `--readback blocking|pipelined` preserves an A/B diagnostic.

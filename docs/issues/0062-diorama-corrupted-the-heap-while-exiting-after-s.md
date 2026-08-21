---
id: 62
title: Diorama corrupted the heap while exiting after shadow rendering
status: resolved
symptom: The real ./run.sh path rendered normally, then printed 'corrupted double-linked list' and aborted during shutdown.
tags: render,shadow,sdl,gpu,lifetime,cleanup
created: 2026-08-21
updated: 2026-08-21
---

## Cause

`Diorama::~Diorama` destroyed its `SDL_GPUDevice` in the destructor body. C++ destroys value members only after that body returns, so the newly added `ShadowMap` member subsequently released its pipelines, texture, and sampler through a dangling device pointer.

## Resolution

`ShadowMap::reset` is the single idempotent resource-release path. `Diorama` calls it before destroying the GPU device, and the later member destructor becomes a no-op. The real `./run.sh --frames 2 --no-vsync` product route now renders and exits normally.

## Verification

Reproduced the abort on the real Vulkan/window launcher, then ran the identical command after the lifetime fix and observed a normal zero exit with no allocator diagnostic.

---
id: 61
title: SDL Vulkan shadow pipeline crashed and mirrored receiver lookups
status: resolved
symptom: The first real cast-shadow render segfaulted during GPU initialization; after that was fixed, a giant diagonal false shadow covered half the connected world.
tags: render,shadow,sdl,vulkan,gpu
created: 2026-08-21
updated: 2026-08-21
---

## Root causes

1. SDL 3.4.14 Vulkan dereferenced a null fragment stage while creating the depth-only graphics
   pipeline. A depth-only target still needs an explicit no-output fragment shader on this backend.
   GDB stopped in `VULKAN_CreateGraphicsPipeline` from `ShadowMap::create_pipeline`, before any draw.
2. Shadow clip Y was converted with OpenGL-style `y * .5 + .5`, but SDL render-target row zero is the
   top while clip +Y is the top. Receivers sampled a vertically mirrored depth location, which
   produced the enormous diagonal mismatch. The same orientation is already documented by the post
   pass.

## Resolution

`shadow.frag` supplies the required stage, and the shared `shadow_sample.glsl` maps Y as
`0.5 - y * 0.5`. The corrected M0000_05_06 frame has local tree and cliff shadows aligned
down-light, with no projection-sized wedge. The shadow-disabled control and enabled result are
distinct real 1024x576 renders.

## Falsifier

A headless shadow render crashes in pipeline creation, or a flat receiver shows a shadow boundary
aligned to the shadow-map projection rather than to caster geometry.

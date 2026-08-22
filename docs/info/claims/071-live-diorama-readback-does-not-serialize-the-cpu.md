---
id: C071
kind: claim
status: holds
created: 2026-08-22
tags: render,performance,gpu
depends: src/render/gpu_readback.cpp#GpuReadback::download_pipelined, src/render/gpu_readback.cpp#GpuReadback::download_blocking
---

## Claim

Live diorama readback does not serialize the CPU on every GPU frame: three persistent download slots are polled without waiting, while headless evidence retains exact blocking readback.

## Evidence

The shipping live path ran 300 paced frames in 5.90 seconds with no warnings/errors after the pipeline change; source inspection and the readback owner show persistent transfer buffers, nonblocking fence collection, and bounded device-loss detection. The 2936-step headless replay produced an exact 589824-pixel frame through blocking mode.

## What would falsify it

the live path allocates a download buffer per frame, waits for a fence before returning, or headless capture returns a frame other than the one just submitted

---
id: 245
title: Rivers bent in straight cuts, and the northern mountains were flat slabs
status: fixed
symptom: A river turns with one 45-degree cut outside and a square corner inside. In the snowfield, the desert, and round the first hills rock is a flat box with a pale top, ledges end in saw teeth, and two ice floes lie on the southern beach.
tags: love,render,diorama,S006
created: 2026-12-24
updated: 2026-12-24
state-items: S006
---

The user (2026-12-24), of two river bends: "You can round things like this".

- `love/render/stage_bends.lua`: where water meets land an angled cell's cut is an arc that runs on from the banks at both ends, and a
  square corner of natural land is rounded by half a cell. The walk is unchanged: FFA's angled tiles are not walked. Quays, rooms, the
  drains and the cells beside bridges, falls and stairs keep their corners.
- Every rock area of the overworld grows crags; `growth=snowcrags` puts snow on their heads. No great peak stands where its foot would
  spread over a way.
- The saw teeth of the snowfield's ledges and of the desert's rim are straight. The floes that lay on the beach over the world's edge
  are gone.

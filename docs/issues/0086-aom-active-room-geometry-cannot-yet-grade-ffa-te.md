---
id: 86
title: AoM active-room geometry cannot yet grade FFA terrain automatically
status: open
symptom: The exact AoM M0000_07_04 mesh is one broad plateau with descending supports while FFA room 00:7,4 contains three separate grass islands, so a shared room name does not define pointwise geometry correspondence
tags: terrain,aom,ffa,validation,geometry
created: 2026-08-27
updated: 2026-08-27
---

tools/compare_runtime_aom.py now preserves the three relevant provenances: trusted FFA source art, an actual shipping-renderer capture, and exactly one AoM active-room SMDL. The comparison is deliberately visual only. An automated geometry score would require a separately evidenced semantic landmark registration or a declared artistic target; camera fitting and mutually exclusive AoM room mosaics cannot supply that missing correspondence.

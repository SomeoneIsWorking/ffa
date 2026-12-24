---
id: 250
title: Crystals, bones, stumps and marsh had been read as plants and sand
status: fixed
created: 2026-12-24
state_items: S005
---

# 0250: Crystals, bones, stumps and marsh had been read as plants and sand

Three of FFA's pictures had been read wrongly from their 16 pixels. Beside Adventures of Mana (plan 0196) they are plain:

- `$46` is a cluster of crystals (this is the Crystal Desert), was modelled as a thick-leaved desert plant. Now `crystal`, ice blue.
- `$48` is a heap of bones, was a thistle. Now `tusks`, ivory.
- `$35` is a dead stump with a few boughs left, was a tuft of twigs. Now `deadwood`, brown, with snow on it where it stands in snow.

The bodies follow FFA's own outlines (`love/render/stage_remains.lua`). An axe still only knocks on the crystals and bones.

The same comparison, a ground read wrongly: FFA's hatched ground `$24` is marsh wherever it lies on the overworld (the axe's seller: "It's swampy
ahead"), and was sand west of the lake, on the lake's isles and round the flower pool. It is `sedge` there now, with shallow water in the west. The
villages' lanes, which borrowed the picture for its sand, use `$05`.

The user on the bank beside that marsh: "looks glitchy". Two slanting cuts stood side by side a cell apart, a saw-tooth instead of a corner; the
shoulder now ends in one slanting face from the ledge's corner to the bank. Neighbouring cells cut the same way belong on one diagonal
(x + 1, z - 1), never on one row, unless the second is a terrace behind the first.

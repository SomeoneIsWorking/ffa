---
id: 250
title: The desert's plants were crystals, the mountain's thistles bones, the snow's shrubs dead stumps
status: fixed
created: 2026-12-24
state_items: S005
---

# 0250: The desert's plants were crystals, the mountain's thistles bones, the snow's shrubs dead stumps

Three of FFA's pictures had been read wrongly from their 16 pixels. Beside Adventures of Mana (plan 0196) they are plain:

- `$46` is a cluster of crystals (this is the Crystal Desert), was modelled as a thick-leaved desert plant. Now `crystal`, ice blue.
- `$48` is a heap of bones, was a thistle. Now `tusks`, ivory.
- `$35` is a dead stump with a few boughs left, was a tuft of twigs. Now `deadwood`, brown, with snow on it where it stands in snow.

The bodies follow FFA's own outlines (`love/render/stage_remains.lua`). An axe still only knocks on the crystals and bones.

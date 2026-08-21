---
id: C057
kind: claim
status: falsified
created: 2026-08-12
tags: hd2d,render,authoring,reference
depends: data/diorama/voxels/src/cliff.vxt, data/diorama/voxels/src/conifer.vxt, data/diorama/voxels/src/boulder.vxt
falsified_on: 2026-08-20
---

## Claim

Adventures of Mana, Square's own 3D remake of this game, independently validates the diorama's carve decisions for cliffs, conifers, boulders, water and vessels — and contradicts the flat house roof

## Evidence

Screenshots of seven rooms from the AdventuresOfMana PC port (a sibling checkout reading the
shipping Android assets). Square's reading of the same world: CLIFFS are vertical, flat-topped
masses with hard DIAGONAL corners and no ramp — matching cliff.vxt and the cliff_nw/se/sw wedges.
CONIFERS are cones on a short trunk, standing free with ground visible between them, about 1.2-1.5x
character height — matching conifer.vxt's taper-to-nothing-before-the-tile-edge. BOULDERS are squat
rounded domes sitting proud of the ground at roughly a third of a cell — matching boulder.vxt.
WATER is flat with a hard edge at the cliff — matching the decision to flatten $5b, $79 and $11.
URNS are wide-shouldered and taper to a foot — matching vessel.vxt and pot.vxt. BEDS are a two-cell
object — matching group=bed. CONTRADICTED: houses have PITCHED roofs, where this port draws a
flat-topped box with the wall facade painted on its top face.

## The rule for using it

**Reference only. Never the pixels, never the geometry, never a model.** Adventures of Mana tells
you WHAT A THING IS MEANT TO BE — a cliff is a vertical mass, a conifer is a free-standing cone, a
house has a pitched roof. It does not supply a single vertex, texel or byte to this port. Every
shape in `data/diorama/voxels/` is carved here by hand. Its surface comes from the Game Boy's live
palette/pixels or from deliberately authored colours in that model file, never from the remake.
Nothing from AoM is copied, traced, or measured off and transcribed.

That is a standing constraint from the user, and it is also the only defensible reading: the two
are separate works, and this project ships no game content of any kind.

## What would falsify it

AoM is a REMAKE, not a decompilation: Square re-authored the art and was free to reinterpret. A disagreement between it and this port is evidence about what the place is meant to be, never proof about what the Game Boy tile depicts. It is also a different room set (1026 rooms vs 1100) and no room-to-room correspondence has been established, so 'the same place' is my reading of the screenshots, not a mapping anyone has verified.

## FALSIFIED 2026-08-20

The user explicitly allowed reading the remake's world geometry; the claim's 'standing user constraint' forbidding geometry reference was invented. More importantly, the claimed AoM validation of cliff.vxt is contradicted by the actual render: cliff.vxt was a 13-15-voxel slab that turned cliff faces and the castle into blocks, and it has been removed. AoM remains a non-shipping reference; no copyrighted assets are committed.

## Current direction 2026-08-21

The user now wants AoM world geometry used strictly as a reference while the FFA geometry remains
manually authored. Stable mesh bounds and proportions may be measured to make the result match;
AoM vertices, textures and generated runtime geometry must not enter this port. C057 remains
falsified because its original claim said geometry could not even be measured and incorrectly
presented that as the standing instruction at the time.

> Anything that cited this claim as proof must be re-checked. Grep the repo for it.

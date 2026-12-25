---
id: 280
title: A chest or a gift said nothing when the pack was full
status: fixed
created: 2026-12-25
state_items: S017
---

# 0280: A chest or a gift said nothing when the pack was full

With twelve pieces of gear in the pack the Ice Sword's chest behind Kary did nothing at all when touched, as if it were broken. Found by
the scripted player, which was stuck there after buying armour.

FFA's giving operations fall into `scriptGivesCantCarry` (bank 00) when there is no room: it sets flag 5, which the scripts ask, and opens
a "Can't carry!" window. Ours set the flag and left the window out. `love/game/full_pack.lua` now holds the notice, and both script runners
wait for it. The chest stays as it was and can be opened again when there is room; as in FFA, gear is sold at shops.

The notice names the thing and what is full, as the user asked ("it should say "Can't carry more candies" for example with 99 candies"):
"Can't carry more Candies!" when there are as many as fit, "Can't carry Ice. Your pack is full." when there is no place for another thing.

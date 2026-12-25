---
id: 284
title: A Moogle kept all its defence
status: fixed
created: 2026-12-25
state_items: S017
---

# 0284: A Moogle kept all its defence

FFA sets the defence to zero while the player is a Moogle (moogleTempZeroDP 02:78B5). Ours worked that out only in a comparison test; in
play the enemies' blows met the full defence. `Difficulty.defense` now answers it wherever a blow or a shot lands.

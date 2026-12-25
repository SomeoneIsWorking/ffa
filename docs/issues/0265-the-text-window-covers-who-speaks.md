---
id: 265
title: Outdoors the text window covers the hero and who speaks
status: fixed
symptom: A message at the top of the picture hides the hero to the shoulders, and the person talked to with him.
tags: love,ui,camera
created: 2026-12-25
updated: 2026-12-26
state-items: S005
---

# 0265: Outdoors the text window covers the hero and who speaks

Found by playing by hand. Keys are `tools/live_play.py` words, from the scripted player's saves; pictures lie in `scratch/screenshots/live-first-half/` (not in git).

Outdoors our camera keeps him in the
middle, and the top window reaches down to there. Seen with Lester in Jadd, 0E (0,4) (save 26: `down:80 left:80 up:90 right:120`), at "A fell.."
on the castle wall (`castle-chain.png`), and at the first words of the game in the arena (`window.png`). A window at the bottom of the picture
leaves the hero free.

## Fixed

FFA's rule for top or bottom goes by the player's row on a still screen. Here it goes by how far down our picture the hero stands
(`Diorama.hero_height`, `love/render/message.lua`), and a window stays where it opened. Looked at with Lester's words.

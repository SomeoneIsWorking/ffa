---
id: 258
title: The naming screen did not say which button does what, and started empty
status: fixed
created: 2026-12-25
state_items: S017
---

# 0258: The naming screen did not say which button does what, and started empty

"Canonical names of the characters should come pre entered then we can change if we want", "user can't see how to submit", "make letters
clickable on touch UI and a submit button" (the user, on the phone).

FFA's screen starts empty and leaves the player to find Start. Ours now holds Sumo and Fuji, the names in the American manual, with the
cursor on an OK beside the name. The first letter picked replaces a name that stood there; B rubs its last letter out. All nine rows of
letters show at once, a finger may tap them and the OK, and the last line names what A and B do. Start still keeps the name.

Checked: `love/app/opening_selftest.lua`; on the tablet, two letters tapped and both names kept with the OK, into the arena.

Seen there too: New Game takes about two seconds before this screen opens, and nothing shows that it is loading (0259).

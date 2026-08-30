---
id: 122
title: Missing FFA ROM had no in-product setup path
status: resolved
symptom: A fresh native launch without an environment variable, .env entry, or repo-local ROM stopped at an error label and gave the player no way to select their legally supplied ROM or an archive containing it.
tags: godot,startup,rom,provisioning,ui,s016
created: 2026-08-30
updated: 2026-08-30
---

Root cause: `godot/assets/ffa_rom_source.gd` only discovered preconfigured filesystem paths, while `godot/app/native_game_shell.gd` had no setup state or file-dialog adapter. Proper fix: keep exact SHA-1 validation in the existing ROM source owner, add bounded direct/ZIP selection with transactional user-storage persistence, and make the pre-game shell present that path before New Game/load. The gameplay session must remain ignorant of picker/import policy.

### Resolution (2026-08-30)
FfaRomSource now accepts exact direct or bounded ZIP selection, requires exactly one matching base image, transactionally persists private ZIP bytes and the chosen path, preserves process-environment automation precedence, and lets saved UI choices override stale dotenv/drop-in policy. NativeGameShell owns missing-ROM and cancellable Change ROM presentation plus clean scene reload; the gameplay session owns none of that policy. Five setup checks, twelve real-scene startup checks, the full combined gate, and a zero-argument native-window launch pass.

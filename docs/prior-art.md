# Prior art — Adventures of Mana (Android)

That of Final Fantasy Adventure itself is in `third_party/FFA-Disassembly/docs/prior-art.md`.

| project | URL | kind | license | target build | build match (addresses checked) | what we may take | notes |
|---|---|---|---|---|---|---|---|
| aom_nx | https://github.com/NaGaa95/aom_nx | Switch wrapper that loads AoM's Android `libmcfandroid.so` in a minimal Android environment | MIT | AoM Android `com.square_enix.adventures` 1.1.4 | not checked; names the same engine member we read (`lib/arm64-v8a/libmcfandroid.so`) and `assets/sk1/sk1.mpk` | evidence only (engine loading, asset list) | our AoM APK version is not recorded, so the 1.1.4 match is open |

Not found (2026-10-13): any RE of AoM's `sk1.mpk`, room or model formats (GitHub, decomp.dev, romhacking.net, XeNTaX-style forums).

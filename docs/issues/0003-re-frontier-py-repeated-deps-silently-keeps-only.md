---
id: 3
title: re_frontier.py: repeated --deps silently keeps only the last value
status: resolved
symptom: A step seeded with several '--deps X --deps Y' flags ends up with only Y; 're_frontier.py next' then lists steps as ready whose real prerequisites are unmet
tags: tooling,re-frontier,gotcha
created: 2026-08-06
updated: 2026-08-06
---

**Cause:** `--deps` is a single string option, not an accumulating one. Passing the flag twice overwrites rather than appends, and nothing warns.

**Fix:** pass dependencies comma-separated in ONE flag — `--deps a,b,c` — or repair afterwards with `re_frontier.py set <id> deps=a,b,c`.

**Why it matters:** this corrupts the dependency graph silently, and the corruption makes `next` report work as unblocked when it is not. Always run `re_frontier.py check` and eyeball `next` after seeding.

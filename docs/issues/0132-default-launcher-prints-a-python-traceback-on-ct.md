---
id: 132
title: Default launcher prints a Python traceback on Ctrl-C
status: resolved
symptom: A normal exact-session Ctrl-C stops the Godot product but bootstrap.py leaks KeyboardInterrupt and prints an internal Python stack trace before exiting 130.
tags: launcher,bootstrap,python,signal,UX,G001
created: 2026-08-30
updated: 2026-08-31
---

Root cause: the bootstrap launch modes called `subprocess.run` directly and let Python convert
SIGINT into an uncaught `KeyboardInterrupt`; the child exits, but the launcher has no single
process-boundary owner that translates the user interrupt into the conventional status 130.
Proper fix: route every child mode through one helper that returns the child code normally and maps
only `KeyboardInterrupt` to 130, exercise both answers through the shipping helper, and rerun the
real zero-argument PTY path to prove clean interruption without a residual process or traceback.

### Resolution (2026-08-31)

All bootstrap modes now route through one `run_child` boundary. It preserves normal child exit
codes and maps only the user-interrupt exception to conventional status 130.
`tools/check_bootstrap.py` proves both answers through the shipping helper and is part of
`scripts/verify.py`; the real zero-argument PTY path now exits with only `^C`, no traceback, and no
residual process.

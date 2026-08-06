---
id: 23
title: Backticks in a shell double-quoted string get command-substituted
status: resolved
symptom: A catalog entry written with --body "... `make tester` ..." lost the backticked text and captured the command output instead
tags: tooling,shell,gotcha
created: 2026-08-06
updated: 2026-08-06
---

Bash performs command substitution inside DOUBLE quotes. Writing Markdown with backticks into a `--body "..."` argument silently executes it and splices the output — here it ran `make tester` in the wrong directory and left a hole in the entry text.

Use a single-quoted string, or a heredoc, whenever the text contains backticks. All the earlier registry entries in this project used heredocs or had no backticks, which is why this only surfaced now.

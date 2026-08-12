---
id: 45
title: The claim-staleness check was an alarm that always fired, so nobody read it
status: resolved
symptom: info.py check printed 22 STALE CLAIM lines out of 37 on every run. I scrolled past them twice in one session while actively adding claims to the pile — the surest sign a warning has stopped being a warning.
tags: tooling,instruments,workflow,gotcha
created: 2026-08-12
updated: 2026-08-12
---

## Cause

Not a bug. A measurement whose signal-to-noise had collapsed, and nobody had measured that.

A claim declares `depends:`, which may be a bare file or `path#symbol`. The checker supports both
and its symbol path is correct — the --selftest's negative case is exactly 'the file was edited but
the function was not' and it reports FRESH. But a census of where the alarms came from:

    36 staleness hits  ->  36 file-scope, 0 symbol-scope

Every alarm the tool had ever raised came from the weakest signal it has. `src/main.cpp` had moved
39 times; any claim naming it is permanently stale and says nothing. So the tool was reporting
'22 stale' where the honest statement was '0 claims are known to have rotted, and 22 name a file
that moved, which is not the same thing'.

## Fix

Split the verdict by strength of evidence, on BOTH surfaces (`claim check` and the `check` run at
session start):

* **symbol-scope staleness** — the actionable list, sets the exit status.
* **file-scope only** — a named, counted advisory that says outright it is not evidence of rot, and
  how to narrow it (`--depends path#symbol`).

Actionable list went 22 -> 0. Every future entry in it will mean something.

## The selftest was asserting against a copy of the code

Worth its own note, because the mutation test is the only reason it was caught. After adding the
new assertions I mutated the reporting side to always report 'symbol' and required a failure — and
the selftest **passed clean**. It had its own local `strongest` lambda duplicating the shipping
logic, so it was validating a copy. Hoisted to one module-scope `staleness_strength()` used by
both; mutating it to a constant is now caught in both directions (always-symbol AND always-file).

## Proven on real data, not just fixtures

Narrowed C044 from two bare files to `room_harvest.cpp#observe_room` and
`check_extraction.py#main`. It immediately moved from the advisory list into the actionable one —
a **true positive**: `main` really had been edited after the claim was written. Re-verified against
the (now stricter) extraction gate, confirmed, and the list returned to 0. The whole loop works.

## The transferable lesson

A warning you have learned to scroll past is a broken instrument, and the moment to act is when you
notice yourself ignoring it — not later. The diagnosis is cheap: ask where the alarms come from. If
they all come from one weak channel and the strong channel has never fired, the tool is not telling
you about your claims, it is telling you about your dependency granularity.

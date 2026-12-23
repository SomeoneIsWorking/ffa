#!/usr/bin/env python3
"""re_frontier.py — the RE-frontier progress tracker for OpenBL2.

The codemap (docs/codemap.md) answers "what subsystem is where + coarse status".
The issue-catalog answers "did we hit this symptom before". Neither answers the
question this project keeps tripping on: **for the ordered chain of RE steps
toward a faithful behaviour (the main menu first), which step is real
reverse-engineering vs a render/behaviour HACK that jumped ahead of the RE?**

This tool tracks exactly that. It operates over a greppable markdown roadmap
(third_party/FFA-Disassembly/docs/re-frontier.md) — one entry per RE step, each with a status, its
dependencies (the RE that must land first), where the ground-truth evidence
lives, and the honest gap. It is zero-dependency (stdlib only).

Statuses (the core axis — real RE vs jumped-ahead hack):
  re-verified   RE'd from ground truth (exe / cooked data) + implemented + VERIFIED on real data
  re-partial    real RE, but a documented honest gap remains
  in-progress   actively being RE'd/implemented, not yet verified
  hack          a shortcut standing in for absent RE -- DEBT. Must be removed and
                replaced with the real mechanism (no-hacks / no-fallbacks hard rule).
  blocked       cannot start: a dependency's RE isn't done (usually COMPUTED, not stored)
  authored      NOT reverse engineering and never can be: the information does not exist in the
                target, so the step is a hand-made judgement (placement, look, framing). Marked
                this way so it is never mistaken for RE and never counted as debt either.
  todo          not started
  skip-by-design deliberately not implemented (e.g. Bink startup movies)

Commands:
  list [--area A] [--status S]   table of entries
  show <id>                      full entry
  next [--area A]                steps ready to work (all deps satisfied) + hacks to replace
  hacks                          every hack entry -- the debt list (no-hacks rule)
  blocked                        steps whose deps' RE isn't done yet
  tree [--area A]                dependency tree per area
  stats                          counts by status
  check                          integrity: unknown deps, cycles, missing fields; exit 1 on drift
  add <id> --title T --area A [--status S] [--deps a,b] [--evidence E] [--where W] [--gap G] [--notes N]
  set <id> field=value ...       update fields (status/deps/evidence/where/gap/notes/title/area)
"""
import argparse
import os
import re
import sys

# The game's roadmap lives in the pinned disassembly by default (this file at
# <repo>/tools/re_frontier.py); the port's own steps are in docs/port-frontier.md. Override with $RE_FRONTIER_ROADMAP so the same
# generic tool can run in-place from a global skill dir against any project.
ROADMAP = os.environ.get(
    "RE_FRONTIER_ROADMAP",
    os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
                 "third_party", "FFA-Disassembly", "docs", "re-frontier.md"))

STATUS_EMOJI = {
    "re-verified": "✅",
    "re-partial": "🟡",
    "in-progress": "🔬",
    "hack": "⛔",
    "todo": "⬜",
    "skip-by-design": "➖",
    "authored": "✍",
    "blocked": "⏸",  # computed
}
# Statuses that count as "the RE this step depends on is done enough to build on".
SATISFIED = {"re-verified", "re-partial", "skip-by-design", "authored"}
FIELDS = ["status", "area", "deps", "evidence", "where", "gap", "notes"]
VALID_STATUS = set(STATUS_EMOJI) - {"blocked"}

HEADER = """# RE Frontier — the ordered RE dependency chain toward a faithful BL2

Tracked by `tools/re_frontier.py` (consult it FIRST; update it in the SAME commit
that changes a step). This is the fine-grained companion to `docs/codemap.md`:
the codemap says *what subsystem exists*, this says *which ordered RE step is
real reverse-engineering vs a hack that jumped ahead*.

**Hard rule (no hacks / no fallbacks):** a `⛔ hack` status is DEBT, never an
acceptable resting state. It marks a shortcut standing in for absent RE and MUST
be removed as its real mechanism lands. `re_frontier.py hacks` is the debt list;
`re_frontier.py next` tells you the next RE-ready step.

**`re-verified` MEANS FAITHFUL to the real target — not "the mechanism runs."** A
step is `re-verified` only when its OUTPUT matches the real game/binary (look /
sound / behavior) on real data. An internal trace ("bytecode reached the call
site", "N rows attached") is a mechanism check, NOT faithfulness — if it runs but
the result doesn't match the real target, it is `re-partial` with the
faithfulness gap named. The user observes the running system; that observation
overrides any internal trace.

**Fail fast & loud:** a failure must surface loudly, never silently fall back —
unless the fallback IS intended behavior of the real target being reproduced.

Statuses: ✅ re-verified · 🟡 re-partial (honest gap) · 🔬 in-progress ·
⛔ hack (debt, must remove) · ✍ authored (a judgement, not RE) · ⬜ todo ·
➖ skip-by-design · ⏸ blocked (computed).

<!-- Machine-edited by tools/re_frontier.py add/set. Format: `## <area>` sections;
     each entry is `### <id> — <title>` followed by `- <field>: <value>` lines. -->
"""


class Entry:
    def __init__(self, eid, title, area):
        self.id = eid
        self.title = title
        self.area = area
        self.status = "todo"
        self.deps = []
        self.evidence = ""
        self.where = ""
        self.gap = ""
        self.notes = ""

    def serialize(self):
        out = [f"### {self.id} — {self.title}"]
        out.append(f"- status: {self.status}")
        deps = ", ".join(self.deps)
        out.append("- deps:" + (f" {deps}" if deps else ""))
        for f in ("evidence", "where", "gap", "notes"):
            value = str(getattr(self, f))
            # MULTI-LINE VALUES ARE INDENTED, so load() can tell a continuation from a new field.
            # They used to be written flat, which round-tripped as silent DATA LOSS: the writer
            # emitted every line, the parser matched only the first, and the next save wrote back
            # the truncated version. Two gap entries were destroyed that way before it was noticed —
            # the tool reported success both times.
            first, *rest = value.split("\n")
            out.append(f"- {f}:" + (f" {first}" if first else ""))
            out.extend(f"  {line}" if line.strip() else "" for line in rest)
        return "\n".join(out)


def load():
    """Parse the project's re-frontier.md into {id: Entry}, preserving area order."""
    entries = {}
    order = []
    area = "misc"
    cur = None
    # FAIL LOUDLY on a missing roadmap. Reading a nonexistent file used to be indistinguishable from
    # reading a healthy one: `load()` returned zero entries, and `check` then reported
    # "OK: no unknown deps, no cycles, every re-verified step cites evidence" — a green result over
    # NOTHING. That is the worst failure mode a validator can have, and it is easy to hit because the
    # default ROADMAP assumes the tool lives at <repo>/tools/, which is false when it runs from a
    # global skill dir: it resolved to a docs/re-frontier.md outside every repository, a path that never exists.
    # Observed in the wild — a project cited `check` for a whole session while it validated nothing.
    if not os.path.isfile(ROADMAP):
        sys.exit(f"re-frontier: no roadmap at {ROADMAP}\n"
                 f"  Set RE_FRONTIER_ROADMAP to the project's frontier file, e.g.\n"
                 f"    RE_FRONTIER_ROADMAP=docs/re-frontier.md {sys.argv[0]} tree\n"
                 f"  (the default only works when this tool lives at <repo>/tools/).")
    with open(ROADMAP, encoding="utf-8") as fh:
        for line in fh:
            line = line.rstrip("\n")
            m = re.match(r"^## +(.+)$", line)
            if m and not line.startswith("### "):
                area = m.group(1).strip()
                continue
            m = re.match(r"^### +(\S+) +— +(.+)$", line)
            if not m:
                m = re.match(r"^### +(\S+) +- +(.+)$", line)
            if m:
                cur = Entry(m.group(1).strip(), m.group(2).strip(), area)
                entries[cur.id] = cur
                order.append(cur.id)
                continue
            m = re.match(r"^- +(\w+): ?(.*)$", line)
            if m and cur:
                key, val = m.group(1), m.group(2).strip()
                last_key = None
                if key == "deps":
                    cur.deps = [d.strip() for d in val.split(",") if d.strip()]
                elif key in ("status", "evidence", "where", "gap", "notes"):
                    setattr(cur, key, val)
                    last_key = key
                cur._last_key = last_key
                continue
            # A continuation of the field above: indented, or blank inside a multi-line value.
            if cur is not None and getattr(cur, "_last_key", None) and not line.startswith("###"):
                if line.startswith("  ") or line == "":
                    key = cur._last_key
                    setattr(cur, key, (getattr(cur, key) + "\n" + line[2:]).rstrip()
                            if line else getattr(cur, key) + "\n")
                    continue
                cur._last_key = None
    # Section separators are blank lines immediately after the final field. They are not part of
    # that field. Without this normalization each load treated the separators as trailing newlines,
    # and every save expanded every inter-entry gap again.
    for entry in entries.values():
        for field in ("evidence", "where", "gap", "notes"):
            setattr(entry, field, getattr(entry, field).rstrip())
    return entries, order


def existing_header():
    """The file's OWN prose above the first `## <area>`, so a hand-edit to the header survives
    the next `add`/`set`. save() used to stamp the HEADER template over it unconditionally,
    which silently reverted every hand edit — including this project's title, which read as
    another project's name for as long as the doc existed because every fix was overwritten
    by the next tool write. HEADER is now only the seed for a file that does not exist yet."""
    try:
        with open(ROADMAP, encoding="utf-8") as fh:
            text = fh.read()
    except FileNotFoundError:
        return HEADER
    marker = text.find("\n## ")
    if marker == -1:
        return HEADER
    return text[:marker].rstrip() + "\n"


def save(entries, order):
    areas = []
    for eid in order:
        a = entries[eid].area
        if a not in areas:
            areas.append(a)
    blocks = [existing_header().rstrip()]
    for area in areas:
        blocks.append(f"## {area}")
        blocks.extend(entries[eid].serialize() for eid in order if entries[eid].area == area)
    with open(ROADMAP, "w", encoding="utf-8") as fh:
        fh.write("\n\n".join(blocks).rstrip() + "\n")


def effective_status(e, entries):
    """A todo/in-progress step whose deps aren't all satisfied is BLOCKED."""
    if e.status in ("todo", "in-progress"):
        for d in e.deps:
            dep = entries.get(d)
            if dep is None or dep.status not in SATISFIED:
                return "blocked"
    return e.status


def emoji(status):
    return STATUS_EMOJI.get(status, "?")


def cmd_list(entries, order, args):
    for eid in order:
        e = entries[eid]
        if args.area and e.area != args.area:
            continue
        eff = effective_status(e, entries)
        if args.status and eff != args.status and e.status != args.status:
            continue
        print(f"{emoji(eff)} {e.status:<14} {eid:<34} {e.title}")


def cmd_show(entries, order, args):
    e = entries.get(args.id)
    if not e:
        print(f"no such entry: {args.id}", file=sys.stderr)
        return 1
    eff = effective_status(e, entries)
    print(f"### {e.id} — {e.title}")
    print(f"  area:     {e.area}")
    print(f"  status:   {emoji(e.status)} {e.status}" +
          (f"  (effective: {emoji(eff)} {eff})" if eff != e.status else ""))
    print(f"  deps:     {', '.join(e.deps) or '—'}")
    for d in e.deps:
        dep = entries.get(d)
        tag = f"{emoji(dep.status)} {dep.status}" if dep else "‼ UNKNOWN"
        print(f"              {d}: {tag}")
    print(f"  evidence: {e.evidence or '—'}")
    print(f"  where:    {e.where or '—'}")
    print(f"  gap:      {e.gap or '—'}")
    print(f"  notes:    {e.notes or '—'}")
    return 0


# A step is RE-ready when there is RE left to do on it and nothing upstream blocks it.
# `re-partial` BELONGS HERE and used not to: it is the status for "the mechanism runs but a
# named gap remains", which is the most actionable RE state a step can be in — more actionable
# than `todo`, because the gap field already says what to read next. Filtering it out made
# `next` answer "the frontier is exhausted" while every real gap in the project sat open, and
# a session obeying the start-here ritual was steered into greenfield or authoring instead.
READY_STATUSES = ("todo", "in-progress", "re-partial")


def cmd_next(entries, order, args):
    ready = []
    scanned = 0
    blocked = 0
    for eid in order:
        e = entries[eid]
        if args.area and e.area != args.area:
            continue
        scanned += 1
        if e.status not in READY_STATUSES:
            continue
        if effective_status(e, entries) == "blocked":
            blocked += 1
            continue
        ready.append(e)
    print("== RE-ready steps (all deps satisfied) ==")
    if not ready:
        # A negative carries its denominator: "none" must be distinguishable from "never looked".
        print(f"  (none of {scanned} step(s) is RE-ready; {blocked} blocked upstream. "
              f"Ready statuses: {', '.join(READY_STATUSES)}.)")
    for e in ready:
        print(f"  {emoji(e.status)} {e.id:<34} {e.title}")
        if e.gap:
            print(f"      gap: {e.gap}")
    if ready:
        print(f"\n  ({len(ready)} of {scanned} step(s) RE-ready; {blocked} blocked upstream. "
              f"'authored' and 're-verified' steps are not RE work and are not listed.)")
    hacks = [entries[i] for i in order if entries[i].status == "hack"
             and (not args.area or entries[i].area == args.area)]
    if hacks:
        print("\n== ⛔ hacks to REPLACE with real RE (no-hacks rule) ==")
        for e in hacks:
            print(f"  {e.id:<34} {e.title}")
            if e.gap:
                print(f"      real mechanism: {e.gap}")


def cmd_hacks(entries, order, args):
    hacks = [entries[i] for i in order if entries[i].status == "hack"]
    if not hacks:
        print("No hacks tracked. (Good — no-hacks rule holds.)")
        return 0
    print(f"⛔ {len(hacks)} hack(s) — DEBT standing in for real RE, must be removed:\n")
    for e in hacks:
        print(f"  {e.id:<34} [{e.area}] {e.title}")
        if e.where:
            print(f"      where: {e.where}")
        if e.gap:
            print(f"      real mechanism: {e.gap}")
    return 0


def cmd_blocked(entries, order, args):
    for eid in order:
        e = entries[eid]
        if effective_status(e, entries) == "blocked":
            unmet = [d for d in e.deps
                     if d not in entries or entries[d].status not in SATISFIED]
            print(f"⏸ {eid:<34} {e.title}")
            print(f"      waiting on: {', '.join(unmet)}")


def cmd_tree(entries, order, args):
    children = {eid: [] for eid in order}
    roots = []
    for eid in order:
        deps = [d for d in entries[eid].deps if d in entries]
        if not deps:
            roots.append(eid)
        for d in deps:
            children[d].append(eid)

    printed = set()

    def walk(eid, depth):
        if args.area and entries[eid].area != args.area:
            return
        e = entries[eid]
        eff = effective_status(e, entries)
        mark = " (seen)" if eid in printed else ""
        print(f"{'  ' * depth}{emoji(eff)} {eid}{mark}")
        if eid in printed:
            return
        printed.add(eid)
        for c in children[eid]:
            walk(c, depth + 1)

    for r in roots:
        walk(r, 0)


def cmd_stats(entries, order, args):
    counts = {}
    for eid in order:
        eff = effective_status(entries[eid], entries)
        counts[eff] = counts.get(eff, 0) + 1
    total = len(order)
    print(f"{total} step(s) tracked:")
    for st in ["re-verified", "re-partial", "in-progress", "blocked", "todo", "hack",
               "authored", "skip-by-design"]:
        if counts.get(st):
            print(f"  {emoji(st)} {st:<14} {counts[st]}")


def roundtrip_selftest():
    """Prove a multi-line field survives save -> load. Runs on a COPY, never the real roadmap.

    This exists because it already failed once, silently: multi-line values were written flat, the
    parser matched only the first line, and the next save wrote the truncation back. Two gap fields
    were destroyed and the tool printed "updated" both times. A registry that loses what it is told
    is worse than no registry, so this is checked rather than assumed."""
    import tempfile
    global ROADMAP
    value = "FIRST line.\n\nTHIRD line after a blank.\n  indented continuation\nLAST line."
    saved = ROADMAP
    with tempfile.TemporaryDirectory() as tmp:
        path = os.path.join(tmp, "roadmap.md")
        with open(path, "w", encoding="utf-8") as fh:
            fh.write("## test\n\n### probe — a step\n- status: todo\n- deps: \n"
                     "- evidence: \n- where: \n- gap: \n- notes: tail field must survive too\n")
        ROADMAP = path
        try:
            entries, order = load()
            entries["probe"].gap = value
            save(entries, order)
            with open(path, encoding="utf-8") as fh:
                first_save = fh.read()
            entries2, order2 = load()
            got, notes = entries2["probe"].gap, entries2["probe"].notes
            save(entries2, order2)
            with open(path, encoding="utf-8") as fh:
                second_save = fh.read()
        finally:
            ROADMAP = saved
    bad = []
    if got.strip() != value.strip():
        bad.append(f"multi-line gap did not survive: wrote {value!r}, read {got!r}")
    if notes.strip() != "tail field must survive too":
        bad.append(f"the field AFTER a multi-line one was corrupted: {notes!r}")
    if second_save != first_save:
        bad.append("a second load/save changed the roadmap; serialization is not idempotent")
    for b in bad:
        print(f"SELFTEST FAIL  {b}", file=sys.stderr)
    print(f"selftest: multi-line values round-trip, the following field stays intact, and repeated "
          f"save is idempotent ({3 - len(bad)}/3 assertions passed)")
    return 1 if bad else 0


ISSUES_DIR = os.environ.get(
    "ISSUE_CATALOG_DIR",
    os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "docs", "issues"))

# A step's prose ASSERTING that an issue is open, e.g. "(issue #43, open)". Deliberately narrow:
# `#43` on its own is not a defect — most citations are legitimate background, and 10 of the 13
# issue numbers this roadmap cites are resolved ones referenced exactly that way. A check firing on
# all ten would be an alarm that always fires. Measured before it was written, which is why it is
# this shape.
OPEN_ASSERTION = re.compile(r"#(\d{1,3})\b[^.\n]{0,24}?\b(open|unresolved|still\s+open)\b", re.I)


def issue_status_map():
    """id -> status from the issue catalog. (None) when the catalog is MISSING, which the caller
    must report rather than treat as 'no contradictions' — a search of a directory that does not
    exist has to say it searched nothing."""
    if not os.path.isdir(ISSUES_DIR):
        return None
    out = {}
    for name in os.listdir(ISSUES_DIR):
        if not name.endswith(".md"):
            continue
        try:
            with open(os.path.join(ISSUES_DIR, name), encoding="utf-8") as fh:
                text = fh.read()
        except OSError:
            continue
        mid = re.search(r"^id:\s*(\d+)", text, re.M)
        mst = re.search(r"^status:\s*(\S+)", text, re.M)
        if mid:
            out[mid.group(1)] = mst.group(1) if mst else "?"
    return out


def check_issue_contradictions(entries, order):
    """The roadmap saying an issue is open while the catalog says resolved.

    This is not hypothetical: room-overlays carried '(issue #43, open)' plus 'which is what stops
    this' for a day after #43 was resolved, and `re_frontier.py next` kept pointing at a solved
    problem until someone re-derived the answer from the listing. Cross-registry drift is invisible
    to a check that only ever reads one registry."""
    status = issue_status_map()
    if status is None:
        print(f"‼ issue catalog not found at {ISSUES_DIR} — this check scanned NOTHING. It is not "
              f"reporting 'no contradictions'; set ISSUE_CATALOG_DIR or restore the catalog.",
              file=sys.stderr)
        return 1
    problems, scanned = 0, 0
    for eid in order:
        e = entries[eid]
        for field in ("gap", "evidence", "notes", "where"):
            text = getattr(e, field, "") or ""
            scanned += 1
            for m in OPEN_ASSERTION.finditer(text):
                num = m.group(1)
                if status.get(num) == "resolved":
                    print(f"‼ {eid}: {field} says issue #{num} is open ({m.group(0)!r}) but the "
                          f"catalog marks it RESOLVED — `next` will keep pointing at a solved "
                          f"problem", file=sys.stderr)
                    problems += 1
    if not problems:
        print(f"cross-registry: scanned {scanned} field(s) against {len(status)} catalogued "
              f"issue(s); no step asserts an issue is open that the catalog has resolved.")
    return problems


def contradiction_selftest():
    """Run check_issue_contradictions against all three classes it must tell apart.

    The noise case is the one that matters and the reason this check is shaped the way it is: a
    resolved issue merely CITED as background must stay silent, because 10 of the 13 issue numbers
    the real roadmap cites are resolved ones referenced exactly that way, and a check firing on
    them would be muted within a day."""
    import tempfile
    global ROADMAP, ISSUES_DIR
    saved_road, saved_iss = ROADMAP, ISSUES_DIR
    with tempfile.TemporaryDirectory() as tmp:
        iss = os.path.join(tmp, "issues")
        os.makedirs(iss)
        for num, st in (("99", "resolved"), ("98", "open")):
            with open(os.path.join(iss, f"{num}.md"), "w", encoding="utf-8") as fh:
                fh.write(f"---\nid: {num}\nstatus: {st}\n---\n\n# t\n")
        path = os.path.join(tmp, "roadmap.md")
        with open(path, "w", encoding="utf-8") as fh:
            fh.write(
                "## test\n\n"
                # MUST fire: asserts open, catalog says resolved.
                "### bad — asserts a resolved issue is open\n- status: todo\n- deps: \n"
                "- evidence: \n- where: \n- gap: blocked by issue #99, open until traced\n"
                "- notes: \n\n"
                # MUST stay silent: the issue really is open.
                "### genuinely-open — asserts an open issue is open\n- status: todo\n- deps: \n"
                "- evidence: \n- where: \n- gap: issue #98, open and still blocking\n- notes: \n\n"
                # MUST stay silent: background citation of a resolved issue. The noise case.
                "### background — merely cites a resolved issue\n- status: todo\n- deps: \n"
                "- evidence: \n- where: \n- gap: the cause was found and recorded in issue #99.\n"
                "- notes: \n")
        ROADMAP, ISSUES_DIR = path, iss
        try:
            entries, order = load()
            import io, contextlib
            buf = io.StringIO()
            with contextlib.redirect_stderr(buf), contextlib.redirect_stdout(io.StringIO()):
                n = check_issue_contradictions(entries, order)
            out = buf.getvalue()
        finally:
            ROADMAP, ISSUES_DIR = saved_road, saved_iss
    bad = []
    if n != 1:
        bad.append(f"expected exactly 1 contradiction, got {n} — see which class below")
    if "bad:" not in out and "bad" not in out:
        bad.append("the ASSERTED-OPEN resolved issue (#99) was not flagged; the check is inert and "
                   "every clean run it reports is worthless")
    if "genuinely-open" in out:
        bad.append("an issue the catalog marks OPEN was flagged as a contradiction — the check "
                   "cannot read the catalog and would fire on real blockers")
    if "background" in out:
        bad.append("a resolved issue merely CITED as background was flagged — this is the noise "
                   "case; 10 of 13 real citations are this shape and the check would be muted")
    for b in bad:
        print(f"SELFTEST FAIL  {b}", file=sys.stderr)
    print(f"selftest: cross-registry check tells asserted-open-but-resolved from genuinely-open "
          f"and from a background citation ({3 - len(bad)}/3 assertions passed)")
    return 1 if bad else 0


def cmd_check(entries, order, args):
    problems = roundtrip_selftest()
    problems += contradiction_selftest()
    problems += check_issue_contradictions(entries, order)
    for eid in order:
        e = entries[eid]
        if e.status not in VALID_STATUS:
            print(f"‼ {eid}: invalid status '{e.status}'", file=sys.stderr)
            problems += 1
        for d in e.deps:
            if d not in entries:
                print(f"‼ {eid}: unknown dependency '{d}'", file=sys.stderr)
                problems += 1
        if e.status == "re-verified" and not e.evidence:
            print(f"‼ {eid}: re-verified but no evidence cited (RE must name ground truth)",
                  file=sys.stderr)
            problems += 1
    # cycle detection
    WHITE, GRAY, BLACK = 0, 1, 2
    color = {eid: WHITE for eid in order}

    def dfs(eid, stack):
        color[eid] = GRAY
        for d in entries[eid].deps:
            if d not in entries:
                continue
            if color[d] == GRAY:
                print(f"‼ dependency cycle: {' -> '.join(stack + [d])}", file=sys.stderr)
                return True
            if color[d] == WHITE and dfs(d, stack + [d]):
                return True
        color[eid] = BLACK
        return False

    for eid in order:
        if color[eid] == WHITE and dfs(eid, [eid]):
            problems += 1
    hacks = sum(1 for i in order if entries[i].status == "hack")
    if hacks:
        print(f"⛔ {hacks} hack(s) present — debt, run `re_frontier.py hacks` (not a check failure, "
              f"but must be burned down).", file=sys.stderr)
    if problems:
        print(f"\n{problems} problem(s) found.", file=sys.stderr)
        return 1
    print("re-frontier OK: no unknown deps, no cycles, every re-verified step cites evidence.")
    return 0


def cmd_scaffold(entries, order, args):
    """Bootstrap an empty roadmap at $RE_FRONTIER_ROADMAP (or the default path)."""
    if os.path.exists(ROADMAP):
        print(f"{ROADMAP} already exists — not overwriting.", file=sys.stderr)
        return 1
    os.makedirs(os.path.dirname(ROADMAP), exist_ok=True)
    starter = Entry("area.first-step", "Describe the first RE step in this chain", args.area or "core")
    starter.status = "todo"
    starter.gap = "Fill in real steps; add deps to encode the RE dependency order."
    save({starter.id: starter}, [starter.id])
    print(f"scaffolded {ROADMAP} — edit it, then `re_frontier.py check`.")
    return 0


def cmd_add(entries, order, args):
    if args.id in entries:
        print(f"entry '{args.id}' already exists (use `set`)", file=sys.stderr)
        return 1
    if args.status not in VALID_STATUS:
        print(f"invalid status '{args.status}'", file=sys.stderr)
        return 1
    e = Entry(args.id, args.title, args.area)
    e.status = args.status
    e.deps = [d.strip() for d in (args.deps or "").split(",") if d.strip()]
    e.evidence = args.evidence or ""
    e.where = args.where or ""
    e.gap = args.gap or ""
    e.notes = args.notes or ""
    entries[e.id] = e
    order.append(e.id)
    save(entries, order)
    print(f"added {e.id}")
    return 0


def cmd_set(entries, order, args):
    e = entries.get(args.id)
    if not e:
        print(f"no such entry: {args.id}", file=sys.stderr)
        return 1
    for kv in args.assignments:
        if "=" not in kv:
            print(f"bad assignment '{kv}' (want field=value)", file=sys.stderr)
            return 1
        key, val = kv.split("=", 1)
        key = key.strip()
        if key == "status":
            if val not in VALID_STATUS:
                print(f"invalid status '{val}'", file=sys.stderr)
                return 1
            e.status = val
        elif key == "deps":
            e.deps = [d.strip() for d in val.split(",") if d.strip()]
        elif key in ("evidence", "where", "gap", "notes", "title", "area"):
            setattr(e, key, val)
        else:
            print(f"unknown field '{key}'", file=sys.stderr)
            return 1
    save(entries, order)
    print(f"updated {e.id}")
    return 0


def main():
    p = argparse.ArgumentParser(description="RE-frontier progress tracker")
    sub = p.add_subparsers(dest="cmd", required=True)

    sp = sub.add_parser("list"); sp.add_argument("--area"); sp.add_argument("--status")
    sp = sub.add_parser("show"); sp.add_argument("id")
    sp = sub.add_parser("next"); sp.add_argument("--area")
    sub.add_parser("hacks")
    sub.add_parser("blocked")
    sp = sub.add_parser("tree"); sp.add_argument("--area")
    sub.add_parser("stats")
    sub.add_parser("check")
    sub.add_parser("selftest")
    sp = sub.add_parser("scaffold"); sp.add_argument("--area")
    sp = sub.add_parser("add")
    sp.add_argument("id"); sp.add_argument("--title", required=True)
    sp.add_argument("--area", required=True); sp.add_argument("--status", default="todo")
    sp.add_argument("--deps"); sp.add_argument("--evidence"); sp.add_argument("--where")
    sp.add_argument("--gap"); sp.add_argument("--notes")
    sp = sub.add_parser("set"); sp.add_argument("id")
    sp.add_argument("assignments", nargs="+")

    args = p.parse_args()
    # scaffold BOOTSTRAPS the roadmap, so it must not require the roadmap to
    # already exist -- load() exits when the file is missing, which made
    # scaffold impossible to run on a project that had never used the tool.
    if args.cmd == "selftest":
        sys.exit(roundtrip_selftest() + contradiction_selftest())
    entries, order = ({}, []) if args.cmd == "scaffold" else load()
    fn = {
        "list": cmd_list, "show": cmd_show, "next": cmd_next, "hacks": cmd_hacks,
        "blocked": cmd_blocked, "tree": cmd_tree, "stats": cmd_stats, "check": cmd_check,
        "scaffold": cmd_scaffold, "add": cmd_add, "set": cmd_set,
    }[args.cmd]
    sys.exit(fn(entries, order, args) or 0)


if __name__ == "__main__":
    main()

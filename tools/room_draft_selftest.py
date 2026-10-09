"""Cache- and ROM-free checks of every room-draft rule on synthetic rooms.

Run through `tools/room_draft.py --selftest`. The AoM classes are checked on hand-built floor
samples and wall/rail triangles; each solver scenario drafts a hand-built room with
tools/room_draft_solver.py and, where movement matters, checks it with tools/room_draft_check.py
through the shipping Lua parser, corridor rule and reach search on virtual terrain files.
"""

from __future__ import annotations

import aom_cell_classes as classes
import aom_world_cache as cache
import room_draft as cli
import room_draft_check as checker
import room_draft_solver as solver

W, H = solver.ROOM_W, solver.ROOM_H
PER_CELL = 16


class Checks:
    def __init__(self) -> None:
        self.count = 0

    def __call__(self, condition: bool, what: str) -> None:
        self.count += 1
        if not condition:
            raise AssertionError(what)


def grid(rows: list[str]) -> list[list[bool]]:
    assert len(rows) == H and all(len(row) == W for row in rows)
    return [[char == "o" for char in row] for row in rows]


def flat(value):
    return [[value] * W for _ in range(H)]


def ground_joins(walk: list[str], cut=(), channel=()) -> dict:
    """Every 4-adjacent walkable pair joined as ground, except `cut` edges; `channel` edges."""
    cells = grid(walk)
    joins = {}
    for z in range(H):
        for x in range(W):
            for other in ((x + 1, z), (x, z + 1)):
                if solver.inside(other) and cells[z][x] and cells[other[1]][other[0]]:
                    key = solver.edge((x, z), other)
                    if key in channel:
                        joins[key] = "channel"
                    elif key not in cut:
                        joins[key] = "ground"
    return joins


def inputs(walk: list[str], aom, water=(), seams=None, cut=(), channel=(), reaches=None,
           ambiguity=None) -> solver.RoomInputs:
    return solver.RoomInputs(grid(walk), [[(x, z) in water for x in range(W)] for z in range(H)], aom,
                             ground_joins(walk, cut, channel), seams or {}, reaches, ambiguity)


def blocked_off_walkable(case: solver.RoomInputs, draft: solver.Draft) -> bool:
    for z in range(H):
        for x in range(W):
            if case.walkable[z][x]:
                continue
            for dx, dz in solver.NEIGHBOURS:
                if solver.inside((x + dx, z + dz)) and case.walkable[z + dz][x + dx] \
                        and draft.levels[z + dz][x + dx] == draft.levels[z][x]:
                    return False
    return True


def probe_room(draft: solver.Draft, walk: list[str], neighbours=None, cut=()):
    """Check room (0,0) drafted from `walk` beside virtual neighbours {room: (text, walk rows)};
    walkable cells are joined everywhere except the room-local `cut` edges."""
    text = solver.document(0x00, (0, 0), draft)
    neighbours = neighbours or {}
    virtual = {f"virtual/{checker.room_name(0x00, room)}": body
               for room, (body, _) in neighbours.items() if body is not None}
    overlay = checker.Overlay(0x00, root=None, drafts={(0, 0): text}, virtual=virtual)
    rows = {(0, 0): grid(walk), **{room: grid(walk_rows) for room, (_, walk_rows) in neighbours.items()}}

    def walkable(cell):
        room = checker.room_of(cell)
        return room in rows and cell[0] >= 0 and cell[1] >= 0 \
            and rows[room][cell[1] % H][cell[0] % W]

    def joined(a, b):
        return walkable(a) and walkable(b) and solver.edge(a, b) not in cut

    local = [(0, 0)] + sorted(room for room, (body, _) in neighbours.items() if body is not None)
    result = checker.probe(overlay, local, (0, 0), checker.lattice_points((0, 0)),
                           checker.local_starts(local, overlay.authored(), walkable), props=False)
    return checker.evaluate((0, 0), walkable, joined, overlay.authored(), result, draft.levels), result, text


def aom_world(cells: dict, walls=(), rails=()) -> classes.AomWorld:
    """`cells` maps a cell to a function (i, j) -> TopFloor or None over its PER_CELL samples."""
    tops = {}
    for (x, z), sample in cells.items():
        for j in range(PER_CELL):
            for i in range(PER_CELL):
                top = sample(i, j)
                if top is not None:
                    tops[(x * PER_CELL + i, z * PER_CELL + j)] = top
    return classes.AomWorld(tops, list(walls), list(rails), PER_CELL)


def surface(height: float, mask: int = classes.GROUND_MASK, normal_y: float = 1.0, below=()):
    def sample(i, j):
        top = cache.TopFloor(height, mask, normal_y)
        top.below = list(below)
        return top
    return sample


def quad(fixed_x: float, z0: float, z1: float, y0: float, y1: float) -> list[tuple[float, ...]]:
    """Two triangles of a vertical plane x = fixed_x over z0..z1 and y0..y1."""
    return [(fixed_x, y0, z0, fixed_x, y1, z0, fixed_x, y0, z1),
            (fixed_x, y1, z0, fixed_x, y1, z1, fixed_x, y0, z1)]


def check_classes(check: Checks) -> None:
    ground = aom_world({(0, 0): surface(0.0), (1, 0): surface(0.0), (2, 0): surface(1.0)})
    cell = ground.cell((0, 0))
    check(cell.walkable and cell.level == 0 and not cell.ambiguity and not cell.water,
          "flat gentle ground-mask floor is walkable at its height")
    check(ground.join((0, 0), (1, 0)) == ("ground", PER_CELL), "level ground joins across every sample")
    check(ground.join((1, 0), (2, 0)) == (None, 0), "a whole-cell step is not a ground join")
    steep = aom_world({(0, 0): surface(0.0, normal_y=0.5)})
    check(not steep.cell((0, 0)).walkable, "ground steeper than 45 degrees is not walkable")
    water = aom_world({(0, 0): surface(0.0, mask=classes.WATER_MASK)})
    check(not water.cell((0, 0)).walkable and water.cell((0, 0)).water, "a water surface is blocked water")
    stream = aom_world({(0, 0): surface(0.0), (1, 0): surface(-0.5, mask=classes.WATER_MASK),
                        (2, 0): surface(0.0)})
    strip = stream.cell((1, 0))
    check(not strip.walkable and strip.water and not strip.ambiguity
          and stream.join((0, 0), (1, 0))[0] is None,
          "a one-cell water strip between banks is blocked water, not a crossing to review")
    obstacle = aom_world({(0, 0): surface(2.0, mask=0x2)})
    check(not obstacle.cell((0, 0)).walkable and obstacle.cell((0, 0)).level == 2
          and not obstacle.cell((0, 0)).water, "a flat $02 top is a blocked obstacle at its height")
    check(aom_world({}).cell((0, 0)).ambiguity == ["no AoM floor"], "a cell without floor is listed")

    def half(i, j):
        return cache.TopFloor(0.0 if i < PER_CELL // 2 else 1.0, classes.GROUND_MASK if i < PER_CELL // 2
                              else 0x2, 1.0)
    mixed = aom_world({(0, 0): half}).cell((0, 0))
    check(mixed.walkable and any(note.startswith("mixed cover") for note in mixed.ambiguity),
          f"half ground, half obstacle is walkable but listed: {mixed.ambiguity}")
    stacked = aom_world({(0, 0): surface(3.0, below=[(0.0, classes.GROUND_MASK, 1.0)])}).cell((0, 0))
    check(stacked.walkable and stacked.level == 3 and any("stacked" in note for note in stacked.ambiguity),
          "ground over other ground (a bridge) takes the top and is listed")

    def spread(i, j):
        return cache.TopFloor(0.0 if j < PER_CELL // 2 else 2.0, classes.GROUND_MASK, 1.0)
    check(any("span" in note for note in aom_world({(0, 0): spread}).cell((0, 0)).ambiguity),
          "ground heights two cells apart in one cell are listed")

    def terrace(i, j):
        return cache.TopFloor(0.0 if i < PER_CELL // 4 else 4.0, classes.GROUND_MASK, 1.0)

    def ramp(i, j):
        return cache.TopFloor(i / PER_CELL, classes.GROUND_MASK, 1.0)
    foot = aom_world({(0, 0): surface(0.0), (1, 0): terrace})
    check(foot.cell((1, 0)).level == 4 and foot.join((0, 0), (1, 0)) == (None, 0),
          "a level-0 neighbour meets only a terrace's cliff foot, which is not the terrace's floor")
    rising = aom_world({(0, 0): surface(0.0), (1, 0): ramp})
    check(rising.join((0, 0), (1, 0)) == ("ground", PER_CELL), "a gentle ramp is one floor and joins its foot")

    walled = aom_world({(0, 0): surface(0.0), (1, 0): surface(0.0)}, walls=quad(1.0, 0.0, 1.0, 0.0, 2.0))
    check(walled.join((0, 0), (1, 0)) == (None, 0), "a wall on the shared edge blocks the join")
    low = aom_world({(0, 0): surface(0.0), (1, 0): surface(0.0)}, walls=quad(1.0, 0.0, 1.0, 3.0, 5.0))
    check(low.join((0, 0), (1, 0))[0] == "ground", "a wall above body height does not block")
    gap = aom_world({(0, 0): surface(0.0), (1, 0): surface(0.0)}, walls=quad(1.0, 0.25, 1.0, 0.0, 2.0))
    check(gap.join((0, 0), (1, 0)) == (None, PER_CELL // 4), "a quarter-cell gap is a narrow passage")

    rails = quad(1.0, 0.0, 1.0, 0.0, 3.0) + quad(2.0, 0.0, 1.0, 0.0, 3.0)
    ladder = aom_world({(1, 0): surface(0.0), (1, 1): surface(3.0), (1, -1): surface(0.0)}, rails=rails)
    channels = [(c.cell, c.axis, c.low, c.high) for c in ladder.channels]
    check(channels == [((1, 0), "z", 0.0, 3.0)], f"paired rails one cell apart are a channel: {channels}")
    check(ladder.join((1, 0), (1, 1))[0] == "channel" and ladder.join((1, 0), (1, -1))[0] == "ground",
          "a channel joins its bottom to the floor at its top")
    single = aom_world({(1, 0): surface(0.0), (1, 1): surface(3.0)}, rails=quad(1.0, 0.0, 1.0, 0.0, 3.0))
    check(not single.channels and single.join((1, 0), (1, 1))[0] is None, "one rail alone is no channel")


WALL = ["ooooo#oooo"] * H
PATH = ["####oo####"] * H
OPEN = ["o" * W] * H


def check_solver(check: Checks) -> None:
    # Blocked cells sit off every walkable neighbour; AoM's separate regions stay separate.
    case = inputs(WALL, flat(0.0))
    draft = solver.solve(case)
    check(blocked_off_walkable(case, draft) and draft.levels[0][5] == 0.5 and draft.levels[0][0] == 0,
          "a blocked wall at AoM ground rises half a cell off its walkable neighbours")
    check(not draft.climbs and not draft.flags, "a flat walled room needs no climb and no review")
    water = solver.solve(inputs(WALL, flat(0.0), water={(5, z) for z in range(H)}))
    check(water.levels[3][5] == -0.5, "a blocked water cell steps down first")
    result, probed, text = probe_room(draft, WALL)
    check(result.passed and not any(b[0] == 5 for _, b in probed.links),
          f"the walled draft passes and nothing enters the wall: {result.violations}")
    check(all(probed.floors[(x + 0.5, z + 0.5)] == draft.levels[z][x] for z in range(H) for x in range(W)),
          "the draft document reads back through love/world/terrain.lua level for level")
    check(text.count("level-row") == H and "climb" not in text, "the document is eight level rows")
    check(text.count(" x0.5") == H and all(probed.grounds[(5.5, z + 0.5)] is None
                                            and probed.grounds[(4.5, z + 0.5)] == 0 for z in range(H)),
          "blocked cells are written with the `x` marker and read back without ground")

    # AoM's sloped ground along a two-wide path becomes one narrow climb per path column per step.
    ramp = flat(6.0)
    for z, value in enumerate((0, 0, 0, 0.25, 0.75, 1.25, 1.75, 2)):
        ramp[z][4] = ramp[z][5] = value
    draft = solver.solve(inputs(PATH, ramp))
    check([draft.levels[z][4] for z in range(H)] == [0, 0, 0, 0, 1, 1, 2, 2],
          f"path levels follow AoM's ramp: {[draft.levels[z][4] for z in range(H)]}")
    check(len(draft.climbs) == 4 and all(c.kind == "ground" for c in draft.climbs) and not draft.flags
          and sum(d.startswith("climb") for d in draft.decisions) == 4,
          "each ramp step is an auto-resolved climb per path column")
    check(draft.climbs[0].record() == "climb 4.5 3.5  4.5 4.5   4.5 3.5  4.5 4.5   0 1  0.34",
          f"a climb runs centre to centre with the narrow half-width: {draft.climbs[0].record()}")
    result, probed, _ = probe_room(draft, PATH)
    check(result.passed and not probed.touches,
          f"ramp climbs touch only their own two cells and connect the path: {result.violations}")

    # A single noisy cell joins its flat neighbours instead of costing four climbs.
    noisy = flat(0.0)
    noisy[2][2] = 0.75
    draft = solver.solve(inputs(OPEN, noisy))
    check(draft.levels[2][2] == 0 and not draft.climbs, "one cell 0.75 off AoM does not become a step")

    # An AoM ladder/vine channel carries a cliff climb; a cliff AoM does not join stays apart.
    cliff = flat(6.0)
    for z in range(H):
        cliff[z][4] = cliff[z][5] = 4.0 if z < 4 else 0.0
    cut = {((4, 3), (4, 4)), ((5, 3), (5, 4))}
    vine = solver.solve(inputs(PATH, cliff, cut=cut, channel={((4, 3), (4, 4))}))
    check(len(vine.climbs) == 1 and vine.climbs[0].kind == "channel" and not vine.flags
          and vine.levels[3][4] == 4 and vine.levels[4][4] == 0,
          f"a channel step is one auto-resolved climb: {[f.line() for f in vine.flags]}")
    result, _, _ = probe_room(vine, PATH, cut={((5, 3), (5, 4))})
    check(result.passed, f"the channel climb connects the two levels: {result.violations}")
    apart = solver.solve(inputs(PATH, cliff, cut=cut))
    check(not apart.climbs and not apart.flags, "a cliff AoM does not join gets no climb")
    result, _, _ = probe_room(apart, PATH, cut=cut)
    check(result.passed and checker.opening_groups(result.openings, "group") == [], "two regions, no openings")

    # Unjoined walkable neighbours on one level are moved apart and listed.
    split = solver.solve(inputs(OPEN, flat(0.0), cut={((x, 3), (x, 4)) for x in range(W)}))
    check(split.levels[3][0] != split.levels[4][0]
          and sum(f.kind == "unjoined-same-level" for f in split.flags) == 1,
          f"a cut through flat ground separates its halves: {[f.line() for f in split.flags]}")

    # AoM ambiguity is the review list.
    ambiguous = solver.solve(inputs(OPEN, flat(0.0), ambiguity={(2, 2): ["mixed cover: 47% ground"]}))
    check([f.line() for f in ambiguous.flags] == ["(2,2) aom-ambiguous: mixed cover: 47% ground"],
          "AoM's ambiguity notes become the cell's review items")

    # Seams: AoM-joined authored neighbours pin the edge, unjoined ones are avoided, an unauthored
    # one is recorded for its own draft, and disagreeing corners are flagged.
    seams = {(x, -1): solver.SeamCell(True, True, 3.0, True) for x in range(W)}
    draft = solver.solve(inputs(OPEN, flat(None), seams=seams))
    check(all(level == 3 for row in draft.levels for level in row) and not draft.climbs,
          "an authored joined seam pins the room's connected floor")
    draft = solver.solve(inputs(OPEN, flat(0.0), seams=seams))
    check(draft.levels[0][0] == 3 and draft.levels[1][0] == 0 and len(draft.climbs) == W
          and all(c.kind == "ground" for c in draft.climbs),
          "a seam three levels off AoM's floor keeps the edge row and climbs down")
    seams = {(-1, z): solver.SeamCell(True, False, 0.0, True) for z in range(H)}
    draft = solver.solve(inputs(OPEN, flat(0.0), seams=seams))
    check(draft.levels[0][0] == 1, "a floor never takes the level of an authored cell AoM does not join")
    seams = {(W, z): solver.SeamCell(True, True, None, False) for z in range(H)}
    draft = solver.solve(inputs(OPEN, flat(0.0), seams=seams))
    check(len(draft.seam_notes) == H and "must meet level 0" in draft.seam_notes[0],
          "an unauthored seam is recorded, not guessed")
    seams = {(-1, z): solver.SeamCell(False, False, 0.0, True, reached=True) for z in range(H)}
    draft = solver.solve(inputs(["#" * W] * H, flat(0.0), seams=seams))
    check(draft.levels[0][0] == 0.5 and draft.levels[0][1] == 0,
          "a blocked edge cell avoids a neighbour's blocked cell its old movement reaches")
    seams = {(-1, 0): solver.SeamCell(True, True, 1.0, True), (0, -1): solver.SeamCell(True, True, 2.0, True)}
    draft = solver.solve(inputs(OPEN, flat(0.0), seams=seams))
    check(any(f.kind == "seam-conflict" for f in draft.flags)
          and any(c.kind == "seam" for c in draft.climbs), "a corner pinned two ways is flagged")

    # A blocked cell an authored neighbour's climb reaches avoids both of its levels.
    draft = solver.solve(inputs(WALL, flat(0.0), reaches={(5, 0): {0.5, 1.0}}))
    check(draft.levels[0][5] == -0.5 and draft.levels[1][5] == 0.5,
          "a wall cell under a neighbour's 0.5/1 climb drops off both levels")
    overlay = checker.Overlay(0x00, root=None, virtual={"virtual/00-00-01.terrain": "\n".join(
        f"level-row {z}  " + " ".join(["0"] * W) for z in range(H)) + "\nclimb 5.5 0.5  5.5 -0.5"
        "   5.5 0.5  5.5 -0.5   0 1  0.34\n"})
    reached = checker.probe(overlay, [], None, [], [], props=False, reach=(0, 0)).reaches
    check(reached == {(5, 7): {0.0, 1.0}}, f"the probe reports a seam climb's reach: {reached}")


def check_movement(check: Checks) -> None:
    # The corridor checker rejects a wide climb that touches a neighbouring cell at its levels.
    steps = [[0.0 if z < 4 else 1.0] * W for z in range(H)]
    draft = solver.solve(inputs(OPEN, steps))
    draft.climbs = [solver.Climb((4, 3), (4, 4), 0.0, 1.0, "ground")]
    result, probed, _ = probe_room(draft, OPEN, cut={((x, 3), (x, 4)) for x in range(W) if x != 4})
    check(result.passed and not probed.touches, f"a narrow climb passes: {result.violations}")
    text = solver.document(0x00, (0, 0), draft).replace("0.34", "0.5")
    overlay = checker.Overlay(0x00, root=None, drafts={(0, 0): text})
    wide = checker.probe(overlay, [(0, 0)], (0, 0), [], [], props=False)
    check({(t[1], t[2]) for t in wide.touches} == {(3, 3), (5, 3), (3, 4), (5, 4), (4, 2), (4, 5)},
          f"a 0.5 half-width corridor touches the cells beside and beyond its two: {wide.touches}")

    # Local reach: openings to an authored neighbour are open or closed, to an unauthored one
    # pending; joined cells the floor leaves unconnected are a split.
    neighbour = "\n".join(f"level-row {z}  " + " ".join(["0"] * W) for z in range(H)) + "\n"
    draft = solver.solve(inputs(OPEN, flat(0.0)))
    result, _, _ = probe_room(draft, OPEN, {(1, 0): (neighbour, OPEN)})
    statuses = {o.side: o.status for o in result.openings}
    check(result.passed and statuses == {"east": "open"}
          and checker.opening_groups(result.openings, "group") == [["east[0..7]"]],
          f"an east seam to a level-0 neighbour is one open opening: {statuses} {result.violations}")
    result, _, _ = probe_room(draft, OPEN, {(0, 1): (None, OPEN)})
    check(result.passed and [(o.side, o.status) for o in result.openings] == [("south", "pending")],
          "a seam AoM joins into an unauthored room is a pending opening")
    result, _, _ = probe_room(draft, OPEN, {(1, 0): (neighbour.replace(" 0", " 2"), OPEN)})
    check(not result.passed and any("not crossable" in v for v in result.violations),
          "a seam AoM joins but the levels refuse is a violation")
    split = solver.solve(inputs(OPEN, flat(0.0)))
    split.levels[3] = [5.0] * W
    result, _, _ = probe_room(split, OPEN)
    check(any("does not connect" in v for v in result.violations),
          "a walkable row raised out of reach splits AoM's joined region")
    leak = solver.solve(inputs(WALL, flat(0.0)))
    leak.levels[2][5] = 0.0
    result, _, _ = probe_room(leak, WALL)
    check(result.passed, f"a marked blocked cell on its neighbours' level is not ground: {result.violations}")
    leak.blocked[2][5] = False
    result, _, _ = probe_room(leak, WALL)
    check(any("blocked cell (5,2)" in v for v in result.violations)
          and any("joins 2 walkable regions" in v for v in result.violations)
          and any("(5,2) is blocked but its floor is ground" in v for v in result.violations),
          f"an unmarked blocked cell on its neighbours' level is entered and joins two regions: "
          f"{result.violations}")

    # A map-space support crossing the room overrides part of a cell, which the check reports.
    draft = solver.solve(inputs(WALL, flat(0.0)))
    supported = {"virtual/00-map.terrain": "support ledge level=4 wall=$51 projection=world  1 1  2 1  2 2  1 2\n"}
    overlay = checker.Overlay(0x00, root=None, drafts={(0, 0): solver.document(0x00, (0, 0), draft)}, virtual=supported)
    probed = checker.probe(overlay, [(0, 0)], (0, 0), checker.lattice_points((0, 0)), [], props=False)
    result = checker.evaluate((0, 0), lambda cell: False, lambda a, b: None, overlay.authored(), probed,
                              draft.levels)
    check(sum("support overrides" in v for v in result.violations) == 4,
          f"a one-cell support square overrides the four cells its closed outline touches: {result.violations}")

    # Batch order drafts outward from authored rooms.
    check(cli.dependency_order([(2, 0), (1, 0)], {(0, 0)}, (16, 16)) == [(1, 0), (2, 0)],
          "the room beside authored terrain is drafted first")
    hidden = checker.Overlay(0x00, root=None, hidden={"00-00-00.terrain"})
    check(hidden.authored() == set(), "a hidden or absent room is not authored")
    other_map = {"virtual/0e-01-00.terrain": "level-row 0  0 0 0 0 0 0 0 0 0 0\n"}
    check(checker.Overlay(0x00, root=None, virtual=other_map).authored() == set()
          and checker.Overlay(0x0E, root=None, virtual=other_map).authored() == {(1, 0)}
          and checker.room_name(0x0E, (1, 0)) == "0e-01-00.terrain",
          "an overlay authors only its own map's rooms")


def run() -> int:
    check = Checks()
    check_classes(check)
    check_solver(check)
    check_movement(check)
    print(f"room draft selftest: {check.count}/{check.count} checks passed (AoM classes, joins, "
          f"channels, blocked levels, ramps, seams, corridor touch, openings, reach, order)")
    return 0

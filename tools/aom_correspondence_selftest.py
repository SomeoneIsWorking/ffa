"""ROM- and cache-free checks of the correspondence census on synthetic FFA loads and AoM links.

Run through `tools/aom_correspondence.py --selftest`.
"""

from __future__ import annotations

import aom_correspondence as census
import aom_world_cache as cache


class Checks:
    def __init__(self) -> None:
        self.count = 0

    def __call__(self, condition: bool, what: str) -> None:
        self.count += 1
        if not condition:
            raise AssertionError(what)


def aom_room(room, cells=(10, 8), boxes=()):
    return {"room": list(room), "cells": list(cells), "collision": "placed",
            "boxes": [[name, x0, z0, x1, z1, [list(jump) for jump in jumps]]
                      for name, (x0, z0, x1, z1), jumps in boxes]}


def world() -> census.Census:
    # FFA: map $00 rooms (0,0) (1,0); a cave map $05 of three rooms in a column; map $01's arena
    # pair (0,7)/(1,7); room 05(3,3) nothing reaches.
    ffa = census.FfaWorld("\n".join([
        "map 00 2 1", "room 00 0 0", "room 00 1 0",
        "map 05 4 4", "room 05 0 0", "room 05 0 1", "room 05 0 2", "room 05 3 3",
        "map 01 2 8", "room 01 0 7", "room 01 1 7",
        # 00(1,0) c(4,2) -> 05(0,0), landing 1.2 cells off AoM's; 05(0,0) c(5,7) back.
        "load 00 1 0 touch 4 2 05 0 0 5 6.8",
        "load 05 0 0 touch 5 7 00 1 0 4.5 3",
        # 05(0,2) c(5,0) leads out to 00(0,0) where AoM has no box: no evidence through it.
        "load 05 0 2 touch 5 0 00 0 0 1 1",
        # 00(0,0) c(7,2) -> 01(1,7), arriving two rows above AoM's arena walkway.
        "load 00 0 0 touch 7 2 01 1 7 8.5 3.5",
        "load 01 1 7 touch 8 2 00 0 0 7.5 3",
        # A load into map $00 from the arena: map $00 takes no door window.
        "load 01 0 7 touch 1 0 00 1 0 2 2",
    ]))
    aom = census.AomWorld({
        0: {"map": 0, "rooms": [
            aom_room((0, 0), boxes=[("in_01", (7, 2, 8, 3), [(23, 5, 0, 18.5, 5.5)])]),
            aom_room((1, 0), boxes=[("in_1", (4, 2, 5, 3), [(7, 0, 0, 6.2, 6.8)])])]},
        7: {"map": 7, "rooms": [
            aom_room((0, 0), (11, 9), [("out", (5, 7, 6, 8), [(0, 1, 0, 4.5, 3.0)])]),
            aom_room((0, 1), (11, 9)), aom_room((0, 2), (11, 9))]},
        23: {"map": 23, "rooms": [
            aom_room((5, 0), (20, 8), [("out_01", (18, 4, 19, 5), [(0, 0, 0, 7.5, 3.0)]),
                                       ("in_1", (1, 4, 2, 5), [(0, 1, 0, 2.0, 2.0)])])]},
    })

    def shape(ffa_map, room, source):
        return 70 if (ffa_map, room) in ((1, (0, 7)), (5, (0, 1)), (5, (0, 2))) else 40

    return census.Census(ffa, aom, shape).run()


def run() -> int:
    check = Checks()
    result = world()
    check(result.anchor_touches == 2 and result.anchor_hits == 2, "both map-$00 touch loads sit on M0000 boxes")
    check([c.source.key() for c in result.best(0, (1, 0))] == [(0, (1, 0), (0, 0))],
          "map $00 keeps its grid identity and takes no door window")
    cave = result.best(5, (0, 0))
    check(len(cave) == 1 and cave[0].source.key() == (7, (0, 0), (0, 0)) and cave[0].confidence == "proven"
          and "round trip" in cave[0].evidence[0],
          "a door whose return load sits on the box back is proven, offset refined past the landing estimate")
    middle, far = result.best(5, (0, 1)), result.best(5, (0, 2))
    check(middle and middle[0].source.key() == (7, (0, 1), (0, 0)) and middle[0].confidence == "likely",
          "a neighbour continues into the next AoM room at the same offset; no door, so shape decides")
    check(not far, "a continuation whose own touch load misses every box is not taken")
    check(not result.best(5, (3, 3)), "a room nothing reaches has no window")
    arena = result.best(1, (1, 7))
    check(arena and arena[0].source.key() == (23, (5, 0), (10, 2)) and arena[0].confidence == "proven",
          "the 20x8 arena's east half is FFA (1,7), two rows down from AoM's door row")
    west = result.best(1, (0, 7))
    check(not west, "the arena's west half is not continued into FFA (0,7): its touch c(1,0) misses AoM's "
                    "in_1 two rows down, as in the real Kraken arena")
    text = census.document(result)
    check("| $05 | 4 | 1 | 1 | 2 |" in text and "No evidence: (0,2) (3,3)" in text and "| $01 | 2 | 1 | 0 | 1 |" in text,
          "the table counts proven, likely and none per map and lists the rooms without evidence")
    try:
        census.FfaWorld("error 07 no header")
    except census.CensusError:
        check.count += 1
    else:
        raise AssertionError("a map the decoders refuse was accepted")
    check(cache.RoomSource(23, (5, 0), (10, 2)).label() == "M0023 (5,0) +(10,2)", "a window labels its offset")
    print(f"aom correspondence selftest: {check.count}/{check.count} checks passed (anchor, round-trip doors, "
          f"offset refinement, continuations, wide rooms, closed anchor map, table)")
    return 0

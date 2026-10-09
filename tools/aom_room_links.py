"""AoM's room exits, read from a room script (`sk1/M####_XX_YY.lua`) in the player's archive.

    uv run --frozen python tools/aom_room_links.py --selftest

A room script declares event boxes and the functions they run: `EvBoxOne("in_1", x, z)` runs
`function in_1()` when the player enters the box, and that function's `mapjump(map, x, y, px, pz,
dir)` (or `mapjumpY(map, x, y, px, py, pz, dir)`, or the engine's `MapJump(map, x, y, px, py, pz,
dir)`) loads AoM room (x, y) of map M#### with the player at room-local (px, pz) map units. sk1.lua
defines the boxes in room-local cells of 30 units (`_chipBoxX/Z`): EvBoxOne and EvBoxOneY cover
[x, x+1] x [z, z+1], EvBoxOneWH [x, x+w] x [z, z+h], EvBoxOneWall [x, x+1] x [z, z+2]; a direct
`AddEventBox(name, x0, y0, z0, x1, y1, z1, flags)` gives its corners in room-local units.

Only literal arithmetic is read; a box or jump whose operands name a variable is skipped, and a
commented-out box (`--`, `--[[ ]]`) is not a box. Offline maintainer use; the product never reads
AoM data.
"""

from __future__ import annotations

import argparse
import ast
import operator
import re
import sys

UNITS_PER_CELL = 30.0
BOX_CALL = re.compile(r"\b(EvBoxOne|EvBoxOneY|EvBoxOneWH|EvBoxOneWall|AddEventBox)\s*\(\s*\"([^\"]*)\"\s*,([^()]*)\)")
JUMP_CALL = re.compile(r"\b(mapjump|mapjumpY|MapJump)\s*\(([^()]*(?:\([^()]*\)[^()]*)*)\)")
FUNCTION = re.compile(r"^\s*function\s+([A-Za-z_][A-Za-z0-9_]*)\s*\(", re.MULTILINE)
# Positional operands per jump form: (map, room x, room y, local x, local z).
JUMP_OPERANDS = {"mapjump": (0, 1, 2, 3, 4), "mapjumpY": (0, 1, 2, 3, 5), "MapJump": (0, 1, 2, 3, 5)}
OPERATORS = {ast.Add: operator.add, ast.Sub: operator.sub, ast.Mult: operator.mul, ast.Div: operator.truediv}


class Box:
    """One event box in room-local cells."""

    __slots__ = ("name", "x0", "z0", "x1", "z1")

    def __init__(self, name: str, x0: float, z0: float, x1: float, z1: float) -> None:
        self.name, self.x0, self.z0, self.x1, self.z1 = name, x0, z0, x1, z1

    def distance(self, x: float, z: float) -> float:
        """How far the point lies outside the box, in cells (0 inside)."""
        dx = max(self.x0 - x, 0.0, x - self.x1)
        dz = max(self.z0 - z, 0.0, z - self.z1)
        return (dx * dx + dz * dz) ** 0.5

    def as_list(self) -> list:
        return [self.name, self.x0, self.z0, self.x1, self.z1]


class Jump:
    """A room load: AoM map, room and the room-local landing cell."""

    __slots__ = ("map", "room", "x", "z")

    def __init__(self, aom_map: int, room: tuple[int, int], x: float, z: float) -> None:
        self.map, self.room, self.x, self.z = aom_map, room, x, z

    def as_list(self) -> list:
        return [self.map, self.room[0], self.room[1], self.x, self.z]


def strip_comments(text: str) -> str:
    text = re.sub(r"--\[(=*)\[.*?\]\1\]", "", text, flags=re.DOTALL)
    return re.sub(r"--[^\n]*", "", text)


def literal(text: str) -> float | None:
    """A numeric literal or + - * / arithmetic of literals; None for anything else."""
    try:
        tree = ast.parse(text.strip(), mode="eval").body
    except SyntaxError:
        return None

    def value(node):
        if isinstance(node, ast.Constant) and isinstance(node.value, (int, float)):
            return float(node.value)
        if isinstance(node, ast.UnaryOp) and isinstance(node.op, (ast.USub, ast.UAdd)):
            inner = value(node.operand)
            return None if inner is None else (-inner if isinstance(node.op, ast.USub) else inner)
        if isinstance(node, ast.BinOp) and type(node.op) in OPERATORS:
            left, right = value(node.left), value(node.right)
            if left is None or right is None or (isinstance(node.op, ast.Div) and right == 0):
                return None
            return OPERATORS[type(node.op)](left, right)
        return None

    return value(tree)


def operands(text: str) -> list[float | None]:
    return [literal(part) for part in text.split(",")] if text.strip() else []


def boxes(text: str) -> list[Box]:
    result = []
    for kind, name, rest in BOX_CALL.findall(strip_comments(text)):
        values = operands(rest)
        if len(values) < 2 or None in values[:2]:
            continue
        if kind == "AddEventBox":
            # AddEventBox(name, x0, y0, z0, x1, y1, z1, flags) in room-local units.
            if len(values) < 6 or None in (values[0], values[2], values[3], values[5]):
                continue
            result.append(Box(name, values[0] / UNITS_PER_CELL, values[2] / UNITS_PER_CELL,
                              values[3] / UNITS_PER_CELL, values[5] / UNITS_PER_CELL))
            continue
        x, z = values[0], values[1]
        if kind == "EvBoxOneWH":
            if len(values) < 4 or None in values[2:4]:
                continue
            result.append(Box(name, x, z, x + values[2], z + values[3]))
        else:
            result.append(Box(name, x, z, x + 1.0, z + (2.0 if kind == "EvBoxOneWall" else 1.0)))
    return result


def functions(text: str) -> dict[str, list[Jump]]:
    """{function name: its literal room loads}, a function running to the next `function`."""
    text = strip_comments(text)
    starts = [(match.start(), match.group(1)) for match in FUNCTION.finditer(text)]
    result: dict[str, list[Jump]] = {}
    for index, (start, name) in enumerate(starts):
        end = starts[index + 1][0] if index + 1 < len(starts) else len(text)
        jumps = result.setdefault(name, [])
        for kind, rest in JUMP_CALL.findall(text[start:end]):
            values = operands(rest)
            picks = JUMP_OPERANDS[kind]
            if len(values) <= max(picks) or any(values[i] is None for i in picks):
                continue
            aom_map, room_x, room_y, x, z = (values[i] for i in picks)
            jumps.append(Jump(int(aom_map), (int(room_x), int(room_y)), x / UNITS_PER_CELL, z / UNITS_PER_CELL))
    return result


def room_links(text: str) -> list[tuple[Box, list[Jump]]]:
    """Every literal event box with the room loads its function makes (possibly none)."""
    handlers = functions(text)
    return [(box, handlers.get(box.name, [])) for box in boxes(text)]


def selftest() -> int:
    checks = 0

    def check(condition: bool, what: str) -> None:
        nonlocal checks
        checks += 1
        if not condition:
            raise AssertionError(what)

    script = """--[[ header ]]
EvBoxOne("in_01",7,2)
EvBoxOne( "in_02", 6, 5.4 );
--EvBoxOne("in_03",1,1)
EvBoxOneWH("wide",2,3,4,1)
EvBoxOne("var",px,1)
AddEventBox("up_01", 7.7*30, 0, 5.7*30, 9*30, 1*30, 7*30, 0);
function in_01()
    mapjump(23,5,0,300+255,165,2)
end
function in_02()
    if scflag == 1 then mapjumpY(24,9,5,225,0,45,3) end
end
function wide()
    MapJump(0, 9-5, 6-4, 195, 0, 90, 2)
end
"""
    links = {box.name: (box, jumps) for box, jumps in room_links(script)}
    check(sorted(links) == ["in_01", "in_02", "up_01", "wide"],
          "literal boxes are read; comments and variables are not")
    check([round(v, 6) for v in links["up_01"][0].as_list()[1:]] == [7.7, 5.7, 9.0, 7.0],
          "a direct AddEventBox gives its corners in room-local units")
    box, jumps = links["in_01"]
    check((box.x0, box.z0, box.x1, box.z1) == (7.0, 2.0, 8.0, 3.0), "EvBoxOne covers one cell")
    check(len(jumps) == 1 and jumps[0].map == 23 and jumps[0].room == (5, 0)
          and (jumps[0].x, jumps[0].z) == (18.5, 5.5), "mapjump lands at room-local cells")
    check(links["in_02"][1][0].as_list() == [24, 9, 5, 7.5, 1.5], "mapjumpY skips its height operand")
    check(links["wide"][0].as_list() == ["wide", 2.0, 3.0, 6.0, 4.0]
          and links["wide"][1][0].room == (4, 2), "EvBoxOneWH and MapJump arithmetic")
    check(links["in_01"][0].distance(7.5, 2.5) == 0.0 and abs(links["in_01"][0].distance(9.0, 2.5) - 1.0) < 1e-9,
          "box distance is zero inside and the gap outside")
    print(f"aom room links selftest: {checks}/{checks} checks passed (boxes, jumps, comments, arithmetic)")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--selftest", action="store_true")
    args = parser.parse_args()
    if args.selftest:
        return selftest()
    parser.error("this module is read by tools/aom_world_import.py; only --selftest runs here")
    return 2


if __name__ == "__main__":
    raise SystemExit(main())

"""The scenes of the comparison: every room, with the pictures of it and, where both players came by, both films of it."""

from __future__ import annotations

import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
PLACES = {"00": "the land", "01": "gardens, caves and heights", "0E": "towns and ruins", "0F": "the coast, the tower and the castle"}

# Our two games, and Adventures of Mana for a third opinion.
PICTURED = ("original", "ours", "aom")

Moment = tuple[float, str, str]
Visit = tuple[float, float]


def visits_of(moments: list[Moment], end: float) -> dict[str, list[Visit]]:
    """When each room was entered and left."""
    entered = [(at, what) for at, kind, what in moments if kind == "room"] + [(end, "")]
    visits: dict[str, list[Visit]] = {}
    for (at, room), (left, _) in zip(entered, entered[1:]):
        visits.setdefault(room, []).append((round(at, 2), round(left, 2)))
    return visits


def dungeon_names() -> dict[str, str]:
    names = {}
    for path in (ROOT / "data" / "diorama" / "dungeons").glob("*.dungeon"):
        for map_id, x, z in re.findall(r"^room (\w\w) (\d+),(\d+)", path.read_text(), re.M):
            names[f"{map_id.upper()}({x},{z})"] = path.stem.replace("-", " ")
    return names


def long(visit: Visit) -> float:
    return visit[1] - visit[0]


def best(room: str, sides: list[dict[str, list[Visit]]], pairs: list[tuple[Moment, Moment]]) -> list[Visit | None]:
    """The visit both paid at the same point of the story, the longest such; else the longest of each."""
    met = []
    for first, second in pairs:
        if first[1] == "room" and first[2] == room:
            both = [next((visit for visit in side[room] if abs(visit[0] - moment[0]) < 0.02), None)
                    for side, moment in zip(sides, (first, second))]
            if all(both):
                met.append(both)
    if met:
        return max(met, key=lambda both: min(map(long, both)))
    return [max(side[room], key=long) if room in side else None for side in sides]


def scenes(folder: Path, sides: list[dict[str, list[Visit]]], pairs: list[tuple[Moment, Moment]]) -> list[dict]:
    """Every room of our game or of either film, in the order of our story, those nobody enters last."""
    pictures = [{path.stem for path in (folder / "rooms" / side).glob("*.png")} for side in PICTURED]
    names, found = dungeon_names(), []
    rooms = {re.sub(r"(\w+)-(\d+)-(\d+)", r"\1(\2,\3)", stem) for stem in pictures[1]} | set(sides[0]) | set(sides[1])
    for room in rooms:
        stem = re.sub(r"\((\d+),(\d+)\)", r"-\1-\2", room)
        # The title, the overview and the ending are pictures, no rooms.
        if stem not in pictures[0]:
            continue
        found.append({"room": room, "place": names.get(room) or PLACES.get(room[:2], "elsewhere"),
                      "pictures": [f"rooms/{side}/{stem}.png" if stem in have else None
                                   for side, have in zip(PICTURED, pictures)],
                      "visits": best(room, sides, pairs)})

    def order(scene: dict) -> tuple:
        ours, original = scene["visits"][1], scene["visits"][0]
        first = sides[1][scene["room"]][0][0] if ours else None
        map_id, x, z = re.match(r"(\w+)\((\d+),(\d+)\)", scene["room"]).groups()
        return (first is None, first or 0, original is None, map_id, int(z), int(x))
    return sorted(found, key=order)

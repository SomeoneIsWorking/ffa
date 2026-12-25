#!/usr/bin/env python3
"""Cut the boss fights out of the original's log for tools/story/duel.lua.

    python3 tools/compare/duels.py FIGHTS.tsv OUT_DIR

FIGHTS.tsv is what `ffa-original-film --fights` writes. One file a fight: a line of what the hero brought, then one a tick of FFA's
own clock (wRndState0, which every tick moves): keys, the hero's x and y, both healths, the random state and the
place of the boss's first part.
"""
import sys
from pathlib import Path

ORDER = (16, 16, 1, 0, 3, 2, 4, 18, 6, 5, 7, 8, 9, 10, 11, 19, 12, 13, 20, 15, 14, 17)  # the bosses as the run meets them
PLAYER, BOSS = 4 * 16, 7 * 16


def main() -> int:
    source, out = Path(sys.argv[1]), Path(sys.argv[2])
    fights, before = [], 0
    for line in source.open():
        cells = line.rstrip("\n").split("\t")
        if cells[1] != "fight":
            continue
        boss = int.from_bytes(bytes.fromhex(cells[12]), "little")
        if not 0 < boss < 0x8000:
            before = 0
            continue
        if before == 0 or boss > before:
            fights.append([])
        before = boss
        fights[-1].append((cells, boss))
    fights = [fight for fight in fights if len(fight) > 100 and fight[0][0][5] != "20"]
    assert len(fights) == len(ORDER), f"{len(fights)} fights"
    for number, (fight, boss_id) in enumerate(zip(fights, ORDER), 1):
        first, health = fight[0]
        stats, gear = bytes.fromhex(first[10]), bytes.fromhex(first[9])
        word = lambda at: stats[at] | stats[at + 1] << 8
        head = [boss_id, int(first[5], 16), int(first[6], 16), int(first[7], 16), health, word(0), word(2), word(4), word(6),
                stats[8], *stats[15:19], int(first[8], 16), gear[0], gear[1], gear[3]]
        rows, clock = [], None
        for cells, boss in fight:
            random = bytes.fromhex(cells[4])
            if random[0] == clock:
                continue
            clock = random[0]
            objects, hp = bytes.fromhex(cells[11]), bytes.fromhex(cells[10])
            hero, head_of = objects[PLAYER:PLAYER + 16], objects[BOSS:BOSS + 16]
            rows.append([int(cells[2], 16), hero[5], hero[4], hero[0], hp[0] | hp[1] << 8, boss, random[0], random[1], int(cells[3], 16),
                         int(cells[8], 16), bytes.fromhex(cells[9])[0], head_of[5], head_of[4]])
        path = out / f"{number:02d}.txt"
        path.write_text("\n".join(" ".join(map(str, row)) for row in [head, *rows]) + "\n")
        print(number, "boss", boss_id, len(rows), "ticks of", len(fight), "frames")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

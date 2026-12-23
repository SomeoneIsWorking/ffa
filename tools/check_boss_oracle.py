#!/usr/bin/env python3
"""Compare the byte-identical guest bossUpdate with the shipping LÖVE boss runtime.

The guest leg is build/ffa-guest-routine-oracle: it boots the ROM, clears the object tables, spawns each of
the 21 bosses through spawnBoss_trampoline and calls bossUpdate once a tick, with one ordinary hit and one
deadly one put where processHitBoss puts them. The native leg is love/oracle/boss.lua over the shipping
owners. Compared every tick: whether the boss is there, its HP, the random state, the projectiles and scripts
it asked for, and the direction and raw X/Y of every one of its objects.
"""

from __future__ import annotations

import json
import pathlib
import shutil
import subprocess
import sys

REPO = pathlib.Path(__file__).resolve().parents[1]
EXECUTABLE = REPO / "build" / "ffa-guest-routine-oracle"
SCRATCH = REPO / "scratch" / "tests" / "boss-oracle"
BOSSES, TICKS, HIT_TICK, HIT_DAMAGE, KILL_TICK = 21, 1500, 300, 7, 900
FIRST_OBJECT, OBJECT_BYTES, OBJECTS = 7, 16, 13
ROW_BYTES, TABLE_OFFSET, NO_PROJECTILE = 24, 4 * 0x4000 - 0x4000 + 0x4739, 0xFF


def guest_commands() -> str:
    lines = ["frames 900",
             "stub bossLoadTiles spawnProjectile_trampoline runScriptByIndex playSFX",
             "expect spawnProjectile_trampoline", "expect runScriptByIndex", "save"]
    for boss in range(BOSSES):
        lines += ["load", "call initNpcRuntimeData", "call initProjectileRuntimeData", "call initObjects",
                  "call bossClearObjectsTracking", f"poke wRndState0 {boss:02x} 00",
                  f"call spawnBoss_trampoline a={boss:x}", "counts discard"]
        for tick in range(TICKS):
            if tick in (HIT_TICK, KILL_TICK):
                damage = 0x8000 | (HIT_DAMAGE if tick == HIT_TICK else 0x7FFF)
                lines += [f"poke wDamageDoneToBoss {damage & 0xFF:02x} {damage >> 8:02x}", "poke wBossIframes 18"]
            lines += ["call bossUpdate", "dump first wBossFirstObjectID 1", "dump hp wCurrentBossHP 2",
                      "dump random wRndState0 2", "counts asked",
                      f"dump objects wObjectRuntimeData.npc1 {OBJECTS * OBJECT_BYTES}"]
    return "\n".join(lines) + "\n"


def guest_rows(output: str, counts: list[int], shoots: list[bool]) -> list[str]:
    rows: list[str] = []
    boss, tick, shots, scripts, seen = -1, 0, 0, 0, {}
    for line in output.splitlines():
        if not line.startswith("{"):
            continue
        record = json.loads(line)
        label = record["label"]
        if label == "discard":
            boss, tick, shots, scripts, seen = boss + 1, 0, 0, 0, {}
        elif label == "asked":
            # A row with no projectile still calls spawnProjectile, which returns at once on $ff.
            shots += record["counts"]["2bec"] if shoots[boss] else 0
            scripts += record["counts"]["31ad"]
        elif label != "objects":
            seen[label] = record["bytes"]
        else:
            gone = seen["first"][0] == 0xFF
            hp = seen["hp"][0] + 0x100 * seen["hp"][1]
            # bossTakeDamage leaves a killed boss's HP below zero; nothing reads it again.
            hp = 0 if gone or hp >= 0x8000 else hp
            fields = [boss, tick, int(gone), hp, *seen["random"], shots, scripts]
            if not gone:
                for index in range(counts[boss]):
                    at = record["bytes"][index * OBJECT_BYTES:(index + 1) * OBJECT_BYTES]
                    fields.append(f"{at[0]}:{at[5]},{at[4]}")
            rows.append(" ".join(str(field) for field in fields))
            tick += 1
    return rows


def main() -> int:
    if not EXECUTABLE.is_file():
        print(f"boss oracle: build {EXECUTABLE.name} first", file=sys.stderr)
        return 1
    SCRATCH.mkdir(parents=True, exist_ok=True)
    commands = SCRATCH / "commands.txt"
    commands.write_text(guest_commands(), encoding="utf-8")
    rom = (REPO / "third_party" / "FFA-Disassembly" / "rom.gb").read_bytes()
    rows = [rom[TABLE_OFFSET + boss * ROW_BYTES:][:ROW_BYTES] for boss in range(BOSSES)]
    guest = subprocess.run([EXECUTABLE, "--project-dir", REPO, "--commands", commands], cwd=REPO, check=True,
                           stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True).stdout
    native = subprocess.run([shutil.which("luajit") or "luajit", "love/oracle/boss.lua", str(TICKS),
                             str(HIT_TICK), str(HIT_DAMAGE), str(KILL_TICK)], cwd=REPO, check=True,
                            stdout=subprocess.PIPE, text=True).stdout.splitlines()
    expected = guest_rows(guest, [row[4] for row in rows], [row[5] != NO_PROJECTILE for row in rows])
    if len(expected) != BOSSES * TICKS or len(native) != len(expected):
        print(f"boss oracle: {len(expected)} guest and {len(native)} native ticks, not {BOSSES * TICKS}",
              file=sys.stderr)
        return 1
    failed: set[str] = set()
    for guest_row, native_row in zip(expected, native):
        boss = guest_row.split()[0]
        if guest_row != native_row and boss not in failed:
            failed.add(boss)
            print(f"boss {boss} first differs:\n  guest  {guest_row}\n  native {native_row}", file=sys.stderr)
    if failed:
        return 1
    print(f"boss oracle: {BOSSES} bosses over {TICKS} ticks each agree with bossUpdate on HP, random state, "
          "projectiles, scripts and every object's direction and place")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

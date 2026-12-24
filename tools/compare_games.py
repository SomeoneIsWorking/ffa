#!/usr/bin/env python3
"""Line up the films of the original and of our game and make the page that shows them side by side (plan 0196).

    python3 tools/compare_games.py [--clip MINUTE:SECONDS]

Needs tools/film_original.py's and tools/film_story.py's output in env-assets/compare. Writes index.html there, to be opened in a
browser: the original on one side, ours on the other, one slider over the whole game, or scene by scene with
tools/compare_rooms.py's pictures. --clip also cuts a short film of both.
"""

from __future__ import annotations

import argparse
import json
import subprocess
from pathlib import Path

from compare.scenes import scenes, visits_of

ROOT = Path(__file__).resolve().parents[1]
FOLDER = ROOT / "env-assets" / "compare"
PAGE = ROOT / "tools" / "compare" / "viewer.html"
TICKS_PER_SECOND = 59.7275
# What a moment is worth for the match: rooms are entered again and again, a story flag is set for the first time once.
# Byte 00 holds what a room does for the moment (its enemies are beaten, its door is open), so those come again and again too.
WORTH = {"flag": 12, "sign": 1, "room": 1}
LEAST_SECONDS = 2.0
TITLE = "07(1,1)"

Moment = tuple[float, str, str]  # seconds, kind, what


def read_log(path: Path) -> list[Moment]:
    moments = []
    for line in path.read_text().splitlines():
        tick, kind, what = line.split("\t")
        moments.append((int(tick), kind, what))
    return moments


def seconds(moments: list[Moment], first: float = 0, after: float = 0) -> list[Moment]:
    return [((tick - first) / TICKS_PER_SECOND + after, kind, what) for tick, kind, what in moments]


def our_story(folder: Path) -> tuple[list[Moment], list[Path]]:
    moments, films, after = [], [], 0.0
    for log in sorted(folder.glob("[0-9][0-9].log")):
        film = log.with_suffix(".mp4")
        if not film.exists():
            break
        chapter = read_log(log)
        moments += seconds(chapter, chapter[0][0], after)
        after += (chapter[-1][0] - chapter[0][0]) / TICKS_PER_SECOND
        films.append(film)
    return moments, films


def shared_kinds(moments: list[Moment]) -> list[Moment]:
    """The moments both games know; a flag counts when it is first set."""
    # Before its title screen the original's memory holds noise.
    title = next((index for index, moment in enumerate(moments) if moment[2] == TITLE), 0)
    seen, kept, room = set(), [], None
    for at, kind, what in moments[title:]:
        moment = (at, kind, what)
        if kind == "flag" and what.startswith("00."):
            moment = (at, "sign", what)
        elif kind == "flag":
            if what in seen:
                continue
            seen.add(what)
        elif kind == "room":
            # The original's title screen is a room of its own; our films enter a chapter's first room anew.
            if what == room or what in (TITLE, "00(0,0)"):
                continue
            room = what
        else:
            continue
        kept.append(moment)
    return kept


def match(one: list[Moment], other: list[Moment]) -> list[tuple[Moment, Moment]]:
    """The heaviest common subsequence of the two games' moments."""
    width = len(other) + 1
    best = [[0] * width]
    for first in one:
        above, row = best[-1], [0] * width
        for index, second in enumerate(other, 1):
            row[index] = max(above[index], row[index - 1])
            if first[1:] == second[1:]:
                row[index] = max(row[index], above[index - 1] + WORTH[first[1]])
        best.append(row)
    pairs, i, j = [], len(one), len(other)
    while i and j:
        if best[i][j] == best[i - 1][j]:
            i -= 1
        elif best[i][j] == best[i][j - 1]:
            j -= 1
        else:
            i, j = i - 1, j - 1
            pairs.append((one[i], other[j]))
    return pairs[::-1]


def thinned(pairs: list[tuple[Moment, Moment]]) -> list[list]:
    """Moments a breath apart become one, so neither side stops all the time; what the story turns on stays."""
    points = [[0.0, 0.0, "New Game"]]
    for first, second in pairs:
        near = min(first[0] - points[-1][0], second[0] - points[-1][1]) < LEAST_SECONDS
        if near and first[1] != "flag":
            continue
        name = f"flag {first[2]}" if first[1] == "flag" else first[2]
        points.append([round(first[0], 2), round(second[0], 2), name])
    return points


def for_browsers(film: Path) -> Path:
    """The film in a form every browser shows: a Chromium without H.264 keeps an MP4 black."""
    shown = film.with_suffix(".webm")
    if not shown.exists() or shown.stat().st_mtime < film.stat().st_mtime:
        part = film.with_suffix(".part.webm")
        subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", str(film), "-c:v", "libvpx-vp9", "-deadline", "realtime",
                        "-cpu-used", "7", "-row-mt", "1", "-threads", "3", "-crf", "31", "-b:v", "0", "-g", "30", str(part)], check=True)
        part.rename(shown)
    return shown


def join(films: list[Path], out: Path) -> None:
    listing = out.with_suffix(".txt")
    listing.write_text("".join(f"file '{film}'\n" for film in films))
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "concat", "-safe", "0", "-i", str(listing), "-c", "copy", str(out)], check=True)
    listing.unlink()


def length(film: Path) -> float:
    shown = subprocess.run(["ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", str(film)],
                           capture_output=True, text=True, check=True)
    return float(shown.stdout)


def clip(points: list[list], minute: float, long: float, out: Path) -> None:
    """A film of both from a shared moment on; the side that is there first holds its last picture."""
    start = max((index for index, point in enumerate(points) if point[1] <= minute * 60), default=0)
    parts, shown = [], 0.0
    index = start
    while index + 1 < len(points) and shown < long:
        spans = [points[index + 1][side] - points[index][side] for side in (0, 1)]
        whole = max(spans)
        parts.append((points[index], spans, whole))
        shown, index = shown + whole, index + 1
    command, graph = ["ffmpeg", "-v", "error", "-y"], []
    for at, (point, spans, whole) in enumerate(parts):
        for side, film in enumerate(("original/film.mp4", "ours.webm")):
            command += ["-ss", f"{point[side]:.2f}", "-t", f"{max(spans[side], 0.1):.2f}", "-i", str(FOLDER / film)]
            size = "500:450:flags=neighbor" if side == 0 else "800:450"
            graph.append(f"[{at * 2 + side}:v]fps=15,scale={size},setsar=1,tpad=stop_mode=clone:stop_duration={whole:.2f},"
                         f"trim=0:{whole:.2f},setpts=PTS-STARTPTS[p{at}s{side}]")
        graph.append(f"[p{at}s0][p{at}s1]hstack[p{at}]")
    graph.append("".join(f"[p{at}]" for at in range(len(parts))) + f"concat=n={len(parts)}:v=1[out]")
    command += ["-filter_complex", ";".join(graph), "-map", "[out]", "-t", str(long), "-c:v", "libx264", "-crf", "24",
                "-pix_fmt", "yuv420p", "-movflags", "+faststart", "-threads", "4", str(out)]
    subprocess.run(command, check=True)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--clip", help="MINUTE:SECONDS, by our game's clock")
    args = parser.parse_args()
    original = seconds(read_log(FOLDER / "original" / "film.log"))
    ours, films = our_story(FOLDER / "ours")
    pairs = match(shared_kinds(original), shared_kinds(ours))
    points = thinned(pairs)
    join([for_browsers(film) for film in films], FOLDER / "ours.webm")
    points.append([length(for_browsers(FOLDER / "original" / "film.mp4")), length(FOLDER / "ours.webm"), "The End"])
    listed = scenes(FOLDER, [visits_of(side, points[-1][index]) for index, side in enumerate((original, ours))], pairs)
    story = {
        "scenes": listed,
        "points": points,
        "chapters": [[round(at, 2), what.split(" ", 1)[1]] for at, kind, what in ours if kind == "chapter"],
        "rooms": [[[round(at, 2), what] for at, kind, what in side if kind == "room"] for side in (original, ours)],
        "helps": [round(at, 2) for at, kind, _ in ours if kind == "help"],
    }
    page = PAGE.read_text().replace("/*STORY*/null", json.dumps(story, separators=(",", ":")))
    (FOLDER / "index.html").write_text(page)
    print(f"{len(points)} shared moments over {points[-1][0] / 60:.0f} and {points[-1][1] / 60:.0f} minutes, "
          f"{len(films)} chapters: {(FOLDER / 'index.html').relative_to(ROOT)}")
    print(f"{len(listed)} scenes: {sum(all(one['pictures'][:2]) for one in listed)} with both games' pictures, "
          f"{sum(bool(one['pictures'][2]) for one in listed)} with Adventures of Mana's, "
          f"{sum(all(one['visits']) for one in listed)} with both films")
    if args.clip:
        minute, long = args.clip.split(":")
        clip(points, float(minute), float(long), FOLDER / "clip.mp4")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

#!/usr/bin/env python3
"""Hand-designed artwork for the diorama's standing objects.

WHY THIS IS CODE AND NOT A FOLDER OF PIXELS. Each asset here is designed, not derived — none of it
comes from the ROM, and none of it could: the game's pictures are 16x16 tiles drawn from directly
above, and a diorama needs objects drawn for a camera looking down at an angle. Expressing the
designs as code keeps every decision named and adjustable (this rock's silhouette, that wall's
mortar depth, how far the key light falls off) instead of frozen into a bitmap nobody can revise.

Run it to regenerate everything:

    python3 tools/art/draw.py

Output goes to data/diorama/art/<name>.png and is referenced by `art=<name>` in
data/diorama/shapes.txt. Nothing here reads the ROM or any game file.

The shared design rules, so the set looks like one set:
  * Key light from the upper left, at the diorama camera's angle. Every asset lights the same way,
    because inconsistent light is the fastest way to make a scene look assembled rather than built.
  * Objects are drawn face-on. They stand as flat planes in the room, so anything drawn with its own
    perspective would fight the room's.
  * Bases are darkened and softened where the object meets the ground, so it sits rather than hovers.
  * Alpha is 0 or 255, never between: the renderer alpha-tests so artwork writes depth honestly.
"""

import math
import struct
import zlib
from pathlib import Path

OUT = Path(__file__).resolve().parents[2] / "data" / "diorama" / "art"

# One cell of the world is this many pixels of artwork. The game's own tile is 16, so this is a 4x
# increase in what the camera has to work with — enough for shading to read at all.
CELL = 64


# ── canvas ──────────────────────────────────────────────────────────────────────────────────────
class Canvas:
    def __init__(self, w, h):
        self.w, self.h = w, h
        self.px = [[(0, 0, 0, 0)] * w for _ in range(h)]

    def put(self, x, y, rgba):
        if 0 <= x < self.w and 0 <= y < self.h and rgba[3] > 0:
            self.px[y][x] = rgba

    def get(self, x, y):
        if 0 <= x < self.w and 0 <= y < self.h:
            return self.px[y][x]
        return (0, 0, 0, 0)

    def write(self, path):
        raw = bytearray()
        for row in self.px:
            raw.append(0)  # filter: none
            for r, g, b, a in row:
                raw += bytes((r, g, b, a))

        def chunk(tag, data):
            return (struct.pack(">I", len(data)) + tag + data +
                    struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF))

        png = (b"\x89PNG\r\n\x1a\n" +
               chunk(b"IHDR", struct.pack(">IIBBBBB", self.w, self.h, 8, 6, 0, 0, 0)) +
               chunk(b"IDAT", zlib.compress(bytes(raw), 9)) +
               chunk(b"IEND", b""))
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(png)
        return len(png)


# ── colour ──────────────────────────────────────────────────────────────────────────────────────
def shade(base, amount):
    """Lighten (amount > 0) or darken (amount < 0), keeping the hue."""
    r, g, b = base
    if amount >= 0:
        return (int(r + (255 - r) * amount), int(g + (255 - g) * amount),
                int(b + (255 - b) * amount))
    k = 1.0 + amount
    return (int(r * k), int(g * k), int(b * k))


def opaque(c):
    return (c[0], c[1], c[2], 255)


# Deterministic value noise. Seeded per asset so a regenerated file is byte-identical: artwork that
# changed every run would make every diff meaningless.
def noise(x, y, seed):
    n = (x * 374761393 + y * 668265263 + seed * 1442695040888963407) & 0xFFFFFFFF
    n = (n ^ (n >> 13)) * 1274126177 & 0xFFFFFFFF
    return ((n ^ (n >> 16)) & 0xFFFF) / 65535.0


def fbm(x, y, seed, scale, octaves=3):
    total, amp, norm = 0.0, 1.0, 0.0
    for o in range(octaves):
        s = scale * (2 ** o)
        xi, yi = x / s, y / s
        x0, y0 = int(math.floor(xi)), int(math.floor(yi))
        fx, fy = xi - x0, yi - y0
        # Smoothstep, so the field has no visible grid.
        fx, fy = fx * fx * (3 - 2 * fx), fy * fy * (3 - 2 * fy)
        n00 = noise(x0, y0, seed + o)
        n10 = noise(x0 + 1, y0, seed + o)
        n01 = noise(x0, y0 + 1, seed + o)
        n11 = noise(x0 + 1, y0 + 1, seed + o)
        v = (n00 * (1 - fx) + n10 * fx) * (1 - fy) + (n01 * (1 - fx) + n11 * fx) * fy
        total += v * amp
        norm += amp
        amp *= 0.5
    return total / norm


# Cellular (Worley) noise: the field is defined by scattered points, and what matters is which point
# a pixel is nearest and how close the second-nearest is. That gives FACETS with CRACKS between
# them, which is what stone actually looks like — smooth fractal noise gives soft lumps, and at this
# resolution soft lumps read as coloured cloud rather than as rock.
#
# Returns (facet_id, offset_from_centre_x, offset_from_centre_y, crack) where crack is 0 on a facet
# edge and 1 at its middle.
def cellular(x, y, seed, scale):
    xi, yi = x / scale, y / scale
    cx, cy = int(math.floor(xi)), int(math.floor(yi))
    best, second = 1e9, 1e9
    bid, bdx, bdy = 0, 0.0, 0.0
    for j in range(-1, 2):
        for i in range(-1, 2):
            gx, gy = cx + i, cy + j
            px = gx + noise(gx, gy, seed)
            py = gy + noise(gx, gy, seed + 977)
            d = math.hypot(px - xi, py - yi)
            if d < best:
                second = best
                best, bid = d, (gx * 73856093 ^ gy * 19349663 ^ seed) & 0xFFFF
                bdx, bdy = xi - px, yi - py
            elif d < second:
                second = d
    return bid, bdx, bdy, min(1.0, (second - best) * 1.7)


# The key light: upper left, matching the diorama's own. Returns how lit a surface is given the
# direction it faces, as a normalised 2D gradient.
def key_light(nx, ny):
    lx, ly = -0.55, -0.78
    return max(0.0, min(1.0, (nx * lx + ny * ly) * 0.5 + 0.5))


# ── the cave set (map $0d) ──────────────────────────────────────────────────────────────────────
# Colour is picked to sit with the DX cave's own palette — magenta rock over a blue-grey floor — so
# hand-drawn objects belong in the room rather than looking pasted into it. Only the COLOUR version
# gets hand-designed art: the DMG rooms are four shades of green, and dropping full-colour artwork
# into one would look far worse than the game's own tiles do.
ROCK = (156, 32, 84)
ROCK_LIT = (236, 132, 176)
ROCK_DARK = (52, 16, 38)


def rock_surface(x, y, seed, scale, base_rgb=ROCK):
    """Shade one pixel of a broken rock face.

    Each Worley cell is one FACET, lit by the direction it leans; the gap between cells is a CRACK,
    driven dark. Two scales are layered so the face has big blocks broken by smaller chips, which is
    what keeps it from reading as a regular pattern.
    """
    fid, dx, dy, crack = cellular(x, y, seed, scale)
    # The facet leans in the direction of its own centre offset, so neighbouring facets catch the
    # light differently and the surface has relief instead of being flat with lines drawn on it.
    lit = key_light(dx * 1.9, dy * 1.9)
    tone = (lit - 0.5) * 1.15
    # Per-facet tint, so no two blocks are exactly the same stone.
    tone += ((fid & 0xFF) / 255.0 - 0.5) * 0.34
    # A second, finer break-up: chips and pitting across each face.
    _, sx, sy, fine = cellular(x, y, seed + 313, scale * 0.34)
    tone += (key_light(sx * 1.4, sy * 1.4) - 0.5) * 0.30
    col = shade(base_rgb, tone * (0.70 if tone >= 0 else 0.85))
    # The cracks. Hard and dark: this is the single thing that makes it read as stone.
    crack = min(crack, fine * 1.6 + 0.25)
    if crack < 0.42:
        col = shade(col, -0.62 * (1.0 - crack / 0.42))
    return col


def cave_wall(cells=6):
    """A cave wall seen face-on: a rock face with a lit upper lip and a dark, dusty base.

    Wide on purpose. A room's wall is one object several cells across, and one wide drawing across
    the whole run avoids the repetition that per-cell artwork would produce.
    """
    w, h = CELL * cells, int(CELL * 1.75)
    c = Canvas(w, h)
    lip = int(h * 0.16)          # the top face of the wall, catching the light
    for y in range(h):
        for x in range(w):
            # A ragged top edge, so the wall does not end in a ruled line.
            top = int(fbm(x, 0, 11, 26.0) * lip * 0.7)
            if y < top:
                continue
            if y < top + lip:
                # The wall's upper surface: brightest, since it faces the light most directly.
                t = (y - top) / max(1, lip)
                c.put(x, y, opaque(shade(rock_surface(x, y, 3, 11.0), 0.40 - t * 0.34)))
                continue
            body = rock_surface(x, y, 7, 17.0)
            # Falls off toward the base: less light reaches the bottom of a wall, and the gradient
            # is most of what gives a flat plane its sense of height.
            depth = (y - top - lip) / max(1, h - top - lip)
            body = shade(body, -0.42 * depth ** 1.35)
            # Grime where the wall meets the floor, which is what stops it looking cut out.
            if depth > 0.86:
                body = shade(body, -0.30 * (depth - 0.86) / 0.14)
            c.put(x, y, opaque(body))
    return c


def cave_boulder(variants=3):
    """A row of DIFFERENT boulders, one cell each.

    Three in one asset rather than one, because the renderer tiles an asset along the run it covers:
    a formation three cells wide therefore gets three distinct rocks instead of the same rock
    printed three times, which read as wallpaper. Each variant differs in height, lean and how it
    breaks up, driven off its index so the set stays reproducible.

    Drawn TALLER than the rock is wide. A standing plane is foreshortened by the camera's downward
    tilt, so artwork at true proportions reads as a flat disc; the stretch is applied once, here,
    rather than as a fudge factor in the renderer.
    """
    w, h = CELL * variants, int(CELL * 1.55)
    c = Canvas(w, h)
    for v in range(variants):
        ox = v * CELL
        seed = 31 + v * 137
        # Each rock sits differently: squatter or taller, leaning left or right.
        tall = [1.00, 0.82, 0.93][v % 3]
        lean = [0.00, 0.10, -0.07][v % 3]
        facet = [13.0, 9.0, 17.0][v % 3]
        cx, cy = CELL * (0.5 + lean), h * 0.60
        rx, ry = CELL * 0.44, h * 0.46 * tall
        for y in range(h):
            for x in range(CELL):
                ang = math.atan2((y - cy) / ry, (x - cx) / rx)
                # A rough silhouette. Rocks are broken, not elliptical, and the outline is what the
                # eye reads first — a smooth edge undoes however good the shading is.
                wobble = (1.0
                          + (fbm(math.cos(ang) * 46 + 80, math.sin(ang) * 46 + 80, seed, 11.0) - 0.5) * 0.30
                          + (fbm(math.cos(ang) * 90, math.sin(ang) * 90, seed + 5, 5.0) - 0.5) * 0.14)
                d = math.hypot((x - cx) / (rx * wobble), (y - cy) / (ry * wobble))
                if d > 1.0:
                    continue
                nx, ny = (x - cx) / rx, (y - cy) / ry
                nz = math.sqrt(max(0.0, 1.0 - min(1.0, nx * nx + ny * ny)))
                lit = key_light(nx, ny) * (0.42 + 0.58 * nz)
                base = shade(ROCK, (lit - 0.44) * 1.30)
                # Faceted, and the facets are shaded by their own lean so they read as planes.
                fid, fdx, fdy, crack = cellular(x + ox, y, seed, facet)
                base = shade(base, (key_light(fdx * 1.6, fdy * 1.6) - 0.5) * 0.52
                                   + ((fid & 0xFF) / 255.0 - 0.5) * 0.22)
                if crack < 0.32:
                    base = shade(base, -0.58 * (1.0 - crack / 0.32))
                # The rock darkens into the ground instead of ending on a ruled line, which is what
                # makes it sit rather than stand cut out.
                foot = (y - h * 0.74) / (h * 0.26)
                if foot > 0:
                    base = shade(base, -0.55 * foot ** 1.4)
                c.put(ox + x, y, opaque(base))
        # Bounce light along the lit edge only. All the way round reads as a sticker outline.
        for y in range(h):
            for x in range(CELL):
                if c.get(ox + x, y)[3] == 0:
                    continue
                if c.get(ox + x - 1, y)[3] == 0 or c.get(ox + x, y - 1)[3] == 0:
                    nx, ny = (x - cx) / rx, (y - cy) / ry
                    if key_light(nx, ny) > 0.60:
                        c.put(ox + x, y, opaque(shade(ROCK_LIT, 0.02)))
    return c


def cave_plant():
    """A cluster of pale cave fronds. Narrow, so it reads as something growing between the rocks."""
    # Taller than the plant is wide, for the same foreshortening reason as the boulder.
    w, h = CELL, int(CELL * 1.25)
    c = Canvas(w, h)
    stalk = (86, 132, 96)
    frond = (150, 206, 150)
    blades = [(-0.22, -0.72, 0.30), (0.0, -1.0, 0.34), (0.24, -0.66, 0.28),
              (-0.34, -0.44, 0.22), (0.36, -0.40, 0.22)]
    for bx, by, length in blades:
        x0, y0 = w * (0.5 + bx * 0.5), h * 0.96
        for t in [i / 260.0 for i in range(261)]:
            # A curve, not a line: a straight blade reads as a stick.
            px = x0 + bx * w * 0.30 * t + math.sin(t * 2.0) * w * 0.05 * bx
            py = y0 + by * h * length * t * (1.9 - t * 0.9)
            thick = max(1, int((1.0 - t) * w * 0.055) + 1)
            tone = shade(frond, -0.34 + t * 0.44)
            for oy in range(-thick, thick + 1):
                for ox in range(-thick, thick + 1):
                    if ox * ox + oy * oy > thick * thick:
                        continue
                    col = tone if t > 0.25 else shade(stalk, t)
                    c.put(int(px + ox), int(py + oy), opaque(col))
    return c


def cave_floor(cells=4):
    """The cave floor seen from above: damp packed stone with grit and scattered pale chips.

    Drawn several cells across and indexed by cell position, so the repeat is every four cells
    rather than every one. An earlier version tried to make a single seamless cell by sampling the
    noise around a torus, which correlated x into y and streaked the whole floor diagonally — a
    bigger asset is both simpler and better.
    """
    w = h = CELL * cells
    c = Canvas(w, h)
    base = (128, 140, 156)
    for y in range(h):
        for x in range(w):
            grit = fbm(x, y, 61, 2.6)
            broad = fbm(x, y, 67, 19.0)
            tone = (broad - 0.5) * 0.34 + (grit - 0.5) * 0.20
            col = shade(base, tone * (0.50 if tone >= 0 else 0.66))
            # Pale chips of stone, as the game's own floor tile shows. Sparse, and lit on their
            # upper-left edge so they read as sitting on the floor rather than as speckle.
            # Sparse on purpose. At one chip in six cells the floor reads as scattered stone; at
            # one in three it read as confetti and fought everything standing on it.
            chip, cdx, cdy, edge = cellular(x, y, 71, 13.0)
            if (chip & 0xFF) > 238 and edge > 0.36:
                col = shade(col, 0.30 + (key_light(cdx * 2.0, cdy * 2.0) - 0.5) * 0.34)
            c.put(x, y, opaque(col))
    return c


def cave_wall_top(cells=4):
    """The TOP of a cave wall, seen from above.

    The near wall of the room is between the camera and everything else, so it is placed flat and
    the camera looks down over it — which means what is needed here is the wall's upper surface, not
    its face. Same stone as `cave-wall`, lit as a horizontal surface: brightest overall, since it
    faces the key light most directly, with the crevices between blocks reading as dark seams.
    """
    w = h = CELL * cells
    c = Canvas(w, h)
    for y in range(h):
        for x in range(w):
            col = rock_surface(x, y, 91, 15.0)
            # A horizontal surface catches more light than a vertical one.
            col = shade(col, 0.16)
            c.put(x, y, opaque(col))
    return c


ASSETS = {
    "cave-floor": cave_floor,
    "cave-wall-top": cave_wall_top,
    "cave-wall": cave_wall,
    "cave-boulder": cave_boulder,
    "cave-plant": cave_plant,
}


def main():
    total = 0
    for name, fn in sorted(ASSETS.items()):
        canvas = fn()
        size = canvas.write(OUT / f"{name}.png")
        total += size
        print(f"  {name:<16} {canvas.w:>4}x{canvas.h:<4}  {size:>7} bytes")
    print(f"{len(ASSETS)} asset(s), {total} bytes -> {OUT}")


if __name__ == "__main__":
    main()

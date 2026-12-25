#!/usr/bin/env python3
"""Draws the product's icon and writes it here and in icons/: uv run --no-project --with resvg-py --with pillow python packaging/make_icons.py

Our own drawing in the spirit of the game's title: a jewelled sword pointing down through flared gold letters, a star behind its blade.
"""

from __future__ import annotations

import io
import math
from pathlib import Path

import resvg_py
from PIL import Image

OUT = Path(__file__).resolve().parent / "icons"

DEFS = """<defs>
<linearGradient id="night" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#0b1030"/><stop offset=".55" stop-color="#17406a"/><stop offset="1" stop-color="#0e6b5c"/></linearGradient>
<linearGradient id="gold" x1="0" y1="0" x2="1" y2=".25"><stop offset="0" stop-color="#fff3b0"/><stop offset=".3" stop-color="#ffc62e"/><stop offset=".62" stop-color="#ee7414"/><stop offset="1" stop-color="#9c2408"/></linearGradient>
<linearGradient id="hilt" x1="0" y1="0" x2="1" y2="0"><stop offset="0" stop-color="#ffe9a0"/><stop offset=".45" stop-color="#e08a2c"/><stop offset="1" stop-color="#7c2c10"/></linearGradient>
<linearGradient id="left" x1="0" y1="0" x2="1" y2="0"><stop offset="0" stop-color="#8fa3b8"/><stop offset="1" stop-color="#ffffff"/></linearGradient>
<linearGradient id="right" x1="0" y1="0" x2="1" y2="0"><stop offset="0" stop-color="#7a8ba2"/><stop offset="1" stop-color="#2f3b50"/></linearGradient>
<radialGradient id="crystal" cx=".36" cy=".3" r=".8"><stop offset="0" stop-color="#ffffff"/><stop offset=".45" stop-color="#bfe6f5"/><stop offset="1" stop-color="#4b7f9d"/></radialGradient>
<radialGradient id="star"><stop offset="0" stop-color="#ffffff"/><stop offset=".45" stop-color="#d8ffe8"/><stop offset="1" stop-color="#7ff0b8"/></radialGradient>
<radialGradient id="halo"><stop offset="0" stop-color="#b8ffd8" stop-opacity=".75"/><stop offset="1" stop-color="#7ff0b8" stop-opacity="0"/></radialGradient>
</defs>"""


def star(x: float, y: float, far: float, near: float, rays: int) -> str:
    points = []
    for step in range(rays * 2):
        angle = step * math.pi / rays - math.pi / 2
        reach = near if step % 2 else far * (1 if step % 4 == 0 else 0.78)
        points.append(f"{x + reach * math.cos(angle):.1f},{y + reach * math.sin(angle):.1f}")
    return f'<circle cx="{x}" cy="{y}" r="{far * 1.05}" fill="url(#halo)"/><polygon points="{" ".join(points)}" fill="url(#star)"/>'


# Flared capitals, 100 wide and 200 high; the strokes swell toward their ends.
F = "M8 0 Q50 8 96 -4 Q92 14 84 30 Q66 20 42 21 L41 84 Q58 86 72 76 Q70 94 66 108 Q56 100 41 101 L43 176 Q44 192 54 200 Q30 197 6 201 Q17 190 18 174 L20 26 Q19 10 8 0Z"
A = "M44 -6 Q58 2 66 -8 L95 172 Q98 190 110 200 Q86 196 64 201 Q73 192 71 176 L67 138 Q50 133 35 138 L30 176 Q29 192 38 200 Q18 197 -4 201 Q8 190 11 174Z M51 40 L38 120 Q51 116 65 120Z"


def letter(shape: str, x: float, y: float, wide: float, high: float) -> str:
    place = f'transform="translate({x} {y}) scale({wide} {high})"'
    return (f'<path d="{shape}" {place} fill="none" stroke="#1a0a10" stroke-width="13" stroke-linejoin="round"/>'
            f'<path d="{shape}" {place} fill="url(#gold)" fill-rule="evenodd" stroke="#fff0b8" stroke-width="3" stroke-linejoin="round"/>')


SWORD = """<g stroke="#160c18" stroke-width="7" stroke-linejoin="round">
<path d="M232 196 L256 196 L256 474 L240 420Z" fill="url(#left)"/><path d="M280 196 L256 196 L256 474 L272 420Z" fill="url(#right)"/></g>
<path d="M256 200 V462" stroke="#e8f4ff" stroke-width="3"/>
<path d="M247 214 q9 10 0 20 q-9 10 0 20 q9 10 0 20 M265 214 q-9 10 0 20 q9 10 0 20 q-9 10 0 20" fill="none" stroke="#6a4a3a" stroke-width="3.5" opacity=".8"/>
<g stroke="#2a0c0c" stroke-width="6" stroke-linejoin="round">
<path d="M239 84 H273 L279 172 H233Z" fill="url(#hilt)"/>
<path d="M256 164 C300 164 322 178 344 160 C352 154 364 162 356 174 C338 200 300 192 278 208 L256 222 L234 208 C212 192 174 200 156 174 C148 162 160 154 168 160 C190 178 212 164 256 164Z" fill="url(#hilt)"/></g>
<path d="M238 104 L275 92 M237 122 L276 110 M236 140 L277 128 M235 158 L278 146" stroke="#fff0c0" stroke-width="5" stroke-linecap="round"/>
<path d="M256 170 L272 188 L256 208 L240 188Z" fill="#e01830" stroke="#4a0410" stroke-width="4"/><path d="M256 175 L264 186 L250 188Z" fill="#ff9aa0"/>
<circle cx="256" cy="60" r="29" fill="url(#crystal)" stroke="#16202c" stroke-width="6"/>
<path d="M256 34 L240 54 L256 84 L272 54Z M240 54 H272" fill="none" stroke="#ffffff" stroke-width="3" opacity=".85"/>"""

ART = (star(256, 336, 158, 50, 16) + letter(F, 32, 214, 0.86, 1.12) + letter(F, 124, 214, 0.86, 1.12) + letter(A, 332, 214, 1.32, 1.12) + SWORD)


def plate(inset: float, corner: float) -> str:
    size = 512 - 2 * inset
    return f'<rect x="{inset}" y="{inset}" width="{size}" height="{size}" rx="{corner}" fill="url(#night)"/>'


def drawing(body: str) -> str:
    return f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 512 512">{DEFS}{body}</svg>\n'


def render(body: str, size: int) -> Image.Image:
    svg = drawing(body)
    return Image.open(io.BytesIO(bytes(resvg_py.svg_to_bytes(svg_string=svg, width=size, height=size)))).convert("RGBA")


def main() -> None:
    whole = plate(14, 106) + f'<g transform="translate(256 256) scale(.93) translate(-256 -254)">{ART}</g>'
    (OUT.parent / "io.github.SomeoneIsWorking.ffa.svg").write_text(drawing(whole))
    for size in (256, 1024):
        render(whole, size).save(OUT / f"icon-{size}.png", optimize=True)
    render(whole, 256).save(OUT / "icon.ico", sizes=[(size, size) for size in (16, 24, 32, 48, 64, 128, 256)])
    # Android cuts its icon out of the middle two thirds; the plate has its shape for launchers that do not cut.
    render(plate(32, 98), 432).save(OUT / "android-background.png", optimize=True)
    render(f'<g transform="translate(256 256) scale(.6) translate(-256 -254)">{ART}</g>', 432).save(OUT / "android-foreground.png", optimize=True)


if __name__ == "__main__":
    main()

"""Draws Adventures of Mana's rooms from our camera's angle, for the third column of the comparison (plan 0196)."""

from __future__ import annotations

import math

import numpy as np

from compare.aom_archive import Archive, Model

# Our camera looks down at 58 degrees; a picture straight along that line, so that a map is drawn once and its rooms cut out.
PITCH = math.radians(58)
DOWN, UP = math.sin(PITCH), math.cos(PITCH)
SCALE = 48
# A texel this solid hides what is behind it; a fainter one tints it.
SOLID, FAINT = 128, 12
SKY = 5


def sampled(texture: np.ndarray, place: np.ndarray) -> np.ndarray:
    height, width = texture.shape[:2]
    return texture[np.floor(place[:, 1] * height).astype(int) % height,
                   np.floor(place[:, 0] * width).astype(int) % width].astype(np.float32)


class Canvas:
    """A picture of the ground from x0,z0 to x1,z1 in cells, with everything standing on it."""

    def __init__(self, x0: float, z0: float, x1: float, z1: float) -> None:
        self.x0, self.y0 = x0, z0 * DOWN
        self.width, self.height = math.ceil((x1 - x0) * SCALE), math.ceil((z1 - z0) * DOWN * SCALE)
        self.colour = np.zeros((self.height, self.width, 3), np.uint8)
        self.near = np.full((self.height, self.width), -np.inf, np.float32)

    def seen(self, corners: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
        """Where corners (…, 3) fall on the picture, and how near the camera."""
        x, y, z = corners[..., 0], corners[..., 1], corners[..., 2]
        return (np.stack([(x - self.x0) * SCALE, (z * DOWN - y * UP - self.y0) * SCALE], -1),
                y * DOWN + z * UP)

    def draw(self, archive: Archive, model: Model, faint: bool) -> None:
        """The solid parts of a model, or, once those of every model are there, the faint ones over them."""
        places, near = self.seen(model.corners)
        low = np.floor(places.min(1)).astype(int)
        high = np.ceil(places.max(1)).astype(int)
        shown = (high[:, 0] > 0) & (high[:, 1] > 0) & (low[:, 0] < self.width) & (low[:, 1] < self.height)
        # The sky hangs over the land as a sheet.
        sky = np.array([texture.startswith(("sky", "sun")) for texture in model.textures])[model.texture]
        order = np.nonzero(shown & ~(sky & (model.corners[..., 1].min(1) > SKY)))[0]
        if faint:
            order = order[np.argsort(near[order].mean(1))]
        light = model.light.astype(np.float32)
        for index in order:
            name, under = model.textures[model.texture[index]], model.under[model.texture[index]]
            textures = [archive.texture(name)] + ([archive.texture(under)] if under else [])
            self.triangle(places[index], near[index], model.uv[index], light[index], textures, low[index], high[index], faint)

    def triangle(self, at, near, uv, light, textures, low, high, faint) -> None:
        (ax, ay), (bx, by), (cx, cy) = at
        area = (by - cy) * (ax - cx) + (cx - bx) * (ay - cy)
        if abs(area) < 1e-6:
            return
        left, top = max(low[0], 0), max(low[1], 0)
        right, bottom = min(high[0], self.width), min(high[1], self.height)
        x = np.arange(left, right, dtype=np.float32) + 0.5 - cx
        y = (np.arange(top, bottom, dtype=np.float32) + 0.5 - cy)[:, None]
        first = ((by - cy) * x + (cx - bx) * y) / area
        second = ((cy - ay) * x + (ax - cx) * y) / area
        third = 1 - first - second
        inside = (first >= -1e-4) & (second >= -1e-4) & (third >= -1e-4)
        depth = first * near[0] + second * near[1] + third * near[2]
        held = self.near[top:bottom, left:right]
        inside &= depth >= held - (1e-3 if faint else 0)
        rows, columns = np.nonzero(inside)
        if not len(rows):
            return
        weights = np.stack([first[rows, columns], second[rows, columns], third[rows, columns]], -1)
        place = weights @ uv
        shine = weights @ light / 255
        texel = sampled(textures[0], place)
        if len(textures) > 1:
            below = sampled(textures[1], place)
            texel = below + (texel - below) * shine[:, 3:]
            texel[:, 3], shine[:, 3] = 255, 1
        texel *= shine
        solid = texel[:, 3]
        kept = (solid > FAINT) & (solid < SOLID) if faint else solid >= SOLID
        rows, columns, texel = rows[kept], columns[kept], texel[kept]
        target = self.colour[top:bottom, left:right]
        if faint:
            share = texel[:, 3:] / 255
            target[rows, columns] = target[rows, columns] * (1 - share) + texel[:, :3] * share
        else:
            target[rows, columns] = texel[:, :3]
            held[rows, columns] = depth[rows, columns]

    def cut(self, x: float, y: float, z: float, across: float, down: float) -> np.ndarray:
        """The part of the picture round a place on the ground, `across` cells wide and as high as `down` of them; black beyond it."""
        at, _ = self.seen(np.array([x, y, z]))
        width, height = round(across * SCALE), round(down * SCALE)
        left, top = round(at[0] - width / 2), round(at[1] - height / 2)
        picture = np.zeros((height, width, 3), np.uint8)
        x0, y0, x1, y1 = max(left, 0), max(top, 0), min(left + width, self.width), min(top + height, self.height)
        if x1 > x0 and y1 > y0:
            picture[y0 - top:y1 - top, x0 - left:x1 - left] = self.colour[y0:y1, x0:x1]
        return picture

"""Draws the app's brand art: the fork-inside-the-gem mark, the icon and the boot images.

Run from the project root:  python tools/make_brand_art.py

Writes:
  icon.png                      256x256 app icon (the mark on a dark rounded tile)
  assets/brand/gem_mark.png     512x512 mark on a clear background (menu, journey cards)
  assets/brand/boot_gem.png     1024x1024 the same mark for the opening, which shows it far larger
  assets/brand/boot_splash.png  3840x2160 still shown while the engine starts: the fork alone, glowing

Everything is drawn from the shapes below (no source image), so a change here redraws every size.
The mark is described in a 256-unit box, the same box the design mockups use.
"""

import os
import struct
import zlib

import numpy as np

MARK_BOX = 256.0
GEM_CORNERS = [(128, 20), (228, 128), (128, 236), (28, 128)]  # top, right, bottom, left
FORK_FOOT = (128, 200)
FORK_SPLIT = (128, 134)
FORK_TIPS = [(92, 92), (164, 92)]
FORK_LINE_WIDTH = 15.0
FORK_STOP_RADIUS = 15.0

GEM_LIGHT = (255, 208, 138)
GEM_AMBER = (255, 166, 38)
GEM_MAGENTA = (224, 0, 224)
FORK_DARK = (26, 4, 32)
ROUTE_PURPLE = (178, 30, 255)
ROUTE_MAGENTA = (224, 0, 224)
TILE_CENTRE = (58, 10, 85)
TILE_EDGE = (10, 1, 16)

ICON_SIZE = 256
ICON_CORNER_RADIUS = 56.0
ICON_MARK_SCALE = 0.86
MARK_SIZE = 512
BOOT_GEM_SIZE = 1024  # the opening shows the gem up to this large on a 4K screen
# The boot still is laid out in a 1920x1080 frame and drawn at twice that size, so it is still sharp on a
# 1440p or 4K screen. Godot scales it to fit the window.
BOOT_FRAME_WIDTH = 1920
BOOT_FRAME_HEIGHT = 1080
BOOT_DETAIL = 2
BOOT_MARK_SIZE = 380.0
BOOT_MARK_CENTRE = (960.0, 450.0)
BOOT_GLOW_REACH = 26.0


class Canvas:
    """An RGBA picture that shapes are painted onto, each with soft (anti-aliased) edges."""

    def __init__(self, width, height):
        self.width = width
        self.height = height
        self.pixels = np.zeros((height, width, 4), dtype=np.float64)
        self.ys, self.xs = np.mgrid[0:height, 0:width].astype(np.float64)
        self.xs += 0.5
        self.ys += 0.5

    def paint(self, distance, colour, strength=1.0):
        """Paints `colour` wherever `distance` (pixels outside the shape's edge) is below zero."""
        coverage = np.clip(0.5 - distance, 0.0, 1.0) * strength
        self.blend(coverage, colour)

    def blend(self, coverage, colour):
        colour = np.broadcast_to(np.asarray(colour, dtype=np.float64), self.pixels[..., :3].shape)
        under_alpha = self.pixels[..., 3]
        out_alpha = coverage + under_alpha * (1.0 - coverage)
        safe = np.where(out_alpha > 0.0, out_alpha, 1.0)
        for channel in range(3):
            under = self.pixels[..., channel]
            mixed = colour[..., channel] * coverage + under * under_alpha * (1.0 - coverage)
            self.pixels[..., channel] = mixed / safe
        self.pixels[..., 3] = out_alpha

    def save(self, path):
        folder = os.path.dirname(path)
        if folder:
            os.makedirs(folder, exist_ok=True)
        rgb = np.clip(self.pixels[..., :3], 0, 255)
        alpha = np.clip(self.pixels[..., 3] * 255.0, 0, 255)
        data = np.dstack([rgb, alpha]).round().astype(np.uint8)
        rows = b"".join(b"\x00" + data[y].tobytes() for y in range(self.height))
        with open(path, "wb") as out:
            out.write(b"\x89PNG\r\n\x1a\n")
            out.write(_png_chunk(b"IHDR", struct.pack(">IIBBBBB", self.width, self.height, 8, 6, 0, 0, 0)))
            out.write(_png_chunk(b"IDAT", zlib.compress(rows, 9)))
            out.write(_png_chunk(b"IEND", b""))
        print("wrote", path)


def _png_chunk(kind, body):
    return struct.pack(">I", len(body)) + kind + body + struct.pack(">I", zlib.crc32(kind + body) & 0xFFFFFFFF)


def distance_to_segment(xs, ys, start, end):
    ax, ay = start
    bx, by = end
    dx, dy = bx - ax, by - ay
    along = np.clip(((xs - ax) * dx + (ys - ay) * dy) / (dx * dx + dy * dy), 0.0, 1.0)
    return np.hypot(xs - (ax + along * dx), ys - (ay + along * dy))


def distance_to_convex_shape(xs, ys, corners):
    """Signed distance to a convex shape whose corners run clockwise on screen (y down)."""
    worst = np.full(xs.shape, -1e9)
    for index, (ax, ay) in enumerate(corners):
        bx, by = corners[(index + 1) % len(corners)]
        edge_x, edge_y = bx - ax, by - ay
        length = np.hypot(edge_x, edge_y)
        outside = ((xs - ax) * edge_y - (ys - ay) * edge_x) / length
        worst = np.maximum(worst, outside)
    return worst


def distance_to_rounded_square(xs, ys, size, radius):
    half = size / 2.0
    qx = np.abs(xs - half) - (half - radius)
    qy = np.abs(ys - half) - (half - radius)
    return np.hypot(np.maximum(qx, 0.0), np.maximum(qy, 0.0)) + np.minimum(np.maximum(qx, qy), 0.0) - radius


def mix(first, second, amount):
    first = np.asarray(first, dtype=np.float64)
    second = np.asarray(second, dtype=np.float64)
    return first + (second - first) * amount[..., None]


class MarkPlacement:
    """Where the 256-unit mark sits on a canvas: its scale and the canvas point of its centre."""

    def __init__(self, size, centre):
        self.scale = size / MARK_BOX
        self.centre = centre

    def point(self, mark_point):
        return (
            self.centre[0] + (mark_point[0] - MARK_BOX / 2.0) * self.scale,
            self.centre[1] + (mark_point[1] - MARK_BOX / 2.0) * self.scale,
        )


def fork_distance(canvas, placement):
    """Distance to the fork: its three lines and the round stop at each end."""
    foot = placement.point(FORK_FOOT)
    split = placement.point(FORK_SPLIT)
    tips = [placement.point(tip) for tip in FORK_TIPS]
    half_line = FORK_LINE_WIDTH * placement.scale / 2.0
    stop = FORK_STOP_RADIUS * placement.scale
    distance = distance_to_segment(canvas.xs, canvas.ys, foot, split) - half_line
    for tip in tips:
        distance = np.minimum(distance, distance_to_segment(canvas.xs, canvas.ys, split, tip) - half_line)
    for centre in [foot] + tips:
        distance = np.minimum(distance, np.hypot(canvas.xs - centre[0], canvas.ys - centre[1]) - stop)
    return distance


def draw_gem(canvas, placement):
    """The amber gem with the dark fork cut into it."""
    corners = [placement.point(corner) for corner in GEM_CORNERS]
    left, top = placement.point((28, 20))
    right, bottom = placement.point((228, 236))
    across = np.clip(((canvas.xs - left) / (right - left) + (canvas.ys - top) / (bottom - top)) / 2.0, 0.0, 1.0)
    upper = mix(GEM_LIGHT, GEM_AMBER, np.clip(across * 2.0, 0.0, 1.0))
    colour = np.where((across < 0.5)[..., None], upper, mix(GEM_AMBER, GEM_MAGENTA, np.clip(across * 2.0 - 1.0, 0.0, 1.0)))
    canvas.paint(distance_to_convex_shape(canvas.xs, canvas.ys, corners), colour)
    canvas.paint(fork_distance(canvas, placement), FORK_DARK)


def draw_glowing_fork(canvas, placement, glow_reach):
    """The fork alone, lit purple to magenta from foot to tips, with a soft glow around it."""
    distance = fork_distance(canvas, placement)
    foot_y = placement.point(FORK_FOOT)[1]
    tip_y = placement.point(FORK_TIPS[0])[1]
    height = np.clip((foot_y - canvas.ys) / (foot_y - tip_y), 0.0, 1.0)
    colour = mix(ROUTE_PURPLE, ROUTE_MAGENTA, height)
    glow = np.exp(-np.square(np.maximum(distance, 0.0) / glow_reach)) * 0.45
    canvas.blend(glow, colour)
    canvas.paint(distance, colour)


def make_icon():
    canvas = Canvas(ICON_SIZE, ICON_SIZE)
    from_centre = np.hypot(canvas.xs - ICON_SIZE * 0.5, canvas.ys - ICON_SIZE * 0.4) / (ICON_SIZE * 0.75)
    tile = mix(TILE_CENTRE, TILE_EDGE, np.clip(from_centre, 0.0, 1.0))
    canvas.paint(distance_to_rounded_square(canvas.xs, canvas.ys, ICON_SIZE, ICON_CORNER_RADIUS), tile)
    draw_gem(canvas, MarkPlacement(ICON_SIZE * ICON_MARK_SCALE, (ICON_SIZE / 2.0, ICON_SIZE / 2.0)))
    canvas.save("icon.png")


def make_gem(size, path):
    canvas = Canvas(size, size)
    draw_gem(canvas, MarkPlacement(size, (size / 2.0, size / 2.0)))
    canvas.save(path)


def make_boot_still():
    centre = (BOOT_MARK_CENTRE[0] * BOOT_DETAIL, BOOT_MARK_CENTRE[1] * BOOT_DETAIL)
    still = Canvas(BOOT_FRAME_WIDTH * BOOT_DETAIL, BOOT_FRAME_HEIGHT * BOOT_DETAIL)
    still.pixels[..., 3] = 1.0  # solid black behind the fork
    draw_glowing_fork(still, MarkPlacement(BOOT_MARK_SIZE * BOOT_DETAIL, centre), BOOT_GLOW_REACH * BOOT_DETAIL)
    still.save("assets/brand/boot_splash.png")


if __name__ == "__main__":
    make_icon()
    make_gem(MARK_SIZE, "assets/brand/gem_mark.png")
    make_gem(BOOT_GEM_SIZE, "assets/brand/boot_gem.png")
    make_boot_still()

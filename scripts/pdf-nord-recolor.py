#!/usr/bin/env python3
"""Recolor page images exactly like zathura's dark mode (Ctrl+R).

A port of recolor_slow() in zathura 2026.10.23 zathura/render.c (the formula
zathura uses when the recolor colors aren't plain grays, as with Nord).
Called by scripts/pdf-nord.sh; not meant to be run by hand.

usage: pdf-nord-recolor.py DARK LIGHT KEEPHUE ADJUST in.png out.png [in out ...]
  DARK    recolor-darkcolor  (what black becomes), #RRGGBB
  LIGHT   recolor-lightcolor (what white becomes), #RRGGBB
  KEEPHUE recolor-keephue           true|false
  ADJUST  recolor-adjust-lightness  true|false
(recolor-reverse-video, which leaves pictures alone, isn't supported: this
config has it off. Colors are taken as opaque.)
"""
import sys

import numpy as np
from PIL import Image

EPS = np.finfo(np.float64).eps
WEIGHTS = np.array([0.30, 0.59, 0.11])  # lightness weights, as in zathura


def hexrgb(s):
    s = s.lstrip("#")
    return np.array([int(s[i:i + 2], 16) / 255.0 for i in (0, 2, 4)])


def colorumax(h, l, l1, l2):
    """zathura's colorumax(): the largest saturation possible for hue h at
    lightness l, forced to 0 at l1 and l2. h: (N,3), l: (N,)."""
    lv = (l - l1) / (l2 - l1)
    u = np.full(l.shape, np.inf)
    v = np.full(l.shape, np.inf)
    with np.errstate(divide="ignore", invalid="ignore"):
        for k in range(3):
            hk = h[:, k]
            pos, neg = hk > EPS, hk < -EPS
            u = np.where(pos, np.minimum(np.abs((1 - l) / hk), u), u)
            v = np.where(pos, np.minimum(np.abs((1 - lv) / hk), v), v)
            u = np.where(neg, np.minimum(np.abs(l / hk), u), u)
            v = np.where(neg, np.minimum(np.abs(lv / hk), v), v)
    v = abs(l2 - l1) * v
    gray = np.all(np.abs(h) <= EPS, axis=1)
    return np.where(gray, 0.0, np.minimum(u, v))


def recolor(rgb, dark, light, keephue, adjust):
    """rgb: (N,3) in 0..1 -> recolored (N,3) in 0..1."""
    l1, l2 = WEIGHTS @ dark, WEIGHTS @ light
    l = rgb @ WEIGHTS
    if not keephue:
        # straight blend between dark and light by lightness
        if adjust:
            l = l * l
        return np.clip(dark + l[:, None] * (light - dark), 0.0, 1.0)
    # keep each color's hue, only move its lightness between dark and light
    h = rgb - l[:, None]
    u = colorumax(h, l, 0.0, 1.0)
    with np.errstate(divide="ignore"):
        s = np.where(np.abs(u) > EPS, 1.0 / u, 0.0)
    if adjust:
        adj = l ** 4
        l = (l - adj) * (s * 0.5) + adj
    l = l * (l2 - l1) + l1
    su = s * colorumax(h, l, l1, l2)
    tr1 = 1.0 - rgb.max(axis=1)  # how black the pixel is -> dark color's tint
    tr2 = rgb.min(axis=1)        # how white the pixel is -> light color's tint
    out = (tr1[:, None] * (dark - l1) + tr2[:, None] * (light - l2)
           + l[:, None] + su[:, None] * h)
    return np.clip(out, 0.0, 1.0)


def main():
    if len(sys.argv) < 7 or len(sys.argv) % 2 == 0:
        sys.exit(__doc__)
    dark, light = hexrgb(sys.argv[1]), hexrgb(sys.argv[2])
    keephue, adjust = sys.argv[3] == "true", sys.argv[4] == "true"
    files = sys.argv[5:]
    for src, dst in zip(files[0::2], files[1::2]):
        img = Image.open(src).convert("RGB")
        px = np.asarray(img).reshape(-1, 3).astype(np.uint32)
        # A page has a few hundred distinct colors: recolor each one once.
        packed = (px[:, 0] << 16) | (px[:, 1] << 8) | px[:, 2]
        uniq, inv = np.unique(packed, return_inverse=True)
        cols = np.stack([(uniq >> 16) & 255, (uniq >> 8) & 255, uniq & 255], axis=1)
        new = np.round(255.0 * recolor(cols / 255.0, dark, light, keephue, adjust))
        out = new.astype(np.uint8)[inv.reshape(-1)].reshape(img.height, img.width, 3)
        Image.fromarray(out).save(dst, dpi=img.info.get("dpi", (300, 300)))


if __name__ == "__main__":
    main()

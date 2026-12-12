"""Extra street surfaces so the lanes of Florence don't all look the same.

    blender --background --python tools/gen_street_textures.py -- assets/textures

Makes: flagstone (big irregular pietraforte slabs, the real Florentine street), setts (small squared
stone blocks in running rows), cobble_dark (rounder, darker, wetter cobbles) and cobble_warm.
Reuses the helpers in gen_textures.py without regenerating the rest of the set.
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import numpy as np  # noqa: E402
import gen_textures as g  # noqa: E402


def make_flagstone(name, seed):
    d1, d2, ident = g.voronoi(6, seed, sx=1.0, sy=0.8)
    rng = np.random.default_rng(seed + 1)
    tones = rng.random(6 * 6 + 8)
    t = tones[ident]
    gap = d2 - d1
    grain = g.fnoise(1.4, seed + 2)
    wear = g.fnoise(3.2, seed + 3)
    stain = g.fnoise(2.2, seed + 4)
    col = np.stack([0.50 + 0.12 * t, 0.46 + 0.10 * t, 0.40 + 0.09 * t], -1)
    col = col * (1 + 0.06 * grain + 0.07 * wear - 0.04 * stain)[..., None]
    dome = g.smoothstep(0.0, 14.0, gap)
    col = col * (0.62 + 0.38 * dome[..., None])
    col = np.where((gap < 5.0)[..., None], np.array([0.17, 0.15, 0.12]), col)
    h = dome * 1.0 + 0.08 * grain
    g.save_albedo(name, np.clip(col, 0, 1))
    g.save_normal(name, h, 5.0)


def make_setts(name, seed):
    # small squared blocks laid in staggered courses, dark joints, worn pale on top
    rng = np.random.default_rng(seed)
    yy, xx = g.grid()
    bh = 36
    bw = 52
    row = yy // bh
    xs = (xx + (row % 2) * (bw // 2)) % g.SIZE
    lx, ly = xs % bw, yy % bh
    ids = row * (g.SIZE // bw + 1) + xs // bw
    tone = rng.random(int(ids.max()) + 1)
    t = tone[ids]
    joint = (lx < 4) | (ly < 4)
    grain = g.fnoise(1.3, seed + 1)
    wear = g.fnoise(3.0, seed + 2)
    col = np.stack([0.46 + 0.13 * t, 0.44 + 0.11 * t, 0.42 + 0.10 * t], -1)
    col = col * (1 + 0.07 * grain + 0.06 * wear)[..., None]
    edge = np.minimum(np.minimum(lx, bw - 1 - lx), np.minimum(ly, bh - 1 - ly))
    dome = g.smoothstep(0, 9, edge)
    col = col * (0.6 + 0.4 * dome[..., None])
    col = np.where(joint[..., None], np.array([0.15, 0.14, 0.12]), col)
    g.save_albedo(name, np.clip(col, 0, 1))
    g.save_normal(name, dome * (~joint) + 0.06 * grain, 5.0)


def make_cobble_variant(name, seed, cells, base, spread, sy):
    d1, d2, ident = g.voronoi(cells, seed, sx=1.0, sy=sy)
    rng = np.random.default_rng(seed + 1)
    tones = rng.random(cells * cells)
    t = tones[ident]
    gap = d2 - d1
    grain = g.fnoise(1.2, seed + 2)
    wear = g.fnoise(3.0, seed + 3)
    col = np.stack([base[0] + spread[0] * t, base[1] + spread[1] * t, base[2] + spread[2] * t], -1)
    col = col * (1 + 0.07 * grain + 0.05 * wear)[..., None]
    dome = g.smoothstep(0.0, 9.0, gap)
    col = col * (0.5 + 0.5 * dome[..., None])
    col = np.where((gap < 3.0)[..., None], np.array([0.17, 0.15, 0.12]), col)
    g.save_albedo(name, np.clip(col, 0, 1))
    g.save_normal(name, dome * 1.0 + 0.1 * grain, 6.0)


if __name__ == "__main__":
    make_flagstone("flagstone", 2100)
    make_setts("setts", 2200)
    make_cobble_variant("cobble_dark", 2300, 22, (0.36, 0.34, 0.31), (0.12, 0.11, 0.10), 1.15)
    make_cobble_variant("cobble_warm", 2400, 16, (0.55, 0.45, 0.34), (0.14, 0.12, 0.09), 1.3)
    print("done")

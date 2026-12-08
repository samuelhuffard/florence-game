"""Procedural PBR-ish textures for the Florence game.

Run with Blender's bundled Python (it ships numpy):
    blender --background --python tools/gen_textures.py -- assets/textures

Every texture is seamless (periodic FFT noise, periodic patterns) so it can tile.
Albedo is sRGB. Normal maps are OpenGL-style (green = up), as Godot expects.
"""
import os
import struct
import sys
import zlib

import numpy as np

SIZE = 1024
OUT = sys.argv[sys.argv.index("--") + 1] if "--" in sys.argv else "assets/textures"
os.makedirs(OUT, exist_ok=True)


# ------------------------------------------------------------------ io

def write_png(name, arr):
    arr = np.ascontiguousarray(np.clip(arr, 0, 255).astype(np.uint8))
    h, w = arr.shape[:2]
    ch = 1 if arr.ndim == 2 else arr.shape[2]
    ctype = {1: 0, 3: 2, 4: 6}[ch]
    raw = b"".join(b"\x00" + arr[y].tobytes() for y in range(h))

    def chunk(t, d):
        c = struct.pack(">I", len(d)) + t + d
        return c + struct.pack(">I", zlib.crc32(t + d) & 0xFFFFFFFF)

    png = (b"\x89PNG\r\n\x1a\n"
           + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, ctype, 0, 0, 0))
           + chunk(b"IDAT", zlib.compress(raw, 6))
           + chunk(b"IEND", b""))
    with open(os.path.join(OUT, name), "wb") as f:
        f.write(png)
    print("wrote", name, flush=True)


def save_albedo(name, rgb):
    write_png(name + ".png", rgb * 255.0)


def save_normal(name, height, strength):
    gx = (np.roll(height, -1, 1) - np.roll(height, 1, 1)) * 0.5 * strength
    gy = (np.roll(height, -1, 0) - np.roll(height, 1, 0)) * 0.5 * strength
    n = np.stack([-gx, gy, np.ones_like(height)], -1)
    n /= np.linalg.norm(n, axis=-1, keepdims=True)
    write_png(name + "_n.png", (n * 0.5 + 0.5) * 255.0)


# ------------------------------------------------------------------ noise

def fnoise(beta, seed, ax=1.0, ay=1.0):
    """Periodic noise with a 1/f^beta power spectrum, standardised to mean 0, std 1.
    ay > 1 stretches features vertically, ax > 1 horizontally."""
    rng = np.random.default_rng(seed)
    white = rng.standard_normal((SIZE, SIZE))
    spec = np.fft.fft2(white)
    fy = np.fft.fftfreq(SIZE)[:, None] * SIZE
    fx = np.fft.fftfreq(SIZE)[None, :] * SIZE
    f = np.sqrt((fx * ax) ** 2 + (fy * ay) ** 2)
    f[0, 0] = 1.0
    amp = 1.0 / f ** (beta / 2.0)
    amp[0, 0] = 0.0
    n = np.fft.ifft2(spec * amp).real
    return (n - n.mean()) / (n.std() + 1e-9)


def smoothstep(a, b, x):
    t = np.clip((x - a) / (b - a), 0.0, 1.0)
    return t * t * (3 - 2 * t)


def grid():
    return np.mgrid[0:SIZE, 0:SIZE]


# ------------------------------------------------------------------ patterns

def brick(seed, bw=64, bh=16, mortar=3):
    """Returns colour (S,S,3), height 0..1 (mortar = 0), mortar mask."""
    rng = np.random.default_rng(seed)
    yy, xx = grid()
    row = yy // bh
    xs = (xx + (row % 2) * (bw // 2)) % SIZE
    lx, ly = xs % bw, yy % bh
    mort = (lx < mortar) | (ly < mortar)
    ids = row * (SIZE // bw) + xs // bw
    tone = rng.random(int(ids.max()) + 1)
    t = tone[ids]
    col = np.stack([0.50 + 0.14 * t, 0.22 + 0.07 * t, 0.15 + 0.05 * t], -1)
    col = col * (1.0 + 0.08 * fnoise(1.2, seed + 1))[..., None]
    col = np.where(mort[..., None], np.array([0.55, 0.52, 0.46]), col)
    edge = np.minimum(np.minimum(lx, bw - 1 - lx), np.minimum(ly, bh - 1 - ly))
    h = smoothstep(0, 5, edge) * (~mort)
    return col, h, mort


def ashlar(seed, base, row_h=(110, 170), blk_w=(170, 330), var=0.10, mortar=7, bevel=12):
    """Irregular cut-stone courses. Returns colour, height."""
    rng = np.random.default_rng(seed)
    S = SIZE
    dist = np.zeros((S, S), np.float32)
    bid = np.zeros((S, S), np.int32)
    y, n = 0, 0
    while y < S:
        rh = int(rng.integers(*row_h))
        if S - (y + rh) < row_h[0]:
            rh = S - y
        widths, tot = [], 0
        while tot < S:
            w = int(rng.integers(*blk_w))
            widths.append(w)
            tot += w
        widths[-1] -= tot - S
        if widths[-1] < blk_w[0] // 2 and len(widths) > 1:
            widths[-2] += widths[-1]
            widths.pop()
        rowd = np.zeros((rh, S), np.float32)
        rowi = np.zeros((rh, S), np.int32)
        x = 0
        for w in widths:
            ly, lx = np.mgrid[0:rh, 0:w]
            rowd[:, x:x + w] = np.minimum(np.minimum(lx, w - 1 - lx), np.minimum(ly, rh - 1 - ly))
            rowi[:, x:x + w] = n
            n += 1
            x += w
        shift = int(rng.integers(0, S))
        dist[y:y + rh] = np.roll(rowd, shift, 1)
        bid[y:y + rh] = np.roll(rowi, shift, 1)
        y += rh
    tone = rng.standard_normal(n + 1)[bid]
    low = fnoise(2.6, seed + 1)
    fine = fnoise(1.0, seed + 2)
    stain = np.clip(fnoise(2.4, seed + 3, ay=8.0), 0, None)
    b = 1.0 + var * tone + 0.06 * low + 0.03 * fine - 0.07 * stain
    col = np.array(base)[None, None, :] * b[..., None]
    mort = dist < mortar * 0.5
    col = np.where(mort[..., None], np.array([0.30, 0.28, 0.25]) * (1 + 0.1 * fine[..., None]), col)
    h = smoothstep(0, bevel, dist) ** 0.7 + 0.12 * fine + 0.05 * low
    return col, h


def voronoi(cells, seed, sx=1.0, sy=1.0):
    rng = np.random.default_rng(seed)
    cs = SIZE / cells
    fx = rng.random((cells, cells))
    fy = rng.random((cells, cells))
    yy, xx = np.mgrid[0:SIZE, 0:SIZE].astype(np.float32)
    cx = (xx // cs).astype(int)
    cy = (yy // cs).astype(int)
    d1 = np.full((SIZE, SIZE), 1e9, np.float32)
    d2 = d1.copy()
    ident = np.zeros((SIZE, SIZE), np.int32)
    for dy in (-1, 0, 1):
        for dx in (-1, 0, 1):
            ci, cj = (cy + dy) % cells, (cx + dx) % cells
            px = (cx + dx + fx[ci, cj]) * cs
            py = (cy + dy + fy[ci, cj]) * cs
            d = np.hypot((xx - px) * sx, (yy - py) * sy)
            better = d < d1
            d2 = np.where(better, d1, np.minimum(d2, d))
            ident = np.where(better, ci * cells + cj, ident)
            d1 = np.where(better, d, d1)
    return d1, d2, ident


# ------------------------------------------------------------------ textures

def make_plaster(name, base, seed):
    low = fnoise(3.2, seed)
    mid = fnoise(2.2, seed + 1)
    fine = fnoise(0.9, seed + 2)
    streak = np.clip(fnoise(2.4, seed + 3, ay=10.0), 0, None)
    b = 1.0 + 0.075 * low + 0.04 * mid + 0.022 * fine - 0.075 * streak
    alb = np.array(base)[None, None, :] * b[..., None]

    # Patches where the plaster has fallen off and the brick shows through
    cn = fnoise(2.8, seed + 4)
    chip = cn > 1.55
    rim = (cn > 1.35) & ~chip
    bcol, bh, _ = brick(seed + 5)
    alb = np.where(rim[..., None], alb * 0.86, alb)
    alb = np.where(chip[..., None], bcol * (0.92 + 0.08 * low[..., None]), alb)

    # Hairline cracks in a few areas
    crack_n = fnoise(2.0, seed + 6)
    crack = (np.abs(crack_n) < 0.035) & (fnoise(3.0, seed + 7) > 0.6)
    alb = np.where(crack[..., None], alb * 0.45, alb)

    h = 0.22 * fine + 0.15 * mid - 0.9 * chip + 0.3 * bh * chip - 0.12 * rim - 0.5 * crack
    save_albedo(name, np.clip(alb, 0, 1))
    save_normal(name, h, 3.0)


def make_stone(name, base, seed, **kw):
    col, h = ashlar(seed, base, **kw)
    save_albedo(name, np.clip(col, 0, 1))
    save_normal(name, h, 7.0)


def make_brick_tex(name, seed):
    col, h, mort = brick(seed)
    fine = fnoise(1.0, seed + 9)
    col = col * (1.0 + 0.06 * fine[..., None])
    save_albedo(name, np.clip(col, 0, 1))
    save_normal(name, h + 0.1 * fine, 5.0)


def make_roof(name, seed):
    rng = np.random.default_rng(seed)
    tw, th = 64, 128
    yy, xx = grid()
    col_i = xx // tw
    row_i = yy // th
    u = (xx % tw) / tw
    v = (yy % th) / th
    ridge = np.sqrt(np.clip(1.0 - (2 * u - 1) ** 2, 0, 1))
    # Each row of tiles overlaps the one above: a ramp with a shadowed lip
    h = ridge * 0.7 + v * 0.35
    lip = smoothstep(0.80, 1.0, v)
    tones = rng.random((SIZE // th + 1, SIZE // tw + 1))
    t = tones[row_i, col_i]
    base = np.stack([0.60 + 0.16 * t, 0.26 + 0.08 * t, 0.15 + 0.05 * t], -1)
    soot = np.clip(fnoise(2.4, seed + 1), 0, None)
    moss = np.clip(fnoise(2.8, seed + 2) - 1.3, 0, 0.6)
    fade = np.clip(fnoise(3.0, seed + 4), -1, 1) * 0.12
    col = base * (1.0 - 0.18 * soot[..., None] - 0.10 * lip[..., None] + fade[..., None])
    col = col * (1.0 - 0.8 * moss[..., None]) + np.array([0.36, 0.38, 0.24]) * 0.8 * moss[..., None]
    gap = smoothstep(0.0, 0.22, np.minimum(u, 1 - u))
    col = col * (0.68 + 0.32 * gap[..., None])
    save_albedo(name, np.clip(col, 0, 1))
    save_normal(name, h + 0.05 * fnoise(1.0, seed + 3), 4.0)


def make_wood(name, base, seed, plank_w=128):
    rng = np.random.default_rng(seed)
    yy, xx = grid()
    pid = xx // plank_w
    lx = xx % plank_w
    tones = rng.random(SIZE // plank_w + 1)
    grain = fnoise(1.6, seed + 1, ay=14.0)
    fine = fnoise(1.0, seed + 2, ay=10.0)
    ring = np.sin((grain * 2.2 + xx * 0.03) * 3.0) * 0.5 + 0.5
    b = 0.85 + 0.25 * tones[pid] + 0.10 * grain + 0.05 * ring
    col = np.array(base)[None, None, :] * b[..., None]
    gap = (lx < 4) | (lx > plank_w - 3)
    col = np.where(gap[..., None], col * 0.35, col)
    h = 0.15 * fine + 0.1 * grain - 0.8 * gap
    save_albedo(name, np.clip(col, 0, 1))
    save_normal(name, h, 3.0)


def make_cobble(name, seed):
    d1, d2, ident = voronoi(18, seed, sx=1.0, sy=1.35)
    rng = np.random.default_rng(seed + 1)
    tones = rng.random(18 * 18)
    t = tones[ident]
    gap = d2 - d1
    grain = fnoise(1.2, seed + 2)
    wear = fnoise(3.0, seed + 3)
    col = np.stack([0.50 + 0.14 * t, 0.46 + 0.12 * t, 0.40 + 0.10 * t], -1)
    col = col * (1 + 0.07 * grain + 0.05 * wear)[..., None]
    dome = smoothstep(0.0, 9.0, gap)
    col = col * (0.5 + 0.5 * dome[..., None])
    col = np.where((gap < 3.0)[..., None], np.array([0.20, 0.17, 0.13]), col)
    h = dome * 1.0 + 0.1 * grain
    save_albedo(name, np.clip(col, 0, 1))
    save_normal(name, h, 6.0)


def make_marble(name, base, vein, seed):
    n = fnoise(2.6, seed)
    n2 = fnoise(2.0, seed + 1)
    cloud = fnoise(3.0, seed + 2)
    v = np.exp(-(np.abs(np.sin(n * 2.0 + n2 * 1.2)) / 0.09) ** 2)
    col = np.array(base)[None, None, :] * (1 + 0.05 * cloud)[..., None]
    col = col * (1 - 0.45 * v[..., None]) + np.array(vein)[None, None, :] * 0.45 * v[..., None]
    save_albedo(name, np.clip(col, 0, 1))


def make_shutter(name, seed):
    """One shutter leaf, 256 x 512 laid into a 1024 px square-free image."""
    w, h = 256, 512
    rng = np.random.default_rng(seed)
    yy, xx = np.mgrid[0:h, 0:w]
    border = 22
    in_frame = (xx < border) | (xx >= w - border) | (yy < border) | (yy >= h - border)
    slat_h = 20
    v = (yy % slat_h) / slat_h
    slat = 0.80 + 0.28 * (1 - v) - 0.35 * smoothstep(0.80, 1.0, v)
    wear = rng.standard_normal((h, w))
    # cheap blur for wear/paint scratches
    for _ in range(3):
        wear = (wear + np.roll(wear, 1, 0) + np.roll(wear, 1, 1) + np.roll(wear, -1, 0) + np.roll(wear, -1, 1)) / 5
    wear = wear / wear.std()
    b = np.where(in_frame, 0.95, slat) * (1 + 0.05 * wear)
    b = np.where(((yy % 128) < 3) | ((yy % 128) > 124), b * 0.9, b)
    img = np.clip(b, 0, 1)[..., None] * np.array([0.92, 0.92, 0.92])
    arr = np.zeros((SIZE, SIZE, 3))
    arr[:h, :w] = img
    # keep the leaf at the top-left; the engine maps uv (0..0.25, 0..0.5)
    write_png(name + ".png", np.clip(arr * 255, 0, 255))


def make_awning(name, color):
    """Striped canvas, 25 cm stripes on a 4 m tile, with a woven look."""
    yy, xx = grid()
    stripe = ((xx // 64) % 2) == 0
    cream = np.array([0.88, 0.84, 0.72])
    base = np.where(stripe[..., None], np.array(color)[None, None, :], cream[None, None, :])
    fine = fnoise(0.8, 950)
    weave = np.sin(xx * 0.9) * np.sin(yy * 0.9)
    col = base * (1.0 + 0.05 * fine[..., None] + 0.03 * weave[..., None])
    stain = np.clip(fnoise(2.4, 951, ay=6.0), 0, None)
    col = col * (1.0 - 0.10 * stain[..., None])
    save_albedo(name, np.clip(col, 0, 1))
    save_normal(name, 0.25 * weave + 0.1 * fine, 2.0)


def make_ivy(name):
    """Ivy clinging to a wall: dense at the bottom, thinning upward. 512 x 512, alpha-cut."""
    S = 512
    rng = np.random.default_rng(970)
    rgb = np.zeros((S, S, 3))
    alpha = np.zeros((S, S), bool)
    yy, xx = np.mgrid[0:S, 0:S]
    greens = [(0.16, 0.32, 0.12), (0.22, 0.42, 0.14), (0.12, 0.26, 0.10), (0.30, 0.46, 0.18)]
    # vines first
    for _ in range(7):
        x = rng.uniform(S * 0.2, S * 0.8)
        for y in range(S - 1, int(S * rng.uniform(0.1, 0.5)), -1):
            x += rng.normal(0, 1.2)
            xi = int(np.clip(x, 2, S - 3))
            alpha[y, xi - 1:xi + 1] = True
            rgb[y, xi - 1:xi + 1] = (0.20, 0.14, 0.08)
    n_leaves = 2300
    for i in range(n_leaves):
        # more leaves low down, fewer high up; they cluster toward the middle
        y = S * (1.0 - rng.beta(1.0, 2.3))
        x = S * np.clip(rng.normal(0.5, 0.22), 0.04, 0.96)
        r = rng.uniform(9, 17)
        ang = rng.uniform(0, np.pi)
        x0, x1 = int(max(0, x - r - 2)), int(min(S, x + r + 2))
        y0, y1 = int(max(0, y - r - 2)), int(min(S, y + r + 2))
        if x1 <= x0 or y1 <= y0:
            continue
        lx = xx[y0:y1, x0:x1] - x
        ly = yy[y0:y1, x0:x1] - y
        u = lx * np.cos(ang) + ly * np.sin(ang)
        v = -lx * np.sin(ang) + ly * np.cos(ang)
        m = (u / r) ** 2 + (v / (r * 0.55)) ** 2 < 1.0
        col = np.array(greens[rng.integers(0, len(greens))]) * rng.uniform(0.8, 1.15)
        shade = 0.85 + 0.3 * (u / r + 1) * 0.5
        sub = rgb[y0:y1, x0:x1]
        sub[m] = col[None, :] * shade[m][:, None]
        alpha[y0:y1, x0:x1] |= m
    out = np.zeros((S, S, 4))
    out[..., :3] = np.clip(rgb, 0, 1) * 255
    out[..., 3] = alpha * 255
    write_png(name + ".png", out)


def make_iron(name):
    """Wrought-iron balustrade, alpha-cut. 256 x 256."""
    S = 256
    yy, xx = np.mgrid[0:S, 0:S]
    a = np.zeros((S, S), bool)
    a |= (yy < 14)                       # top rail
    a |= (yy > S - 18)                   # bottom rail
    a |= ((xx % 32) > 12) & ((xx % 32) < 18) & (yy > 10)  # bars
    a |= ((yy > 110) & (yy < 118))       # mid rail
    cx, cy = (xx % 64) - 32, yy - 64
    r = np.sqrt(cx ** 2 + cy ** 2)
    a |= (r > 17) & (r < 22) & (yy > 40) & (yy < 90)       # scroll circles
    rgb = np.zeros((S, S, 3)) + 0.06
    out = np.zeros((S, S, 4))
    out[..., :3] = rgb * 255
    out[..., 3] = a * 255
    write_png(name + ".png", out)


# ------------------------------------------------------------------ main

PLASTER = {
    "ochre": (0.80, 0.62, 0.36),
    "terracotta": (0.74, 0.43, 0.29),
    "cream": (0.83, 0.76, 0.60),
    "pink": (0.78, 0.58, 0.50),
    "sage": (0.60, 0.64, 0.50),
    "rust": (0.64, 0.37, 0.25),
    "gray": (0.68, 0.66, 0.60),
    "yellow": (0.86, 0.73, 0.42),
}

# ------------------------------------------------------------------ people

def _ell(X, Y, cx, cy, rx, ry):
    return ((X - cx) / rx) ** 2 + ((Y - cy) / ry) ** 2


def _gauss(X, Y, cx, cy, sx, sy):
    return np.exp(-(((X - cx) / sx) ** 2 + ((Y - cy) / sy) ** 2))


def make_face(name, skin, hair, eye, seed, stubble=False, bald_top=False):
    """Face texture for a planar front projection of the head: X, Y in [-1, 1], Y up.
    The top-left 12 px block is pure hair colour and the bottom-right block pure skin:
    the back of the head samples those."""
    S = 256
    rng = np.random.default_rng(seed)
    jj, ii = np.meshgrid(np.arange(S), np.arange(S))
    X = jj / (S - 1) * 2 - 1
    Y = 1 - ii / (S - 1) * 2
    sk = np.array(skin)
    col = np.ones((S, S, 3)) * sk
    grain = fnoise(1.0, seed)[:S, :S] if False else rng.standard_normal((S, S))
    for _ in range(2):
        grain = (grain + np.roll(grain, 1, 0) + np.roll(grain, 1, 1) + np.roll(grain, -1, 0) + np.roll(grain, -1, 1)) / 5
    grain /= grain.std() + 1e-6
    col *= (1 + 0.018 * grain)[..., None]
    r = np.sqrt(X ** 2 * 0.9 + Y ** 2)
    col *= (1 - 0.20 * smoothstep(0.55, 1.05, r))[..., None]
    # cheeks, sockets, nose
    col += np.array([0.045, -0.01, -0.015]) * (_gauss(X, Y, 0.45, -0.15, 0.18, 0.14) + _gauss(X, Y, -0.45, -0.15, 0.18, 0.14))[..., None]
    for sx in (-1, 1):
        col *= (1 - 0.16 * _gauss(X, Y, sx * 0.33, 0.13, 0.17, 0.11))[..., None]
    col *= (1 + 0.07 * _gauss(X, Y, 0, -0.05, 0.05, 0.2))[..., None]        # nose ridge highlight
    col *= (1 - 0.18 * _gauss(X, Y, 0, -0.27, 0.11, 0.04))[..., None]       # under the nose
    for sx in (-1, 1):
        col *= (1 - 0.10 * _gauss(X, Y, sx * 0.13, -0.08, 0.04, 0.12))[..., None]  # nose sides
        nost = _ell(X, Y, sx * 0.065, -0.235, 0.035, 0.018) < 1
        col[nost] *= 0.45
    # eyes
    for sx in (-1, 1):
        cx, cy = sx * 0.34, 0.11
        e = _ell(X, Y, cx, cy, 0.118, 0.05)
        sclera = e < 1
        col[sclera] = np.array([0.90, 0.87, 0.82])
        ir = _ell(X, Y, cx, cy - 0.004, 0.044, 0.046) < 1
        col[ir & sclera] = np.array(eye)
        pu = _ell(X, Y, cx, cy - 0.005, 0.022, 0.024) < 1
        col[pu & sclera] = np.array([0.03, 0.03, 0.03])
        hl = _ell(X, Y, cx + 0.015, cy + 0.015, 0.011, 0.011) < 1
        col[hl & sclera] = np.array([0.95, 0.95, 0.95])
        lid = (e >= 1) & (e < 1.55) & (Y > cy - 0.01)
        col[lid] = col[lid] * 0.35 + np.array([0.06, 0.04, 0.03]) * 0.65
        low = (e >= 1) & (e < 1.3) & (Y < cy)
        col[low] *= 0.8
        # eyebrow
        bc = 0.275 + 0.045 * np.cos((X - cx) * 5.5)
        brow = (np.abs(Y - bc) < 0.032 - 0.012 * np.abs(X - cx) / 0.18) & (np.abs(X - cx) < 0.19)
        col[brow] = col[brow] * 0.25 + np.array(hair) * 0.75
    # mouth
    lips = _ell(X, Y, 0, -0.48, 0.2, 0.055) < 1
    lipcol = sk * np.array([0.82, 0.62, 0.60])
    col[lips] = col[lips] * 0.3 + lipcol * 0.7
    mline = (np.abs(Y - (-0.48 + 0.10 * X ** 2)) < 0.011) & (np.abs(X) < 0.19)
    col[mline] = np.array([0.22, 0.10, 0.09])
    col *= (1 - 0.12 * _gauss(X, Y, 0, -0.62, 0.15, 0.05))[..., None]       # under the lip
    col *= (1 - 0.15 * smoothstep(-0.7, -0.98, Y) * (np.abs(X) < 0.8))[..., None]  # jaw shade
    if stubble:
        st = (Y < -0.25) & (np.abs(X) < 0.75) & (Y > -0.98)
        sn = rng.random((S, S)) < 0.35
        col[st & sn] *= 0.72
        col[st] *= 0.93
    # hair line and sideburns
    hn = rng.random((S, S))
    hairline = 0.66 - 0.10 * X ** 2 + (0.08 if bald_top else 0.0)
    hairmask = (Y > hairline) | ((np.abs(X) > 0.83) & (Y > 0.02))
    hc = np.array(hair) * (0.85 + 0.3 * hn)[..., None]
    col = np.where(hairmask[..., None], hc, col)
    col[:12, :12] = np.array(hair)
    col[-12:, -12:] = sk
    save_albedo(name, np.clip(col, 0, 1))


def make_cloth(name, seed):
    """Neutral wool weave, tinted per uniform in the engine."""
    yy, xx = grid()
    weave = np.sin(xx * 1.6) * np.sin(yy * 1.6)
    fine = fnoise(0.9, seed)
    low = fnoise(2.6, seed + 1)
    b = 0.82 + 0.05 * weave + 0.04 * fine + 0.05 * low
    col = np.stack([b, b, b], -1)
    save_albedo(name, np.clip(col, 0, 1))
    save_normal(name, 0.35 * weave + 0.15 * fine, 1.6)


def make_leather(name, seed):
    fine = fnoise(1.2, seed)
    low = fnoise(2.8, seed + 1)
    b = 0.85 + 0.06 * fine + 0.08 * low
    col = np.stack([b, b, b], -1)
    save_albedo(name, np.clip(col, 0, 1))
    save_normal(name, 0.3 * fine, 2.0)


if __name__ == "__main__":
    for i, (k, c) in enumerate(PLASTER.items()):
        make_plaster("plaster_" + k, c, 100 + i * 17)
    make_stone("stone_ashlar", (0.66, 0.60, 0.50), 300)
    make_stone("stone_paving", (0.72, 0.69, 0.62), 310, row_h=(180, 260), blk_w=(260, 480), mortar=6, bevel=8)
    make_brick_tex("brick", 400)
    make_roof("roof_tile", 500)
    make_wood("wood_planks", (0.58, 0.40, 0.24), 600)
    make_cobble("cobble", 700)
    make_marble("marble_white", (0.80, 0.78, 0.73), (0.42, 0.42, 0.44), 800)
    make_marble("marble_green", (0.22, 0.42, 0.32), (0.80, 0.90, 0.82), 810)
    make_marble("marble_pink", (0.80, 0.58, 0.56), (0.95, 0.85, 0.80), 820)
    make_awning("awning_red", (0.62, 0.15, 0.13), )
    make_awning("awning_green", (0.20, 0.40, 0.26))
    make_awning("awning_blue", (0.20, 0.30, 0.50))
    make_awning("awning_cream", (0.86, 0.72, 0.38))
    make_shutter("shutter", 900)
    make_iron("iron_rail")
    make_ivy("ivy")
    SKINS = [(0.86, 0.68, 0.56), (0.78, 0.58, 0.44), (0.70, 0.50, 0.38), (0.90, 0.75, 0.65),
             (0.62, 0.44, 0.33), (0.82, 0.64, 0.52), (0.88, 0.72, 0.60), (0.74, 0.55, 0.42)]
    HAIRS = [(0.12, 0.08, 0.05), (0.05, 0.04, 0.04), (0.35, 0.24, 0.14), (0.62, 0.50, 0.30),
             (0.18, 0.12, 0.08), (0.45, 0.44, 0.42), (0.08, 0.06, 0.05), (0.55, 0.40, 0.22)]
    EYES = [(0.30, 0.20, 0.12), (0.25, 0.40, 0.58), (0.30, 0.42, 0.28), (0.22, 0.15, 0.10),
            (0.35, 0.50, 0.62), (0.28, 0.18, 0.10), (0.40, 0.30, 0.18), (0.30, 0.45, 0.55)]
    for i in range(8):
        make_face("face_%d" % i, SKINS[i], HAIRS[i], EYES[i], 1000 + i, stubble=(i % 3 == 0), bald_top=(i == 5))
    make_cloth("cloth", 1100)
    make_leather("leather", 1110)
    print("done")

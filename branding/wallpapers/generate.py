#!/usr/bin/env python3
"""AngoraOS stok duvar kâğıtları.

Her tasarım 8K'da (7680x4320) prosedürel olarak çizilir, sonra Lanczos ile
alt çözünürlüklere küçültülür. Logo branding/logo/*.svg'den rsvg-convert ile alınır.

Kullanım (derleme makinesinde):
    python3 generate.py <çıktı_dizini> [önizleme_dizini] [tasarım ...]

Gerekenler: python3-numpy python3-pil python3-scipy librsvg2-bin
"""

import io
import os
import subprocess
import sys

import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
LOGO_DIR = os.path.join(HERE, "..", "logo")

W, H = 7680, 4320
SIZES = [(7680, 4320), (5120, 2880), (3840, 2160), (2560, 1440), (1920, 1080)]
A = W / H

# Piksel koordinatları (0..1), en-boy düzeltmeli x için ux = u * A
_v, _u = np.mgrid[0:H, 0:W].astype(np.float32)
U = _u / W
V = _v / H
del _u, _v


# ── Yardımcılar ──────────────────────────────────────────────

def hexc(h):
    h = h.lstrip("#")
    return np.array([int(h[i:i + 2], 16) / 255.0 for i in (0, 2, 4)], dtype=np.float32)


def smoothstep(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0), 0.0, 1.0)
    return t * t * (3 - 2 * t)


def lerp(a, b, t):
    """a, b: renk (3,), t: (H,W) → (H,W,3)"""
    t = t[..., None]
    return a * (1 - t) + b * t


def gradient_stops(t, stops):
    """t: (H,W) 0..1; stops: [(konum, '#renk'), ...] → (H,W,3)"""
    out = np.zeros(t.shape + (3,), dtype=np.float32)
    pos = [p for p, _ in stops]
    cols = [hexc(c) for _, c in stops]
    for i in range(len(stops) - 1):
        lo, hi = pos[i], pos[i + 1]
        m = (t >= lo) & (t <= hi) if i == len(stops) - 2 else (t >= lo) & (t < hi)
        k = np.clip((t - lo) / (hi - lo), 0, 1)
        k = k * k * (3 - 2 * k)
        out[m] = (cols[i] * (1 - k[m, None]) + cols[i + 1] * k[m, None])
    out[t < pos[0]] = cols[0]
    out[t > pos[-1]] = cols[-1]
    return out


def radial(cx, cy, r):
    """(cx,cy) merkezli, r yarıçaplı 0..1 uzaklık (en-boy düzeltmeli)."""
    return np.sqrt(((U - cx) * A) ** 2 + (V - cy) ** 2) / r


def glow(img, cx, cy, r, color, strength):
    d = radial(cx, cy, r)
    g = np.exp(-d * d * 2.5) * strength
    img += hexc(color) * g[..., None]


def blur_small(arr, radius_px, scale=8):
    """Büyük yarıçaplı bulanıklığı düşük çözünürlükte yapıp geri büyütür (hızlı)."""
    from scipy.ndimage import gaussian_filter

    h, w = arr.shape
    small = Image.fromarray(arr.astype(np.float32), "F").resize((w // scale, h // scale), Image.BILINEAR)
    blurred = gaussian_filter(np.asarray(small, dtype=np.float32), radius_px / scale / 2)
    big = Image.fromarray(blurred, "F").resize((w, h), Image.BICUBIC)
    return np.clip(np.asarray(big, dtype=np.float32), 0, 1)


def logo_alpha(variant, height_px):
    """Logoyu verilen yükseklikte alfa maskesi olarak döndürür (h, w)."""
    svg = os.path.join(LOGO_DIR, f"angoraos-logo-{variant}.svg")
    png = subprocess.run(["rsvg-convert", "-h", str(height_px), svg], check=True, capture_output=True).stdout
    im = Image.open(io.BytesIO(png)).convert("RGBA")
    return np.asarray(im, dtype=np.float32)[..., 3] / 255.0


def place(mask, cx, cy):
    """Maskeyi tam ekran bir alfa katmanına (cx,cy merkezli) yerleştirir."""
    layer = np.zeros((H, W), dtype=np.float32)
    h, w = mask.shape
    x0 = int(cx * W - w / 2)
    y0 = int(cy * H - h / 2)
    layer[y0:y0 + h, x0:x0 + w] = mask
    return layer


def composite(img, alpha, color, opacity=1.0):
    a = (alpha * opacity)[..., None]
    img[:] = img * (1 - a) + hexc(color) * a


def add_logo(img, cx, cy, height, color="#ffffff", opacity=0.95, glow_color=None, glow_strength=0.0, shadow=0.0):
    mask = place(logo_alpha("beyaz", int(height * H)), cx, cy)
    if glow_color:
        g = blur_small(mask, height * H * 0.18)
        img += hexc(glow_color) * (g * glow_strength)[..., None]
    if shadow:
        s = blur_small(np.roll(mask, int(H * 0.006), axis=0), height * H * 0.05)
        img *= (1 - s * shadow)[..., None]
    composite(img, mask, color, opacity)


def finish(img, seed):
    """Bantlaşmayı önlemek için hafif tanecik (±1 LSB üçgen dither)."""
    rng = np.random.default_rng(seed)
    noise = (rng.random((H, W), dtype=np.float32) - rng.random((H, W), dtype=np.float32)) / 255.0
    img += noise[..., None] * 1.2
    return (np.clip(img, 0, 1) * 255 + 0.5).astype(np.uint8)


def band_cover(v_edge):
    """Kenar çizgisinin altındaki alanı yumuşak (kenar yumuşatmalı) kaplama olarak verir."""
    return np.clip((V - v_edge) * H + 0.5, 0, 1)


# ── Tasarımlar ───────────────────────────────────────────────

def gece():
    t = smoothstep(0.0, 1.0, radial(0.5, 0.44, 1.05))
    img = lerp(hexc("#1e2c52"), hexc("#03040a"), t)
    glow(img, 0.82, 0.92, 0.75, "#2b1b55", 0.55)
    glow(img, 0.12, 0.05, 0.55, "#0f2a4a", 0.45)
    add_logo(img, 0.5, 0.46, 0.22, glow_color="#5b7cff", glow_strength=0.55)
    return finish(img, 1)


def tiftik():
    img = lerp(hexc("#0b0806"), hexc("#1a120a"), V)
    cols = ["#2e2112", "#4f3a1e", "#7d5f33", "#b8955a", "#e6d2a3"]
    phase = [0.0, 0.17, 0.33, 0.52, 0.71]
    for k, c in enumerate(cols):
        edge = (0.42 + 0.105 * k
                + 0.065 * np.sin(2 * np.pi * (0.75 * U + phase[k]))
                + 0.022 * np.sin(2 * np.pi * (2.3 * U + phase[k] * 1.7))
                - 0.10 * (U - 0.5))
        cov = band_cover(edge)
        d = np.maximum(V - edge, 0)
        base = hexc(c)
        # Bant içinde aşağı doğru hafif koyulaşma + üst kenarda ipeksi parlaklık
        shade = (1 - np.clip(d * 2.2, 0, 0.45))[..., None] * base
        shine = (np.exp(-d / 0.010) * 0.30)[..., None] * hexc("#fff3d6")
        layer = shade + shine
        # Bir önceki katmanın üzerine yumuşak gölge
        shadow = np.exp(-np.maximum(edge - V, 0) / 0.025) * 0.35 * (V < edge)
        img *= (1 - shadow * 0.6)[..., None]
        img[:] = img * (1 - cov[..., None]) + layer * cov[..., None]
    add_logo(img, 0.5, 0.24, 0.16, color="#f4e7c6", opacity=0.92, glow_color="#c9a86a", glow_strength=0.35)
    return finish(img, 2)


def kapadokya():
    img = gradient_stops(V, [(0.0, "#17142f"), (0.30, "#4a3470"), (0.50, "#b86386"), (0.64, "#f2a46a"), (0.75, "#ffd39a")])
    glow(img, 0.5, 0.66, 0.55, "#ffcf8a", 0.45)
    rng = np.random.default_rng(7)
    layers = [
        (0.66, "#9b6a86", 0.030, 0.55),
        (0.72, "#6d4466", 0.050, 0.70),
        (0.80, "#3f2643", 0.080, 0.85),
        (0.90, "#1e1022", 0.110, 1.00),
    ]
    for base, col, cone_h, opacity in layers:
        edge = base + 0.012 * np.sin(2 * np.pi * (1.3 * U + rng.random())) + 0.006 * np.sin(2 * np.pi * (4.1 * U + rng.random()))
        # Peri bacaları: geniş gövde, yuvarlak konik uç, üstte taşan şapka taşı
        for _ in range(int(4 + 5 * rng.random())):
            c = rng.random()
            w = 0.018 + 0.022 * rng.random()
            h = cone_h * (0.9 + 1.1 * rng.random())
            d = np.abs(U - c) / w
            body = np.sqrt(np.clip(1 - d ** 2.2, 0, 1))   # yuvarlak omuzlu gövde
            edge = np.minimum(edge, edge - h * body)
            # Şapka: gövdenin tepesinde, gövdeden biraz geniş, basık elips
            cw = w * 0.42
            cd = np.abs(U - c) / cw
            cap = np.sqrt(np.clip(1 - cd ** 2, 0, 1)) * h * 0.10
            top = base - h - 0.004
            edge = np.where(cd < 1, np.minimum(edge, top - cap), edge)
        cov = band_cover(edge)
        # Pus: uzak katmanlar gökle karışır
        layer = hexc(col) * (1 - 0.12 * np.clip((V - edge) * 8, 0, 1))[..., None]
        a = (cov * opacity)[..., None]
        img[:] = img * (1 - a) + layer * a
    add_logo(img, 0.5, 0.30, 0.13, color="#fff4e6", opacity=0.88, glow_color="#ffd9a8", glow_strength=0.4)
    return finish(img, 3)


def bogaz():
    img = lerp(hexc("#04101f"), hexc("#0a2a4a"), V)
    cols = ["#0b3a63", "#0e5f92", "#1b8bbf", "#45b9da", "#a6e3ee"]
    phase = [0.05, 0.28, 0.47, 0.66, 0.9]
    for k, c in enumerate(cols):
        edge = (0.30 + 0.14 * k
                + 0.10 * np.sin(2 * np.pi * (0.55 * U + phase[k]))
                + 0.028 * np.sin(2 * np.pi * (1.9 * U + phase[k] * 2.1))
                + 0.16 * (U - 0.5))
        cov = band_cover(edge)
        d = np.maximum(V - edge, 0)
        base = hexc(c)
        top = np.clip(1 - d * 3.0, 0.55, 1)[..., None]
        layer = base * top + (np.exp(-d / 0.006) * 0.25)[..., None] * hexc("#e8fbff")
        shadow = np.exp(-np.maximum(edge - V, 0) / 0.02) * (V < edge)
        img *= (1 - shadow * 0.35)[..., None]
        img[:] = img * (1 - cov[..., None]) + layer * cov[..., None]
    add_logo(img, 0.5, 0.36, 0.19, opacity=0.96, shadow=0.35, glow_color="#7fd4ff", glow_strength=0.25)
    return finish(img, 4)


def acik():
    img = lerp(hexc("#f5f6f8"), hexc("#dde2ea"), smoothstep(0, 1, 0.6 * V + 0.4 * U))
    glow(img, 0.2, 0.25, 0.6, "#dce6ff", 0.35)
    glow(img, 0.85, 0.8, 0.6, "#ffe6d8", 0.30)
    img = np.clip(img, 0, 1)
    mask = place(logo_alpha("siyah", int(0.62 * H)), 0.5, 0.5)
    # Kabartma: üstte açık, altta koyu kaydırılmış kopya
    off = int(H * 0.004)
    hi = np.roll(mask, -off, axis=0)
    lo = np.roll(mask, off, axis=0)
    img += (hi * 0.05)[..., None]
    img -= (lo * 0.06)[..., None]
    composite(img, mask, "#c9ced8", 0.35)
    return finish(img, 5)


DESIGNS = {
    "gece": gece,
    "tiftik": tiftik,
    "kapadokya": kapadokya,
    "bogaz": bogaz,
    "acik": acik,
}


def main():
    out = sys.argv[1] if len(sys.argv) > 1 else "out"
    prev = sys.argv[2] if len(sys.argv) > 2 else None
    names = sys.argv[3:] or list(DESIGNS)
    for name in names:
        print(f"[+] {name}: 8K çiziliyor...", flush=True)
        arr = DESIGNS[name]()
        im = Image.fromarray(arr, "RGB")
        d = os.path.join(out, name)
        os.makedirs(d, exist_ok=True)
        for w, h in SIZES:
            im2 = im if (w, h) == (W, H) else im.resize((w, h), Image.LANCZOS)
            p = os.path.join(d, f"angoraos-{name}-{w}x{h}.jpg")
            im2.save(p, "JPEG", quality=95, subsampling=0, optimize=True)
            print(f"    {w}x{h}  {os.path.getsize(p) // 1024} KB", flush=True)
        if prev:
            os.makedirs(prev, exist_ok=True)
            im.resize((1920, 1080), Image.LANCZOS).save(os.path.join(prev, f"{name}.jpg"), "JPEG", quality=88)


if __name__ == "__main__":
    main()

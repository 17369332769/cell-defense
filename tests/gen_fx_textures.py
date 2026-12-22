"""
生成 3 张纯数学程序化通用光效贴图到 assets/art/fx/（确定性、零锯齿、极小体积）：
  - glow_soft.png   (128x128 RGBA) 平滑径向软光晕，配合 Additive 任意着色发光
  - ring_soft.png   (128x128 RGBA) 柔和径向冲击波环，用于爆炸/脉冲/底座柔光
  - noise_cloud.png (128x128 RGBA) 径向衰减有机生物云雾，用于毒雾/腐蚀池/火焰叠层
"""
import math
import os
from PIL import Image

OUT_DIR = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "assets", "art", "fx")
os.makedirs(OUT_DIR, exist_ok=True)


def gen_glow_soft(size=128):
    im = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    px = im.load()
    c = (size - 1) * 0.5
    for y in range(size):
        for x in range(size):
            r = math.hypot(x - c, y - c) / c
            if r >= 1.0:
                continue
            # 中心亮核 + 柔和指数外散（无硬边）
            v = math.exp(-3.6 * r * r) * (1.0 - r * r)
            a = max(0, min(255, int(round(v * 255.0))))
            px[x, y] = (255, 255, 255, a)
    im.save(os.path.join(OUT_DIR, "glow_soft.png"), optimize=True)


def gen_ring_soft(size=128):
    im = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    px = im.load()
    c = (size - 1) * 0.5
    for y in range(size):
        for x in range(size):
            r = math.hypot(x - c, y - c) / c
            if r >= 1.0:
                continue
            # 半径 0.72 处亮环 + 向内外平滑羽化
            d = (r - 0.72) / 0.16
            ring = math.exp(-d * d * 1.4)
            inner = math.exp(-((r - 0.52) / 0.25) ** 2) * 0.18
            v = min(1.0, (ring + inner) * (1.0 - max(0.0, (r - 0.88) / 0.12)))
            a = max(0, min(255, int(round(v * 255.0))))
            px[x, y] = (255, 255, 255, a)
    im.save(os.path.join(OUT_DIR, "ring_soft.png"), optimize=True)


def _hash2(ix, iy):
    n = (ix * 374761393 + iy * 668265263) ^ 0x5BF03635
    n = (n ^ (n >> 13)) * 1274126177
    return ((n ^ (n >> 16)) & 0xFFFF) / 65535.0


def _vnoise(x, y):
    ix, iy = int(math.floor(x)), int(math.floor(y))
    fx, fy = x - ix, y - iy
    ux = fx * fx * (3.0 - 2.0 * fx)
    uy = fy * fy * (3.0 - 2.0 * fy)
    a = _hash2(ix, iy)
    b = _hash2(ix + 1, iy)
    c = _hash2(ix, iy + 1)
    d = _hash2(ix + 1, iy + 1)
    return a + (b - a) * ux + (c - a) * uy + (a - b - c + d) * ux * uy


def _fbm(x, y):
    val = 0.0
    amp = 0.52
    freq = 1.0
    for _ in range(4):
        val += amp * _vnoise(x * freq, y * freq)
        freq *= 2.07
        amp *= 0.48
    return val


def gen_noise_cloud(size=128):
    im = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    px = im.load()
    c = (size - 1) * 0.5
    for y in range(size):
        for x in range(size):
            nx = (x - c) / c
            ny = (y - c) / c
            r = math.hypot(nx, ny)
            if r >= 1.0:
                continue
            n = _fbm(nx * 2.6 + 5.1, ny * 2.6 + 3.7)
            falloff = max(0.0, 1.0 - r * r) ** 1.6
            v = max(0.0, min(1.0, (0.35 + 0.85 * n) * falloff))
            lum = int(round(205 + 50 * min(1.0, n)))
            a = max(0, min(255, int(round(v * 235.0))))
            px[x, y] = (lum, lum, lum, a)
    im.save(os.path.join(OUT_DIR, "noise_cloud.png"), optimize=True)


if __name__ == "__main__":
    gen_glow_soft()
    gen_ring_soft()
    gen_noise_cloud()
    print("[gen_fx] Generated 3 FX textures in", OUT_DIR)

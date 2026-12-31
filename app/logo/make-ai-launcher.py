# Makes the icon of the AI Launcher. Run: python app\logo\make-ai-launcher.py   (needs numpy and Pillow; half a minute)
# "Orb", since 2026-12-31 (user: "such a light thing like the jarvis logo"): a sphere's thin skin is pushed about on the sphere, and where it
# folds the light piles up. Nothing is drawn by hand: millions of points of the skin are counted where they land. The live orb in the window
# (ui/orb.js) has the same skin (SKIN) and colours, so the icon is one moment of it.
# Writes ai-launcher-orb.png (512), .ico, ai-launcher-orb-80.png (the plain window) and ui/orb.png (96, the title bar).
# The smaller the size, the stronger rim and light. A new look needs a new NAME, here, as $AppIcon in app/Common.ps1 and in app/Classic.ps1:
# Windows keeps showing an old icon for a file name it has cached.
import io, os, struct
from concurrent.futures import ProcessPoolExecutor
import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
NAME = 'ai-launcher-orb'
SKIN = [[0.4046, 2.5835, 2.0015], [0.5523, 2.4309, 2.456], [0.4401, 1.7846, 0.6717], [0.0835, 4.6034, 1.6149], [0.0629, 4.4847, 5.1108]]   # strength, how fine, shift


def push(p, waves, time=0.):
    x, y, z = p; o = np.zeros_like(p)
    for a, f, s in waves:
        o[0] += a * np.sin(f * y + s + time) * np.cos(f * .7 * z - s); o[1] += a * np.sin(f * z + s * 1.7) * np.cos(f * .8 * x + s + time * .6); o[2] += a * np.sin(f * x + s * 2.3 - time) * np.cos(f * .6 * y - s)
    return o


def step(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1); return t * t * (3 - 2 * t)


def light(n, radius, rim, gain, points):
    r = np.random.default_rng(1); got = np.zeros((3, n * n)); left = points; k = SKIN
    while left > 0:
        m = min(left, 3_000_000); left -= m; v = r.normal(size=(3, m)); v /= np.linalg.norm(v, axis=0)
        q = v + push(v, k); q = q + .55 * push(q, k[::-1], 1.); q /= np.linalg.norm(q, axis=0)
        glow = .05 + 1.5 * step(.25, .95, np.sin(2.1 * v[0] + k[0][2]) * np.cos(1.7 * v[1] - k[1][2]) + .5 * np.sin(2.6 * v[2] + k[2][2]))   # some of the skin glows, most is nearly clear
        t = .5 + .5 * np.sin(1.6 * v[1] + 1.9 * v[2] + k[1][2]); s = .5 + .5 * np.sin(2.3 * v[0] - 1.4 * v[1] + k[2][2])
        colour = [.06 + 1.12 * t + .45 * s * t, .07 + .22 * (1 - t) * s + .05 * t, 1.45 - .55 * t - .55 * s * t]                                  # blue, violet, pink, a little red
        at = ((-q[1] * radius + 1) * .5 * n).astype(int) * n + ((q[0] * radius + 1) * .5 * n).astype(int)
        for i in range(3): got[i] += np.bincount(at, weights=glow * colour[i], minlength=n * n)
    got = got.reshape(3, n, n) / (points / (n * n))
    y, x = np.mgrid[0:n, 0:n]; x = (x + .5) / n * 2 - 1; y = 1 - (y + .5) / n * 2; d = np.hypot(x, y); a = np.arctan2(y, x)
    line = np.exp(-((d - radius) / (.0085 * rim)) ** 2); halo = np.exp(-np.abs(d - radius) / (.045 * min(rim, 1.6))) * .30 + np.exp(-np.abs(d - radius) / .15) * .13
    a1 = .5 + .5 * np.cos(a - 2.2); a2 = .5 + .5 * np.cos(a + .7)
    edge = np.stack([.30 + .95 * a2 + .45 * (1 - a1) * (1 - a2), .16 + .42 * a1 * a2 + .10 * a1, 1.15 - .55 * (1 - a1) * (1 - a2)]); power = .55 + .75 * (.5 + .5 * np.sin(2 * a + .6)) * (.6 + .4 * np.sin(5 * a + 1))
    inside = step(radius + .012, radius - .01, d); l = got * inside * gain + edge * (line * 1.9 * power + halo * power) + np.array([.22, .04, .34])[:, None, None] * np.exp(-(d / .62) ** 2) * .10 * inside
    m = 1 - np.exp(-1.25 * l ** .86); white = 1 - np.exp(-.35 * np.maximum(l.max(0) - 1.6, 0)); rgb = np.clip(m + white * (1 - m) * .8, 0, 1)
    alpha = np.clip((d < radius + .004) + rgb.max(0) * 1.15 * np.exp(-np.maximum(d - radius, 0) / .09) * step(1, .93, d), 0, 1)               # the ball is dark glass, its shine is see-through
    return Image.fromarray((np.moveaxis(np.concatenate([np.where(alpha > 0, np.clip(rgb / np.maximum(alpha, .02), 0, 1), 0), alpha[None]]), 0, 2) * 255).astype(np.uint8))


if __name__ == '__main__':
    with ProcessPoolExecutor(3) as pool: large, medium, small = [f.result() for f in [pool.submit(light, *a) for a in ((896, .86, 1, 1.35, 20_000_000), (448, .89, 2.0, 1.9, 9_000_000), (384, .92, 4.0, 3.2, 8_000_000))]]
    at = lambda n: (large if n > 64 else medium if n > 32 else small).resize((n, n), Image.LANCZOS)
    base = os.path.join(HERE, NAME); at(512).save(base + '.png', optimize=True); at(80).save(base + '-80.png', optimize=True); medium.resize((96, 96), Image.LANCZOS).save(os.path.join(HERE, '..', 'ui', 'orb.png'), optimize=True)
    pictures = []
    for n in (256, 128, 64, 48, 40, 32, 24, 20, 16):
        b = io.BytesIO(); at(n).save(b, 'PNG', optimize=True); pictures.append((n, b.getvalue()))
    head = struct.pack('<HHH', 0, 1, len(pictures)); where = 6 + 16 * len(pictures)
    for n, b in pictures: head += struct.pack('<BBBBHHII', n % 256, n % 256, 0, 0, 1, 32, len(b), where); where += len(b)
    open(base + '.ico', 'wb').write(head + b''.join(b for _, b in pictures)); print(NAME, [(n, len(b)) for n, b in pictures])

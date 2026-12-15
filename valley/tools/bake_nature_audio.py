"""Offline source for Mai Valley's original environmental loops. Python, NumPy, SciPy, FFmpeg."""
from pathlib import Path
import numpy as np
from scipy.signal import butter, sosfilt
import subprocess

OUT = Path(__file__).resolve().parents[1] / 'godot' / 'assets' / 'ambience'
OUT.mkdir(parents=True, exist_ok=True)
SR = 32000
XFADE_SEC = 0.25
XFADE = int(round(XFADE_SEC * SR))
WARMUP_SEC = 0.85
WARMUP = int(round(WARMUP_SEC * SR))

rng = np.random.default_rng(425)
rand = rng.uniform
pi2 = np.pi * 2

target_len = 0
mix = np.zeros((1, 2))
t = np.zeros(1)


def band(n, lo, hi):
    filt = butter(2, [lo, hi], btype='band', fs=SR, output='sos')
    # Full IIR filter state warmup (>= 0.85s discarded pre-roll; longer for ultra-low modulation bands)
    pre = WARMUP if lo >= 1.0 else max(WARMUP, int(round(3.5 * SR)))
    raw = rng.normal(size=pre + n)
    result = sosfilt(filt, raw)[pre:]
    result = result - np.mean(result)
    return result / (np.std(result) + 1e-8)


def start(seconds):
    global mix, t, target_len
    target_len = int(round(SR * seconds))
    # Generate target_len + XFADE samples so tail [target_len : target_len + XFADE]
    # crossfades seamlessly into head [0 : XFADE] with continuous waveform & slope.
    mix = np.zeros((target_len + XFADE, 2), dtype=np.float64)
    t = np.arange(len(mix), dtype=np.float64) / SR


def air(lo, hi, amp, rate):
    shared = band(len(t), lo, hi)
    for c in range(2):
        layer = shared * .72 + band(len(t), lo, hi) * .70
        env = band(len(t), .05, rate)
        mix[:, c] += amp * layer * (1.0 + .28 * np.tanh(env))


def place(s, x, pan, echo=0):
    start_idx = round(s * SR) % target_len
    idx = np.arange(len(x))
    # Write event across the extended buffer (and wrap into tail if near seam)
    pos_main = (start_idx + idx) % target_len
    pan_gain = np.sqrt([1.0 - pan, 1.0 + pan])
    samples = x[:, None] * pan_gain
    mix[pos_main] += samples
    tail_mask = pos_main < XFADE
    if np.any(tail_mask):
        mix[pos_main[tail_mask] + target_len] += samples[tail_mask]
    if echo:
        place(s + .084, x * echo, -pan * .5)
        place(s + .173, x * echo * .41, pan * .32)


def note(d, curve, attack=.08):
    n = max(8, round(d * SR))
    u = np.arange(n, dtype=np.float64) / float(n)
    f = np.interp(u, np.linspace(0.0, 1.0, len(curve)), curve)
    phase = pi2 * np.cumsum(f * (1.0 + .006 * np.sin(u * d * pi2 * 35.0))) / SR
    env = np.minimum(1.0, u / attack) * np.minimum(1.0, (1.0 - u) / .26) * (np.sin(np.pi * u) ** .38)
    # Zero endpoints smoothly so discrete notes never introduce sub-sample clicks
    env[0] = 0.0
    env[-1] = 0.0
    return env * (np.sin(phase) + .104 * np.sin(2.0 * phase) + .033 * np.sin(3.0 * phase))


def bake(name, rms):
    # Remove any residual DC offset before loop crossfade
    centered = mix - np.mean(mix[:target_len], axis=0, keepdims=True)
    # Equal-power cosine crossfade (0.25s) folding [target_len : target_len + XFADE] into [0 : XFADE]:
    # At index 0: sin(0)*head + cos(0)*tail[0] == centered[target_len], directly adjacent to centered[target_len - 1]!
    # At index XFADE-1: sin(pi/2)*head + cos(pi/2)*tail == centered[XFADE - 1], directly adjacent to centered[XFADE]!
    theta = np.linspace(0.0, 0.5 * np.pi, XFADE, endpoint=True)[:, None]
    w_head = np.sin(theta)
    w_tail = np.cos(theta)
    loop = centered[:target_len].copy()
    loop[:XFADE] = centered[:XFADE] * w_head + centered[target_len:target_len + XFADE] * w_tail
    loop -= np.mean(loop, axis=0, keepdims=True)

    cur_rms = float(np.sqrt(np.mean(loop ** 2))) + 1e-9
    cur_peak = float(np.max(np.abs(loop))) + 1e-9
    loop *= min(rms / cur_rms, .76 / cur_peak)

    subprocess.run(
        [
            'ffmpeg', '-loglevel', 'error', '-y',
            '-f', 'f32le', '-ac', '2', '-ar', str(SR),
            '-i', '-',
            '-c:a', 'libvorbis', '-q:a', '5',
            str(OUT / (name + '.ogg'))
        ],
        input=loop.astype('<f4').tobytes(),
        check=True
    )


start(17)
air(65, 235, .36, .32)
air(220, 1050, .34, .74)
air(950, 4600, .24, 1.4)
air(3100, 7800, .09, 2.1)
mix[:] *= (1.0 + .28 * np.sin(pi2 * t * 2.0 / 17.0) + .13 * np.sin(pi2 * t * 5.0 / 17.0))[:, None]
for i in range(44):
    n = int(rand(.07, .43) * SR)
    place(rand(0, 17), band(n, 1700, 6300) * np.hanning(n) * rand(.04, .28), rand(-.82, .82))
bake('canopy', .132)

start(13)
air(118, 510, .32, 1.2)
air(540, 3150, .35, 3.0)
air(2250, 8200, .14, 2.0)
for i in range(2250):
    f = rand(380, 1300) * (1.75 if i % 4 else .66)
    u = np.arange(round(SR * rand(.011, .09))) / SR
    win = np.hanning(len(u)) if len(u) >= 8 else np.ones_like(u)
    bubble = np.sin(pi2 * f * u * (1.0 + u * rand(1.5, 5.0))) * np.exp(-u * rand(55, 160)) * np.minimum(u * 1450.0, 1.0)
    bubble[-min(16, len(bubble)):] *= np.linspace(1.0, 0.0, min(16, len(bubble)))
    place(rand(0, 13), bubble * rand(.12, 1.15), rand(-.9, .9))
bake('brook', .145)

start(19)
air(105, 690, .38, .6)
air(730, 3850, .29, 1.5)
air(3700, 11000, .24, 2.3)
for i in range(2700):
    n = int(rand(.013, .089) * SR)
    u = np.arange(n) / SR
    tap = band(n, rand(750, 2600), rand(4500, 10800)) * np.minimum(u * 4000.0, 1.0) * np.exp(-u * rand(74, 235))
    tap[0] = 0.0
    tap[-min(16, n):] *= np.linspace(1.0, 0.0, min(16, n))
    place(rand(0, 19), tap * rand(.08, 1.25), rand(-.96, .96))
for i in range(84):
    f = rand(460, 1600)
    place(rand(0, 19), note(.033, [f * .75, f * 1.1, f]) * rand(.2, 1.1), rand(-.85, .85))
bake('rain', .143)

start(13)
air(70, 410, .19, .68)
air(370, 1450, .11, .89)
for i in range(410):
    u = np.arange(4000) / SR
    f = rand(171, 530)
    tap = band(len(u), 190, 2650) * .65 + np.sin(pi2 * f * u) + .35 * np.sin(pi2 * 1.52 * f * u)
    env = np.exp(-u * rand(37, 91)) * np.minimum(u * 750.0, 1.0)
    env[0] = 0.0
    env[-32:] *= np.linspace(1.0, 0.0, 32)
    place(rand(0, 13), tap * env * rand(.08, .7), rand(-.94, .94), .14)
bake('roof', .117)

start(29)
for j, s in enumerate([.67, 3.8, 7.6, 9.9, 15.6, 18.2, 23.7, 26.0]):
    pitch = rand(1730, 2670)
    pan = rand(-.82, .82)
    vol = rand(.28, .68)
    song = [(.16, [.8, 1.15, 1.22, 1.17, .84]), (.09, [.84, 1.28, 1.33]), (.21, [1.09, 1.08, .72, .9, .65])]
    if j % 3 == 1:
        song = [(.064, [1.38, 1.03, .9]), (.122, [.97, 1.38, 1.44, 1.04])] * 2
    if j % 3 == 2:
        song = [(.26, [.86, .94, 1.08, 1.09, .81])] + [(.068, [1.22, 1.35, 1.05])] * 4
    for d, f in song:
        place(s, note(d, np.array(f) * pitch) * rand(.55, 1.0) * vol, pan, .19)
        s += d + rand(.038, .104)
bake('songbirds', .058)

start(23)
for pan, base, period in [(-.7, 3860, .94), (.54, 3310, 1.53), (.13, 4650, 2.35)]:
    for s in np.arange(rand(0, 1), 22, period):
        if rand() < .26:
            continue
        v = rand(.26, .76)
        for j in range(int(rand(3, 6))):
            f = base * rand(.98, 1.03)
            place(s + j * .060, note(.041, [f, f * 1.04, f * .98], .27) * v, pan, .105)
air(2900, 4900, .009, 1.5)
bake('crickets', .057)

"""Bake Mai Valley's original ambient beds and calls. Requires NumPy, SciPy and FFmpeg."""
from pathlib import Path
import subprocess

import numpy as np
from scipy.signal import butter, fftconvolve, sosfilt

OUT = Path(__file__).resolve().parents[1] / 'godot' / 'assets' / 'ambience'
SR = 32000
TAU = np.pi * 2


def start(seconds, seed):
    global mix, rng, rand
    mix = np.zeros((round(SR * seconds), 2))
    rng = np.random.default_rng(seed)
    rand = rng.uniform


def band(n, lo, hi):
    filt = butter(2, [lo, hi], btype='band', fs=SR, output='sos')
    noise = rng.normal(size=n)
    # Warm the filter with the loop's own tail.
    result = sosfilt(filt, np.r_[noise[-2048:], noise])[-n:]
    return result / (np.std(result) + 1e-8)


def air(lo, hi, amp, rate):
    n = len(mix)
    shared = band(n, lo, hi)
    for c in range(2):
        layer = shared * .72 + band(n, lo, hi) * .70
        # Interpolate a sparse envelope that joins smoothly across the loop seam.
        knots = rand(.66, 1.34, max(3, round(n / SR * rate)))
        env = np.interp(np.arange(n), np.linspace(0, n, len(knots) + 1), np.r_[knots, knots[0]])
        mix[:, c] += amp * layer * env


def place(s, x, pan):
    pos = (round(s * SR) + np.arange(len(x))) % len(mix)
    mix[pos] += x[:, None] * np.sqrt([1 - pan, 1 + pan])


def note(d, curve, attack=.08):
    u = np.arange(round(d * SR)) / (d * SR)
    f = np.interp(u, np.linspace(0, 1, len(curve)), curve)
    phase = TAU * np.cumsum(f * (1 + .006 * np.sin(u * d * TAU * rand(21, 39)))) / SR
    env = np.minimum(1, u / attack) * np.minimum(1, (1 - u) / .26) * np.sin(np.pi * u)**.38
    return env * (np.sin(phase) + .086 * np.sin(2 * phase) + .032 * np.sin(3 * phase))


def bake(name, rms, peak=.72):
    mix[:] *= min(rms / np.sqrt(np.mean(mix**2)), peak / np.max(np.abs(mix)))
    subprocess.run(['ffmpeg', '-loglevel', 'error', '-y', '-f', 'f32le', '-ac', '2', '-ar', str(SR),
                    '-i', '-', '-c:a', 'libvorbis', '-q:a', '4', '-fflags', '+bitexact',
                    str(OUT / (name + '.ogg'))], input=mix.astype('<f4').tobytes(), check=True)


def bake_call(family, index, peak):
    # Diffuse, short reflections in the opposite ear soften isolated whistles.
    dry = mix.mean(axis=1)
    t = np.arange(round(.42 * SR)) / SR
    for c in range(2):
        ir = band(len(t), 300, 4300) * np.exp(-16 * t) * np.minimum(1, t * 40)
        ir *= .25 / np.sqrt(np.sum(ir**2))
        mix[:, c] += fftconvolve(dry, ir)[:len(dry)]
    name = family if index == 0 else f'{family}_{index + 1}'
    bake(name, .076, peak)


def ripples(s, pan, count):
    # A few overlapping low plips from the same stone with differing decay times.
    for _ in range(count):
        f = rand(310, 1070)
        t = np.arange(round(.118 * SR)) / SR
        phase = TAU * f * t * (1 + t * rand(.22, 1.8))
        plip = np.sin(phase) * np.exp(-t * rand(48, 108)) * np.minimum(t * 380, 1)
        place(s + rand(0, .27), plip * rand(.22, .73), pan + rand(-.12, .12))


def bake_beds():
    start(43, 425)
    air(85, 310, .32, .41)
    air(285, 1170, .29, .86)
    air(1100, 4550, .14, 1.4)
    air(3200, 7350, .045, 2.1)
    bake('canopy', .107)

    start(37, 426)
    air(145, 565, .31, 1.5)
    air(475, 1530, .18, 3.4)
    air(1330, 3190, .049, 5.2)
    for _ in range(90):
        ripples(rand(0, 37), rand(-.76, .76), 4)
    bake('brook', .060)

    start(31, 427)
    air(105, 690, .38, .6)
    air(730, 3850, .24, 1.5)
    air(3700, 9300, .12, 2.3)
    for _ in range(3200):
        n = round(rand(.013, .089) * SR)
        t = np.arange(n) / SR
        tap = band(n, rand(750, 2150), rand(3900, 7800)) * np.minimum(t * 2700, 1)
        place(rand(0, 31), tap * np.exp(-t * rand(74, 235)) * rand(.08, .86), rand(-.96, .96))
    bake('rain', .076)

    start(29, 428)
    air(70, 410, .19, .68)
    air(370, 1450, .11, .89)
    for _ in range(880):
        t = np.arange(4000) / SR
        f = rand(171, 530)
        tap = band(len(t), 190, 2650) * .65 + np.sin(TAU * f * t) + .35 * np.sin(TAU * 1.52 * f * t)
        tap *= np.exp(-t * rand(37, 91)) * np.minimum(t * 750, 1) * rand(.08, .7)
        side = rand(-.94, .94)
        s = rand(0, 29)
        place(s, tap, side)
        place(s + .084, tap * .14, -side * .5)
    bake('roof', .078)


def bake_birds():
    # Relative frequency contours, in individual notes separated by short breaths.
    sweep = (.19, [.82, 1.11, 1.19, 1.16, .81])
    trill = (.064, [1.14, 1.28, .99])
    lift = (.11, [.80, .89, 1.17, 1.26])
    drop = (.22, [1.16, 1.03, .78, .86, .68])
    flute = (.29, [.91, .96, 1.01, 1.02, .98, .84])
    for i, (pitch, song) in enumerate([
        (1810, [sweep, lift, drop]), (2130, [trill, trill, lift, sweep]),
        (1420, [flute, flute]), (1950, [drop, lift, trill, trill, trill]),
        (1690, [lift, sweep, flute, drop]), (2260, [sweep, trill, trill]),
        (1340, [flute, lift, drop]), (1840, [lift, lift, trill, drop, trill]),
    ]):
        start(2, 510 + i)
        s = .055
        side = (-1)**i * rand(.22, .72)
        for duration, curve in song:
            d = duration * rand(.89, 1.1)
            tone = note(d, np.array(curve) * pitch * rand(.96, 1.04))
            place(s, tone * rand(.55, .95), side)
            s += d + rand(.042, .14)
        bake_call('songbirds', i, .29)


def bake_night():
    for i, (pitch, gap, pulses) in enumerate([
        (3150, .057, [3, 4, 3]), (3660, .039, [6, 5]), (2880, .08, [3, 3]), (3450, .048, [8]),
    ]):
        start(2.7, 610 + i)
        s = .07
        for count in pulses:
            for j in range(count):
                f = pitch * rand(.98, 1.015)
                tone = note(gap * .69, [f, f * 1.032, f * .98], .27)
                place(s, tone * rand(.5, .95), (-1)**i * .53)
                s += gap * rand(.92, 1.1)
            s += rand(.34, .56)
        bake_call('crickets', i, .26)

    for i, pitch in enumerate([455, 592, 360]):
        start(2.4, 620 + i)
        for j in range(2 + i % 2):
            d = rand(.24, .4)
            t = np.arange(round(d * SR)) / SR
            f = pitch * rand(.95, 1.02)
            throat = note(d, [f * .88, f, f * 1.04, f * .91], .24)
            throat += .5 * note(d, [f * 1.81, f * 2, f * 2.07, f * 1.84])
            throat *= (.58 + .42 * np.sin(TAU * rand(24, 34) * t))
            place(.05 + j * .63, throat * rand(.5, 1), (-1)**i * .38)
        bake_call('frogs', i, .36)


def bake_details():
    for i in range(3):
        start(2.3, 710 + i)
        for _ in range(4 + i):
            s = rand(.07, 1.35)
            side = rand(-.7, .7)
            n = round(SR * rand(.21, .5))
            place(s, band(n, 400, 1740) * np.hanning(n) * .075, side)
            ripples(s, side, 7)
        bake_call('ripples', i, .46)

        start(2.9, 720 + i)
        for _ in range(38 + i * 11):
            s = rand(.08, 2.0)
            n = round(rand(.05, .37) * SR)
            leaf = band(n, rand(810, 1590), rand(3100, 5600)) * np.hanning(n)
            place(s, leaf * rand(.12, .92), (s - 1) * .58 * (-1)**i)
        bake_call('leaves', i, .45)


if __name__ == '__main__':
    OUT.mkdir(parents=True, exist_ok=True)
    bake_beds()
    bake_birds()
    bake_night()
    bake_details()

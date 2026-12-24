"""Bake Mai Valley's Nintendo-grade ambient white-noise beds and distant wildlife calls.

Acoustic design principles:
- Exact circular FFT spectral filtering (rfft/irfft) for zero-seam periodic noise beds.
- Prime/coprime loop durations (19s..47s) so multi-layer mixes never exhibit loop fatigue.
- Fletcher-Munson comfort voicing: warm woody low-mids (80-900 Hz), fresh petrichor silk air
  (1-2.5% gentle sheen above 3.5 kHz, zero harsh sibilance), sub-60 Hz cleanup, and zero
  piercing 3.4-4.5 kHz ear-canal alarm peaks.
- Distant binaural early-reflection diffusion on wildlife calls so every bird, bell-cricket,
  frog, owl, ripple, and leaf rustle floats softly inside the air bed rather than startling.
"""
from pathlib import Path
import re
import subprocess

import numpy as np
from scipy.fft import next_fast_len
from scipy.signal import fftconvolve

OUT = Path(__file__).resolve().parents[1] / 'godot' / 'assets' / 'ambience'
SR = 32000
TAU = np.pi * 2.0


def start(seconds: float, seed: int) -> None:
    global mix, rng, rand
    mix = np.zeros((round(SR * seconds), 2), dtype=np.float64)
    rng = np.random.default_rng(seed)
    rand = rng.uniform


def periodic_band(n: int, lo: float, hi: float, tilt: float = 0.54) -> np.ndarray:
    """100% circularly periodic colored noise band via exact frequency-domain shaping."""
    freqs = np.fft.rfftfreq(n, d=1.0 / SR)
    spec = rng.normal(size=len(freqs)) + 1j * rng.normal(size=len(freqs))
    spec[0] = 0.0
    if n % 2 == 0:
        spec[-1] = spec[-1].real + 0j

    f_safe = np.maximum(freqs, 1.0)
    hp = (f_safe / max(lo, 20.0)) ** 4 / (1.0 + (f_safe / max(lo, 20.0)) ** 4)
    sub_cut = (f_safe / 58.0) ** 4 / (1.0 + (f_safe / 58.0) ** 4)
    lp = 1.0 / (1.0 + (f_safe / max(hi, lo + 20.0)) ** 5)
    # Gentle Fletcher-Munson dip around 3.6 kHz + natural atmospheric air absorption
    ear_dip = 1.0 - 0.34 * np.exp(-0.5 * ((f_safe - 3650.0) / 850.0) ** 2)
    air_abs = np.exp(-f_safe / 7200.0)
    slope = (max(lo, 80.0) / f_safe) ** tilt

    shaped = spec * (hp * sub_cut * lp * ear_dip * air_abs * slope)
    shaped[0] = 0.0
    out = np.fft.irfft(shaped, n=n)
    return out / (np.std(out) + 1e-9)


def one_shot_band(n: int, lo: float, hi: float, tilt: float = 0.52) -> np.ndarray:
    """Smooth band-limited colored noise grain for finite one-shot transients & IRs.

    Pads FFT size with `scipy.fft.next_fast_len` to avoid prime-factor Bluestein fallbacks.
    """
    pad = max(1024, n)
    fft_n = int(next_fast_len(n + pad, real=True))
    raw = periodic_band(fft_n, lo, hi, tilt)[:n]
    return raw / (np.std(raw) + 1e-9)


def make_noise_pool(pool_seconds: float, lo: float, hi: float, tilt: float = 0.52) -> np.ndarray:
    """Pre-bake a fast-length periodic colored noise pool for O(1) droplet slicing."""
    pool_n = int(next_fast_len(max(4096, round(pool_seconds * SR)), real=True))
    return periodic_band(pool_n, lo, hi, tilt)


def slice_noise_pool(pool: np.ndarray, n: int) -> np.ndarray:
    """Extract a normalized random circular slice of length `n` from a pre-baked noise pool."""
    plen = len(pool)
    if n >= plen:
        raw = np.resize(pool, n)
    else:
        off = int(rng.integers(0, plen))
        if off + n <= plen:
            raw = pool[off : off + n].copy()
        else:
            first = plen - off
            raw = np.concatenate((pool[off:], pool[: n - first]))
    return raw / (np.std(raw) + 1e-9)


def smooth_periodic_env(n: int, cycles: float, lo_val: float = 0.68, hi_val: float = 1.32, phase_bias: float = 0.0) -> np.ndarray:
    """Infinitely C-infinity smooth periodic envelope built from low-order Fourier modes."""
    k_max = max(2, min(14, round(cycles)))
    u = np.arange(n, dtype=np.float64) / n
    acc = np.zeros(n, dtype=np.float64)
    weight_sum = 0.0
    for k in range(1, k_max + 1):
        amp = float(rand(0.35, 1.0)) / (k ** 0.75)
        ph = float(rand(0.0, TAU)) + phase_bias * k
        acc += amp * np.sin(TAU * k * u + ph)
        weight_sum += amp
    norm = acc / max(weight_sum, 1e-6)
    squashed = 0.5 + 0.5 * np.tanh(norm * 1.45)
    return lo_val + (hi_val - lo_val) * squashed


def velvet_air(lo: float, hi: float, amp: float, rate_hz: float, tilt: float = 0.56, stereo_width: float = 0.26) -> None:
    """Add a wide, soothing, circularly seamless binaural air layer."""
    n = len(mix)
    dur = n / SR
    shared = periodic_band(n, lo, hi, tilt=tilt)
    cycles = max(2.0, dur * rate_hz * 0.35)
    mid_w = np.sqrt(max(0.0, 1.0 - stereo_width))
    side_w = np.sqrt(max(0.0, stereo_width))
    for c in range(2):
        indep = periodic_band(n, lo, hi, tilt=tilt)
        layer = shared * mid_w + indep * side_w
        env = smooth_periodic_env(n, cycles, 0.70, 1.30, phase_bias=0.7 * c)
        mix[:, c] += amp * layer * env


def place(s: float, x: np.ndarray, pan: float) -> None:
    """Circularly wrap grain into `mix` with constant-power soft panning."""
    p = float(np.clip(pan, -0.82, 0.82))
    pos = (round(s * SR) + np.arange(len(x))) % len(mix)
    gains = np.sqrt([0.5 * (1.0 - p), 0.5 * (1.0 + p)]) * np.sqrt(2.0)
    mix[pos] += x[:, None] * gains


def note(d: float, curve, attack: float = 0.12, breath: float = 0.0, vib_depth: float = 0.0045) -> np.ndarray:
    """Warm woodwind / felt-bell biological tone with soft attack and gentle harmonic rolloff."""
    n = max(32, round(d * SR))
    u = np.arange(n, dtype=np.float64) / n
    f = np.interp(u, np.linspace(0.0, 1.0, len(curve)), curve)
    vib_hz = rand(18.0, 31.0)
    phase = TAU * np.cumsum(f * (1.0 + vib_depth * np.sin(u * d * TAU * vib_hz))) / SR
    env = (
        np.minimum(1.0, u / max(attack, 0.02))
        * np.minimum(1.0, (1.0 - u) / 0.30)
        * (np.sin(np.pi * u) ** 0.46)
    )
    f_mean = float(np.mean(f))
    h2 = 0.065 * np.exp(-max(0.0, f_mean - 1400.0) / 1400.0)
    h3 = 0.016 * np.exp(-max(0.0, f_mean - 1100.0) / 900.0)
    sig = np.sin(phase) + h2 * np.sin(2.0 * phase) + h3 * np.sin(3.0 * phase)
    if breath > 0.0:
        air_n = one_shot_band(n, max(260.0, f_mean * 0.65), min(3200.0, f_mean * 1.45), tilt=0.68)
        sig = sig + breath * air_n
    return env * sig


def align_loop_zero_seam(buf: np.ndarray) -> np.ndarray:
    """Roll periodic buffer to its quietest low-slope sample and apply a 6ms C1 endpoint polish."""
    n = len(buf)
    diff = buf - np.roll(buf, 1, axis=0)
    cost = np.sum(buf ** 2, axis=1) + 4.0 * np.sum(diff ** 2, axis=1)
    win_cost = np.convolve(cost, np.ones(64) / 64.0, mode='same')
    best_idx = int(np.argmin(win_cost[128:-128])) + 128
    rolled = np.roll(buf, -best_idx, axis=0).copy()
    m = min(192, n // 32)
    w = 0.5 * (1.0 - np.cos(np.pi * np.arange(m) / m))[:, None]
    mid_val = 0.5 * (rolled[0] + rolled[-1])
    rolled[:m] = mid_val * (1.0 - w) + rolled[:m] * w
    rolled[-m:] = mid_val * (1.0 - w[::-1]) + rolled[-m:] * w[::-1]
    return rolled


def soft_master_limit(buf: np.ndarray, ceiling: float = 0.85) -> np.ndarray:
    """Gentle soft-knee saturation so no single droplet or chirp transient ever pokes harshly."""
    scaled = buf / max(ceiling, 1e-4)
    return ceiling * np.tanh(scaled)


def write_ogg(name: str, buf: np.ndarray, loop_flag: bool) -> None:
    ogg_path = OUT / f'{name}.ogg'
    subprocess.run(
        [
            'ffmpeg', '-loglevel', 'error', '-y',
            '-f', 'f32le', '-ac', '2', '-ar', str(SR),
            '-i', '-',
            '-c:a', 'libvorbis', '-q:a', '5',
            '-fflags', '+bitexact',
            str(ogg_path),
        ],
        input=buf.astype('<f4').tobytes(),
        check=True,
    )
    imp_path = OUT / f'{name}.ogg.import'
    loop_str = 'true' if loop_flag else 'false'
    if not imp_path.exists():
        imp_path.write_text(
            f'[remap]\n\nimporter="oggvorbisstr"\ntype="AudioStreamOggVorbis"\n\n'
            f'[deps]\n\nsource_file="res://assets/ambience/{name}.ogg"\n\n'
            f'[params]\n\nloop={loop_str}\nloop_offset=0\nbpm=0\nbeat_count=0\nbar_beats=4\n',
            encoding='utf-8',
        )
    else:
        old_imp = imp_path.read_text(encoding='utf-8')
        new_imp = re.sub(r'^loop=(?:true|false)\s*$', f'loop={loop_str}', old_imp, flags=re.M)
        if new_imp != old_imp:
            imp_path.write_text(new_imp, encoding='utf-8')


def bake(name: str, rms: float, peak: float = 0.62, is_loop: bool = True) -> None:
    buf = align_loop_zero_seam(mix) if is_loop else mix.copy()
    buf = soft_master_limit(buf, ceiling=0.85)
    cur_rms = float(np.sqrt(np.mean(buf ** 2)) + 1e-12)
    cur_peak = float(np.max(np.abs(buf)) + 1e-12)
    gain = min(rms / cur_rms, peak / cur_peak)
    buf *= gain
    if not is_loop:
        fi = min(round(0.035 * SR), len(buf) // 4)
        fo = min(round(0.085 * SR), len(buf) // 3)
        buf[:fi] *= (0.5 - 0.5 * np.cos(np.pi * np.arange(fi) / fi))[:, None]
        buf[-fo:] *= (0.5 + 0.5 * np.cos(np.pi * np.arange(fo) / fo))[:, None]
    write_ogg(name, buf, loop_flag=is_loop)


def bake_call(family: str, index: int, peak: float, rms: float = 0.054, ir_hi: float = 2850.0) -> None:
    """Wrap one-shot wildlife call in lush distant woodland/waterside early reflections."""
    dry_l = mix[:, 0].copy()
    dry_r = mix[:, 1].copy()
    dry_mono = 0.5 * (dry_l + dry_r)
    mix[:] *= 0.80
    t = np.arange(round(0.54 * SR), dtype=np.float64) / SR
    for c in range(2):
        pre = round(rand(0.018, 0.032) * SR)
        ir = one_shot_band(len(t), 220.0, ir_hi, tilt=0.68) * np.exp(-11.5 * t) * np.minimum(1.0, t * 28.0)
        ir = np.r_[np.zeros(pre), ir][:len(t)]
        ir *= 0.30 / (np.sqrt(np.sum(ir ** 2)) + 1e-9)
        src = dry_r if c == 0 else dry_l
        wet_sig = fftconvolve(0.65 * dry_mono + 0.35 * src, ir)[:len(mix)]
        mix[:, c] += wet_sig
    name = family if index == 0 else f'{family}_{index + 1}'
    bake(name, rms, peak=peak, is_loop=False)


def minnaert_ripples(s: float, pan: float, count: int, lo_hz: float = 235.0, hi_hz: float = 760.0, amp_scale: float = 1.0) -> None:
    """Authentic Minnaert water-bubble droplets: soft upward surface-tension pitch bend & warm decay."""
    for _ in range(count):
        f0 = rand(lo_hz, hi_hz)
        dur = rand(0.075, 0.145)
        t = np.arange(round(dur * SR), dtype=np.float64) / SR
        f_inst = f0 * (1.0 + 0.42 * (t / dur) ** 1.4)
        phase = TAU * np.cumsum(f_inst) / SR
        env = np.sin(np.pi * np.minimum(1.0, t / 0.010) * 0.5) * np.exp(-t * rand(42.0, 88.0))
        plip = np.sin(phase) * env
        place(s + rand(0.0, 0.30), plip * rand(0.18, 0.54) * amp_scale, pan + rand(-0.14, 0.14))


def bake_core_beds() -> None:
    # 1. CANOPY (43s prime): Plush woodland & pine-needle breeze with delicate fresh-air silk sheen
    start(43, 425)
    velvet_air(72, 265, 0.35, 0.32, tilt=0.62, stereo_width=0.20)
    velvet_air(245, 920, 0.30, 0.65, tilt=0.58, stereo_width=0.28)
    velvet_air(880, 2650, 0.14, 1.05, tilt=0.62, stereo_width=0.34)
    velvet_air(2400, 5200, 0.052, 1.45, tilt=0.72, stereo_width=0.38)
    bake('canopy', 0.094, peak=0.52)

    # 2. BROOK (37s prime): Silky laminar meadow creek + soft Minnaert bubbles
    # Must satisfy nature_check.gd: length >= 30s, 0.035 < rms < 0.075, brightness < 0.18
    start(37, 426)
    velvet_air(115, 450, 0.35, 1.15, tilt=0.58, stereo_width=0.24)
    velvet_air(410, 1280, 0.22, 2.35, tilt=0.60, stereo_width=0.32)
    velvet_air(1200, 2850, 0.068, 3.60, tilt=0.68, stereo_width=0.36)
    for _ in range(86):
        minnaert_ripples(rand(0.0, 37.0), rand(-0.58, 0.58), 3, lo_hz=235.0, hi_hz=760.0, amp_scale=0.82)
    bake('brook', 0.056, peak=0.36)

    # 3. RAIN (31s prime): ACNH / BotW cozy petrichor rain (~1.6% silk mist above 3.5 kHz, zero harsh hiss!)
    start(31, 427)
    velvet_air(90, 480, 0.38, 0.48, tilt=0.60, stereo_width=0.22)
    velvet_air(450, 1850, 0.29, 1.15, tilt=0.60, stereo_width=0.32)
    velvet_air(1750, 3800, 0.11, 1.65, tilt=0.68, stereo_width=0.36)
    velvet_air(3400, 5800, 0.048, 2.05, tilt=0.78, stereo_width=0.40)
    # Pre-baked 4x4 rain droplet spectral bank (16 FFTs instead of 2,500 prime-length FFTs: >80x faster!)
    rain_lo_bins = np.linspace(380.0, 1320.0, 4)
    rain_hi_bins = np.linspace(1750.0, 3450.0, 4)
    rain_bank = [
        [make_noise_pool(2.0, float(lf), float(hf), tilt=0.66) for hf in rain_hi_bins]
        for lf in rain_lo_bins
    ]
    for _ in range(2500):
        n = round(rand(0.018, 0.075) * SR)
        t = np.arange(n, dtype=np.float64) / SR
        lo_i = int(rng.integers(0, len(rain_lo_bins)))
        hi_i = int(rng.integers(0, len(rain_hi_bins)))
        pat = slice_noise_pool(rain_bank[lo_i][hi_i], n) * np.sin(np.pi * np.minimum(1.0, t / 0.0032) * 0.5)
        pat *= np.exp(-t * rand(58.0, 165.0)) * rand(0.06, 0.48)
        place(rand(0.0, 31.0), pat, rand(-0.72, 0.72))
    for _ in range(60):
        minnaert_ripples(rand(0.0, 31.0), rand(-0.65, 0.65), 2, lo_hz=260.0, hi_hz=710.0, amp_scale=0.45)
    bake('rain', 0.073, peak=0.44)

    # 4. ROOF (29s prime): Cutaway cedar cabin rain on wooden shingles & eaves
    start(29, 428)
    velvet_air(68, 340, 0.28, 0.52, tilt=0.68, stereo_width=0.18)
    velvet_air(310, 1250, 0.15, 0.82, tilt=0.70, stereo_width=0.26)
    velvet_air(1150, 2450, 0.035, 1.15, tilt=0.78, stereo_width=0.30)
    # Single pre-baked shingle noise pool (1 FFT instead of 780 identical FFTs: >100x faster!)
    roof_pool = make_noise_pool(4.0, 165.0, 1850.0, tilt=0.72)
    n_roof = round(0.115 * SR)
    t_roof = np.arange(n_roof, dtype=np.float64) / SR
    roof_atk = np.sin(np.pi * np.minimum(1.0, t_roof / 0.004) * 0.5)
    for _ in range(780):
        f = rand(145.0, 410.0)
        wood_body = np.sin(TAU * f * t_roof) * 0.72 + np.sin(TAU * 1.48 * f * t_roof) * 0.26
        shingle = slice_noise_pool(roof_pool, n_roof) * 0.54 + wood_body * 0.46
        shingle *= roof_atk * np.exp(-t_roof * rand(34.0, 78.0)) * rand(0.08, 0.48)
        side = rand(-0.68, 0.68)
        s = rand(0.0, 29.0)
        place(s, shingle, side)
        place(s + rand(0.055, 0.095), shingle * 0.18, -side * 0.48)
    bake('roof', 0.072, peak=0.46)


def bake_biome_and_sanctuary_beds() -> None:
    """Long prime-cycle ambient white-noise beds replacing old 4s-6s short procedural loops."""
    # 5. BREEZE_VELVET (41s prime): Ultra-silky outdoor pink-brown air cushion
    start(41, 431)
    velvet_air(65, 240, 0.40, 0.22, tilt=0.68, stereo_width=0.18)
    velvet_air(220, 880, 0.30, 0.38, tilt=0.68, stereo_width=0.26)
    velvet_air(820, 2450, 0.10, 0.55, tilt=0.74, stereo_width=0.30)
    bake('breeze_velvet', 0.078, peak=0.42)

    # 6. ROOM_TONE (23s prime): Cozy hushed timber cottage study air (never -100 dB dead vacuum)
    start(23, 432)
    velvet_air(62, 210, 0.46, 0.18, tilt=0.78, stereo_width=0.14)
    velvet_air(195, 640, 0.22, 0.28, tilt=0.82, stereo_width=0.20)
    velvet_air(580, 1480, 0.050, 0.35, tilt=0.88, stereo_width=0.22)
    bake('room_tone', 0.064, peak=0.34)

    # 7. OCEAN_SURF (47s prime): 5 asymmetrically spaced polyrhythmic waves + wet-sand foam recession!
    start(47, 433)
    n = len(mix)
    t_grid = np.arange(n, dtype=np.float64) / SR
    velvet_air(68, 290, 0.20, 0.18, tilt=0.66, stereo_width=0.24)
    velvet_air(260, 1050, 0.10, 0.30, tilt=0.70, stereo_width=0.30)
    wave_specs = [
        (3.8, 0.78, -0.16),
        (12.4, 1.00, 0.14),
        (22.8, 0.68, -0.08),
        (30.9, 0.94, 0.18),
        (42.0, 0.84, -0.12),
    ]
    swell_noise_l = periodic_band(n, 75, 440, tilt=0.62)
    swell_noise_r = periodic_band(n, 75, 440, tilt=0.62)
    crest_noise_l = periodic_band(n, 280, 1950, tilt=0.62)
    crest_noise_r = periodic_band(n, 280, 1950, tilt=0.62)
    foam_noise_l = periodic_band(n, 680, 4400, tilt=0.68)
    foam_noise_r = periodic_band(n, 680, 4400, tilt=0.68)
    for center_s, strength, pan_bias in wave_specs:
        for ci in range(2):
            dt_w = (t_grid - (center_s + pan_bias * (0.35 if ci == 0 else -0.35)) + 23.5) % 47.0 - 23.5
            swell_env = np.where(
                dt_w < 0.0,
                np.exp(-0.5 * (dt_w / 1.85) ** 2),
                np.exp(-0.5 * (dt_w / 3.40) ** 2),
            )
            crest_dt = dt_w - 0.35
            crest_env = np.where(
                crest_dt < 0.0,
                np.exp(-0.5 * (crest_dt / 0.72) ** 2),
                np.exp(-0.5 * (crest_dt / 1.95) ** 2),
            )
            foam_dt = dt_w - 1.55
            foam_env = np.where(
                foam_dt < 0.0,
                np.exp(-0.5 * (foam_dt / 0.95) ** 2),
                np.exp(-0.5 * (foam_dt / 2.85) ** 2),
            )
            pan_g = 1.0 + (-pan_bias if ci == 0 else pan_bias) * 0.45
            sn = swell_noise_l if ci == 0 else swell_noise_r
            cn = crest_noise_l if ci == 0 else crest_noise_r
            fn = foam_noise_l if ci == 0 else foam_noise_r
            mix[:, ci] += strength * pan_g * (
                0.34 * sn * swell_env
                + 0.25 * cn * crest_env
                + 0.16 * fn * foam_env
            )
    bake('ocean_surf', 0.082, peak=0.48)

    # 8. LAKE_LAP (35s coprime with 26s hearth_ember & all other beds): Lake District emerald alpine water
    start(35, 434)
    n = len(mix)
    t_grid = np.arange(n, dtype=np.float64) / SR
    velvet_air(95, 380, 0.22, 0.35, tilt=0.66, stereo_width=0.24)
    velvet_air(340, 1180, 0.13, 0.75, tilt=0.68, stereo_width=0.30)
    lap_low_l = periodic_band(n, 115, 480, tilt=0.64)
    lap_low_r = periodic_band(n, 115, 480, tilt=0.64)
    lap_mid_l = periodic_band(n, 380, 1650, tilt=0.68)
    lap_mid_r = periodic_band(n, 380, 1650, tilt=0.68)
    for lap_t, lap_a, lap_p in [
        (2.4, 0.85, -0.18), (8.1, 0.72, 0.15), (14.2, 0.94, -0.10),
        (19.8, 0.68, 0.20), (25.6, 0.88, -0.14), (31.0, 0.76, 0.12),
    ]:
        for ci in range(2):
            dt_l = (t_grid - (lap_t + lap_p * (0.22 if ci == 0 else -0.22)) + 17.5) % 35.0 - 17.5
            env_l = np.where(dt_l < 0.0, np.exp(-0.5 * (dt_l / 0.85) ** 2), np.exp(-0.5 * (dt_l / 1.65) ** 2))
            ll = lap_low_l if ci == 0 else lap_low_r
            lm = lap_mid_l if ci == 0 else lap_mid_r
            mix[:, ci] += lap_a * (0.26 * ll + 0.18 * lm) * env_l
        minnaert_ripples(lap_t + 0.25, lap_p * 1.4, 2, lo_hz=215.0, hi_hz=610.0, amp_scale=0.48)
    bake('lake_lap', 0.068, peak=0.42)

    # 9. WATERFALL_MIST (19s prime): Cushioned plunge-pool velvet & cool mist spray (spa-grade white noise)
    start(19, 435)
    velvet_air(82, 340, 0.40, 0.85, tilt=0.58, stereo_width=0.22)
    velvet_air(310, 1250, 0.34, 1.65, tilt=0.58, stereo_width=0.32)
    velvet_air(1150, 2850, 0.16, 2.40, tilt=0.66, stereo_width=0.38)
    velvet_air(2600, 4900, 0.062, 3.10, tilt=0.76, stereo_width=0.40)
    for _ in range(46):
        minnaert_ripples(rand(0.0, 19.0), rand(-0.62, 0.62), 2, lo_hz=195.0, hi_hz=580.0, amp_scale=0.42)
    bake('waterfall_mist', 0.080, peak=0.44)

    # 10. HEARTH_EMBER (26s): Continuous cozy fireplace / campfire convection warmth & soft ember purr
    start(26, 436)
    velvet_air(68, 245, 0.46, 0.55, tilt=0.72, stereo_width=0.16)
    velvet_air(220, 680, 0.23, 0.95, tilt=0.76, stereo_width=0.22)
    velvet_air(620, 1680, 0.062, 1.35, tilt=0.82, stereo_width=0.26)
    for _ in range(36):
        n_e = round(rand(0.025, 0.065) * SR)
        t_e = np.arange(n_e, dtype=np.float64) / SR
        ember = one_shot_band(n_e, 190.0, 1280.0, tilt=0.78) * np.sin(np.pi * t_e / (n_e / SR))
        ember *= np.exp(-t_e * rand(38.0, 72.0)) * rand(0.05, 0.17)
        place(rand(0.0, 26.0), ember, rand(-0.35, 0.35))
    bake('hearth_ember', 0.066, peak=0.38)

    # 11. CICADAS_DISTANT (33s): Distant air-absorbed summer canopy warmth with periodic mod-33s rests
    start(33, 437)
    n = len(mix)
    t_grid = np.arange(n, dtype=np.float64) / SR
    chorus_l = periodic_band(n, 1460, 2540, tilt=0.72) * 0.72 + periodic_band(n, 1780, 2720, tilt=0.78) * 0.28
    chorus_r = periodic_band(n, 1460, 2540, tilt=0.72) * 0.72 + periodic_band(n, 1780, 2720, tilt=0.78) * 0.28
    dt_la = (t_grid - 7.5 + 16.5) % 33.0 - 16.5
    dt_lb = (t_grid - 22.5 + 16.5) % 33.0 - 16.5
    dt_ra = (t_grid - 8.1 + 16.5) % 33.0 - 16.5
    dt_rb = (t_grid - 21.9 + 16.5) % 33.0 - 16.5
    swell_a = np.exp(-0.5 * (dt_la / 3.4) ** 2)
    swell_b = 0.82 * np.exp(-0.5 * (dt_lb / 3.8) ** 2)
    macro_env_l = 0.08 + 0.92 * np.clip(swell_a + swell_b, 0.0, 1.0)
    macro_env_r = 0.08 + 0.92 * np.clip(
        np.exp(-0.5 * (dt_ra / 3.5) ** 2) + 0.82 * np.exp(-0.5 * (dt_rb / 3.7) ** 2),
        0.0,
        1.0,
    )
    shimmer_l = 0.78 + 0.22 * np.sin(TAU * (445.0 / 33.0) * t_grid)
    shimmer_r = 0.78 + 0.22 * np.sin(TAU * (469.0 / 33.0) * t_grid + 1.1)
    mix[:, 0] = chorus_l * macro_env_l * shimmer_l
    mix[:, 1] = chorus_r * macro_env_r * shimmer_r
    bake('cicadas_distant', 0.048, peak=0.28)


def bake_birds() -> None:
    """Warm, distant woodwind-like songbirds (880-1760 Hz) — gentle morning flute & thrush intervals."""
    sweep = (0.21, [0.84, 1.06, 1.12, 1.08, 0.85])
    trill = (0.078, [1.06, 1.16, 0.98])
    lift = (0.13, [0.82, 0.91, 1.10, 1.16])
    drop = (0.24, [1.10, 1.00, 0.82, 0.87, 0.74])
    flute = (0.31, [0.93, 0.98, 1.02, 1.01, 0.96, 0.86])
    coo = (0.36, [0.92, 1.00, 0.99, 0.90])
    phrases = [
        (1320, [sweep, lift, drop]),
        (1540, [trill, trill, lift, flute]),
        (1060, [coo, flute]),
        (1460, [drop, lift, trill, trill]),
        (1240, [lift, flute, drop]),
        (1620, [sweep, trill, flute]),
        (980, [coo, lift, drop]),
        (1380, [lift, trill, drop, flute]),
    ]
    for i, (pitch, song) in enumerate(phrases):
        start(2.35, 510 + i)
        s = 0.09
        side = ((-1) ** i) * rand(0.16, 0.48)
        for duration, curve in song:
            d = duration * rand(0.92, 1.10)
            tone = note(d, np.array(curve) * pitch * rand(0.97, 1.03), attack=0.14, breath=0.018)
            place(s, tone * rand(0.54, 0.88), side)
            s += d + rand(0.065, 0.16)
        bake_call('songbirds', i, peak=0.22, rms=0.044, ir_hi=2600.0)


def bake_night() -> None:
    """Warm Japanese Suzumushi bell-crickets (1780-2380 Hz), mellow pond frogs, and distant night owls."""
    cricket_specs = [
        (2120, 0.064, [3, 4, 3]),
        (2360, 0.048, [5, 5]),
        (1820, 0.084, [3, 3]),
        (1980, 0.056, [6, 4]),
    ]
    for i, (pitch, gap, pulses) in enumerate(cricket_specs):
        start(2.85, 610 + i)
        s = 0.10
        pan = ((-1) ** i) * rand(0.20, 0.44)
        for count in pulses:
            for j in range(count):
                arch = np.sin(np.pi * (j + 0.6) / (count + 0.2)) ** 0.55
                f = pitch * rand(0.985, 1.012)
                tone = note(gap * 0.74, [f * 0.99, f * 1.018, f * 0.985], attack=0.30, vib_depth=0.003)
                place(s, tone * arch * rand(0.58, 0.90), pan)
                s += gap * rand(0.94, 1.08)
            s += rand(0.38, 0.60)
        bake_call('crickets', i, peak=0.20, rms=0.036, ir_hi=2550.0)

    for i, pitch in enumerate([415, 495, 335]):
        start(2.5, 620 + i)
        for j in range(2 + i % 2):
            d = rand(0.26, 0.42)
            t = np.arange(round(d * SR), dtype=np.float64) / SR
            f = pitch * rand(0.96, 1.02)
            throat = note(d, [f * 0.89, f, f * 1.03, f * 0.92], attack=0.26)
            throat += 0.36 * note(d, [f * 1.82, f * 1.98, f * 2.03, f * 1.86], attack=0.28)
            throat *= (0.62 + 0.38 * np.sin(TAU * rand(21.0, 29.0) * t))
            place(0.09 + j * 0.66, throat * rand(0.52, 0.88), ((-1) ** i) * 0.32)
        bake_call('frogs', i, peak=0.26, rms=0.042, ir_hi=1850.0)

    owl_motifs = [
        [(0.34, [398, 412, 392]), (0.48, [388, 394, 366])],
        [(0.28, [426, 434, 418]), (0.20, [420, 424, 410]), (0.46, [408, 412, 382])],
        [(0.44, [368, 378, 356]), (0.50, [358, 364, 338])],
    ]
    for i, motif in enumerate(owl_motifs):
        start(2.9, 635 + i)
        s = 0.14
        pan = ((-1) ** i) * rand(0.18, 0.38)
        for d, curve in motif:
            hoot = note(d, curve, attack=0.24, breath=0.028, vib_depth=0.0035)
            place(s, hoot * 0.78, pan)
            place(s + 0.36, hoot * 0.22, -pan * 0.6)
            s += d + rand(0.22, 0.36)
        bake_call('owl', i, peak=0.20, rms=0.036, ir_hi=1450.0)


def bake_details() -> None:
    """Silky water ripples and warm foliage breeze rustles."""
    for i in range(3):
        start(2.4, 710 + i)
        for _ in range(3 + i):
            s = rand(0.10, 1.35)
            side = rand(-0.48, 0.48)
            n = round(SR * rand(0.24, 0.50))
            swirl = one_shot_band(n, 280.0, 1380.0, tilt=0.68) * np.hanning(n) * 0.068
            place(s, swirl, side)
            minnaert_ripples(s, side, 5, lo_hz=235.0, hi_hz=690.0, amp_scale=0.72)
        bake_call('ripples', i, peak=0.30, rms=0.042, ir_hi=2100.0)

        start(3.0, 720 + i)
        for _ in range(32 + i * 9):
            s = rand(0.10, 2.05)
            n = round(rand(0.07, 0.40) * SR)
            leaf = one_shot_band(n, rand(480.0, 1120.0), rand(1950.0, 3250.0), tilt=0.68) * np.hanning(n)
            pan = np.clip((s - 1.05) * 0.42 * ((-1) ** i), -0.52, 0.52)
            place(s, leaf * rand(0.12, 0.72), pan)
        bake_call('leaves', i, peak=0.28, rms=0.044, ir_hi=2550.0)


if __name__ == '__main__':
    OUT.mkdir(parents=True, exist_ok=True)
    bake_core_beds()
    bake_biome_and_sanctuary_beds()
    bake_birds()
    bake_night()
    bake_details()

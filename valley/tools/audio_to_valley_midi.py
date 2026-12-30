#!/usr/bin/env python3
"""Mai Valley · Studio-Grade Harmony & Contour Audio-to-MIDI Transcriber (v3).

Converts an audio recording (.mp3 / .wav / .ogg) into a harmonically pure,
rhythmically tight Standard MIDI File (Format 1, < 8 KB) for ValleyMidiSequencer:
  - Track 1 (Ch 0, Program 0):  Felt Piano Singing Lead (vibrato-immune, overtone-free contour)
  - Track 2 (Ch 1, Program 1):  Felt Piano Broken-Chord Arpeggios + Bar-Synced CC64 Pedal
  - Track 3 (Ch 2, Program 48): Voice-Led Pure Triad Chamber Strings (orchestral swells)
  - Track 4 (Ch 3, Program 32): Warm Root Upright Bass Foundation
"""

from __future__ import annotations

import argparse
from dataclasses import dataclass
from pathlib import Path
import struct
import subprocess
from typing import Dict, List, Optional, Set, Tuple

import numpy as np
from scipy.ndimage import gaussian_filter1d, maximum_filter1d, minimum_filter1d


SR = 22050
HOP = 256  # 11.61 ms/frame (86.133 fps)
MIDI_MIN = 28  # E1
MIDI_MAX = 96  # C7
N_NOTES = MIDI_MAX - MIDI_MIN + 1
TPQ = 480

MAJOR_SCALE_OFFSETS = (0, 2, 4, 5, 7, 9, 11)
# Diatonic triads + gentle first-inversion / add-color awareness
REL_TRIADS = [
    ("I",   (0, 4, 7),  0, False),
    ("ii",  (2, 5, 9),  2, True),
    ("iii", (4, 7, 11), 4, True),
    ("IV",  (5, 9, 0),  5, False),
    ("V",   (7, 11, 2), 7, False),
    ("vi",  (9, 0, 4),  9, True),
]


@dataclass
class NoteEvent:
    start_s: float
    end_s: float
    pitch: int
    velocity: int
    channel: int


@dataclass
class BarHarmony:
    bar_idx: int
    start_s: float
    end_s: float
    label: str
    root_pc: int
    triad_pcs: Set[int]
    is_minor: bool
    swell_ratio: float


def decode_mono_audio(path: Path, sr: int = SR) -> np.ndarray:
    proc = subprocess.run(
        ["ffmpeg", "-v", "error", "-i", str(path), "-ac", "1", "-ar", str(sr), "-f", "f32le", "-"],
        capture_output=True,
        check=True,
    )
    y = np.frombuffer(proc.stdout, dtype=np.float32).copy()
    if len(y) == 0:
        raise ValueError(f"Decoded audio is empty: {path}")
    peak = float(np.max(np.abs(y)))
    if peak > 1e-6:
        y /= peak
    return y


def compute_analytic_cqt(y: np.ndarray, sr: int = SR, hop: int = HOP) -> np.ndarray:
    """Computes semitone-accurate analytic Hilbert envelopes for MIDI 28..96."""
    if len(y) == 0:
        raise ValueError("Cannot compute CQT on empty audio buffer")
    n_frames = 1 + max(0, (len(y) - 1) // hop)
    n_fft = 1 << int(np.ceil(np.log2(max(4096, len(y)))))
    y_rfft = np.fft.rfft(y, n=n_fft)
    freqs = np.fft.rfftfreq(n_fft, d=1.0 / sr)
    m_env = 1 << int(np.ceil(np.log2(max(256, n_frames))))
    frame_pos = np.arange(n_frames, dtype=np.float64) * hop * m_env / n_fft
    idx0_base = np.floor(frame_pos).astype(np.int32)
    frac_base = (frame_pos - idx0_base).astype(np.float32)
    idx1_base = np.minimum(m_env - 1, idx0_base + 1)

    cqt = np.zeros((N_NOTES, n_frames), dtype=np.float32)
    for i in range(N_NOTES):
        midi = MIDI_MIN + i
        f0 = 440.0 * (2.0 ** ((midi - 69.0) / 12.0))
        bw_hz = min(max(f0 * 0.024, 2.0), 38.0)
        sigma_f = bw_hz * 0.5
        lo_b = max(1, int(np.floor((f0 - 3.8 * sigma_f) * n_fft / sr)))
        hi_b = min(len(freqs) - 1, int(np.ceil((f0 + 3.8 * sigma_f) * n_fft / sr)))
        span = hi_b - lo_b + 1
        if span <= 0:
            continue
        # Dynamically widen envelope IFFT size when high-register bandwidth span >= m_env
        # (prevents MIDI 83..96 from being zeroed on clips > 2.97s).
        if span >= m_env:
            m_env_band = 1 << int(np.ceil(np.log2(span + 1)))
            pos_b = frame_pos * (m_env_band / m_env)
            idx0 = np.floor(pos_b).astype(np.int32)
            frac = (pos_b - idx0).astype(np.float32)
            idx1 = np.minimum(m_env_band - 1, idx0 + 1)
        else:
            m_env_band = m_env
            idx0 = idx0_base
            frac = frac_base
            idx1 = idx1_base

        w = (2.0 * np.exp(-0.5 * ((freqs[lo_b : hi_b + 1] - f0) / sigma_f) ** 2)).astype(np.float32)
        center_b = int(round(f0 * n_fft / sr))
        buf = np.zeros(m_env_band, dtype=np.complex64)
        bins = np.arange(lo_b, hi_b + 1)
        buf[(bins - center_b) % m_env_band] = y_rfft[lo_b : hi_b + 1] * w
        env = (np.abs(np.fft.ifft(buf)) * (m_env_band / n_fft)).astype(np.float32)
        raw = env[idx0] * (1.0 - frac) + env[idx1] * frac
        cqt[i] = gaussian_filter1d(raw, sigma=1.6)
    return cqt


def deconvolve_harmonics(cqt: np.ndarray) -> np.ndarray:
    """Strongly suppresses piano & bowed-string overtones (+12, +19, +24, +28, +31, +34)."""
    fund = cqt.copy()
    # Upright piano & cello/viola 2nd harmonic (+12) is typically 75%-95% of fundamental!
    overtones = [(12, 0.85), (19, 0.44), (24, 0.30), (28, 0.20), (31, 0.12), (34, 0.08)]
    for i in range(N_NOTES):
        base = fund[i]
        for semi, weight in overtones:
            if i + semi < N_NOTES:
                fund[i + semi] = np.maximum(0.0, fund[i + semi] - weight * base)
    # Symmetric vectorized neighbor suppression against an immutable padded snapshot
    # (prevents upward in-place scan bias that left bin i+2 8.33x louder than i-2).
    padded = np.pad(fund, ((1, 1), (0, 0)), mode="constant")
    neigh = np.maximum(padded[:-2], padded[2:])
    mask = np.where(fund < neigh * 0.72, 0.12, 1.0).astype(np.float32)
    fund *= mask
    return fund


def clamp_idx(v: int, n: int) -> int:
    return max(0, min(n - 1, v))


def detect_key_and_beat_grid(
    cqt: np.ndarray,
    fund: np.ndarray,
    fps: float,
) -> Tuple[int, Set[int], float, float]:
    """Detects diatonic key scale, exact studio BPM (0.02 BPM precision), and Bar 1 downbeat."""
    chroma = np.zeros(12, dtype=np.float64)
    for i in range(N_NOTES):
        chroma[(MIDI_MIN + i) % 12] += float(np.sum(fund[i] ** 1.5))
    if np.max(chroma) > 0:
        chroma /= np.max(chroma)

    best_key_root = 0
    best_key_score = -1e9
    for kr in range(12):
        scale = {(kr + o) % 12 for o in MAJOR_SCALE_OFFSETS}
        sc = sum(chroma[p] for p in scale) - 1.8 * sum(chroma[p] for p in range(12) if p not in scale)
        if sc > best_key_score:
            best_key_score = sc
            best_key_root = kr
    key_scale = {(best_key_root + o) % 12 for o in MAJOR_SCALE_OFFSETS}

    # Vibrato-invariant broadband onset envelope: pool 3 adjacent semitones first so violin vibrato stays flat!
    vib_inv = maximum_filter1d(cqt, size=3, axis=0)
    trail_min = minimum_filter1d(vib_inv, size=max(1, int(round(0.14 * fps))), axis=1)
    if vib_inv.shape[1] <= 3:
        return best_key_root, key_scale, 75.0, 0.0
    sharp_rise = np.maximum(0.0, vib_inv[:, 3:] - np.maximum(vib_inv[:, :-3], trail_min[:, :-3] * 1.35))
    onset = np.sum(sharp_rise[12:58, :], axis=0).astype(np.float64)
    if len(onset) == 0 or float(np.max(onset)) <= 0.0:
        return best_key_root, key_scale, 75.0, 0.0
    times = np.arange(len(onset), dtype=np.float64) / fps

    # Zero-padded rfft BPM scan (~50x-100x faster than 1,320-step np.exp() DFT loop) + exact local zoom.
    n_fft_bpm = 1 << int(np.ceil(np.log2(max(16384, len(onset) * 8))))
    onset_spec = np.abs(np.fft.rfft(onset, n=n_fft_bpm))
    df = fps / float(n_fft_bpm)
    coarse_bpms = np.arange(66.0, 132.0, 0.05)
    idx1 = np.clip(np.round((coarse_bpms / 60.0) / df).astype(np.int64), 0, len(onset_spec) - 1)
    idx2 = np.clip(np.round((coarse_bpms / 30.0) / df).astype(np.int64), 0, len(onset_spec) - 1)
    coarse_coh = onset_spec[idx1] + 1.30 * onset_spec[idx2]

    # Pick top 3 separated coarse peaks and refine with exact DFT at 0.05 BPM resolution.
    seed_bpms: List[float] = []
    for k_idx in np.argsort(coarse_coh)[::-1]:
        cand_b = float(coarse_bpms[k_idx])
        if all(abs(cand_b - sb) >= 0.45 for sb in seed_bpms):
            seed_bpms.append(cand_b)
            if len(seed_bpms) >= 3:
                break

    best_bpm = 75.0
    best_coh = -1.0
    evaluated_bpms: Set[float] = set()
    for center_b in seed_bpms:
        lo_b = max(66.0, round((center_b - 0.25) * 20.0) / 20.0)
        hi_b = min(131.95, round((center_b + 0.25) * 20.0) / 20.0)
        for bpm in np.arange(lo_b, hi_b + 0.001, 0.05):
            bpm_r = round(float(bpm), 2)
            if bpm_r in evaluated_bpms:
                continue
            evaluated_bpms.add(bpm_r)
            bs = 60.0 / bpm_r
            e1 = np.abs(np.sum(onset * np.exp(-1j * 2.0 * np.pi * times / bs)))
            e2 = np.abs(np.sum(onset * np.exp(-1j * 2.0 * np.pi * times / (bs * 0.5))))
            coh = float(e1 + 1.30 * e2)
            if coh > best_coh:
                best_coh = coh
                best_bpm = bpm_r

    beat_s = 60.0 / best_bpm
    eighth_s = beat_s * 0.5
    ang = float(np.angle(np.sum(onset * np.exp(-1j * 2.0 * np.pi * times / eighth_s))))
    phase0 = (-ang / (2.0 * np.pi)) * eighth_s
    if phase0 < 0:
        phase0 += eighth_s

    bass_onset = np.sum(sharp_rise[8:28, :], axis=0)
    best_bar_off = phase0
    best_bar_sc = -1.0
    bar_s = beat_s * 4.0
    max_t = len(bass_onset) / fps
    first_active = float(np.argmax(onset > np.max(onset) * 0.08)) / fps

    for k in range(8):
        cand = (phase0 + k * eighth_s) % bar_s
        sc = 2.5 if abs(cand - first_active) < 0.32 else 0.0
        t_c = cand
        while t_c < max_t - 0.2:
            fi = int(round(t_c * fps))
            sc += float(np.max(bass_onset[max(0, fi - 4) : min(len(bass_onset), fi + 5)]))
            t_c += bar_s
        if sc > best_bar_sc:
            best_bar_sc = sc
            best_bar_off = cand

    if best_bar_off > bar_s * 0.65:
        best_bar_off = max(0.0, best_bar_off - bar_s)

    return best_key_root, key_scale, best_bpm, float(best_bar_off)


def decode_bar_harmonies(
    cqt: np.ndarray,
    fund: np.ndarray,
    smooth_rms: np.ndarray,
    rms_baseline: float,
    key_root: int,
    bpm: float,
    bar0_offset: float,
    fps: float,
) -> List[BarHarmony]:
    """Viterbi bar-by-bar diatonic chord decoder."""
    n_frames = fund.shape[1]
    total_dur = n_frames / fps
    bar_s = (60.0 / bpm) * 4.0
    n_bars = max(1, int(np.ceil((total_dur - bar0_offset) / bar_s)))

    chords = []
    for lbl, rel_set, rel_root, is_min in REL_TRIADS:
        chords.append(
            (
                lbl,
                {(key_root + o) % 12 for o in rel_set},
                (key_root + rel_root) % 12,
                is_min,
            )
        )
    n_c = len(chords)
    emit = np.zeros((n_bars, n_c), dtype=np.float64)
    bar_spans: List[Tuple[float, float, float]] = []

    for b in range(n_bars):
        t0 = 0.0 if b == 0 else (bar0_offset + b * bar_s)
        t1 = min(total_dur, bar0_offset + (b + 1) * bar_s)
        f0 = clamp_idx(int(round(t0 * fps)), n_frames)
        f1 = max(f0 + 2, clamp_idx(int(round(t1 * fps)), n_frames))
        swell = float(np.mean(smooth_rms[f0:f1])) / max(0.04, rms_baseline)
        bar_spans.append((t0, t1, swell))

        f_bass_end = min(f1, f0 + max(4, int(round(1.6 * fps))))
        bass_sl = cqt[8:27, f0:f_bass_end]  # Raw CQT MIDI 36..54 preserves true F2/G2/C3/E2 bass fundamentals!
        bass_pc = np.zeros(12, dtype=np.float64)
        for m_i in range(bass_sl.shape[0]):
            # Weight lowest octave (C2..B2) 1.35x over C3..F#3 so bass root beats 5th harmonic
            w_oct = 1.35 if m_i < 12 else 0.90
            bass_pc[(36 + m_i) % 12] += float(np.mean(bass_sl[m_i])) * w_oct
        if np.max(bass_pc) > 1e-6:
            bass_pc /= np.max(bass_pc)

        body_sl = fund[17:49, f0:f1]
        body_pc = np.zeros(12, dtype=np.float64)
        for m_i in range(body_sl.shape[0]):
            body_pc[(45 + m_i) % 12] += float(np.mean(body_sl[m_i]))
        if np.max(body_pc) > 1e-6:
            body_pc /= np.max(body_pc)

        for ci, (_lbl, tones, root_pc, is_min) in enumerate(chords):
            in_sum = sum(body_pc[p] for p in tones)
            out_sum = sum(body_pc[p] for p in range(12) if p not in tones)
            pillar_bonus = 0.14 if not is_min else 0.0
            emit[b, ci] = (
                in_sum
                - 0.58 * out_sum
                + 1.25 * bass_pc[root_pc]
                + 0.22 * sum(bass_pc[p] for p in tones if p != root_pc)
                + pillar_bonus
            )

    dp = np.zeros((n_bars, n_c), dtype=np.float64)
    back = np.zeros((n_bars, n_c), dtype=np.int32)
    dp[0] = emit[0]
    for b in range(1, n_bars):
        for cj in range(n_c):
            best_prev = 0
            best_val = -1e18
            for ci in range(n_c):
                trans = 0.18 if ci == cj else 0.0
                if (ci == 3 and cj in (0, 2, 5)) or (ci == 0 and cj == 4) or (ci in (2, 5) and cj == 0):
                    trans += 0.22
                val = dp[b - 1, ci] + trans + emit[b, cj]
                if val > best_val:
                    best_val = val
                    best_prev = ci
            dp[b, cj] = best_val
            back[b, cj] = best_prev

    path = [int(np.argmax(dp[-1]))]
    for b in range(n_bars - 1, 0, -1):
        path.append(int(back[b, path[-1]]))
    path.reverse()

    out: List[BarHarmony] = []
    # Scale degree 1 (tonic) and scale degree 7 (leading tone) transposed cleanly to detected `key_root`
    tonic_m4 = 60 + (key_root % 12)
    tonic_m5 = tonic_m4 + 12
    lead_m3 = tonic_m4 - 1
    lead_m4 = tonic_m5 - 1
    for b, ci in enumerate(path):
        t0, t1, swell = bar_spans[b]
        lbl, tones, root_pc, is_min = chords[ci]
        # Note: if iii has a strong tonic (scale degree 1) melody/inner voice and weak leading tone (degree 7),
        # treat triad as I/3 {degree 3, degree 5, degree 1} so degree 7 never clashes with degree 1 in ANY key!
        f0 = clamp_idx(int(round(t0 * fps)), n_frames)
        f1 = max(f0 + 2, clamp_idx(int(round(t1 * fps)), n_frames))
        tonic_energy = 0.0
        lead_energy = 0.0
        for m_t in (tonic_m4, tonic_m5):
            if MIDI_MIN <= m_t <= MIDI_MAX:
                tonic_energy += float(np.mean(fund[m_t - MIDI_MIN, f0:f1]))
        for m_l in (lead_m3, lead_m4):
            if MIDI_MIN <= m_l <= MIDI_MAX:
                lead_energy += float(np.mean(fund[m_l - MIDI_MIN, f0:f1]))
        eff_tones = set(tones)
        if lbl == "iii" and tonic_energy > lead_energy * 1.15:
            eff_tones = {(key_root + 4) % 12, (key_root + 7) % 12, key_root % 12}  # I/3!
        out.append(BarHarmony(b, t0, t1, lbl, root_pc, eff_tones, is_min, swell))
    return out


def bar_at_time(bars: List[BarHarmony], t_s: float) -> BarHarmony:
    for b in bars:
        if t_s < b.end_s:
            return b
    return bars[-1]


def voice_lead_triad(prev_voicing: List[int], triad_pcs: Set[int], center_midi: int = 62) -> List[int]:
    """Selects a warm 3-note triad voicing around D4..G4 minimizing leap from previous bar."""
    candidates: List[List[int]] = []
    for m0 in range(52, 65):
        if (m0 % 12) not in triad_pcs:
            continue
        for m1 in range(m0 + 3, min(72, m0 + 9)):
            if (m1 % 12) not in triad_pcs or (m1 % 12) == (m0 % 12):
                continue
            rem_pcs = triad_pcs - {m0 % 12, m1 % 12}
            for m2 in range(m1 + 3, min(77, m1 + 9)):
                if (m2 % 12) in rem_pcs:
                    candidates.append([m0, m1, m2])
    if not candidates:
        return [60, 64, 67]
    if not prev_voicing:
        return min(candidates, key=lambda v: abs(np.mean(v) - center_midi))
    return min(
        candidates,
        key=lambda v: sum(abs(a - b) for a, b in zip(v, prev_voicing)) + 0.25 * abs(np.mean(v) - center_midi),
    )


def transcribe_notes_and_pedals(
    y: np.ndarray,
    cqt: np.ndarray,
    fps: float,
    *,
    high_coda_after_s: Optional[float] = None,
    strings_start_s: float = 0.0,
    strings_end_s: Optional[float] = None,
) -> Tuple[List[NoteEvent], List[Tuple[float, int]], float]:
    fund = deconvolve_harmonics(cqt)
    n_frames = fund.shape[1]

    hop_samples = max(1, int(round(SR / fps)))
    # O(N) vectorized windowed RMS via prefix sum of squares
    y_sq_csum = np.empty(len(y) + 1, dtype=np.float64)
    y_sq_csum[0] = 0.0
    np.cumsum(y.astype(np.float64) ** 2, out=y_sq_csum[1:])
    s0 = np.arange(n_frames, dtype=np.int64) * hop_samples
    s1 = np.minimum(len(y), s0 + hop_samples * 4)
    lens = np.maximum(1, s1 - s0)
    valid_mask = s1 > s0
    frame_rms = np.zeros(n_frames, dtype=np.float32)
    frame_rms[valid_mask] = np.sqrt(
        np.maximum(0.0, (y_sq_csum[s1[valid_mask]] - y_sq_csum[s0[valid_mask]]) / lens[valid_mask])
    ).astype(np.float32)
    smooth_rms = gaussian_filter1d(frame_rms, sigma=fps * 1.1)
    rms_base = float(np.percentile(smooth_rms[smooth_rms > 0.015], 40)) if np.any(smooth_rms > 0.015) else 0.14

    key_root, key_scale, bpm, bar0_off = detect_key_and_beat_grid(cqt, fund, fps)
    bars = decode_bar_harmonies(cqt, fund, smooth_rms, rms_base, key_root, bpm, bar0_off, fps)

    beat_s = 60.0 / bpm
    eighth_s = beat_s * 0.5
    sixteenth_s = beat_s * 0.25

    # Vibrato-immune attack detector:
    # Compare current fundamental peak against the 3-semitone-pooled 160ms trailing minimum!
    # When violin vibrato wobbles +-0.4 semitones, the 3-semitone neighborhood stays high, so ratio ~ 1.05 (rejected!).
    # When a piano hammer strikes, the note jumps > 1.75x above its 160ms trough in < 35ms!
    vib_pool = maximum_filter1d(cqt, size=3, axis=0)
    vib_trough = minimum_filter1d(vib_pool, size=max(3, int(round(0.16 * fps))), axis=1)

    attack_flux = np.zeros_like(fund)
    attack_flux[:, 3:] = np.maximum(0.0, fund[:, 3:] - 0.78 * fund[:, :-3])
    global_peak = float(np.percentile(fund[fund > 1e-4], 99.0)) if np.any(fund > 1e-4) else 0.45

    # Step 1: Collect genuine hammer note candidates per 16th-note slot across the beat grid
    raw_hits: List[Tuple[float, int, float, int]] = []  # (time_s, midi, raw_amp, vel)
    min_retrigger = int(round(0.24 * fps))

    for i in range(12, N_NOTES):  # MIDI 40 (E2) .. 96 (C7)
        midi = MIDI_MIN + i
        if (midi % 12) not in key_scale:
            continue  # 100% diatonic key lock — zero chromatic accidentals!

        reg_gain = 1.25 if midi < 52 else (1.38 if midi >= 81 else 1.0)
        fl_thr = 0.015 / reg_gain
        amp_thr = 0.034 / reg_gain
        row_fl = attack_flux[i]
        row_amp = fund[i]

        last_f = -999
        f = 4
        while f < n_frames - 5:
            fl = float(row_fl[f])
            if fl >= fl_thr and fl >= float(np.max(row_fl[f - 3 : f + 4])):
                if f - last_f >= min_retrigger:
                    pk_amp = float(np.max(row_amp[f : min(n_frames, f + 7)]))
                    # Vibrato immunity check on raw 3-bin pooled CQT
                    raw_pk = float(np.max(cqt[i, f : min(n_frames, f + 6)]))
                    trough_before = float(np.min(vib_trough[i, max(0, f - 8) : f + 1]))
                    hammer_ratio = raw_pk / max(0.008, trough_before)

                    bh_now = bar_at_time(bars, f / fps)
                    req_ratio = 1.82 if bh_now.swell_ratio >= 1.22 else 1.48

                    lo_i = max(0, i - 1)
                    hi_i = min(N_NOTES, i + 2)
                    neigh_amp = float(np.max(fund[lo_i:hi_i, f : min(n_frames, f + 5)]))

                    if pk_amp >= amp_thr and hammer_ratio >= req_ratio and pk_amp >= neigh_amp * 0.88:
                        raw_t = max(0.0, (f - 1) / fps)
                        # Gentle rhythmic snap (65%) toward nearest 16th-note grid for studio tightness
                        grid_k = round((raw_t - bar0_off) / sixteenth_s)
                        grid_t = max(0.0, bar0_off + grid_k * sixteenth_s)
                        snapped_t = raw_t * 0.35 + grid_t * 0.65 if abs(raw_t - grid_t) < 0.075 else raw_t

                        norm_v = min(1.0, (pk_amp * reg_gain / max(0.12, global_peak)) ** 0.60)
                        vel = int(np.clip(round(42 + norm_v * 70), 38, 112))
                        raw_hits.append((snapped_t, midi, pk_amp, vel))
                        last_f = f
                        f += 6
                        continue
            f += 1

    # Step 2: Group simultaneous hits (within 55ms) and strip remaining +12/+19/+24 overtone ghosts!
    raw_hits.sort(key=lambda x: (x[0], x[1]))
    simult_groups: List[List[Tuple[float, int, float, int]]] = []
    for h in raw_hits:
        if simult_groups and (h[0] - simult_groups[-1][0][0]) <= 0.055:
            simult_groups[-1].append(h)
        else:
            simult_groups.append([h])

    clean_groups: List[List[Tuple[float, int, float, int]]] = []
    for grp in simult_groups:
        kept: List[Tuple[float, int, float, int]] = []
        # Bottom-up overtone check: if a lower pitch in the same strike explains an upper +12/+19/+24, drop the ghost!
        for cand in sorted(grp, key=lambda x: x[1]):
            t_c, m_c, amp_c, vel_c = cand
            is_ghost = False
            for _, m_lo, amp_lo, _ in kept:
                diff = m_c - m_lo
                if diff == 12 and amp_c < amp_lo * 1.15:
                    is_ghost = True
                    break
                if diff in (19, 24, 28) and amp_c < amp_lo * 0.85:
                    is_ghost = True
                    break
            if not is_ghost:
                kept.append(cand)
        if kept:
            clean_groups.append(kept)

    # Step 3: Melodic Contour Separation (Right-Hand Singing Lead Ch 0 vs. Left-Hand Chord Arpeggio Ch 1)
    lead_notes: List[NoteEvent] = []
    detected_accomp: List[NoteEvent] = []
    prev_lead_pitch: Optional[int] = None
    prev_lead_time: float = -10.0

    for grp in clean_groups:
        t_g = grp[0][0]
        bh = bar_at_time(bars, t_g + 0.05)
        # Score each candidate >= 60 (C4) for being the true singing melody note:
        # Favors strong amplitude + smooth melodic proximity (<= 7 semitones from previous melody note)
        best_mel = None
        best_mel_sc = -1e9
        for item in grp:
            _t, m, amp, vel = item
            if m < 60:
                continue
            # Optional register cap before a late high celesta coda (disabled by default for general inputs)
            if high_coda_after_s is not None and t_g < high_coda_after_s and m > 77:
                continue
            prox_pen = 0.0
            if prev_lead_pitch is not None and (t_g - prev_lead_time) < 2.2:
                leap = abs(m - prev_lead_pitch)
                if leap > 9:
                    prox_pen = (leap - 7) * 0.018
            chord_bonus = 0.015 if (m % 12) in bh.triad_pcs else 0.0
            # Do not let a low accompaniment chord tone (60..64) steal the melody if previous melody just sang >= 67 (< 0.7s ago)
            if prev_lead_pitch is not None and (t_g - prev_lead_time) < 0.72 and m <= 64 and (prev_lead_pitch - m) >= 5 and (m % 12) in bh.triad_pcs:
                continue
            sc = amp + chord_bonus - prox_pen
            if sc > best_mel_sc:
                best_mel_sc = sc
                best_mel = item

        if best_mel is not None:
            t_m, m_m, _amp_m, vel_m = best_mel
            # Non-chord passing tones on strong beats must have confident velocity, otherwise skip weak overtone
            if (m_m % 12) in bh.triad_pcs or vel_m >= 52:
                dur_m = min(bh.end_s - 0.02, t_m + beat_s * 1.45)
                lead_notes.append(NoteEvent(t_m, max(t_m + 0.20, dur_m), m_m, vel_m, 0))
                prev_lead_pitch = m_m
                prev_lead_time = t_m

        for item in grp:
            if item is best_mel:
                continue
            t_a, m_a, _amp_a, vel_a = item
            if 48 <= m_a <= 69 and (m_a % 12) in bh.triad_pcs:
                detected_accomp.append(NoteEvent(t_a, min(bh.end_s - 0.03, t_a + beat_s * 1.5), m_a, min(92, vel_a), 1))

    # Strict monophonic legato cleanup on Ch 0 Lead: ZERO overlapping dissonances!
    lead_notes.sort(key=lambda n: n.start_s)
    dedup_lead: List[NoteEvent] = []
    for ln in lead_notes:
        if dedup_lead and (ln.start_s - dedup_lead[-1].start_s) < 0.14:
            # Keep louder/closer one
            if ln.velocity > dedup_lead[-1].velocity:
                dedup_lead[-1] = ln
            continue
        dedup_lead.append(ln)
    lead_notes = dedup_lead

    for idx_l in range(len(lead_notes) - 1):
        cur_l = lead_notes[idx_l]
        nxt_l = lead_notes[idx_l + 1]
        if cur_l.end_s > nxt_l.start_s - 0.01:
            cur_l.end_s = max(cur_l.start_s + 0.12, nxt_l.start_s - 0.012)
        # Also prevent a melody suspension (like C4 or F4) from clashing by a minor 2nd against a strong B3/E4 chord change:
        bh_cur = bar_at_time(bars, cur_l.start_s + 0.04)
        if (cur_l.pitch % 12) not in bh_cur.triad_pcs:
            # Passing/neighbor tone resolves quickly (max 1 beat) rather than ringing as a wrong sustained note!
            cur_l.end_s = min(cur_l.end_s, cur_l.start_s + beat_s * 0.85)

    # Step 4: Cohesive Nintendo-grade Broken-Chord Accompaniment (Ch 1), Strings (Ch 2) & Upright Bass (Ch 3)
    accomp_notes: List[NoteEvent] = []
    bass_notes: List[NoteEvent] = []
    string_notes: List[NoteEvent] = []
    pedal_events: List[Tuple[float, int]] = []
    prev_str_voicing: List[int] = []

    for bi, bh in enumerate(bars):
        bar_dur = bh.end_s - bh.start_s
        if bar_dur < 0.60:
            continue

        # Clean CC64 sustain repedaling at EVERY bar / chord boundary!
        if bi == 0:
            pedal_events.append((max(0.0, bh.start_s), 127))
        else:
            pedal_events.append((max(0.0, bh.start_s - 0.035), 0))
            pedal_events.append((bh.start_s + 0.012, 127))

        # Upright Bass root in warm D2..C3 (MIDI 38..49)
        bass_midi = 36 + bh.root_pc
        if bass_midi < 38:
            bass_midi += 12  # C3 (48) so it doesn't sound muddy, F2(41), G2(43), E2(40), A2(45), D2->D3(50)
        b_vel = int(np.clip(round(56 + min(1.0, bh.swell_ratio * 0.5) * 26), 50, 84))
        bass_notes.append(NoteEvent(bh.start_s + 0.01, max(bh.start_s + 0.4, bh.end_s - 0.06), bass_midi, b_vel, 3))

        # Left-hand warm eighth-note broken-chord arpeggio (Beats 1.5, 2.0, 2.5: 5th -> 8ve -> 10th/3rd in C3..E4):
        # Blends detected accompaniment notes with gentle chord-tone arpeggio completion if sparse,
        # strictly avoiding any semitone clash with the active Ch 0 melody!
        bar_det = [a for a in detected_accomp if bh.start_s <= a.start_s < bh.end_s - 0.15]
        if len(bar_det) >= 2:
            for a in bar_det[:4]:
                if not any(
                    bh.start_s <= ln.start_s < bh.end_s and abs((ln.pitch % 12) - (a.pitch % 12)) in (1, 11)
                    for ln in lead_notes
                ):
                    accomp_notes.append(a)
        else:
            # Build gentle 3-note broken triad arpeggio on eighth-notes 1, 2, 3 of the bar (like original piano!)
            fifth_pc = (bh.root_pc + 7) % 12
            third_pcs = list(bh.triad_pcs - {bh.root_pc, fifth_pc})
            third_pc = third_pcs[0] if third_pcs else ((bh.root_pc + 4) % 12)

            p_fifth = 48 + fifth_pc if (48 + fifth_pc) >= bass_midi + 3 else 60 + fifth_pc
            p_oct = bass_midi + 12 if bass_midi + 12 <= 60 else bass_midi
            p_third = 60 + third_pc if (60 + third_pc) <= 65 else 48 + third_pc
            arp_seq = [(bh.start_s + eighth_s * 1.0, p_fifth), (bh.start_s + eighth_s * 2.0, p_oct), (bh.start_s + eighth_s * 3.0, p_third)]
            base_arp_vel = int(np.clip(round(46 + min(1.0, bh.swell_ratio * 0.45) * 22), 42, 68))
            for t_arp, p_arp in arp_seq:
                if t_arp + 0.25 >= bh.end_s:
                    continue
                # Skip if right-hand melody is playing a semitone away at t_arp (e.g. melody C4 against B3 on G chord!)
                clashes_mel = any(
                    bh.start_s <= ln.start_s < bh.end_s and abs((ln.pitch % 12) - (p_arp % 12)) in (1, 11)
                    for ln in lead_notes
                )
                # Also avoid striking exact same pitch simultaneously with lead melody
                dups_mel = any(abs(ln.start_s - t_arp) < 0.10 and ln.pitch == p_arp for ln in lead_notes)
                if not clashes_mel and not dups_mel:
                    accomp_notes.append(NoteEvent(t_arp, bh.end_s - 0.04, p_arp, base_arp_vel, 1))

        # Voice-Led Pure Triad Chamber Strings (Ch 2) in orchestral swell sections
        in_str_window = bh.start_s >= strings_start_s and (strings_end_s is None or bh.end_s <= strings_end_s)
        if bh.swell_ratio >= 1.26 and in_str_window:
            voicing = voice_lead_triad(prev_str_voicing, bh.triad_pcs, center_midi=62)
            prev_str_voicing = voicing
            s_vel = int(np.clip(round(44 + min(1.0, (bh.swell_ratio - 1.15) / 0.85) * 38), 42, 82))
            for sm in voicing:
                # Omit string third B if melody holds a strong C suspension in this bar so strings stay 100% consonant!
                mel_semitone_clash = any(
                    bh.start_s <= ln.start_s < bh.end_s
                    and (ln.end_s - ln.start_s) >= 0.45
                    and abs((ln.pitch % 12) - (sm % 12)) in (1, 11)
                    for ln in lead_notes
                )
                if not mel_semitone_clash:
                    string_notes.append(NoteEvent(bh.start_s + 0.02, bh.end_s - 0.02, sm, s_vel, 2))
        else:
            prev_str_voicing = []

    # Tie consecutive identical string notes smoothly across same-chord bars (e.g. G -> G)
    merged_strings: List[NoteEvent] = []
    by_spitch: Dict[int, List[NoteEvent]] = {}
    for sn in string_notes:
        by_spitch.setdefault(sn.pitch, []).append(sn)
    for _sp, slist in by_spitch.items():
        slist.sort(key=lambda x: x.start_s)
        cur_s = slist[0]
        for nxt_s in slist[1:]:
            if nxt_s.start_s - cur_s.end_s <= 0.10:
                cur_s.end_s = nxt_s.end_s
                cur_s.velocity = max(cur_s.velocity, nxt_s.velocity)
            else:
                merged_strings.append(cur_s)
                cur_s = nxt_s
        merged_strings.append(cur_s)

    if bars:
        pedal_events.append((max(0.0, bars[-1].end_s - 0.10), 0))

    all_notes = lead_notes + accomp_notes + merged_strings + bass_notes
    all_notes.sort(key=lambda n: (n.start_s, n.channel, n.pitch))
    return all_notes, pedal_events, bpm


def _vlq(val: int) -> bytes:
    val = max(0, int(val))
    out = [val & 0x7F]
    val >>= 7
    while val > 0:
        out.append((val & 0x7F) | 0x80)
        val >>= 7
    out.reverse()
    return bytes(out)


def _sec_to_tick(sec: float, bpm: float, tpq: int = TPQ) -> int:
    return max(0, int(round(sec * (bpm / 60.0) * tpq)))


def write_standard_midi(
    out_path: Path,
    notes: List[NoteEvent],
    pedals: List[Tuple[float, int]],
    bpm: float,
    title: str = "Sunlight Through The Pines",
) -> int:
    tracks_bytes: List[bytes] = []

    us_per_beat = int(round(60_000_000.0 / max(30.0, bpm)))
    t0 = bytearray()
    title_b = title.encode("utf-8")
    t0 += _vlq(0) + b"\xFF\x03" + _vlq(len(title_b)) + title_b
    t0 += _vlq(0) + b"\xFF\x58\x04\x04\x02\x18\x08"
    t0 += _vlq(0) + b"\xFF\x51\x03" + us_per_beat.to_bytes(3, "big")
    t0 += _vlq(0) + b"\xFF\x2F\x00"
    tracks_bytes.append(bytes(t0))

    track_specs = [
        (0, 0, "Felt Piano Lead", False),
        (1, 1, "Felt Piano Chords", True),
        (2, 48, "Pine Chamber Strings", False),
        (3, 32, "Warm Upright Bass", False),
    ]

    for ch, prog, trk_name, use_pedal in track_specs:
        ch_notes = [n for n in notes if n.channel == ch]
        if not ch_notes:
            continue
        raw_ev: List[Tuple[int, int, bytes]] = []
        name_b = trk_name.encode("utf-8")
        raw_ev.append((0, 0, b"\xFF\x03" + _vlq(len(name_b)) + name_b))
        raw_ev.append((0, 1, bytes([0xC0 | ch, prog & 0x7F])))
        pan = 68 if ch == 0 else (56 if ch == 1 else (64 if ch == 2 else 62))
        vol = 112 if ch == 0 else (88 if ch == 1 else (76 if ch == 2 else 92))
        raw_ev.append((0, 2, bytes([0xB0 | ch, 10, pan])))
        raw_ev.append((0, 3, bytes([0xB0 | ch, 7, vol])))

        if use_pedal:
            for p_sec, p_val in pedals:
                tk = _sec_to_tick(p_sec, bpm)
                raw_ev.append((tk, 4, bytes([0xB0 | ch, 64, p_val & 0x7F])))

        by_pitch: Dict[int, List[Tuple[int, int, int]]] = {}
        for n in ch_notes:
            st = _sec_to_tick(n.start_s, bpm)
            en = max(st + 36, _sec_to_tick(n.end_s, bpm))
            by_pitch.setdefault(n.pitch, []).append((st, en, n.velocity))

        for pitch, spans in by_pitch.items():
            spans.sort()
            for idx_s, (st, en, vel) in enumerate(spans):
                if idx_s + 1 < len(spans) and en >= spans[idx_s + 1][0]:
                    en = max(st + 16, spans[idx_s + 1][0] - 6)
                raw_ev.append((st, 6, bytes([0x90 | ch, pitch & 0x7F, vel & 0x7F])))
                raw_ev.append((en, 5, bytes([0x80 | ch, pitch & 0x7F, 0])))

        raw_ev.sort(key=lambda x: (x[0], x[1]))
        tb = bytearray()
        prev_tk = 0
        for tk, _, payload in raw_ev:
            delta = max(0, tk - prev_tk)
            tb += _vlq(delta) + payload
            prev_tk = tk
        tb += _vlq(120) + b"\xFF\x2F\x00"
        tracks_bytes.append(bytes(tb))

    out = bytearray()
    out += b"MThd" + struct.pack(">IHHH", 6, 1, len(tracks_bytes), TPQ)
    for trk in tracks_bytes:
        out += b"MTrk" + struct.pack(">I", len(trk)) + trk

    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_bytes(bytes(out))
    return len(out)


def main() -> None:
    ap = argparse.ArgumentParser(description="Transcribe audio into a harmonically pure Mai Valley .mid (v3)")
    ap.add_argument("input_audio", type=Path)
    ap.add_argument("output_mid", type=Path)
    ap.add_argument("--title", default="Sunlight Through The Pines")
    ap.add_argument("--high-coda-after", type=float, default=None, help="Optional seconds before which melody caps at F5 (MIDI 77)")
    ap.add_argument("--strings-start", type=float, default=0.0, help="Earliest time (s) for chamber string swells")
    ap.add_argument("--strings-end", type=float, default=None, help="Optional latest time (s) for chamber string swells")
    args = ap.parse_args()

    y = decode_mono_audio(args.input_audio)
    fps = SR / HOP
    cqt = compute_analytic_cqt(y, SR, HOP)
    notes, pedals, bpm = transcribe_notes_and_pedals(
        y,
        cqt,
        fps,
        high_coda_after_s=args.high_coda_after,
        strings_start_s=args.strings_start,
        strings_end_s=args.strings_end,
    )
    n_bytes = write_standard_midi(args.output_mid, notes, pedals, bpm, title=args.title)

    src_bytes = args.input_audio.stat().st_size
    ratio = src_bytes / max(1, n_bytes)
    by_ch = {c: sum(1 for n in notes if n.channel == c) for c in range(4)}
    str_spans = [n for n in notes if n.channel == 2]
    s_min = min((n.start_s for n in str_spans), default=0.0)
    s_max = max((n.end_s for n in str_spans), default=0.0)
    print(
        f"[OK] {args.input_audio.name} ({src_bytes:,} B) -> {args.output_mid.name} ({n_bytes:,} B, {ratio:.1f}x smaller)"
    )
    print(
        f"     BPM={bpm:.2f} | Total notes={len(notes)} | Ch0 Lead={by_ch[0]}, Ch1 Chords={by_ch[1]}, Ch2 Strings={by_ch[2]} ({s_min:.1f}s..{s_max:.1f}s), Ch3 Bass={by_ch[3]} | Pedals={len(pedals)}"
    )


if __name__ == "__main__":
    main()

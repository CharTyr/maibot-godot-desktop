// 程序化 WebAudio 环境声场（微风/细雨/篝火粉噪滤波）与脚步/木门/挥舞/家居互动拟音合成
import { CONFIG } from './config.js';

// =========================================================================
// 2. PROCEDURAL WEBAUDIO WHITE-NOISE MIXER & COZY FOLEY
//    (Wind Breeze + Rain Wash & Droplets + Campfire Crackle + Tactile Foley)
// =========================================================================
export const AudioSys = {
  ctx: null,
  windGain: null,
  windFilter: null,
  rainGain: null,
  fireBedGain: null,
  pinkBuf: null,
  whiteBuf: null,
  unlocked: false,
  crackleCooldown: 0,
  dropCooldown: 0,
  musicBoxActive: false,
  musicBoxStep: 0,
  musicBoxTimer: null,

  canPlay() {
    return Boolean(this.ctx && CONFIG.audioEnabled && this.ctx.state === 'running');
  },

  unlock() {
    if (!CONFIG.audioEnabled) return;
    const AC = (typeof window !== 'undefined') && (window.AudioContext || window.webkitAudioContext);
    if (!AC) return;
    try {
      if (!this.ctx) {
        this.ctx = new AC();
        this.setupAmbienceChannels();
      }
      if (this.ctx.state === 'suspended') {
        const res = this.ctx.resume();
        if (res && typeof res.catch === 'function') res.catch(() => {});
      }
      this.unlocked = true;
    } catch (e) {
      // Audio optional in restricted frames
    }
  },

  setEnabled(enabled) {
    const next = Boolean(enabled);
    CONFIG.audioEnabled = next;
    if (!next) {
      if (this.musicBoxActive) this.toggleMusicBox(false);
      if (this.ctx) {
        const now = this.ctx.currentTime;
        if (this.windGain) this.windGain.gain.setTargetAtTime(0.0, now, 0.08);
        if (this.rainGain) this.rainGain.gain.setTargetAtTime(0.0, now, 0.08);
        if (this.fireBedGain) this.fireBedGain.gain.setTargetAtTime(0.0, now, 0.08);
      }
    } else if (this.ctx && this.ctx.state === 'suspended') {
      try {
        const res = this.ctx.resume();
        if (res && typeof res.catch === 'function') res.catch(() => {});
      } catch (e) {
        // Ignore autoplay rejection until next gesture
      }
    }
    return next;
  },

  setupAmbienceChannels() {
    const ctx = this.ctx;
    const len = ctx.sampleRate * 4;

    // Shared 4s pink/brown + white noise buffers
    const pinkBuf = ctx.createBuffer(1, len, ctx.sampleRate);
    const whiteBuf = ctx.createBuffer(1, len, ctx.sampleRate);
    const pData = pinkBuf.getChannelData(0);
    const wData = whiteBuf.getChannelData(0);
    let b0 = 0, b1 = 0, b2 = 0;
    for (let i = 0; i < len; i++) {
      const w = Math.random() * 2 - 1;
      wData[i] = w * 0.5;
      b0 = 0.997 * b0 + w * 0.029;
      b1 = 0.985 * b1 + w * 0.032;
      b2 = 0.950 * b2 + w * 0.048;
      pData[i] = (b0 + b1 + b2) * 0.36;
    }
    this.pinkBuf = pinkBuf;
    this.whiteBuf = whiteBuf;

    // 1) Meadow Wind Bed
    const windSrc = ctx.createBufferSource();
    windSrc.buffer = pinkBuf;
    windSrc.loop = true;
    const windFilter = ctx.createBiquadFilter();
    windFilter.type = 'bandpass';
    windFilter.frequency.value = 360;
    windFilter.Q.value = 1.5;
    const windGain = ctx.createGain();
    windGain.gain.value = 0.0;
    windSrc.connect(windFilter);
    windFilter.connect(windGain);
    windGain.connect(ctx.destination);
    windSrc.start();
    this.windFilter = windFilter;
    this.windGain = windGain;

    // 2) Gentle Rain Wash Bed
    const rainSrc = ctx.createBufferSource();
    rainSrc.buffer = whiteBuf;
    rainSrc.loop = true;
    const rainLP = ctx.createBiquadFilter();
    rainLP.type = 'lowpass';
    rainLP.frequency.value = 1480;
    const rainHP = ctx.createBiquadFilter();
    rainHP.type = 'highpass';
    rainHP.frequency.value = 310;
    const rainGain = ctx.createGain();
    rainGain.gain.value = 0.0;
    rainSrc.connect(rainLP);
    rainLP.connect(rainHP);
    rainHP.connect(rainGain);
    rainGain.connect(ctx.destination);
    rainSrc.start();
    this.rainGain = rainGain;

    // 3) Warm Campfire Hearth Rumble
    const fireSrc = ctx.createBufferSource();
    fireSrc.buffer = pinkBuf;
    fireSrc.loop = true;
    const fireLP = ctx.createBiquadFilter();
    fireLP.type = 'lowpass';
    fireLP.frequency.value = 165;
    const fireBedGain = ctx.createGain();
    fireBedGain.gain.value = 0.0;
    fireSrc.connect(fireLP);
    fireLP.connect(fireBedGain);
    fireBedGain.connect(ctx.destination);
    fireSrc.start();
    this.fireBedGain = fireBedGain;
  },

  updateAmbience(dt, gustLevel, hasCampfire) {
    if (!this.ctx || !this.windGain) return;
    const now = this.ctx.currentTime;
    const master = CONFIG.audioEnabled ? 1.0 : 0.0;

    // Wind
    const wTarget = master * CONFIG.windMix * (0.03 + gustLevel * 0.085) * (0.35 + 0.65 * CONFIG.windStrength);
    this.windGain.gain.setTargetAtTime(wTarget, now, 0.14);
    this.windFilter.frequency.setTargetAtTime(295 + gustLevel * 320, now, 0.16);

    // Rain
    const rTarget = master * CONFIG.rainMix * 0.095;
    this.rainGain.gain.setTargetAtTime(rTarget, now, 0.18);

    // Campfire warm bed
    const fireScale = hasCampfire ? 1.0 : 0.55;
    const fTarget = master * CONFIG.fireMix * 0.11 * fireScale;
    this.fireBedGain.gain.setTargetAtTime(fTarget, now, 0.18);

    if (!CONFIG.audioEnabled || this.ctx.state !== 'running') return;

    // Stochastic pine-wood crackle impulses
    if (CONFIG.fireMix > 0.03) {
      this.crackleCooldown -= dt;
      if (this.crackleCooldown <= 0 && Math.random() < dt * (5.5 + 9.0 * CONFIG.fireMix) * fireScale) {
        this.spawnCrackle(CONFIG.fireMix * fireScale);
        this.crackleCooldown = 0.04 + Math.random() * 0.12;
      }
    }

    // Stochastic soft raindrop ticks on leaves/stones
    if (CONFIG.rainMix > 0.06) {
      this.dropCooldown -= dt;
      if (this.dropCooldown <= 0 && Math.random() < dt * (7.0 + 14.0 * CONFIG.rainMix)) {
        this.spawnRainDrop(CONFIG.rainMix);
        this.dropCooldown = 0.03 + Math.random() * 0.08;
      }
    }
  },

  spawnCrackle(level) {
    if (!this.canPlay()) return;
    const ctx = this.ctx;
    const now = ctx.currentTime;
    const dur = 0.014 + Math.random() * 0.022;
    const len = Math.max(16, Math.floor(ctx.sampleRate * dur));
    const buf = ctx.createBuffer(1, len, ctx.sampleRate);
    const ch = buf.getChannelData(0);
    for (let i = 0; i < len; i++) {
      ch[i] = (Math.random() * 2 - 1) * Math.pow(1 - i / len, 2.2);
    }
    const src = ctx.createBufferSource();
    src.buffer = buf;
    const bp = ctx.createBiquadFilter();
    bp.type = 'bandpass';
    bp.frequency.value = 1700 + Math.random() * 2300;
    bp.Q.value = 2.4;
    const g = ctx.createGain();
    g.gain.setValueAtTime(Math.max(0.001, (0.035 + Math.random() * 0.055) * level), now);
    g.gain.exponentialRampToValueAtTime(0.0008, now + dur);
    src.connect(bp);
    bp.connect(g);
    g.connect(ctx.destination);
    src.start(now);
  },

  spawnRainDrop(level) {
    if (!this.canPlay()) return;
    const ctx = this.ctx;
    const now = ctx.currentTime;
    const osc = ctx.createOscillator();
    const g = ctx.createGain();
    osc.type = 'sine';
    const baseF = 950 + Math.random() * 1250;
    osc.frequency.setValueAtTime(baseF, now);
    osc.frequency.exponentialRampToValueAtTime(baseF * 1.35, now + 0.028);
    g.gain.setValueAtTime(Math.max(0.001, 0.012 * level), now);
    g.gain.exponentialRampToValueAtTime(0.0005, now + 0.03);
    osc.connect(g);
    g.connect(ctx.destination);
    osc.start(now);
    osc.stop(now + 0.032);
  },

  playStep(onHardPath) {
    if (!this.canPlay()) return;
    const ctx = this.ctx;
    const now = ctx.currentTime;
    const dur = onHardPath ? 0.038 : 0.070;
    const len = Math.max(16, Math.floor(ctx.sampleRate * dur));
    const buf = ctx.createBuffer(1, len, ctx.sampleRate);
    const ch = buf.getChannelData(0);
    for (let i = 0; i < len; i++) {
      ch[i] = (Math.random() * 2 - 1) * Math.sin((i / len) * Math.PI);
    }
    const src = ctx.createBufferSource();
    src.buffer = buf;
    const filter = ctx.createBiquadFilter();
    filter.type = onHardPath ? 'lowpass' : 'bandpass';
    filter.frequency.value = (onHardPath ? 620 : 1620) + (Math.random() - 0.5) * 220;
    filter.Q.value = onHardPath ? 1.0 : 1.4;
    const gain = ctx.createGain();
    gain.gain.setValueAtTime(onHardPath ? 0.05 : 0.065, now);
    gain.gain.exponentialRampToValueAtTime(0.001, now + dur);
    src.connect(filter);
    filter.connect(gain);
    gain.connect(ctx.destination);
    src.start(now);
  },

  playBuildTap(kind) {
    if (!this.canPlay()) return;
    const ctx = this.ctx;
    const now = ctx.currentTime;
    const osc = ctx.createOscillator();
    const g = ctx.createGain();
    osc.type = 'triangle';
    const f0 = kind === 'erase' ? 310 : (kind === 'struct' ? 420 : 520);
    osc.frequency.setValueAtTime(f0 + (Math.random() - 0.5) * 35, now);
    osc.frequency.exponentialRampToValueAtTime(f0 * (kind === 'erase' ? 0.68 : 1.24), now + 0.075);
    g.gain.setValueAtTime(0.075, now);
    g.gain.exponentialRampToValueAtTime(0.001, now + 0.08);
    osc.connect(g);
    g.connect(ctx.destination);
    osc.start(now);
    osc.stop(now + 0.085);
  },

  playBlockNote(floorIdx, removing) {
    if (!this.canPlay()) return;
    const ctx = this.ctx;
    const now = ctx.currentTime;
    const scale = [392.00, 440.00, 523.25, 587.33, 659.25, 783.99, 880.00];
    const base = scale[Math.max(0, Math.min(scale.length - 1, floorIdx))];
    const osc = ctx.createOscillator();
    const g = ctx.createGain();
    osc.type = 'triangle';
    osc.frequency.setValueAtTime(removing ? base * 1.04 : base * 0.92, now);
    osc.frequency.exponentialRampToValueAtTime(removing ? base * 0.74 : base, now + 0.09);
    g.gain.setValueAtTime(0.09, now);
    g.gain.exponentialRampToValueAtTime(0.001, now + 0.16);
    osc.connect(g);
    g.connect(ctx.destination);
    osc.start(now);
    osc.stop(now + 0.17);
  },

  playChime() {
    if (!this.canPlay()) return;
    const ctx = this.ctx;
    const now = ctx.currentTime;
    const notes = [523.25, 659.25, 783.99];
    notes.forEach((freq, idx) => {
      const osc = ctx.createOscillator();
      const g = ctx.createGain();
      osc.type = 'sine';
      const t0 = now + idx * 0.09;
      osc.frequency.setValueAtTime(freq, t0);
      g.gain.setValueAtTime(0.001, t0);
      g.gain.linearRampToValueAtTime(0.055, t0 + 0.02);
      g.gain.exponentialRampToValueAtTime(0.0008, t0 + 0.65);
      osc.connect(g);
      g.connect(ctx.destination);
      osc.start(t0);
      osc.stop(t0 + 0.68);
    });
  },

  playDoor(entering) {
    if (!this.canPlay()) return;
    const ctx = this.ctx;
    const now = ctx.currentTime;
    // Wooden latch click + warm creak interval
    const f0 = entering ? 240 : 320;
    const f1 = entering ? 360 : 220;
    const osc = ctx.createOscillator();
    const g = ctx.createGain();
    osc.type = 'triangle';
    osc.frequency.setValueAtTime(f0, now);
    osc.frequency.exponentialRampToValueAtTime(f1, now + 0.14);
    g.gain.setValueAtTime(0.085, now);
    g.gain.exponentialRampToValueAtTime(0.001, now + 0.16);
    osc.connect(g);
    g.connect(ctx.destination);
    osc.start(now);
    osc.stop(now + 0.17);

    const latch = ctx.createOscillator();
    const lg = ctx.createGain();
    latch.type = 'sine';
    latch.frequency.setValueAtTime(entering ? 587.33 : 493.88, now + 0.08);
    lg.gain.setValueAtTime(0.045, now + 0.08);
    lg.gain.exponentialRampToValueAtTime(0.0008, now + 0.24);
    latch.connect(lg);
    lg.connect(ctx.destination);
    latch.start(now + 0.08);
    latch.stop(now + 0.25);
  },

  playSlash() {
    if (!this.canPlay()) return;
    const ctx = this.ctx;
    const now = ctx.currentTime;
    const dur = 0.22;
    const len = Math.max(16, Math.floor(ctx.sampleRate * dur));
    const buf = ctx.createBuffer(1, len, ctx.sampleRate);
    const ch = buf.getChannelData(0);
    for (let i = 0; i < len; i++) {
      const t = i / len;
      ch[i] = (Math.random() * 2 - 1) * Math.pow(1 - t, 1.5) * Math.min(1, t * 10);
    }
    const src = ctx.createBufferSource();
    src.buffer = buf;
    const filter = ctx.createBiquadFilter();
    filter.type = 'bandpass';
    filter.frequency.setValueAtTime(980, now);
    filter.frequency.exponentialRampToValueAtTime(280, now + dur);
    filter.Q.value = 1.9;
    const gain = ctx.createGain();
    gain.gain.setValueAtTime(0.14, now);
    gain.gain.exponentialRampToValueAtTime(0.002, now + dur);
    src.connect(filter);
    filter.connect(gain);
    gain.connect(ctx.destination);
    src.start(now);
  },

  // =========================================================================
  // 2B. COZY MAI VALLEY INTERACTION FOLEY & SOUNDSCAPE HELPERS
  // =========================================================================

  // 1) Crystalline warm glass-jar clink + ascending pentatonic star shimmer
  playStarDrop(starIndex = 0) {
    if (!this.canPlay()) return;
    try {
      const ctx = this.ctx;
      const now = ctx.currentTime;
      const idx = Math.max(0, Math.floor(Number(starIndex) || 0));
      const scale = [523.25, 587.33, 659.25, 783.99, 880.00, 1046.50, 1174.66, 1318.51];
      const noteFreq = scale[idx % scale.length];

      // Glass jar tap resonance (pair of warm slightly inharmonic sine partials)
      const fGlass = 1820 + (idx % 5) * 95;
      [
        { f: fGlass, amp: 0.042, dec: 0.095 },
        { f: fGlass * 2.38, amp: 0.018, dec: 0.055 }
      ].forEach((p) => {
        const osc = ctx.createOscillator();
        const g = ctx.createGain();
        osc.type = 'sine';
        osc.frequency.setValueAtTime(p.f, now);
        osc.frequency.exponentialRampToValueAtTime(p.f * 0.985, now + p.dec);
        g.gain.setValueAtTime(0.0008, now);
        g.gain.linearRampToValueAtTime(p.amp, now + 0.004);
        g.gain.exponentialRampToValueAtTime(0.0005, now + p.dec);
        osc.connect(g);
        g.connect(ctx.destination);
        osc.start(now);
        osc.stop(now + p.dec + 0.01);
      });

      // Gentle ascending pentatonic shimmer + octave bell halo
      [
        { delay: 0.032, f: noteFreq, amp: 0.058, dec: 0.56 },
        { delay: 0.088, f: noteFreq * 2.0, amp: 0.022, dec: 0.44 }
      ].forEach((n) => {
        const t0 = now + n.delay;
        const osc = ctx.createOscillator();
        const g = ctx.createGain();
        osc.type = 'sine';
        osc.frequency.setValueAtTime(n.f, t0);
        g.gain.setValueAtTime(0.0008, t0);
        g.gain.linearRampToValueAtTime(n.amp, t0 + 0.014);
        g.gain.exponentialRampToValueAtTime(0.0005, t0 + n.dec);
        osc.connect(g);
        g.connect(ctx.destination);
        osc.start(t0);
        osc.stop(t0 + n.dec + 0.02);
      });
    } catch (e) {
      // Safe no-op
    }
  },

  // 2) Warm copper-kettle simmering bubbles + gentle filtered steam puff
  playKettleSteam() {
    if (!this.canPlay()) return;
    try {
      const ctx = this.ctx;
      const now = ctx.currentTime;

      // Layer A: 4 soft simmering water bubbles
      const bubbleTimes = [0.0, 0.095, 0.21, 0.34];
      bubbleTimes.forEach((dt, i) => {
        const t0 = now + dt;
        const osc = ctx.createOscillator();
        const g = ctx.createGain();
        osc.type = 'sine';
        const f0 = 285 + i * 38 + Math.random() * 45;
        osc.frequency.setValueAtTime(f0, t0);
        osc.frequency.exponentialRampToValueAtTime(f0 * 1.65, t0 + 0.052);
        g.gain.setValueAtTime(0.0008, t0);
        g.gain.linearRampToValueAtTime(0.028, t0 + 0.012);
        g.gain.exponentialRampToValueAtTime(0.0005, t0 + 0.062);
        osc.connect(g);
        g.connect(ctx.destination);
        osc.start(t0);
        osc.stop(t0 + 0.068);
      });

      // Layer B: Soft airy filtered steam puff
      const dur = 0.68;
      const len = Math.max(32, Math.floor(ctx.sampleRate * dur));
      const buf = ctx.createBuffer(1, len, ctx.sampleRate);
      const ch = buf.getChannelData(0);
      for (let i = 0; i < len; i++) {
        const t = i / len;
        const env = Math.sin(Math.min(1, t * 4.5) * Math.PI * 0.5) * Math.pow(1 - t, 1.35);
        ch[i] = (Math.random() * 2 - 1) * env;
      }
      const src = ctx.createBufferSource();
      src.buffer = buf;
      const hp = ctx.createBiquadFilter();
      hp.type = 'highpass';
      hp.frequency.value = 1150;
      const bp = ctx.createBiquadFilter();
      bp.type = 'bandpass';
      bp.frequency.setValueAtTime(2450, now + 0.06);
      bp.frequency.exponentialRampToValueAtTime(1680, now + 0.06 + dur);
      bp.Q.value = 1.4;
      const g = ctx.createGain();
      g.gain.setValueAtTime(0.055, now + 0.06);
      g.gain.exponentialRampToValueAtTime(0.0008, now + 0.06 + dur);
      src.connect(hp);
      hp.connect(bp);
      bp.connect(g);
      g.connect(ctx.destination);
      src.start(now + 0.06);

      // Layer C: Whisper-soft warm kettle sigh harmonic (never shrill)
      const wOsc = ctx.createOscillator();
      const wGain = ctx.createGain();
      wOsc.type = 'sine';
      wOsc.frequency.setValueAtTime(1380, now + 0.10);
      wOsc.frequency.exponentialRampToValueAtTime(1520, now + 0.42);
      wGain.gain.setValueAtTime(0.0005, now + 0.10);
      wGain.gain.linearRampToValueAtTime(0.013, now + 0.24);
      wGain.gain.exponentialRampToValueAtTime(0.0005, now + 0.62);
      wOsc.connect(wGain);
      wGain.connect(ctx.destination);
      wOsc.start(now + 0.10);
      wOsc.stop(now + 0.64);
    } catch (e) {
      // Safe no-op
    }
  },

  // 3) Soft parchment rustle for Hand-Journal & nightly diary page flips
  playPageTurn() {
    if (!this.canPlay()) return;
    try {
      const ctx = this.ctx;
      const now = ctx.currentTime;

      const strokes = [
        { delay: 0.0,   dur: 0.055, fStart: 1350, fEnd: 2100, gain: 0.032 },
        { delay: 0.052, dur: 0.145, fStart: 1920, fEnd: 860,  gain: 0.048 }
      ];
      strokes.forEach((s) => {
        const t0 = now + s.delay;
        const len = Math.max(16, Math.floor(ctx.sampleRate * s.dur));
        const buf = ctx.createBuffer(1, len, ctx.sampleRate);
        const ch = buf.getChannelData(0);
        for (let i = 0; i < len; i++) {
          const t = i / len;
          ch[i] = (Math.random() * 2 - 1) * Math.sin(t * Math.PI) * (0.65 + 0.35 * Math.cos(t * Math.PI));
        }
        const src = ctx.createBufferSource();
        src.buffer = buf;
        const bp = ctx.createBiquadFilter();
        bp.type = 'bandpass';
        bp.frequency.setValueAtTime(s.fStart, t0);
        bp.frequency.exponentialRampToValueAtTime(s.fEnd, t0 + s.dur);
        bp.Q.value = 1.15;
        const g = ctx.createGain();
        g.gain.setValueAtTime(s.gain, t0);
        g.gain.exponentialRampToValueAtTime(0.0008, t0 + s.dur);
        src.connect(bp);
        bp.connect(g);
        g.connect(ctx.destination);
        src.start(t0);
      });
    } catch (e) {
      // Safe no-op
    }
  },

  // 4) Warm vintage Polaroid mechanical shutter click + soft film-eject whir
  playShutter() {
    if (!this.canPlay()) return;
    try {
      const ctx = this.ctx;
      const now = ctx.currentTime;

      // Double leaf-shutter mechanical clicks
      [
        { delay: 0.0,   dur: 0.016, freq: 2150, gain: 0.085 },
        { delay: 0.046, dur: 0.020, freq: 1480, gain: 0.072 }
      ].forEach((c) => {
        const t0 = now + c.delay;
        const len = Math.max(16, Math.floor(ctx.sampleRate * c.dur));
        const buf = ctx.createBuffer(1, len, ctx.sampleRate);
        const ch = buf.getChannelData(0);
        for (let i = 0; i < len; i++) {
          ch[i] = (Math.random() * 2 - 1) * Math.pow(1 - i / len, 2.8);
        }
        const src = ctx.createBufferSource();
        src.buffer = buf;
        const bp = ctx.createBiquadFilter();
        bp.type = 'bandpass';
        bp.frequency.value = c.freq;
        bp.Q.value = 1.8;
        const g = ctx.createGain();
        g.gain.setValueAtTime(c.gain, t0);
        g.gain.exponentialRampToValueAtTime(0.0008, t0 + c.dur);
        src.connect(bp);
        bp.connect(g);
        g.connect(ctx.destination);
        src.start(t0);
      });

      // Warm camera-body thump
      const body = ctx.createOscillator();
      const bg = ctx.createGain();
      body.type = 'triangle';
      body.frequency.setValueAtTime(235, now);
      body.frequency.exponentialRampToValueAtTime(92, now + 0.032);
      bg.gain.setValueAtTime(0.065, now);
      bg.gain.exponentialRampToValueAtTime(0.0008, now + 0.035);
      body.connect(bg);
      bg.connect(ctx.destination);
      body.start(now);
      body.stop(now + 0.04);

      // Gentle vintage instant-photo eject whir
      const whirDur = 0.14;
      const wOsc = ctx.createOscillator();
      const wLp = ctx.createBiquadFilter();
      const wG = ctx.createGain();
      wOsc.type = 'triangle';
      wOsc.frequency.setValueAtTime(165, now + 0.085);
      wOsc.frequency.exponentialRampToValueAtTime(138, now + 0.085 + whirDur);
      wLp.type = 'lowpass';
      wLp.frequency.value = 520;
      wG.gain.setValueAtTime(0.0008, now + 0.085);
      wG.gain.linearRampToValueAtTime(0.022, now + 0.11);
      wG.gain.exponentialRampToValueAtTime(0.0006, now + 0.085 + whirDur);
      wOsc.connect(wLp);
      wLp.connect(wG);
      wG.connect(ctx.destination);
      wOsc.start(now + 0.085);
      wOsc.stop(now + 0.085 + whirDur + 0.01);
    } catch (e) {
      // Safe no-op
    }
  },

  // 5A) Tactile soft leaf rustle + cheerful botanical pop for harvesting crops/flowers
  playHarvest() {
    if (!this.canPlay()) return;
    try {
      const ctx = this.ctx;
      const now = ctx.currentTime;

      // Soft foliage brush
      const dur = 0.075;
      const len = Math.max(16, Math.floor(ctx.sampleRate * dur));
      const buf = ctx.createBuffer(1, len, ctx.sampleRate);
      const ch = buf.getChannelData(0);
      for (let i = 0; i < len; i++) {
        ch[i] = (Math.random() * 2 - 1) * Math.sin((i / len) * Math.PI);
      }
      const src = ctx.createBufferSource();
      src.buffer = buf;
      const bp = ctx.createBiquadFilter();
      bp.type = 'bandpass';
      bp.frequency.value = 1480 + (Math.random() - 0.5) * 260;
      bp.Q.value = 1.3;
      const ng = ctx.createGain();
      ng.gain.setValueAtTime(0.042, now);
      ng.gain.exponentialRampToValueAtTime(0.0008, now + dur);
      src.connect(bp);
      bp.connect(ng);
      ng.connect(ctx.destination);
      src.start(now);

      // Tactile warm stem pop + marimba sparkle
      const pop = ctx.createOscillator();
      const pg = ctx.createGain();
      pop.type = 'sine';
      pop.frequency.setValueAtTime(355, now + 0.012);
      pop.frequency.exponentialRampToValueAtTime(695, now + 0.072);
      pg.gain.setValueAtTime(0.068, now + 0.012);
      pg.gain.exponentialRampToValueAtTime(0.0008, now + 0.088);
      pop.connect(pg);
      pg.connect(ctx.destination);
      pop.start(now + 0.012);
      pop.stop(now + 0.095);

      const over = ctx.createOscillator();
      const og = ctx.createGain();
      over.type = 'triangle';
      over.frequency.setValueAtTime(880, now + 0.05);
      og.gain.setValueAtTime(0.036, now + 0.05);
      og.gain.exponentialRampToValueAtTime(0.0006, now + 0.21);
      over.connect(og);
      og.connect(ctx.destination);
      over.start(now + 0.05);
      over.stop(now + 0.22);
    } catch (e) {
      // Safe no-op
    }
  },

  // 5B) Gentle watering-can sprinkle & droplets for garden plots
  playWatering() {
    if (!this.canPlay()) return;
    try {
      const ctx = this.ctx;
      const now = ctx.currentTime;

      // Soft airy sprinkle shower bed
      const dur = 0.42;
      const len = Math.max(32, Math.floor(ctx.sampleRate * dur));
      const buf = ctx.createBuffer(1, len, ctx.sampleRate);
      const ch = buf.getChannelData(0);
      for (let i = 0; i < len; i++) {
        const t = i / len;
        ch[i] = (Math.random() * 2 - 1) * Math.sin(t * Math.PI);
      }
      const src = ctx.createBufferSource();
      src.buffer = buf;
      const bp = ctx.createBiquadFilter();
      bp.type = 'bandpass';
      bp.frequency.setValueAtTime(980, now);
      bp.frequency.exponentialRampToValueAtTime(1420, now + dur);
      bp.Q.value = 0.95;
      const sg = ctx.createGain();
      sg.gain.setValueAtTime(0.048, now);
      sg.gain.exponentialRampToValueAtTime(0.0008, now + dur);
      src.connect(bp);
      bp.connect(sg);
      sg.connect(ctx.destination);
      src.start(now);

      // 6 delicate water-droplet plinks
      for (let i = 0; i < 6; i++) {
        const t0 = now + 0.02 + i * 0.056 + Math.random() * 0.022;
        const osc = ctx.createOscillator();
        const g = ctx.createGain();
        osc.type = 'sine';
        const f0 = 760 + Math.random() * 680;
        osc.frequency.setValueAtTime(f0, t0);
        osc.frequency.exponentialRampToValueAtTime(f0 * 1.42, t0 + 0.032);
        g.gain.setValueAtTime(0.022, t0);
        g.gain.exponentialRampToValueAtTime(0.0005, t0 + 0.038);
        osc.connect(g);
        g.connect(ctx.destination);
        osc.start(t0);
        osc.stop(t0 + 0.042);
      }
    } catch (e) {
      // Safe no-op
    }
  },

  // 6) Warm affectionate double-boop when patting or poking a resident
  playHeadpat() {
    if (!this.canPlay()) return;
    try {
      const ctx = this.ctx;
      const now = ctx.currentTime;
      const boops = [
        { delay: 0.0,   f0: 440.00, f1: 587.33, dur: 0.088, amp: 0.058 },
        { delay: 0.095, f0: 587.33, f1: 783.99, dur: 0.115, amp: 0.064 }
      ];
      boops.forEach((b) => {
        const t0 = now + b.delay;
        const osc = ctx.createOscillator();
        const lp = ctx.createBiquadFilter();
        const g = ctx.createGain();
        osc.type = 'triangle';
        osc.frequency.setValueAtTime(b.f0, t0);
        osc.frequency.exponentialRampToValueAtTime(b.f1, t0 + b.dur * 0.72);
        lp.type = 'lowpass';
        lp.frequency.value = 1750;
        g.gain.setValueAtTime(0.0008, t0);
        g.gain.linearRampToValueAtTime(b.amp, t0 + 0.012);
        g.gain.exponentialRampToValueAtTime(0.0006, t0 + b.dur);
        osc.connect(lp);
        lp.connect(g);
        g.connect(ctx.destination);
        osc.start(t0);
        osc.stop(t0 + b.dur + 0.01);
      });
    } catch (e) {
      // Safe no-op
    }
  },

  // 7A) Gentle celesta / music-box pentatonic lullaby tine pluck
  playMusicBoxNote(stepIdx = 0) {
    if (!this.canPlay()) return;
    try {
      const ctx = this.ctx;
      const now = ctx.currentTime;
      const melody = [
        523.25, 659.25, 783.99, 1046.50,
        880.00, 783.99, 659.25, 587.33,
        523.25, 587.33, 659.25, 880.00,
        783.99, 659.25, 587.33, 523.25
      ];
      const idx = Math.abs(Math.floor(Number(stepIdx) || 0)) % melody.length;
      const f = melody[idx];

      // Fundamental pure celesta sine + warm octave + quick steel-tine metallic shimmer
      const partials = [
        { freq: f,        amp: 0.044, dec: 0.85 },
        { freq: f * 2.0,  amp: 0.014, dec: 0.48 },
        { freq: f * 2.76, amp: 0.009, dec: 0.085 }
      ];
      partials.forEach((p) => {
        const osc = ctx.createOscillator();
        const g = ctx.createGain();
        osc.type = 'sine';
        osc.frequency.setValueAtTime(p.freq, now);
        g.gain.setValueAtTime(0.0006, now);
        g.gain.linearRampToValueAtTime(p.amp, now + 0.005);
        g.gain.exponentialRampToValueAtTime(0.0004, now + p.dec);
        osc.connect(g);
        g.connect(ctx.destination);
        osc.start(now);
        osc.stop(now + p.dec + 0.02);
      });
    } catch (e) {
      // Safe no-op
    }
  },

  // 7B) Toggle gentle hand-wound music-box lullaby arpeggio loop on/off
  toggleMusicBox(active) {
    const next = (active === undefined) ? !this.musicBoxActive : Boolean(active);
    if (this.musicBoxTimer !== null) {
      clearInterval(this.musicBoxTimer);
      this.musicBoxTimer = null;
    }
    this.musicBoxActive = next && Boolean(CONFIG.audioEnabled);
    if (!this.musicBoxActive) return false;

    this.playMusicBoxNote(this.musicBoxStep++);
    this.musicBoxTimer = setInterval(() => {
      if (!this.musicBoxActive || !CONFIG.audioEnabled) {
        if (this.musicBoxTimer !== null) {
          clearInterval(this.musicBoxTimer);
          this.musicBoxTimer = null;
        }
        this.musicBoxActive = false;
        return;
      }
      if (this.canPlay()) {
        this.playMusicBoxNote(this.musicBoxStep++);
      }
    }, 480);
    return true;
  },

  // 8) Delicate high harmonic bell trail for shooting stars & post-rain rainbows
  playMeteorShimmer() {
    if (!this.canPlay()) return;
    try {
      const ctx = this.ctx;
      const now = ctx.currentTime;
      const bells = [1046.50, 1318.51, 1567.98, 2093.00, 2637.02];
      bells.forEach((freq, i) => {
        const t0 = now + i * 0.088;
        const dur = 1.05 - i * 0.06;
        const osc = ctx.createOscillator();
        const over = ctx.createOscillator();
        const g = ctx.createGain();
        const og = ctx.createGain();

        osc.type = 'sine';
        osc.frequency.setValueAtTime(freq, t0);
        g.gain.setValueAtTime(0.0005, t0);
        g.gain.linearRampToValueAtTime(0.032 * (1 - i * 0.08), t0 + 0.035);
        g.gain.exponentialRampToValueAtTime(0.0004, t0 + dur);

        over.type = 'sine';
        over.frequency.setValueAtTime(freq * 1.5, t0);
        og.gain.setValueAtTime(0.0004, t0);
        og.gain.linearRampToValueAtTime(0.009, t0 + 0.04);
        og.gain.exponentialRampToValueAtTime(0.0004, t0 + dur * 0.65);

        osc.connect(g);
        g.connect(ctx.destination);
        over.connect(og);
        og.connect(ctx.destination);
        osc.start(t0);
        osc.stop(t0 + dur + 0.02);
        over.start(t0);
        over.stop(t0 + dur * 0.65 + 0.02);
      });
    } catch (e) {
      // Safe no-op
    }
  }
};

// 程序化 WebAudio 环境声场（微风/细雨/篝火粉噪滤波）与脚步/木门/挥舞拟音合成
import { CONFIG } from './config.js';

// =========================================================================
      // 2. PROCEDURAL WEBAUDIO WHITE-NOISE MIXER & FOLEY
      //    (Wind Breeze + Rain Wash & Droplets + Campfire Crackle + Focus Chime)
      // =========================================================================
      export const AudioSys = {
        ctx: null,
        windGain: null,
        windFilter: null,
        rainGain: null,
        fireBedGain: null,
        unlocked: false,
        crackleCooldown: 0,
        dropCooldown: 0,

        unlock() {
          if (!CONFIG.audioEnabled) return;
          const AC = window.AudioContext || window.webkitAudioContext;
          if (!AC) return;
          try {
            if (!this.ctx) {
              this.ctx = new AC();
              this.setupAmbienceChannels();
            }
            if (this.ctx.state === 'suspended') {
              this.ctx.resume();
            }
            this.unlocked = true;
          } catch (e) {
            // Audio optional in restricted frames
          }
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
          g.gain.setValueAtTime((0.035 + Math.random() * 0.055) * level, now);
          g.gain.exponentialRampToValueAtTime(0.0008, now + dur);
          src.connect(bp);
          bp.connect(g);
          g.connect(ctx.destination);
          src.start(now);
        },

        spawnRainDrop(level) {
          const ctx = this.ctx;
          const now = ctx.currentTime;
          const osc = ctx.createOscillator();
          const g = ctx.createGain();
          osc.type = 'sine';
          const baseF = 950 + Math.random() * 1250;
          osc.frequency.setValueAtTime(baseF, now);
          osc.frequency.exponentialRampToValueAtTime(baseF * 1.35, now + 0.028);
          g.gain.setValueAtTime(0.012 * level, now);
          g.gain.exponentialRampToValueAtTime(0.0005, now + 0.03);
          osc.connect(g);
          g.connect(ctx.destination);
          osc.start(now);
          osc.stop(now + 0.032);
        },

        playStep(onHardPath) {
          if (!this.ctx || !CONFIG.audioEnabled || this.ctx.state !== 'running') return;
          const ctx = this.ctx;
          const now = ctx.currentTime;
          const dur = onHardPath ? 0.038 : 0.070;
          const len = Math.floor(ctx.sampleRate * dur);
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
          if (!this.ctx || !CONFIG.audioEnabled || this.ctx.state !== 'running') return;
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
          if (!this.ctx || !CONFIG.audioEnabled || this.ctx.state !== 'running') return;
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
          if (!this.ctx || !CONFIG.audioEnabled || this.ctx.state !== 'running') return;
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
          if (!this.ctx || !CONFIG.audioEnabled || this.ctx.state !== 'running') return;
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
          if (!this.ctx || !CONFIG.audioEnabled || this.ctx.state !== 'running') return;
          const ctx = this.ctx;
          const now = ctx.currentTime;
          const dur = 0.22;
          const len = Math.floor(ctx.sampleRate * dur);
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
        }
      };

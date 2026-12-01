// Mai Valley · 核心场景引擎（WebGL2 混合管线、室内外切换、角色关节动画与 2.5D 防卡死物理）
import {
  DEFAULTS, CONFIG, HOME_GRID, TILE_PX, HOME_HALF_PX,
  BLK_W_TILES, BLK_D_TILES, BLK_W_PX, BLK_D_PX, BLK_H_PX,
  isTreeType, state
} from './config.js';
import { AudioSys } from './audio.js';
import { VERT_SRC, FRAG_SRC, compileShader } from './shaders.js';
import {
  TREE_OAK_SPRITE, TREE_APPLE_SPRITE, TREE_PINE_SPRITE, prepTreePalette
} from './sprites-trees.js';
import { CHARACTER_MANIFEST, CHARACTER_SPRITE_PACKS } from './sprites-characters.js';
import {
  createCharacterRegistry,
  drawCharacterBubbleIcon,
  autoOutdoorReturnOffset,
  autoIndoorCompanionPlan
} from './character-registry.js';

export function bootMeadowDemo() {
      // =========================================================================
      // 3. WEBGL2 SETUP & GLSL ES 3.00 SHADERS
      //    Integrates procedural studies from https://github.com/gokayfem/glsl-studies:
      //    - common/wind.glsl (4-harmonic damped spring gust waves)
      //    - construction/lib/14_cobblestones.glsl (porphyry setts & wet joints)
      //    - construction/lib/04_tongue_and_groove_boards.glsl (oiled oak planks)
      //    - liquids/lib/14_rain_rings_on_a_pond.glsl (expanding rain ring packets)
      //    - volumes/lib/17_embedded_lantern.glsl (inverse-square warm firelight)
      // =========================================================================
      const canvas = document.getElementById('stage');
      const gl = canvas.getContext('webgl2', {
        alpha: false,
        antialias: false,
        depth: false,
        stencil: false,
        preserveDrawingBuffer: true
      });

      const errorBanner = document.getElementById('errorBanner');
      if (!gl) {
        errorBanner.style.display = 'flex';
        window.__gameSelfTest = () => ({ ok: false, reason: 'WebGL2 unavailable' });
        return;
      }

      let program;
      try {
        const vs = compileShader(gl, gl.VERTEX_SHADER, VERT_SRC);
        const fs = compileShader(gl, gl.FRAGMENT_SHADER, FRAG_SRC);
        program = gl.createProgram();
        gl.attachShader(program, vs);
        gl.attachShader(program, fs);
        gl.linkProgram(program);
        if (!gl.getProgramParameter(program, gl.LINK_STATUS)) {
          throw new Error('GLSL Link Error: ' + gl.getProgramInfoLog(program));
        }
      } catch (err) {
        errorBanner.style.display = 'flex';
        document.getElementById('errorText').textContent = err.message;
        window.__gameSelfTest = () => ({ ok: false, reason: err.message });
        return;
      }

      gl.useProgram(program);
      const vao = gl.createVertexArray();
      gl.bindVertexArray(vao);

      const U = {
        uRes: gl.getUniformLocation(program, 'uRes'),
        uCamPix: gl.getUniformLocation(program, 'uCamPix'),
        uTime: gl.getUniformLocation(program, 'uTime'),
        uGrassDensity: gl.getUniformLocation(program, 'uGrassDensity'),
        uFlowerDensity: gl.getUniformLocation(program, 'uFlowerDensity'),
        uWindStrength: gl.getUniformLocation(program, 'uWindStrength'),
        uWindPeriod: gl.getUniformLocation(program, 'uWindPeriod'),
        uCloudShadow: gl.getUniformLocation(program, 'uCloudShadow'),
        uRainAmount: gl.getUniformLocation(program, 'uRainAmount'),
        uDuskMix: gl.getUniformLocation(program, 'uDuskMix'),
        uNightMix: gl.getUniformLocation(program, 'uNightMix'),
        uIndoorMix: gl.getUniformLocation(program, 'uIndoorMix'),
        uTransitionFade: gl.getUniformLocation(program, 'uTransitionFade'),
        uInteractTex: gl.getUniformLocation(program, 'uInteractTex'),
        uEntityTex: gl.getUniformLocation(program, 'uEntityTex'),
        uHomesteadTex: gl.getUniformLocation(program, 'uHomesteadTex')
      };

      // =========================================================================
      // 4. TEXTURES: TOROIDAL INTERACTION, ENTITY DEPTH & HOMESTEAD TILEMAP
      // =========================================================================
      const FIELD_SIZE = 256;
      const FIELD_SCALE = 3.0;
      const fieldPushX = new Float32Array(FIELD_SIZE * FIELD_SIZE);
      const fieldPushY = new Float32Array(FIELD_SIZE * FIELD_SIZE);
      const fieldTrample = new Float32Array(FIELD_SIZE * FIELD_SIZE);
      const fieldGust = new Float32Array(FIELD_SIZE * FIELD_SIZE);
      const fieldBytes = new Uint8Array(FIELD_SIZE * FIELD_SIZE * 4);

      const interactTex = gl.createTexture();
      gl.activeTexture(gl.TEXTURE0);
      gl.bindTexture(gl.TEXTURE_2D, interactTex);
      gl.pixelStorei(gl.UNPACK_FLIP_Y_WEBGL, false);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.REPEAT);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.REPEAT);
      for (let i = 0; i < FIELD_SIZE * FIELD_SIZE; i++) {
        fieldBytes[i * 4] = 128;
        fieldBytes[i * 4 + 1] = 128;
      }
      gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA8, FIELD_SIZE, FIELD_SIZE, 0, gl.RGBA, gl.UNSIGNED_BYTE, fieldBytes);

      const entCanvas = document.createElement('canvas');
      const entCtx = entCanvas.getContext('2d', { willReadFrequently: false });
      entCtx.imageSmoothingEnabled = false;

      const entityTex = gl.createTexture();
      gl.activeTexture(gl.TEXTURE1);
      gl.bindTexture(gl.TEXTURE_2D, entityTex);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.NEAREST);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.NEAREST);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);

      // 128x128 Homestead Data: R=tileType (0..3), G=seed, B=warmLight, A=windmillBreeze
      const homeTiles = new Uint8Array(HOME_GRID * HOME_GRID);
      const homeBytes = new Uint8Array(HOME_GRID * HOME_GRID * 4);
      for (let i = 0; i < HOME_GRID * HOME_GRID; i++) {
        homeBytes[i * 4 + 1] = (i * 73 + 19) & 255;
      }

      const homesteadTex = gl.createTexture();
      gl.activeTexture(gl.TEXTURE2);
      gl.bindTexture(gl.TEXTURE_2D, homesteadTex);
      gl.pixelStorei(gl.UNPACK_FLIP_Y_WEBGL, false);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.NEAREST);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.NEAREST);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
      gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA8, HOME_GRID, HOME_GRID, 0, gl.RGBA, gl.UNSIGNED_BYTE, homeBytes);

      gl.uniform1i(U.uInteractTex, 0);
      gl.uniform1i(U.uEntityTex, 1);
      gl.uniform1i(U.uHomesteadTex, 2);

      let lowW = 480;
      let lowH = 270;

      function updateViewportSize() {
        const w = Math.max(240, window.innerWidth);
        const h = Math.max(180, window.innerHeight);
        const ps = Math.max(1, Math.round(CONFIG.pixelScale));
        lowW = Math.max(160, Math.ceil(w / ps));
        lowH = Math.max(120, Math.ceil(h / ps));
        canvas.width = lowW;
        canvas.height = lowH;
        canvas.style.width = (lowW * ps) + 'px';
        canvas.style.height = (lowH * ps) + 'px';
        entCanvas.width = lowW;
        entCanvas.height = lowH;
        entCtx.imageSmoothingEnabled = false;
        gl.viewport(0, 0, lowW, lowH);
      }

      window.addEventListener('resize', updateViewportSize);
      updateViewportSize();

      // =========================================================================
      // 5. HOMESTEAD GRID HELPERS, LIGHTING BAKE & PERSISTENCE
      // =========================================================================
      function worldToTile(wx, wy) {
        return {
          tx: Math.floor((wx + HOME_HALF_PX) / TILE_PX),
          ty: Math.floor((wy + HOME_HALF_PX) / TILE_PX)
        };
      }

      function tileToWorldCenter(tx, ty, w, h) {
        return {
          wx: -HOME_HALF_PX + (tx + (w || 1) * 0.5) * TILE_PX,
          wy: -HOME_HALF_PX + (ty + (h || 1) * 0.5) * TILE_PX
        };
      }

      function inGrid(tx, ty) {
        return tx >= 2 && tx < HOME_GRID - 2 && ty >= 2 && ty < HOME_GRID - 2;
      }

      function getBlockCol(bx, by) {
        for (let i = 0; i < state.blockCols.length; i++) {
          const c = state.blockCols[i];
          if (c.bx === bx && c.by === by) return c;
        }
        return null;
      }

      function findBlockColAtTile(tx, ty) {
        for (let i = 0; i < state.blockCols.length; i++) {
          const c = state.blockCols[i];
          if (c.stack.length > 0 && tx >= c.bx && tx < c.bx + BLK_W_TILES && ty >= c.by && ty < c.by + BLK_D_TILES) {
            return c;
          }
        }
        return null;
      }

      function getBlockAt(bx, by, bz) {
        const col = getBlockCol(bx, by);
        if (!col || bz < 0 || bz >= col.stack.length) return null;
        return col.stack[bz];
      }

      function isSolidWallBlock(b) {
        return b !== null && (b.type === 'blk_cream' || b.type === 'blk_log' || b.type === 'blk_stone');
      }

      function recomputeBlockDoors() {
        const visited = new Set();
        for (let i = 0; i < state.blockCols.length; i++) {
          const startCol = state.blockCols[i];
          if (startCol.stack.length === 0) continue;
          const key0 = startCol.bx + ',' + startCol.by;
          if (visited.has(key0)) continue;

          const comp = [];
          const q = [startCol];
          visited.add(key0);
          while (q.length > 0) {
            const cur = q.shift();
            comp.push(cur);
            const dirs = [[-2, 0], [2, 0], [0, -1], [0, 1]];
            for (let d = 0; d < dirs.length; d++) {
              const nb = getBlockCol(cur.bx + dirs[d][0], cur.by + dirs[d][1]);
              if (nb && nb.stack.length > 0) {
                const nk = nb.bx + ',' + nb.by;
                if (!visited.has(nk)) {
                  visited.add(nk);
                  q.push(nb);
                }
              }
            }
          }

          const candidates = [];
          let explicitDoors = 0;
          for (let j = 0; j < comp.length; j++) {
            const col = comp[j];
            const b0 = col.stack[0];
            if (!isSolidWallBlock(b0)) continue;
            const frontB0 = getBlockAt(col.bx, col.by + 1, 0);
            if (!isSolidWallBlock(frontB0)) {
              candidates.push(col);
              if (b0.explicitDoor) explicitDoors++;
            } else {
              b0.door = false;
            }
          }
          if (explicitDoors === 0 && candidates.length > 0) {
            let sumX = 0;
            for (let j = 0; j < candidates.length; j++) sumX += candidates[j].bx;
            const midX = sumX / candidates.length;
            candidates.sort((a, b) => (b.by - a.by) || (Math.abs(a.bx - midX) - Math.abs(b.bx - midX)));
            for (let j = 0; j < candidates.length; j++) {
              candidates[j].stack[0].door = (j === 0);
            }
          } else {
            for (let j = 0; j < candidates.length; j++) {
              candidates[j].stack[0].door = Boolean(candidates[j].stack[0].explicitDoor);
            }
          }
        }
      }

      function findStructureAt(tx, ty) {
        for (let i = 0; i < state.structures.length; i++) {
          const s = state.structures[i];
          if (tx >= s.tx && tx < s.tx + s.w && ty >= s.ty && ty < s.ty + s.h) {
            return s;
          }
        }
        return null;
      }

      function canPlaceStructure(tx, ty, w, h) {
        for (let dy = 0; dy < h; dy++) {
          for (let dx = 0; dx < w; dx++) {
            if (!inGrid(tx + dx, ty + dy)) return false;
            if (findStructureAt(tx + dx, ty + dy)) return false;
            if (findBlockColAtTile(tx + dx, ty + dy)) return false;
          }
        }
        return true;
      }

      function canPlaceBlockFootprint(bx, by) {
        for (let dx = 0; dx < BLK_W_TILES; dx++) {
          if (!inGrid(bx + dx, by)) return false;
          if (findStructureAt(bx + dx, by)) return false;
        }
        return true;
      }

      function rebuildHomesteadTexture() {
        for (let ty = 0; ty < HOME_GRID; ty++) {
          for (let tx = 0; tx < HOME_GRID; tx++) {
            const idx = ty * HOME_GRID + tx;
            let warm = 0.0;
            let breeze = 0.0;

            for (let i = 0; i < state.blockCols.length; i++) {
              const col = state.blockCols[i];
              if (col.stack.length === 0) continue;
              const cx = col.bx + 1.0;
              const cy = col.by + 0.5;
              const dx = (tx + 0.5) - cx;
              const dy = (ty + 0.5) - cy;
              const d2 = dx * dx + dy * dy;
              if (d2 < 46.0) {
                const rNorm = Math.sqrt(d2) / 6.7;
                const att = Math.max(0.0, (1.0 - rNorm) / (1.0 + 2.4 * rNorm * rNorm));
                warm = Math.min(1.0, warm + att * Math.min(0.95, 0.35 + col.stack.length * 0.16));
              }
              const topBlk = col.stack[col.stack.length - 1];
              if (topBlk && topBlk.windmill && d2 < 160.0) {
                const rNorm = Math.sqrt(d2) / 12.5;
                breeze = Math.min(1.0, breeze + Math.max(0.0, 1.0 - rNorm) * 0.95);
              }
            }

            for (let i = 0; i < state.structures.length; i++) {
              const s = state.structures[i];
              const cx = s.tx + s.w * 0.5;
              const cy = s.ty + s.h * 0.5;
              const dx = (tx + 0.5) - cx;
              const dy = (ty + 0.5) - cy;
              const d2 = dx * dx + dy * dy;

              if (s.type === 'campfire') {
                if (d2 < 110.0) {
                  const rNorm = Math.sqrt(d2) / 10.4;
                  const att = Math.max(0.0, (1.0 - rNorm) / (1.0 + 2.0 * rNorm * rNorm));
                  warm = Math.min(1.0, warm + att * 1.25);
                }
              } else if (s.type === 'lantern' || s.type === 'chair') {
                const maxD = s.type === 'lantern' ? 52.0 : 58.0;
                if (d2 < maxD) {
                  const rNorm = Math.sqrt(d2) / Math.sqrt(maxD);
                  const att = Math.max(0.0, (1.0 - rNorm) / (1.0 + 2.3 * rNorm * rNorm));
                  warm = Math.min(1.0, warm + att * (s.type === 'lantern' ? 0.98 : 0.62));
                }
              } else if (isTreeType(s.type)) {
                if (d2 < 56.0) {
                  const rNorm = Math.sqrt(d2) / Math.sqrt(56.0);
                  breeze = Math.min(1.0, breeze + Math.max(0.0, 1.0 - rNorm) * 0.45);
                }
              }
            }

            homeBytes[idx * 4]     = homeTiles[idx];
            homeBytes[idx * 4 + 2] = Math.round(warm * 255);
            homeBytes[idx * 4 + 3] = Math.round(breeze * 255);
          }
        }

        gl.activeTexture(gl.TEXTURE2);
        gl.bindTexture(gl.TEXTURE_2D, homesteadTex);
        gl.pixelStorei(gl.UNPACK_FLIP_Y_WEBGL, false);
        gl.texSubImage2D(gl.TEXTURE_2D, 0, 0, 0, HOME_GRID, HOME_GRID, gl.RGBA, gl.UNSIGNED_BYTE, homeBytes);
        if (typeof nudgeEntitiesOutOfObstacles === 'function' && typeof residents !== 'undefined' && typeof critters !== 'undefined') {
          nudgeEntitiesOutOfObstacles();
        }
      }

      function seedStarterHomestead() {
        homeTiles.fill(0);
        state.blockCols = [];
        state.structures = [];
        state.nextStructId = 1;

        const c = HOME_GRID / 2; // 64
        for (let dy = -2; dy <= 1; dy++) {
          for (let dx = -4; dx <= 3; dx++) {
            homeTiles[(c + dy) * HOME_GRID + (c + dx)] = 1;
          }
        }
        for (let dx = 4; dx <= 8; dx++) {
          homeTiles[(c - 2) * HOME_GRID + (c + dx)] = 1;
          homeTiles[(c - 1) * HOME_GRID + (c + dx)] = 1;
        }
        for (let dy = 2; dy <= 4; dy++) {
          homeTiles[(c + dy) * HOME_GRID + (c - 1)] = 1;
          homeTiles[(c + dy) * HOME_GRID + c] = 1;
        }

        for (let dy = -2; dy <= 1; dy++) {
          for (let dx = -9; dx <= -5; dx++) {
            homeTiles[(c + dy) * HOME_GRID + (c + dx)] = 2;
          }
        }

        [[c + 4, c - 4], [c + 5, c - 4], [c + 4, c - 3], [c + 5, c - 3],
         [c - 3, c + 2], [c - 2, c + 2], [c + 1, c + 2], [c + 2, c + 2]].forEach(([tx, ty]) => {
          homeTiles[ty * HOME_GRID + tx] = 3;
        });

        const pushStack = (bx, by, list) => {
          state.blockCols.push({ bx, by, stack: list });
        };
        // Back wing (by = c - 6): warm red-shake main roof + forest-green 3F tower
        pushStack(c - 4, c - 6, [{ type: 'blk_stone' }, { type: 'blk_cream' }, { type: 'blk_roof', variant: 0 }]);
        pushStack(c - 2, c - 6, [{ type: 'blk_stone' }, { type: 'blk_cream' }, { type: 'blk_roof', variant: 1 }]);
        pushStack(c,     c - 6, [{ type: 'blk_stone' }, { type: 'blk_cream' }, { type: 'blk_roof', variant: 0 }]);
        pushStack(c + 2, c - 6, [{ type: 'blk_stone' }, { type: 'blk_log' },   { type: 'blk_cream' }, { type: 'blk_roof', variant: 3 }]);

        // Middle main facade (by = c - 5)
        pushStack(c - 4, c - 5, [{ type: 'blk_stone' }, { type: 'blk_cream' }, { type: 'blk_roof', variant: 0 }]);
        pushStack(c - 2, c - 5, [{ type: 'blk_cream' }, { type: 'blk_cream' }, { type: 'blk_roof', variant: 1 }]);
        pushStack(c,     c - 5, [{ type: 'blk_cream' }, { type: 'blk_porch' }]);
        pushStack(c + 2, c - 5, [{ type: 'blk_stone' }, { type: 'blk_log' },   { type: 'blk_cream' }, { type: 'blk_roof', variant: 3 }]);

        // Front veranda & protruding entrance hall (by = c - 4)
        pushStack(c - 4, c - 4, [{ type: 'blk_porch' }]);
        pushStack(c - 2, c - 4, [{ type: 'blk_cream', explicitDoor: true }, { type: 'blk_roof', variant: 0 }]);
        pushStack(c,     c - 4, [{ type: 'blk_porch' }]);
        pushStack(c + 2, c - 4, [{ type: 'blk_stone' }]);

        // 4-Block Stacked Windmill Silo Tower on the East Ridge
        pushStack(c + 6, c - 5, [
          { type: 'blk_stone', explicitDoor: true },
          { type: 'blk_stone' },
          { type: 'blk_log' },
          { type: 'blk_roof', variant: 2, windmill: true }
        ]);

        recomputeBlockDoors();

        state.structures.push(
          { id: state.nextStructId++, type: 'chair',    tx: c - 9,  ty: c - 2, w: 4, h: 3 },
          { id: state.nextStructId++, type: 'campfire', tx: c + 4,  ty: c,     w: 4, h: 3 },
          { id: state.nextStructId++, type: 'lantern',  tx: c - 4,  ty: c - 2, w: 1, h: 1 },
          { id: state.nextStructId++, type: 'lantern',  tx: c + 3,  ty: c - 2, w: 1, h: 1 },
          { id: state.nextStructId++, type: 'tree',     tx: c - 8,  ty: c - 7, w: 3, h: 3 },
          { id: state.nextStructId++, type: 'tree',     tx: c + 1,  ty: c - 10,w: 3, h: 3 },
          { id: state.nextStructId++, type: 'apple',    tx: c + 9,  ty: c,     w: 3, h: 3 },
          { id: state.nextStructId++, type: 'pine',     tx: c - 10, ty: c + 2, w: 3, h: 3 },
          { id: state.nextStructId++, type: 'pine',     tx: c + 9,  ty: c - 7, w: 3, h: 3 }
        );

        rebuildHomesteadTexture();
      }

      // =========================================================================
      // 6. INTERACTION FIELD STAMPS
      // =========================================================================
      function stampField(wx, wy, radiusPx, strengthPush, strengthTrample, velX, velY) {
        const cx = wx / FIELD_SCALE;
        const cy = wy / FIELD_SCALE;
        const rCells = Math.ceil(radiusPx / FIELD_SCALE);
        const rSq = Math.max(0.5, (radiusPx / FIELD_SCALE) * (radiusPx / FIELD_SCALE));

        const minX = Math.floor(cx - rCells);
        const maxX = Math.ceil(cx + rCells);
        const minY = Math.floor(cy - rCells);
        const maxY = Math.ceil(cy + rCells);

        for (let iy = minY; iy <= maxY; iy++) {
          const dy = iy + 0.5 - cy;
          const wrapY = ((iy % FIELD_SIZE) + FIELD_SIZE) % FIELD_SIZE;
          const rowOff = wrapY * FIELD_SIZE;
          for (let ix = minX; ix <= maxX; ix++) {
            const dx = ix + 0.5 - cx;
            const d2 = dx * dx + dy * dy;
            if (d2 > rSq) continue;
            const dist = Math.sqrt(d2);
            const falloff = 1.0 - dist / Math.sqrt(rSq);
            const smooth = falloff * falloff;
            const idx = rowOff + (((ix % FIELD_SIZE) + FIELD_SIZE) % FIELD_SIZE);

            const nx = dist > 0.001 ? dx / dist : 0.0;
            const ny = dist > 0.001 ? dy / dist : 0.0;
            const px = nx * 0.78 + velX * 0.22;
            const py = ny * 0.78 + velY * 0.22;

            fieldPushX[idx] = Math.max(-1, Math.min(1, fieldPushX[idx] + px * smooth * strengthPush));
            fieldPushY[idx] = Math.max(-1, Math.min(1, fieldPushY[idx] + py * smooth * strengthPush));
            if (strengthTrample > 0) {
              fieldTrample[idx] = Math.min(1, Math.max(fieldTrample[idx], smooth * strengthTrample));
            }
          }
        }
      }

      const activeShockwaves = [];
      function stampShockwaveRing(wx, wy, innerR, outerR, power) {
        const cx = wx / FIELD_SCALE;
        const cy = wy / FIELD_SCALE;
        const maxC = Math.ceil(outerR / FIELD_SCALE);
        const inC = innerR / FIELD_SCALE;
        const outC = outerR / FIELD_SCALE;

        for (let iy = Math.floor(cy - maxC); iy <= Math.ceil(cy + maxC); iy++) {
          const dy = iy + 0.5 - cy;
          const wrapY = ((iy % FIELD_SIZE) + FIELD_SIZE) % FIELD_SIZE;
          const rowOff = wrapY * FIELD_SIZE;
          for (let ix = Math.floor(cx - maxC); ix <= Math.ceil(cx + maxC); ix++) {
            const dx = ix + 0.5 - cx;
            const dist = Math.sqrt(dx * dx + dy * dy);
            if (dist < inC || dist > outC || dist < 0.01) continue;
            const band = Math.sin(((dist - inC) / Math.max(0.01, outC - inC)) * Math.PI);
            const idx = rowOff + (((ix % FIELD_SIZE) + FIELD_SIZE) % FIELD_SIZE);
            const push = band * power;
            fieldPushX[idx] = Math.max(-1, Math.min(1, fieldPushX[idx] + (dx / dist) * push * 0.9));
            fieldPushY[idx] = Math.max(-1, Math.min(1, fieldPushY[idx] + (dy / dist) * push * 0.9));
            fieldGust[idx] = Math.min(1, Math.max(fieldGust[idx], band * power));
          }
        }
      }

      // =========================================================================
      // 7. ENTITIES: DECLARATIVE CHARACTER REGISTRY, RESIDENTS, CRITTERS & FX
      // =========================================================================
      const charRegistry = createCharacterRegistry(CHARACTER_MANIFEST, CHARACTER_SPRITE_PACKS);

      function createResidentFromSpec(spec) {
        return {
          charId: spec.id,
          name: spec.name,
          profile: spec,
          x: spec.spawn.x,
          y: spec.spawn.y,
          z: 0,
          vz: 0,
          vx: 0,
          vy: 0,
          facingX: spec.spawn.facingX,
          facingY: 0.4,
          facingUp: false,
          pendingEnterDoor: null,
          pendingExitHouse: false,
          standUpGrace: 0,
          detourSign: 0,
          detourTimer: 0,
          gait: 0,
          landSquash: 0,
          emoteTimer: 0,
          hopQueued: false,
          walkPhase: Math.random() * 6.28,
          stepTimer: 0,
          slashTimer: 0,
          slashCooldown: 0,
          slashAngle: 0,
          targetX: null,
          targetY: null,
          waypoints: null,
          wpIdx: 0,
          repathCount: 0,
          stuckTimer: 0,
          roamWait: 0.8 + Math.random() * 1.2,
          pose: 'stand',
          nextPose: 'stand',
          greetCooldown: 2.0
        };
      }

      function clearActorPath(actor) {
        if (!actor) return;
        actor.targetX = null;
        actor.targetY = null;
        actor.waypoints = null;
        actor.wpIdx = 0;
        actor.repathCount = 0;
        actor.stuckTimer = 0;
        actor.detourTimer = 0;
        actor.detourCoast = 0;
        actor.pendingEnterDoor = null;
        actor.pendingExitHouse = false;
      }

      const residents = charRegistry.list().map((spec) => createResidentFromSpec(spec));
      const urlCharParam = (typeof URLSearchParams !== 'undefined')
        ? new URLSearchParams(window.location.search).get('char')
        : null;
      const desiredActiveId = (urlCharParam && charRegistry.has(urlCharParam))
        ? urlCharParam
        : charRegistry.getDefaultActiveId();
      const foundInitIdx = residents.findIndex((r) => r.charId === desiredActiveId);
      state.activeCharIdx = foundInitIdx >= 0 ? foundInitIdx : 0;
      let player = residents[state.activeCharIdx];

      function getCharacterRoster() {
        return {
          activeIndex: state.activeCharIdx,
          activeId: player ? player.charId : null,
          characters: residents.map((r, idx) => ({
            index: idx,
            id: r.charId,
            name: r.name,
            shortLabel: (r.profile && r.profile.shortLabel) || r.name,
            active: idx === state.activeCharIdx
          }))
        };
      }

      function emitRosterChange() {
        window.dispatchEvent(new CustomEvent('meadow:rosterchange', {
          detail: getCharacterRoster()
        }));
      }

      const camera = {
        x: -lowW * 0.5,
        y: -lowH * 0.5,
        shakeX: 0,
        shakeY: 0,
        trauma: 0
      };

      const critters = [];
      const particles = [];

      function syncCritters() {
        while (critters.length < CONFIG.critterCount) {
          const angle = Math.random() * Math.PI * 2;
          const dist = 36 + Math.random() * 130;
          const kindRoll = Math.random();
          const kind = kindRoll < 0.45 ? 0 : (kindRoll < 0.80 ? 1 : 2);
          critters.push({
            kind,
            x: player.x + Math.cos(angle) * dist,
            y: player.y + Math.sin(angle) * dist * 0.72,
            vx: 0,
            vy: 0,
            goalX: (Math.random() - 0.5) * 180,
            goalY: (Math.random() - 0.5) * 130,
            pauseTimer: Math.random() * 2.5,
            hopPhase: Math.random() * 6.28,
            facing: Math.random() < 0.5 ? -1 : 1
          });
        }
        if (critters.length > CONFIG.critterCount) {
          critters.length = CONFIG.critterCount;
        }
      }

      function spawnPetalBurst(wx, wy, count, speedScale, customColors) {
        const colors = customColors || [
          '#62d648', '#8be86b', '#ffab5c', '#ecd258', '#f3f1da', '#e181af'
        ];
        for (let i = 0; i < count; i++) {
          const ang = Math.random() * Math.PI * 2;
          const spd = (16 + Math.random() * 40) * speedScale;
          particles.push({
            x: wx + (Math.random() - 0.5) * 8,
            y: wy + (Math.random() - 0.5) * 5,
            z: 2 + Math.random() * 6,
            vx: Math.cos(ang) * spd + 14 * CONFIG.windStrength,
            vy: Math.sin(ang) * spd * 0.65 + 3,
            vz: 22 + Math.random() * 30,
            gravity: 66,
            life: 0,
            maxLife: 0.7 + Math.random() * 0.7,
            color: colors[Math.floor(Math.random() * colors.length)],
            size: Math.random() < 0.3 ? 2 : 1,
            vfxTop: false
          });
        }
      }

      function triggerEmote(actor) {
        actor.emoteTimer = 1.25;
        if (actor.pose === 'stand') {
          clearActorPath(actor);
          actor.vz = 76;
          actor.hopQueued = true;
        } else {
          actor.vz = 32;
        }
        AudioSys.playChime();
        const cols = actor.profile && actor.profile.vfx && actor.profile.vfx.emoteBurst;
        spawnPetalBurst(actor.x, actor.y - 6, 8, 0.55, cols);
      }

      function triggerSlash() {
        if (player.slashCooldown > 0) return;
        AudioSys.unlock();
        AudioSys.playSlash();
        standUpFromSeat(player);
        player.slashTimer = 0.34;
        player.slashCooldown = 0.38;
        player.slashAngle = Math.atan2(player.facingY, player.facingX);
        // Joyful airborne spin-hop + gentle forward lunge!
        player.vz = Math.max(player.vz, 84);
        player.vx += Math.cos(player.slashAngle) * 44;
        player.vy += Math.sin(player.slashAngle) * 30;
        camera.trauma = Math.min(1.0, camera.trauma + 0.22);

        const reachX = player.x + Math.cos(player.slashAngle) * 18;
        const reachY = player.y + Math.sin(player.slashAngle) * 12;
        activeShockwaves.push({
          x: reachX,
          y: reachY,
          radius: 5,
          maxRadius: 58,
          speed: 190,
          life: 1.0
        });

        for (let i = 0; i < critters.length; i++) {
          const c = critters[i];
          const dx = c.x - reachX;
          const dy = c.y - reachY;
          const d = Math.hypot(dx, dy);
          if (d < 52 && d > 0.1) {
            c.vx += (dx / d) * 55;
            c.vy += (dy / d) * 38;
            c.pauseTimer = 0;
          }
        }

        for (let i = 0; i < state.structures.length; i++) {
          const s = state.structures[i];
          if (!isTreeType(s.type)) continue;
          const pos = tileToWorldCenter(s.tx, s.ty, s.w, s.h);
          const footY = -HOME_HALF_PX + (s.ty + s.h) * TILE_PX - 3;
          if (Math.hypot(pos.wx - reachX, (footY - 18) - reachY) < 68) {
            shakeTree(s, false);
          }
        }

        const waveColors = player.profile && player.profile.vfx && player.profile.vfx.slashBurst;
        spawnPetalBurst(reachX, reachY, 14, 0.95, waveColors);
      }

      function shakeTree(s, showFeedback) {
        s.shakeTimer = 0.65;
        AudioSys.playBuildTap('struct');
        const scStruct = Math.max(1, Math.round(CONFIG.structScale || 1));
        const pos = tileToWorldCenter(s.tx, s.ty, s.w, s.h);
        const footWorldY = -HOME_HALF_PX + (s.ty + s.h) * TILE_PX - 3;
        const leafPalette = s.type === 'apple'
          ? ['#88bd4b', '#6ba342', '#e04242', '#b8cf5b']
          : (s.type === 'pine'
            ? ['#699462', '#4f7856', '#9e6242', '#9ab36c']
            : ['#9cc254', '#72a346', '#c9a649', '#b8cf63']);
        const spanW = (s.type === 'tree' ? 78 : (s.type === 'apple' ? 56 : 44)) * scStruct;
        const baseZ = (s.type === 'tree' ? 78 : 48) * scStruct;
        for (let k = 0; k < 12; k++) {
          if (particles.length >= 96) break;
          particles.push({
            x: pos.wx + (Math.random() - 0.5) * spanW,
            y: footWorldY - 4 + (Math.random() - 0.5) * 8,
            z: baseZ + Math.random() * 36 * scStruct,
            vx: (Math.random() - 0.5) * 26 + CONFIG.windStrength * 18,
            vy: 4 + (Math.random() - 0.5) * 10,
            vz: 8 + Math.random() * 14,
            gravity: 28,
            life: 0,
            maxLife: 1.7 + Math.random() * 0.9,
            color: leafPalette[Math.floor(Math.random() * leafPalette.length)],
            size: 2,
            vfxTop: true
          });
        }
        if (!s.shakeCooldown || s.shakeCooldown <= 0) {
          s.shakeCooldown = 2.0;
        }
      }


      // =========================================================================
      // 8B. STARDEW HOUSE DOORS, INDOOR COTTAGE SCENE & SEAT INTERACTION
      // =========================================================================
      const INDOOR_HALF_W = 148;
      const INDOOR_MIN_Y  = -68;
      const INDOOR_MAX_Y  = 84;

      function getOutdoorDoorHotspots() {
        const sc = Math.max(1, Math.round(CONFIG.structScale || 1));
        const doors = [];
        for (let i = 0; i < state.blockCols.length; i++) {
          const col = state.blockCols[i];
          if (!col.stack || col.stack.length === 0) continue;
          const b0 = col.stack[0];
          if (!b0.door) continue;
          const xLeft = -HOME_HALF_PX + col.bx * TILE_PX - (sc - 1) * 24;
          const footY = -HOME_HALF_PX + (col.by + 1) * TILE_PX - 3;
          const frontBlk = getBlockAt(col.bx, col.by + 1, 0);
          const hasFrontPorch = frontBlk && frontBlk.type === 'blk_porch';
          const doorX = xLeft + 24 * sc;
          const stepY = hasFrontPorch ? (footY + 24 * sc + 8) : (footY + 9);
          doors.push({
            col,
            bx: col.bx,
            by: col.by,
            doorX,
            doorFootY: footY,
            stepX: doorX,
            stepY,
            clickMinX: doorX - 12 * sc,
            clickMaxX: doorX + 12 * sc,
            clickMinY: footY - 34 * sc,
            clickMaxY: hasFrontPorch ? (footY + 25 * sc) : (footY + 6 * sc)
          });
        }
        return doors;
      }

      function analyzeHouseAtColumn(startCol) {
        const visited = new Set();
        const comp = [];
        if (startCol) {
          const q = [startCol];
          visited.add(startCol.bx + ',' + startCol.by);
          while (q.length > 0) {
            const cur = q.shift();
            comp.push(cur);
            const dirs = [[-2, 0], [2, 0], [0, -1], [0, 1]];
            for (let d = 0; d < dirs.length; d++) {
              const nb = getBlockCol(cur.bx + dirs[d][0], cur.by + dirs[d][1]);
              if (nb && nb.stack && nb.stack.length > 0) {
                const nk = nb.bx + ',' + nb.by;
                if (!visited.has(nk)) {
                  visited.add(nk);
                  q.push(nb);
                }
              }
            }
          }
        }
        let creamCnt = 0, logCnt = 0, stoneCnt = 0, maxFloors = 1, hasMill = false;
        for (let i = 0; i < comp.length; i++) {
          const st = comp[i].stack;
          maxFloors = Math.max(maxFloors, st.length);
          for (let z = 0; z < st.length; z++) {
            const t = st[z].type;
            if (t === 'blk_cream') creamCnt++;
            else if (t === 'blk_log') logCnt++;
            else if (t === 'blk_stone') stoneCnt++;
            if (st[z].windmill) hasMill = true;
          }
        }
        let wallStyle = 'cream';
        if (logCnt > creamCnt && logCnt >= stoneCnt) wallStyle = 'log';
        else if (stoneCnt > creamCnt && stoneCnt > logCnt) wallStyle = 'stone';
        return {
          blocksCount: Math.max(1, comp.length),
          floors: maxFloors,
          wallStyle,
          isMill: hasMill && comp.length <= 2
        };
      }

      function requestEnterHouse(doorInfo) {
        if (state.sceneMode === 'indoor' || state.doorFadeDir !== 0) return;
        let chosen = doorInfo;
        if (!chosen) {
          const doors = getOutdoorDoorHotspots();
          if (doors.length === 0) return;
          doors.sort((a, b) => Math.hypot(player.x - a.stepX, player.y - a.stepY) - Math.hypot(player.x - b.stepX, player.y - b.stepY));
          chosen = doors[0];
        }
        const info = analyzeHouseAtColumn(chosen.col);
        state.activeHouse = {
          doorBx: chosen.bx,
          doorBy: chosen.by,
          returnX: chosen.stepX,
          returnY: chosen.stepY + 4,
          wallStyle: info.wallStyle,
          isMill: info.isMill,
          blocksCount: info.blocksCount,
          floors: info.floors
        };
        AudioSys.unlock();
        AudioSys.playDoor(true);
        state.doorPendingMode = 'indoor';
        state.doorFadeDir = 1;
        state.doorPushTimer = 0;
        clearActorPath(player);
      }

      function requestExitHouse() {
        if (state.sceneMode !== 'indoor' || state.doorFadeDir !== 0) return;
        AudioSys.unlock();
        AudioSys.playDoor(false);
        state.doorPendingMode = 'outdoor';
        state.doorFadeDir = 1;
        state.doorPushTimer = 0;
        clearActorPath(player);
      }

      function isSeatOccupiedByOther(sx, sy, actor, radius) {
        for (let i = 0; i < residents.length; i++) {
          const o = residents[i];
          if (o === actor || o.pose === 'stand') continue;
          if (Math.hypot(o.x - sx, o.y - sy) < radius) return true;
        }
        return false;
      }

      function applyPendingSceneSwitch() {
        if (state.doorPendingMode === 'indoor') {
          state.sceneMode = 'indoor';
          particles.length = 0;
          player.x = 0;
          player.y = 66;
          player.vx = 0;
          player.vy = 0;
          player.z = 0;
          player.vz = 0;
          player.pose = 'stand';
          player.nextPose = 'stand';
          player.facingUp = true;
          clearActorPath(player);

          const indoorSeats = getIndoorSeatSpots();
          let slot = 0;
          for (let i = 0; i < residents.length; i++) {
            const partner = residents[i];
            if (partner === player) continue;
            const plan = autoIndoorCompanionPlan(slot, indoorSeats);
            slot++;
            const entryClamped = clampTargetOutsideColliders(plan.x, plan.y, 7.2);
            partner.x = entryClamped.wx;
            partner.y = entryClamped.wy;
            partner.vx = 0;
            partner.vy = 0;
            partner.z = 0;
            partner.vz = 0;
            partner.pose = 'stand';
            partner.facingUp = false;
            setActorDestination(partner, plan.tx, plan.ty, {
              manual: false,
              nextPose: plan.nextPose
            });
            partner.roamWait = 3.5 + slot * 0.8;
          }

          camera.x = -lowW * 0.5;
          camera.y = -12 - lowH * 0.5;

        } else if (state.doorPendingMode === 'outdoor') {
          state.sceneMode = 'outdoor';
          particles.length = 0;
          const rx = state.activeHouse.returnX || 0;
          const ry = state.activeHouse.returnY || 36;
          const outClamped = clampTargetOutsideColliders(rx, ry, 8.0);
          player.x = outClamped.wx;
          player.y = outClamped.wy;
          player.vx = 0;
          player.vy = 0;
          player.z = 0;
          player.vz = 0;
          player.pose = 'stand';
          player.nextPose = 'stand';
          player.facingUp = false;
          clearActorPath(player);

          let slot = 0;
          for (let i = 0; i < residents.length; i++) {
            const partner = residents[i];
            if (partner === player) continue;
            const off = autoOutdoorReturnOffset(slot);
            slot++;
            const pClamped = clampTargetOutsideColliders(rx + off[0], ry + off[1], 8.0);
            partner.x = pClamped.wx;
            partner.y = pClamped.wy;
            partner.vx = 0;
            partner.vy = 0;
            partner.z = 0;
            partner.vz = 0;
            partner.pose = 'stand';
            partner.nextPose = 'stand';
            partner.facingUp = false;
            clearActorPath(partner);
            partner.roamWait = 1.0 + slot * 0.6;
          }

          camera.x = player.x - lowW * 0.5;
          camera.y = player.y - lowH * 0.67;

        }
        state.doorPendingMode = null;
      }

      // Indoor interactive seat targets & solid furniture colliders
      function standUpFromSeat(actor) {
        if (actor.pose !== 'stand') {
          actor.pose = 'stand';
          actor.standUpGrace = 0.65;
          if (actor.z <= 0.5) actor.vz = 38;
        }
      }

      function getIndoorSeatSpots() {
        return [
          { id: 'armchair_l', label: '壁炉绒布单椅', x: -36, y: 23, hitMinX: -48, hitMaxX: -24, hitMinY: -4,  hitMaxY: 21 },
          { id: 'armchair_r', label: '茶桌软垫木椅', x:  34, y: 23, hitMinX:  22, hitMaxX:  46, hitMinY: -4,  hitMaxY: 21 },
          { id: 'hearth_pad', label: '壁炉暖绒坐垫', x: -18, y: -32,hitMinX: -29, hitMaxX: -7,  hitMinY: -42, hitMaxY: -26 },
          { id: 'desk_stool', label: '书桌原木圆凳', x: -102,y: 34, hitMinX: -112,hitMaxX: -95, hitMinY: 18,  hitMaxY: 37 }
        ];
      }

      function buildIndoorColliders() {
        return [
          // Room outer wall boundaries (leaving front doorway x=-24..24 open down to y=86)
          { minX: -200, maxX: 200,  minY: -120, maxY: -66, treeRef: null },
          { minX: -200, maxX: -145, minY: -120, maxY: 110, treeRef: null },
          { minX:  145, maxX: 200,  minY: -120, maxY: 110, treeRef: null },
          { minX: -200, maxX: -24,  minY: 79,   maxY: 120, treeRef: null },
          { minX:  24,  maxX: 200,  minY: 79,   maxY: 120, treeRef: null },
          // Kitchen stove & counter (top-left)
          { minX: -144, maxX: -84,  minY: -68,  maxY: -44, treeRef: null },
          // Brick fireplace hearth (back-center-left)
          { minX: -36,  maxX: 0,    minY: -68,  maxY: -50, treeRef: null },
          // Unified back-right bookshelf + nightstand + bed (zero V-notch gaps between pieces!)
          { minX: 30,   maxX: 96,   minY: -68,  maxY: -50, treeRef: null },
          { minX: 95,   maxX: 141,  minY: -68,  maxY: -10, treeRef: null },
          // Study desk (lower-left — generous clearance around round stool!)
          { minX: -142, maxX: -116, minY: 4,    maxY: 44,  treeRef: null, isSeatFurniture: true },
          // Central round oak tea table (generous walkway gap on both sides!)
          { minX: -11,  maxX: 11,   minY: 8,    maxY: 22,  treeRef: null, isSeatFurniture: true },
          // Compact backrests of left & right armchairs (tagged isSeatFurniture so sitting/leaving NEVER snags!)
          { minX: -45,  maxX: -27,  minY: 1,    maxY: 8,   treeRef: null, isSeatFurniture: true },
          { minX: 25,   maxX: 43,   minY: 1,    maxY: 8,   treeRef: null, isSeatFurniture: true },
          // Potted corner plants
          { minX: -142, maxX: -124, minY: 60,   maxY: 75,  treeRef: null },
          { minX: 122,  maxX: 142,  minY: 58,   maxY: 75,  treeRef: null }
        ];
      }

      function findOutdoorSeatAtPoint(wx, wy, actor) {
        const sc = Math.max(1, Math.round(CONFIG.structScale || 1));
        for (let i = state.structures.length - 1; i >= 0; i--) {
          const s = state.structures[i];
          const pos = tileToWorldCenter(s.tx, s.ty, s.w, s.h);
          const footY = -HOME_HALF_PX + (s.ty + s.h) * TILE_PX - 3;
          if (s.type === 'chair') {
            if (wx >= pos.wx - 37 * sc && wx <= pos.wx + 6 * sc &&
                wy >= footY - 32 * sc && wy <= footY - 5 * sc) {
              const sy = footY - 7 * sc;
              if (actor && actor.pose !== 'stand' && Math.abs(actor.y - sy) < 9 * sc &&
                  actor.x >= pos.wx - 34 * sc && actor.x <= pos.wx + 2 * sc) {
                return { stepOff: true, x: actor.x, y: footY + 6 * sc };
              }
              const slots = [pos.wx - 25 * sc, pos.wx - 9 * sc];
              slots.sort((a, b) => Math.abs(wx - a) - Math.abs(wx - b));
              for (let k = 0; k < slots.length; k++) {
                const sx = slots[k];
                if (!isSeatOccupiedByOther(sx, sy, actor, 13 * sc)) {
                  return { x: sx, y: sy, stepOffY: footY + 6 * sc, pose: 'sit_chair', label: '花园木长椅' };
                }
              }
              return { occupiedByOther: true, x: pos.wx - 17 * sc, y: footY + 6 * sc };
            }
          } else if (s.type === 'campfire') {
            const sy = footY - 7 * sc;
            if (wx >= pos.wx - 46 * sc && wx <= pos.wx - 20 * sc &&
                wy >= footY - 24 * sc && wy <= footY - 6 * sc) {
              const sx = pos.wx - 33 * sc;
              if (actor && actor.pose !== 'stand' && Math.hypot(actor.x - sx, actor.y - sy) < 12 * sc) {
                return { stepOff: true, x: sx, y: footY + 6 * sc };
              }
              if (isSeatOccupiedByOther(sx, sy, actor, 13 * sc)) {
                return { occupiedByOther: true, x: sx, y: footY + 6 * sc };
              }
              return { x: sx, y: sy, stepOffY: footY + 6 * sc, pose: 'sit_fire', label: '篝火原木坐凳' };
            }
            if (wx >= pos.wx + 20 * sc && wx <= pos.wx + 46 * sc &&
                wy >= footY - 24 * sc && wy <= footY - 6 * sc) {
              const sx = pos.wx + 33 * sc;
              if (actor && actor.pose !== 'stand' && Math.hypot(actor.x - sx, actor.y - sy) < 12 * sc) {
                return { stepOff: true, x: sx, y: footY + 6 * sc };
              }
              if (isSeatOccupiedByOther(sx, sy, actor, 13 * sc)) {
                return { occupiedByOther: true, x: sx, y: footY + 6 * sc };
              }
              return { x: sx, y: sy, stepOffY: footY + 6 * sc, pose: 'sit_fire', label: '篝火原木坐凳' };
            }
          }
        }
        return null;
      }

      // =========================================================================
      // 8. INPUT HYGIENE, CHARACTER SWITCHING & WORLD INTERACTION
      // =========================================================================
      const keys = new Set();
      const OPPOSITES = {
        KeyW: 'KeyS', KeyS: 'KeyW', ArrowUp: 'ArrowDown', ArrowDown: 'ArrowUp',
        KeyA: 'KeyD', KeyD: 'KeyA', ArrowLeft: 'ArrowRight', ArrowRight: 'ArrowLeft'
      };

      function switchActiveCharacter(idOrIdx, opts) {
        const n = residents.length;
        if (n === 0) return null;
        let nextIdx = -1;
        if (typeof idOrIdx === 'string') {
          nextIdx = residents.findIndex((r) => r.charId === idOrIdx);
        }
        if (nextIdx < 0) {
          const num = Number(idOrIdx);
          nextIdx = Number.isFinite(num) ? (((Math.round(num) % n) + n) % n) : 0;
        }
        state.activeCharIdx = nextIdx;
        player = residents[state.activeCharIdx];
        clearActorPath(player);
        player.manualTarget = false;
        if (!(opts && opts.silent)) {
          triggerEmote(player);
        }
        emitRosterChange();
        return player;
      }

      function registerRuntimeCharacter(rawSpec, spritePack, opts) {
        const spec = charRegistry.register(rawSpec, spritePack);
        const existingIdx = residents.findIndex((r) => r.charId === spec.id);
        if (existingIdx >= 0) {
          residents[existingIdx].name = spec.name;
          residents[existingIdx].profile = spec;
        } else {
          const newRes = createResidentFromSpec(spec);
          if (state.sceneMode === 'indoor') {
            const plan = autoIndoorCompanionPlan(Math.max(0, residents.length - 1), getIndoorSeatSpots());
            const clamped = clampTargetOutsideColliders(plan.x, plan.y, 7.2);
            newRes.x = clamped.wx;
            newRes.y = clamped.wy;
          } else {
            const clamped = clampTargetOutsideColliders(newRes.x, newRes.y, 7.6);
            newRes.x = clamped.wx;
            newRes.y = clamped.wy;
          }
          residents.push(newRes);
        }
        if (opts && opts.select) {
          switchActiveCharacter(spec.id, opts);
        } else {
          emitRosterChange();
        }
        return spec;
      }

      async function registerRuntimeCharacterFromUrls(specWithUrls, opts) {
        const spec = await charRegistry.registerFromUrls(specWithUrls);
        return registerRuntimeCharacter(spec, charRegistry.getSprites(spec.id), opts);
      }

      function updateRuntimeCharacter(id, patch) {
        const spec = charRegistry.update(id, patch);
        if (!spec) return null;
        const r = residents.find((item) => item.charId === id);
        if (r) {
          r.name = spec.name;
          r.profile = spec;
        }
        emitRosterChange();
        return spec;
      }

      function unregisterRuntimeCharacter(id) {
        if (residents.length <= 1) return false;
        const idx = residents.findIndex((r) => r.charId === id);
        if (idx < 0) return false;
        charRegistry.unregister(id);
        residents.splice(idx, 1);
        if (state.activeCharIdx >= residents.length) {
          state.activeCharIdx = residents.length - 1;
        } else if (idx < state.activeCharIdx) {
          state.activeCharIdx = Math.max(0, state.activeCharIdx - 1);
        }
        player = residents[state.activeCharIdx];
        emitRosterChange();
        return true;
      }

      window.addEventListener('keydown', (e) => {
        if (e.target && (e.target.tagName === 'INPUT' || e.target.tagName === 'SELECT')) return;
        AudioSys.unlock();

        if (e.code === 'Tab') {
          e.preventDefault();
          switchActiveCharacter((state.activeCharIdx + 1) % residents.length);
          return;
        }
        if (e.code === 'KeyE') {
          e.preventDefault();
          if (state.sceneMode === 'indoor') {
            requestExitHouse();
          } else {
            requestEnterHouse(null);
          }
          return;
        }
        if (e.code === 'Escape' && state.sceneMode === 'indoor') {
          requestExitHouse();
          return;
        }
        if (e.code === 'KeyM') {
          CONFIG.audioEnabled = !CONFIG.audioEnabled;
          if (CONFIG.audioEnabled) AudioSys.unlock();
          return;
        }
        if (OPPOSITES[e.code]) {
          keys.delete(OPPOSITES[e.code]);
          clearActorPath(player);
          standUpFromSeat(player);
        }
        keys.add(e.code);
        if (e.code === 'Space' || e.code === 'KeyF' || e.code === 'KeyJ') {
          e.preventDefault();
          triggerSlash();
        }
      });

      window.addEventListener('keyup', (e) => {
        keys.delete(e.code);
      });

      function clearKeys() {
        keys.clear();
      }
      window.addEventListener('blur', clearKeys);
      document.addEventListener('visibilitychange', () => {
        if (document.hidden) clearKeys();
      });

      const pointer = {
        active: false,
        down: false,
        button: 0,
        worldX: 0,
        worldY: 0,
        vx: 0,
        vy: 0
      };

      function updatePointerWorld(clientX, clientY) {
        const rect = canvas.getBoundingClientRect();
        const sx = ((clientX - rect.left) / Math.max(1, rect.width)) * lowW;
        const sy = ((clientY - rect.top) / Math.max(1, rect.height)) * lowH;
        const wx = sx + Math.floor(camera.x);
        const wy = sy + Math.floor(camera.y);
        pointer.vx = wx - pointer.worldX;
        pointer.vy = wy - pointer.worldY;
        pointer.worldX = wx;
        pointer.worldY = wy;
        pointer.active = true;
      }

      canvas.addEventListener('pointermove', (e) => {
        updatePointerWorld(e.clientX, e.clientY);
      });

      canvas.addEventListener('pointerdown', (e) => {
        AudioSys.unlock();
        updatePointerWorld(e.clientX, e.clientY);
        pointer.down = true;
        pointer.button = e.button;

        if (e.button === 2) {
          player.facingX = pointer.worldX - player.x;
          player.facingY = pointer.worldY - player.y;
          triggerSlash();
          return;
        }

        // Petting companion (or tapping active character's hat while standing idle)
        for (let i = 0; i < residents.length; i++) {
          const r = residents[i];
          if (r === player) {
            if (r.pose === 'stand' && r.targetX === null && Math.hypot(pointer.worldX - r.x, pointer.worldY - (r.y - 30)) < 10) {
              triggerEmote(r);
              return;
            }
          } else if (Math.hypot(pointer.worldX - r.x, pointer.worldY - (r.y - 22)) < 16) {
            triggerEmote(r);
            return;
          }
        }

        // INDOOR INTERACTIONS: Exit doormat, fireplace toggle, tea kettle, bookshelf, and sit spots
        if (state.sceneMode === 'indoor') {
          const wx = pointer.worldX;
          const wy = pointer.worldY;
          if (wx >= -28 && wx <= 28 && wy >= 66 && wy <= 98) {
            if (Math.hypot(player.x, player.y - 74) < 28) {
              requestExitHouse();
            } else {
              setActorDestination(player, 0, 78, { manual: true, nextPose: 'stand', pendingExitHouse: true });
              spawnPetalBurst(0, 76, 4, 0.38, ['#ffd86b', '#f5e6c6']);
            }
            return;
          }
          if (wx >= -40 && wx <= 4 && wy >= -96 && wy <= -44) {
            state.indoorFireLit = !state.indoorFireLit;
            AudioSys.playBuildTap('struct');
            if (state.indoorFireLit) {
              spawnPetalBurst(-18, -54, 10, 0.55, ['#ffcf56', '#ff8c3b', '#fff4c2']);
            }
            return;
          }
          if (wx >= -144 && wx <= -82 && wy >= -92 && wy <= -40) {
            state.indoorTeaSteam = 2.4;
            AudioSys.playChime();
            spawnPetalBurst(-112, -56, 8, 0.45, ['#ffffff', '#ffe9a8', '#9be2ff']);
            return;
          }
          if (wx >= 26 && wx <= 70 && wy >= -106 && wy <= -48) {
            AudioSys.playBuildTap('tile');
            spawnPetalBurst(48, -68, 6, 0.4, ['#ffd86b', '#9be2ff', '#a8e870']);
            return;
          }
          const inSeats = getIndoorSeatSpots();
          for (let si = 0; si < inSeats.length; si++) {
            const st = inSeats[si];
            if (wx >= st.hitMinX && wx <= st.hitMaxX && wy >= st.hitMinY && wy <= st.hitMaxY) {
              const alreadyHere = player.pose !== 'stand' && Math.hypot(player.x - st.x, player.y - st.y) < 13;
              if (alreadyHere) {
                setActorDestination(player, st.x, Math.min(72, st.y + 12), { manual: true, nextPose: 'stand' });
                return;
              }
              if (!isSeatOccupiedByOther(st.x, st.y, player, 13)) {
                for (let oi = 0; oi < residents.length; oi++) {
                  const other = residents[oi];
                  if (other === player) continue;
                  if (other.targetX !== null && Math.hypot(other.targetX - st.x, other.targetY - st.y) < 15) {
                    clearActorPath(other);
                    other.nextPose = 'stand';
                    other.roamWait = 0.6;
                  }
                }
                setActorDestination(player, st.x, st.y, { manual: true, nextPose: 'sit_indoor' });
                spawnPetalBurst(st.x, st.y, 3, 0.35, ['#ffd86b', '#f5e6c6']);
                return;
              }
              return;
            }
          }
          const inPlan = setActorDestination(player, wx, wy, { manual: true, nextPose: 'stand' });
          spawnPetalBurst(inPlan.goalX, inPlan.goalY, 3, 0.35, ['#f5e6c6', '#ffd86b']);
          return;
        }

        // OUTDOOR INTERACTIONS:
        // 1) Click on any 1F house front door to walk over & enter house
        const doors = getOutdoorDoorHotspots();
        for (let di = 0; di < doors.length; di++) {
          const d = doors[di];
          if (pointer.worldX >= d.clickMinX && pointer.worldX <= d.clickMaxX &&
              pointer.worldY >= d.clickMinY && pointer.worldY <= d.clickMaxY) {
            if (Math.hypot(player.x - d.stepX, player.y - d.stepY) < 26) {
              requestEnterHouse(d);
            } else {
              setActorDestination(player, d.stepX, d.stepY, {
                manual: true,
                nextPose: 'stand',
                pendingEnterDoor: d
              });
              spawnPetalBurst(d.stepX, d.stepY - 4, 5, 0.42, ['#ffd86b', '#f5e6c6']);
            }
            return;
          }
        }

        // 2) Click on outdoor garden bench or campfire log seat to sit down (or hop off onto front terrace if already seated)
        const outSeat = findOutdoorSeatAtPoint(pointer.worldX, pointer.worldY, player);
        if (outSeat) {
          if (outSeat.stepOff || outSeat.occupiedByOther) {
            setActorDestination(player, outSeat.x, outSeat.y, { manual: true, nextPose: 'stand' });
            return;
          }
          for (let oi = 0; oi < residents.length; oi++) {
            const otherRes = residents[oi];
            if (otherRes === player) continue;
            if (otherRes.targetX !== null && Math.hypot(otherRes.targetX - outSeat.x, otherRes.targetY - outSeat.y) < 15) {
              clearActorPath(otherRes);
              otherRes.nextPose = 'stand';
              otherRes.roamWait = 0.6;
            }
          }
          setActorDestination(player, outSeat.x, outSeat.y, { manual: true, nextPose: outSeat.pose });
          spawnPetalBurst(outSeat.x, outSeat.y, 4, 0.38, ['#ffd86b', '#9ec16a']);
          return;
        }

        // 3) Click on tree canopy to gently shake boughs & shower leaves
        const scClick = Math.max(1, Math.round(CONFIG.structScale || 1));
        for (let i = state.structures.length - 1; i >= 0; i--) {
          const s = state.structures[i];
          if (!isTreeType(s.type)) continue;
          const pos = tileToWorldCenter(s.tx, s.ty, s.w, s.h);
          const footY = -HOME_HALF_PX + (s.ty + s.h) * TILE_PX - 3;
          const halfW = (s.type === 'tree' ? 34 : (s.type === 'apple' ? 26 : 20)) * scClick;
          const topH  = (s.type === 'tree' ? 126 : (s.type === 'apple' ? 82 : 80)) * scClick;
          if (Math.abs(pointer.worldX - pos.wx) <= halfW &&
              pointer.worldY <= footY - 22 * scClick &&
              pointer.worldY >= footY - topH) {
            shakeTree(s, false);
            return;
          }
        }

        // 4) Walk to clicked meadow / path point via A* + LOS pathfinding
        const outPlan = setActorDestination(player, pointer.worldX, pointer.worldY, { manual: true, nextPose: 'stand' });
        spawnPetalBurst(outPlan.goalX, outPlan.goalY, 4, 0.42);
      });

      window.addEventListener('pointerup', () => {
        pointer.down = false;
      });

      canvas.addEventListener('contextmenu', (e) => e.preventDefault());

      canvas.addEventListener('wheel', (e) => {
        e.preventDefault();
        const dir = e.deltaY < 0 ? 1 : -1;
        const nextScale = Math.max(1, Math.min(4, Math.round(CONFIG.pixelScale) + dir));
        if (nextScale !== CONFIG.pixelScale) {
          CONFIG.pixelScale = nextScale;
          updateViewportSize();
        }
      }, { passive: false });

      // =========================================================================
      // 10. PIXEL-ART SPRITE & HOMESTEAD PROP RENDERING (Depth-Encoded Alpha)
      // =========================================================================
      let outdoorShadowPass = false;
      function drawGroundShadow(ctx, x, y, w, h, alphaVal) {
        const rx = Math.round(x);
        const ry = Math.round(y);
        const rw = Math.round(w);
        const rh = Math.round(h);
        if (rw <= 0 || rh <= 0) return;
        if (state.sceneMode === 'indoor') {
          ctx.fillStyle = 'rgba(18, 12, 8, ' + alphaVal + ')';
          ctx.fillRect(rx, ry, rw, rh);
          return;
        }
        if (!outdoorShadowPass) return;
        // Clear first so overlapping shadows stay at clean single-layer alpha (< 0.30) and never exceed 0.40!
        ctx.clearRect(rx, ry, rw, rh);
        ctx.fillStyle = 'rgba(12, 20, 12, ' + alphaVal + ')';
        ctx.fillRect(rx, ry, rw, rh);
      }
      function footAlpha(screenFootY) {
        if (state.sceneMode === 'indoor') return '1.0';
        const norm = Math.max(0, Math.min(1, screenFootY / Math.max(1, lowH)));
        return (0.48 + norm * 0.46).toFixed(3);
      }

      function fillDepthRect(ctx, x, y, w, h, hex, alphaStr) {
        const rx = Math.round(x);
        const ry = Math.round(y);
        const rw = Math.round(w);
        const rh = Math.round(h);
        if (rw <= 0 || rh <= 0) return;
        const r = parseInt(hex.slice(1, 3), 16);
        const g = parseInt(hex.slice(3, 5), 16);
        const b = parseInt(hex.slice(5, 7), 16);
        if (alphaStr !== '1.0') {
          ctx.clearRect(rx, ry, rw, rh);
        }
        ctx.fillStyle = 'rgba(' + r + ',' + g + ',' + b + ',' + alphaStr + ')';
        ctx.fillRect(rx, ry, rw, rh);
      }

      function renderTreeSprite(ctx, s, sx, footY, sc, time, aStr) {
        const sprite = s.type === 'apple'
          ? TREE_APPLE_SPRITE
          : (s.type === 'pine' ? TREE_PINE_SPRITE : TREE_OAK_SPRITE);
        prepTreePalette(sprite);

        // Harmonic traveling-wave wind response + interactive shake spring
        const phase = time * 1.95 + s.id * 1.73;
        const wAmt = 0.55 + CONFIG.windStrength * 1.85;
        const shakeOsc = s.shakeTimer > 0
          ? Math.sin(s.shakeTimer * 36.0) * (s.shakeTimer * 2.8)
          : 0.0;

        const sway1 = Math.round(Math.sin(phase) * (0.75 * wAmt) + shakeOsc * 0.65);
        const sway2 = Math.round(Math.sin(phase - 0.48) * (1.25 * wAmt) + shakeOsc * 0.95);
        const sway3 = Math.round(Math.sin(phase - 0.95) * (1.75 * wAmt) + shakeOsc * 1.25);
        const swayBird = Math.round(Math.sin(time * 2.7 + s.id * 2.1 - 0.6) * (0.7 + CONFIG.windStrength * 1.5) + shakeOsc * 1.1);

        // Soft tiered pixel ground shadow anchored under roots & swaying subtly with canopy
        const shHalfW = s.type === 'tree' ? 46 : (s.type === 'apple' ? 32 : 25);
        drawGroundShadow(ctx, sx - (shHalfW - 6) * sc + Math.round(sway1 * 0.5) * sc, footY - 11 * sc, (shHalfW * 2 - 12) * sc, 15 * sc, 0.25);
        drawGroundShadow(ctx, sx - shHalfW * sc + Math.round(sway1 * 0.5) * sc, footY - 8 * sc, shHalfW * 2 * sc, 10 * sc, 0.25);

        const baseX = sx - Math.floor(sprite.w / 2) * sc;
        const baseY = footY + 2 * sc - sprite.h * sc;
        const spans = sprite.spans;
        const rgbArr = sprite.rgb;
        let lastPal = -1;

        for (let i = 0; i < spans.length; i++) {
          const sp = spans[i];
          const pid = sp[4];
          const dx = pid === 0 ? 0 : (pid === 1 ? sway1 : (pid === 2 ? sway2 : (pid === 3 ? sway3 : swayBird)));
          const pidx = sp[3];
          if (pidx !== lastPal) {
            ctx.fillStyle = 'rgba(' + rgbArr[pidx] + ',' + aStr + ')';
            lastPal = pidx;
          }
          const trx = baseX + (sp[1] + dx) * sc;
          const tryY = baseY + sp[0] * sc;
          const trw = sp[2] * sc;
          ctx.clearRect(trx, tryY, trw, sc);
          ctx.fillRect(trx, tryY, trw, sc);
        }
      }
      // =========================================================================
      // STARDEW-VALLEY 16-BIT PIXEL TILESET RENDERER FOR MODULAR '房块' & PROPS
      // Warm #361f1a pixel outlines, scalloped wood-shake shingles, rounded
      // river-stone courses, cylindrical wood-grain logs & louvered shutters!
      // =========================================================================
      function pixHash(x, y) {
        let n = (Math.imul(x | 0, 374761393) + Math.imul(y | 0, 668265263)) | 0;
        n = Math.imul(n ^ (n >>> 13), 1274126177);
        return (n ^ (n >>> 16)) >>> 0;
      }

      function drawBlockRow(ctx, by, camX, camY, time, nightMix) {
        const sc = Math.max(1, Math.round(CONFIG.structScale || 1));
        const W = BLK_W_PX;
        const D = BLK_D_PX;
        const H = BLK_H_PX;
        const OUT = '#361f1a';

        const rowCols = [];
        let maxZ = 0;
        for (let i = 0; i < state.blockCols.length; i++) {
          const col = state.blockCols[i];
          if (col.by === by && col.stack.length > 0) {
            rowCols.push(col);
            if (col.stack.length > maxZ) maxZ = col.stack.length;
          }
        }
        if (rowCols.length === 0) return;
        rowCols.sort((a, b) => a.bx - b.bx);

        const baseFootY = Math.round((-HOME_HALF_PX + (by + 1) * TILE_PX - 3) - camY);
        if (baseFootY < -110 * sc || baseFootY > lowH + 350 * sc) return;
        const aStr = footAlpha(baseFootY);
        const litNight = nightMix > 0.22;

        //Local pixel-grid helpers (coords in unscaled art pixels relative to screen, multiplied by integer sc)
        function pRect(x0, y0, w, h, hex) {
          if (w <= 0 || h <= 0) return;
          fillDepthRect(ctx, x0, y0, w, h, hex, aStr);
        }

        function uRect(ux, uy, uw, uh, hex) {
          if (uw <= 0 || uh <= 0) return;
          fillDepthRect(ctx, ux * sc, uy * sc, uw * sc, uh * sc, hex, aStr);
        }

        function uBox(ux, uy, uw, uh, fillHex, outHex) {
          if (uw <= 0 || uh <= 0) return;
          uRect(ux, uy, uw, uh, outHex || OUT);
          if (uw > 2 && uh > 2) {
            uRect(ux + 1, uy + 1, uw - 2, uh - 2, fillHex);
          }
        }

        function pGlow(ux, uy, uw, uh, rgba) {
          if (uw <= 0 || uh <= 0) return;
          ctx.fillStyle = rgba;
          ctx.fillRect(Math.round(ux * sc), Math.round(uy * sc), Math.round(uw * sc), Math.round(uh * sc));
        }

        // Note: work in integer art-pixel coordinates when sc === 1, or sub-grid base when sc >= 1:
        // To guarantee exact alignment with camX/camY at any sc, pass screen origin (x0, fy) in screen px and offset by o * sc!
        function bRect(bx0, bfy, ox, oy, w, h, hex) {
          if (w <= 0 || h <= 0) return;
          fillDepthRect(ctx, bx0 + ox * sc, bfy + oy * sc, w * sc, h * sc, hex, aStr);
        }

        function bBox(bx0, bfy, ox, oy, w, h, fillHex, outHex) {
          if (w <= 0 || h <= 0) return;
          bRect(bx0, bfy, ox, oy, w, h, outHex || OUT);
          if (w > 2 && h > 2) {
            bRect(bx0, bfy, ox + 1, oy + 1, w - 2, h - 2, fillHex);
          }
        }

        function bGlow(bx0, bfy, ox, oy, w, h, rgba) {
          if (w <= 0 || h <= 0) return;
          ctx.fillStyle = rgba;
          ctx.fillRect(Math.round(bx0 + ox * sc), Math.round(bfy + oy * sc), Math.round(w * sc), Math.round(h * sc));
        }

        function bShade(bx0, bfy, ox, oy, w, h, alphaDark) {
          if (w <= 0 || h <= 0) return;
          // Multiply RGB on entCanvas while preserving exact depth alpha!
          ctx.save();
          ctx.globalCompositeOperation = 'source-atop';
          ctx.fillStyle = 'rgba(24, 14, 10, ' + alphaDark + ')';
          ctx.fillRect(Math.round(bx0 + ox * sc), Math.round(bfy + oy * sc), Math.round(w * sc), Math.round(h * sc));
          ctx.restore();
        }

        // Ground contact shadows (drawn in Pass 0 outdoors)
        for (let i = 0; i < rowCols.length; i++) {
          const col = rowCols[i];
          const xLeft = Math.round(-HOME_HALF_PX + col.bx * TILE_PX - (sc - 1) * 24 - camX);
          drawGroundShadow(ctx, xLeft - 4 * sc, baseFootY - 5 * sc, (W + 8) * sc, 9 * sc, 0.27);
        }

        function drawStoneBand(bx0, bfy, ox, oy, w, h, seedBase, mossy) {
          bRect(bx0, bfy, ox, oy, w, h, '#382924');
          let ry = 1;
          let rowI = 0;
          while (ry < h - 1) {
            const rh = Math.min((rowI % 2 === 0) ? 6 : 5, h - 1 - ry);
            if (rh < 3) break;
            let cx = 1 + ((rowI * 5 + seedBase) & 3);
            if (cx > 2) {
              bRect(bx0, bfy, ox + 1, oy + ry, cx - 2, rh, '#7d837a');
              bRect(bx0, bfy, ox + 1, oy + ry, cx - 2, 1, '#a2a89d');
            }
            let colI = 0;
            while (cx < w - 2) {
              const sw = Math.min(7 + (pixHash(colI + seedBase, rowI) % 5), w - 1 - cx);
              if (sw < 4) break;
              const v = pixHash(colI * 3 + seedBase, rowI * 7) & 3;
              let cTop, cMid, cBot;
              if (v === 0) { cTop = '#b3b8ae'; cMid = '#8f968b'; cBot = '#6d7369'; }
              else if (v === 1) { cTop = '#a89f92'; cMid = '#8a8073'; cBot = '#696055'; }
              else if (v === 2) { cTop = '#9da398'; cMid = '#7d8479'; cBot = '#5e645b'; }
              else { cTop = '#b0a99b'; cMid = '#918a7c'; cBot = '#70695d'; }

              bRect(bx0, bfy, ox + cx, oy + ry, sw, rh, cMid);
              bRect(bx0, bfy, ox + cx + 1, oy + ry, sw - 2, 1, cTop);
              bRect(bx0, bfy, ox + cx, oy + ry + 1, 1, rh - 2, cTop);
              bRect(bx0, bfy, ox + cx + 1, oy + ry + rh - 1, sw - 1, 1, cBot);
              bRect(bx0, bfy, ox + cx, oy + ry, 1, 1, '#382924');
              bRect(bx0, bfy, ox + cx + sw - 1, oy + ry + rh - 1, 1, 1, '#382924');
              cx += sw + 1;
              colI++;
            }
            ry += rh + 1;
            rowI++;
          }
          if (mossy) {
            const tufts = [[3, 7], [18, 5], [34, 8]];
            for (let ti = 0; ti < tufts.length; ti++) {
              const mx = tufts[ti][0];
              const mw = tufts[ti][1];
              if (mx + mw < w - 2) {
                bRect(bx0, bfy, ox + mx, oy + h - 3, mw, 2, '#4d8240');
                bRect(bx0, bfy, ox + mx + 1, oy + h - 4, mw - 3, 1, '#6da854');
              }
            }
          }
        }

        function drawStardewWindow(bx0, bfy, ox, oy, shutterKind, hasFlowerbox) {
          const w = 20;
          const h = 18;
          bShade(bx0, bfy, ox - 3, oy + h, w + 6, 2, 0.26);
          bBox(bx0, bfy, ox - 2, oy - 2, w + 4, 4, '#b8763e');
          bRect(bx0, bfy, ox - 1, oy - 1, w + 2, 1, '#de9c5e');
          bBox(bx0, bfy, ox, oy + 1, w, h - 1, '#8c552b');

          const gx = ox + 2;
          const gy = oy + 3;
          const gw = w - 4;
          const gh = h - 5;
          if (litNight) {
            bGlow(bx0, bfy, gx, gy, gw, gh, 'rgba(245, 184, 76, 0.98)');
            bGlow(bx0, bfy, gx + 1, gy + 1, gw - 2, gh - 2, 'rgba(255, 232, 152, 0.98)');
          } else {
            bRect(bx0, bfy, gx, gy, gw, gh, '#3a5973');
            bRect(bx0, bfy, gx + 1, gy + 1, gw - 2, gh - 2, '#5684a3');
            bRect(bx0, bfy, gx + 2, gy + 2, 2, 1, '#b8e6f5');
            bRect(bx0, bfy, gx + 2, gy + 3, 1, 1, '#8cc4de');
            bRect(bx0, bfy, gx + 10, gy + 2, 1, 2, '#b8e6f5');
            bRect(bx0, bfy, gx + 2, gy + 9, 2, 1, '#9cd2e8');
          }
          bRect(bx0, bfy, gx + Math.floor(gw / 2) - 1, gy, 2, gh, '#4a2b18');
          bRect(bx0, bfy, gx, gy + Math.floor(gh / 2) - 1, gw, 2, '#4a2b18');

          if (shutterKind) {
            const sHi  = shutterKind === 'green' ? '#6ea362' : '#cc6652';
            const sMid = shutterKind === 'green' ? '#4c7d48' : '#a34839';
            const sLo  = shutterKind === 'green' ? '#335734' : '#732e24';
            const sxs = [ox - 5, ox + w];
            for (let si = 0; si < 2; si++) {
              const sx = sxs[si];
              bBox(bx0, bfy, sx, oy + 1, 5, h - 2, sMid);
              bRect(bx0, bfy, sx + 1, oy + 2, 3, 1, sHi);
              for (let ly = oy + 4; ly < oy + h - 3; ly += 3) {
                bRect(bx0, bfy, sx + 1, ly, 3, 1, sLo);
              }
            }
          }

          if (hasFlowerbox) {
            bBox(bx0, bfy, ox - 3, oy + h - 2, w + 6, 5, '#8c552b');
            bRect(bx0, bfy, ox - 2, oy + h - 1, w + 4, 1, '#b5743c');
            bRect(bx0, bfy, ox - 2, oy + h - 4, w + 4, 3, '#3b6e38');
            bRect(bx0, bfy, ox - 1, oy + h - 5, w + 2, 2, '#5ca14a');
            const fls = [[0, '#e3597d', '#ff9bb3'], [6, '#f2bd42', '#fff08a'], [12, '#6299e8', '#a8d0ff'], [17, '#e3597d', '#ff9bb3']];
            for (let fi = 0; fi < fls.length; fi++) {
              bRect(bx0, bfy, ox + fls[fi][0], oy + h - 5, 3, 3, fls[fi][1]);
              bRect(bx0, bfy, ox + fls[fi][0], oy + h - 5, 1, 1, fls[fi][2]);
            }
          } else {
            bBox(bx0, bfy, ox - 2, oy + h - 2, w + 4, 4, '#9c6234');
            bRect(bx0, bfy, ox - 1, oy + h - 1, w + 2, 1, '#c7854c');
          }
        }

        function drawStardewDoor(bx0, bfy, stoneArch) {
          const dw = 22;
          const dh = 35;
          const dx = Math.floor((W - dw) / 2);
          const dy = -dh;
          if (stoneArch) {
            bBox(bx0, bfy, dx - 3, dy - 2, dw + 6, dh + 2, '#7d8479');
            bRect(bx0, bfy, dx - 2, dy - 1, dw + 4, 2, '#a6ad9f');
          } else {
            bBox(bx0, bfy, dx - 2, dy - 2, dw + 4, dh + 2, '#8c5329');
            bRect(bx0, bfy, dx - 1, dy - 1, dw + 2, 1, '#bf7b43');
          }
          bBox(bx0, bfy, dx, dy, dw, dh, '#9e6234');
          const seams = [dx + 5, dx + 10, dx + 15];
          for (let si = 0; si < seams.length; si++) {
            bRect(bx0, bfy, seams[si], dy + 1, 1, dh - 2, '#6e401f');
            bRect(bx0, bfy, seams[si] + 1, dy + 1, 1, dh - 2, '#b87744');
          }
          bBox(bx0, bfy, dx + 5, dy + 4, 12, 9, '#4a2b18');
          if (litNight) {
            bGlow(bx0, bfy, dx + 6, dy + 5, 10, 7, 'rgba(255, 224, 132, 0.98)');
          } else {
            bRect(bx0, bfy, dx + 6, dy + 5, 10, 7, '#f2b652');
            bRect(bx0, bfy, dx + 7, dy + 6, 8, 5, '#ffe694');
          }
          bRect(bx0, bfy, dx + 10, dy + 5, 2, 7, '#4a2b18');
          bRect(bx0, bfy, dx + 1, dy + 15, 4, 2, '#3d4147');
          bRect(bx0, bfy, dx + 1, dy + 26, 4, 2, '#3d4147');
          bRect(bx0, bfy, dx + dw - 5, dy + 19, 3, 3, OUT);
          bRect(bx0, bfy, dx + dw - 4, dy + 19, 2, 2, '#ffd863');

          bBox(bx0, bfy, dx - 4, -4, dw + 8, 4, '#8d9488');
          bRect(bx0, bfy, dx - 3, -3, dw + 6, 1, '#b3baad');
          bBox(bx0, bfy, dx - 2, -1, dw + 4, 3, '#787f74');

          // Warm brass porch sconce lantern beside door
          bRect(bx0, bfy, dx - 7, dy + 9, 4, 2, OUT);
          bBox(bx0, bfy, dx - 8, dy + 11, 5, 7, '#ffcf63');
          bGlow(bx0, bfy, dx - 7, dy + 12, 3, 5, 'rgba(255, 238, 168, 0.96)');
        }

        function drawTopTerrace(bx0, bfy, topOffY, bx, bz, kind) {
          const ty0 = topOffY - D;
          const nN = getBlockAt(bx, by - 1, bz);
          const nS = getBlockAt(bx, by + 1, bz);
          const nW = getBlockAt(bx - 2, by, bz);
          const nE = getBlockAt(bx + 2, by, bz);

          if (kind === 'stone') {
            drawStoneBand(bx0, bfy, 0, ty0, W, D, bx * 7 + by * 13 + bz, false);
            if (!nN) {
              for (let mx = 2; mx <= W - 8; mx += 10) {
                bBox(bx0, bfy, mx, ty0 - 4, 7, 6, '#93998e');
                bRect(bx0, bfy, mx + 1, ty0 - 3, 5, 1, '#b5bcb0');
              }
            }
            if (!nS) {
              for (let mx = 2; mx <= W - 8; mx += 10) {
                bBox(bx0, bfy, mx, topOffY - 6, 7, 6, '#93998e');
                bRect(bx0, bfy, mx + 1, topOffY - 5, 5, 1, '#b5bcb0');
              }
            }
          } else {
            bBox(bx0, bfy, 0, ty0, W, D, '#b57b45');
            for (let py = ty0 + 5; py < topOffY - 1; py += 5) {
              bRect(bx0, bfy, 1, py, W - 2, 1, '#7d4e27');
              bRect(bx0, bfy, 1, py + 1, W - 2, 1, '#cc9158');
            }
            if (kind === 'wood') {
              if (!nN) {
                bBox(bx0, bfy, 0, ty0 - 6, W, 3, '#b87942');
                for (let rx = 3; rx <= W - 5; rx += 8) {
                  bBox(bx0, bfy, rx, ty0 - 4, 3, 5, '#8f582b');
                }
              }
              if (!nW) bBox(bx0, bfy, 0, ty0 - 4, 4, D + 4, '#9c6234');
              if (!nE) bBox(bx0, bfy, W - 4, ty0 - 4, 4, D + 4, '#824f27');
              if (!nS) {
                for (let rx = 4; rx <= W - 6; rx += 7) {
                  bBox(bx0, bfy, rx, topOffY - 7, 3, 7, '#8f582b');
                }
                bBox(bx0, bfy, 0, topOffY - 8, W, 3, '#c4844b');
              }
            }
          }
        }

        function roofPalette(v) {
          // v=0,1: Stardew Warm Berry-Terracotta Wood-Shake; v=2: Stardew Slate-Blue; v=3: Forest Moss-Green
          if (v === 2) return { hi: '#7b94b0', mid: '#5e7694', alt: '#526885', notch: '#364861', eave: '#28364a', back: '#465b75' };
          if (v === 3) return { hi: '#84ab68', mid: '#688f52', alt: '#597d45', notch: '#3b5730', eave: '#2b4024', back: '#46663b' };
          return { hi: '#e68865', mid: '#cc6b4b', alt: '#ba5b3d', notch: '#873824', eave: '#632518', back: '#99432c' };
        }

        function drawShingleSlope(bx0, bfy, lxOff, yStartOff, rw, slopeH, v, drawEave) {
          const p = roofPalette(v);
          bRect(bx0, bfy, lxOff, yStartOff, rw, slopeH, p.mid);
          const tileW = 6;
          const tileH = 5;
          const rows = Math.floor(slopeH / tileH) + 1;
          for (let rIdx = 0; rIdx < rows; rIdx++) {
            const ry = yStartOff + rIdx * tileH;
            if (ry >= yStartOff + slopeH) break;
            const hCur = Math.min(tileH, yStartOff + slopeH - ry);
            const stagger = (rIdx & 1) ? 3 : 0;
            if (ry + hCur <= yStartOff + slopeH) {
              bRect(bx0, bfy, lxOff, ry + hCur - 1, rw, 1, p.notch);
            }
            for (let txS = lxOff - stagger; txS < lxOff + rw; txS += tileW) {
              const sx0 = Math.max(lxOff, txS);
              const sx1 = Math.min(lxOff + rw, txS + tileW);
              if (sx1 <= sx0) continue;
              const hv = pixHash(txS, rIdx) % 5;
              const body = hv === 0 ? p.alt : (hv === 1 ? p.hi : p.mid);
              if (hCur >= 3) {
                bRect(bx0, bfy, sx0, ry, sx1 - sx0, hCur - 1, body);
                bRect(bx0, bfy, sx0, ry, Math.max(1, sx1 - sx0 - 1), 1, p.hi);
              }
              if (txS >= lxOff && txS < lxOff + rw) {
                bRect(bx0, bfy, txS, ry, 1, hCur, p.notch);
                if (hCur >= 2 && txS + 1 < lxOff + rw) {
                  bRect(bx0, bfy, txS + 1, ry + hCur - 2, 1, 1, p.notch);
                }
              }
            }
          }
          if (drawEave) {
            bRect(bx0, bfy, lxOff, yStartOff + slopeH - 2, rw, 1, p.eave);
            bRect(bx0, bfy, lxOff, yStartOff + slopeH - 1, rw, 1, OUT);
          }
        }

        // Render floor-by-floor (bz = 0 .. maxZ - 1)
        for (let bz = 0; bz < maxZ; bz++) {
          for (let ci = 0; ci < rowCols.length; ci++) {
            const col = rowCols[ci];
            if (bz >= col.stack.length) continue;
            const blk = col.stack[bz];
            const bx = col.bx;
            const x0 = Math.round(-HOME_HALF_PX + bx * TILE_PX - (sc - 1) * 24 - camX);
            if (x0 < -150 * sc || x0 > lowW + 150 * sc) continue;

            const popDy = blk.pop > 0 ? -Math.round(Math.sin((blk.pop / 0.26) * Math.PI) * 5 * sc) : 0;
            const fy = baseFootY - bz * H * sc + popDy;

            const above    = getBlockAt(bx, by, bz + 1);
            const frontBlk = getBlockAt(bx, by + 1, bz);
            const backBlk  = getBlockAt(bx, by - 1, bz);
            const leftBlk  = getBlockAt(bx - 2, by, bz);
            const rightBlk = getBlockAt(bx + 2, by, bz);
            const btype = blk.type;

            if (btype === 'blk_cream') {
              if (!above) {
                drawTopTerrace(x0, fy, -H, bx, bz, 'wood');
              } else if (above.type === 'blk_porch') {
                drawTopTerrace(x0, fy, -H, bx, bz, 'plain');
              }

              bRect(x0, fy, 0, -H, W, H, '#f5e6c6');
              bRect(x0, fy, W - 8, -H, 8, H, '#ead7b3');
              for (let pyT = 4; pyT < H - 8; pyT += 5) {
                for (let pxT = 5; pxT < W - 6; pxT += 9) {
                  if ((pixHash(bx + pxT, bz * 31 + pyT) % 3) === 0) {
                    bRect(x0, fy, pxT, -H + pyT, 3, 2, '#e6d2ab');
                  }
                }
              }

              if (bz === 0) {
                drawStoneBand(x0, fy, 0, -9, W, 9, bx * 11, true);
              } else {
                bRect(x0, fy, 0, -4, W, 3, '#965b2c');
                bRect(x0, fy, 0, -1, W, 1, OUT);
              }

              bRect(x0, fy, 0, -H, W, 1, OUT);
              bRect(x0, fy, 0, -H + 1, W, 1, '#c7854a');
              bRect(x0, fy, 0, -H + 2, W, 2, '#8f5529');
              bRect(x0, fy, 0, -H + 4, W, 1, OUT);
              bShade(x0, fy, 1, -H + 5, W - 2, 2, 0.14);

              const sameL = leftBlk && leftBlk.type === 'blk_cream';
              const sameR = rightBlk && rightBlk.type === 'blk_cream';
              if (!sameL) {
                bRect(x0, fy, 0, -H, 1, H, OUT);
                bRect(x0, fy, 1, -H + 1, 1, H - 2, '#c9884d');
                bRect(x0, fy, 2, -H + 1, 2, H - 2, '#965b2c');
                bRect(x0, fy, 4, -H + 1, 1, H - 2, OUT);
                for (let d = 0; d < 6; d++) {
                  bRect(x0, fy, 5 + d, -H + 5 + (5 - d), 2, 2, '#6e3f1d');
                }
              } else {
                bRect(x0, fy, 0, -H + 1, 2, H - 2, '#8f5529');
                bRect(x0, fy, 2, -H + 1, 1, H - 2, '#5c3418');
              }

              if (!sameR) {
                bRect(x0, fy, W - 1, -H, 1, H, OUT);
                bRect(x0, fy, W - 4, -H + 1, 3, H - 2, '#7d4922');
                bRect(x0, fy, W - 5, -H + 1, 1, H - 2, OUT);
                for (let d = 0; d < 6; d++) {
                  bRect(x0, fy, W - 7 - d, -H + 5 + (5 - d), 2, 2, '#5c3418');
                }
              } else {
                bRect(x0, fy, W - 2, -H + 1, 2, H - 2, '#7d4922');
              }

              if (!isSolidWallBlock(frontBlk)) {
                if (bz === 0 && blk.door) {
                  drawStardewDoor(x0, fy, false);
                } else {
                  drawStardewWindow(x0, fy, 14, -H + 10, 'green', bz === 0);
                }
              }

            } else if (btype === 'blk_log') {
              if (!above) {
                drawTopTerrace(x0, fy, -H, bx, bz, 'wood');
              } else if (above.type === 'blk_porch') {
                drawTopTerrace(x0, fy, -H, bx, bz, 'plain');
              }

              const logRows = bz === 0 ? 6 : 7;
              let yCur = -H;
              const maxY = bz === 0 ? -7 : 0;
              for (let cIdx = 0; cIdx < logRows; cIdx++) {
                const lh = (cIdx === logRows - 1) ? (maxY - yCur) : 6;
                if (lh <= 0) break;
                bRect(x0, fy, 0, yCur, W, 1, '#472816');
                bRect(x0, fy, 0, yCur + 1, W, 1, '#de9e5d');
                if (lh > 3) {
                  bRect(x0, fy, 0, yCur + 2, W, lh - 3, '#b8763d');
                  const gxS = 7 + ((cIdx * 13 + bx) % 14);
                  bRect(x0, fy, gxS, yCur + 3, 8, 1, '#995c2b');
                  bRect(x0, fy, ((gxS + 19) % 34) + 5, yCur + 2, 5, 1, '#cfa06b');
                }
                if (lh >= 3) {
                  bRect(x0, fy, 0, yCur + lh - 1, W, 1, '#7d4922');
                }
                if (!(leftBlk && leftBlk.type === 'blk_log')) {
                  bBox(x0, fy, -2, yCur, 7, Math.min(6, lh), '#dba66e');
                  bRect(x0, fy, 0, yCur + 2, 3, 2, '#f2cfa0');
                  bRect(x0, fy, 1, yCur + 2, 1, 1, '#9e6234');
                } else {
                  bRect(x0, fy, 0, yCur, 1, lh, '#5c3418');
                }
                if (!(rightBlk && rightBlk.type === 'blk_log')) {
                  bBox(x0, fy, W - 5, yCur, 7, Math.min(6, lh), '#c9925b');
                  bRect(x0, fy, W - 3, yCur + 2, 3, 2, '#e6be8c');
                  bRect(x0, fy, W - 2, yCur + 2, 1, 1, '#8c5329');
                }
                yCur += lh;
              }
              bRect(x0, fy, 0, -1, W, 1, OUT);
              if (bz === 0) {
                drawStoneBand(x0, fy, 0, -7, W, 7, bx * 5 + 3, true);
              }
              if (!isSolidWallBlock(frontBlk)) {
                if (bz === 0 && blk.door) {
                  drawStardewDoor(x0, fy, false);
                } else {
                  drawStardewWindow(x0, fy, 14, -H + 10, 'red', bz === 0);
                }
              }

            } else if (btype === 'blk_stone') {
              if (!above) {
                drawTopTerrace(x0, fy, -H, bx, bz, 'stone');
              } else if (above.type === 'blk_porch') {
                drawTopTerrace(x0, fy, -H, bx, bz, 'plain');
              }

              drawStoneBand(x0, fy, 0, -H, W, H, bx * 17 + bz * 29, bz === 0);
              bBox(x0, fy, -1, -H, W + 2, 5, '#969c91');
              bRect(x0, fy, 0, -H + 1, W, 1, '#b8bfb2');
              bShade(x0, fy, 1, -H + 5, W - 2, 2, 0.22);
              if (!isSolidWallBlock(frontBlk)) {
                if (bz === 0 && blk.door) {
                  drawStardewDoor(x0, fy, true);
                } else {
                  drawStardewWindow(x0, fy, 14, -H + 11, null, false);
                }
              }

            } else if (btype === 'blk_porch') {
              // Warm tongue-and-groove wooden porch floor
              bBox(x0, fy, 0, -D, W, D - 4, '#b57b45');
              for (let pyP = -D + 5; pyP < -5; pyP += 5) {
                bRect(x0, fy, 1, pyP, W - 2, 1, '#7d4e27');
              }
              bBox(x0, fy, 0, -6, W, 6, '#875128');
              bRect(x0, fy, 1, -5, W - 2, 1, '#bd824b');

              // Clean Stardew lean-to shingle porch awning at the top beam (never obscures rear windows!)
              if (!above) {
                drawShingleSlope(x0, fy, -2, -H - 8, W + 4, 11, 0, true);
                bBox(x0, fy, -2, -H - 10, W + 4, 3, '#a86634');
              } else {
                bBox(x0, fy, -1, -H, W + 2, 6, '#965b2c');
                bRect(x0, fy, 0, -H + 1, W, 1, '#c9884d');
              }

              // Turned wooden porch columns
              bBox(x0, fy, 0, -H + 3, 6, H - 8, '#a86a35');
              bRect(x0, fy, 1, -H + 4, 1, H - 10, '#d49556');
              bBox(x0, fy, W - 6, -H + 3, 6, H - 8, '#965b2c');

              // Warm glowing festoon lights under porch eave
              const bulbXs = [12, 23, 34];
              for (let bi = 0; bi < bulbXs.length; bi++) {
                bBox(x0, fy, bulbXs[bi], -H + 3, 4, 4, '#ffe375');
                bGlow(x0, fy, bulbXs[bi] + 1, -H + 4, 2, 2, 'rgba(255, 252, 214, 0.98)');
              }

              if (bz === 0 && !frontBlk) {
                bBox(x0, fy, 5, -17, 11, 3, '#b87942');
                bBox(x0, fy, 32, -17, 11, 3, '#b87942');
                bBox(x0, fy, 8, -15, 3, 10, '#875128');
                bBox(x0, fy, 37, -15, 3, 10, '#875128');
                bBox(x0, fy, 14, -7, 20, 4, '#ad6e39');
                bBox(x0, fy, 15, -4, 18, 4, '#c4844b');
                bBox(x0, fy, 16, -1, 16, 3, '#965b2c');
                bBox(x0, fy, 6, -11, 6, 6, '#b85c3b');
                bRect(x0, fy, 5, -14, 8, 4, '#4c8743');
                bRect(x0, fy, 7, -15, 3, 2, '#f26b8a');
              } else {
                for (let sxR = 7; sxR <= W - 8; sxR += 6) {
                  bBox(x0, fy, sxR, -16, 3, 11, '#875128');
                }
                bBox(x0, fy, 4, -18, W - 8, 4, '#bd824b');
                bBox(x0, fy, 13, -14, 22, 5, '#7d4922');
                bRect(x0, fy, 14, -17, 20, 4, '#4c8743');
                bRect(x0, fy, 16, -18, 3, 2, '#ffcf56');
                bRect(x0, fy, 23, -18, 3, 2, '#f26b8a');
                bRect(x0, fy, 29, -18, 3, 2, '#6da8f7');
              }

            } else if (btype === 'blk_roof') {
              const v = blk.variant || 0;
              const pal = roofPalette(v);
              const hasL = leftBlk && leftBlk.type === 'blk_roof';
              const hasR = rightBlk && rightBlk.type === 'blk_roof';
              const hasB = backBlk && backBlk.type === 'blk_roof';
              const hasF = frontBlk && frontBlk.type === 'blk_roof';

              if (!hasF && bz > 0) {
                bShade(x0, fy, 0, 3, W, 4, 0.34);
                bShade(x0, fy, 0, 7, W, 2, 0.16);
              }

              if (!hasL && !hasR && !hasB && !hasF) {
                const spireH = 54;
                for (let r = 0; r < D + 3; r++) {
                  const hw = Math.round(10 + (r / (D + 3)) * (W * 0.5 - 7));
                  const ry = -D + r;
                  bRect(x0, fy, Math.floor(W / 2) - hw - 1, ry, hw * 2 + 2, 1, OUT);
                  bRect(x0, fy, Math.floor(W / 2) - hw, ry, hw * 2, 1, pal.back);
                }
                for (let r = 0; r < spireH; r++) {
                  const t = r / (spireH - 1);
                  const hw = Math.max(2, Math.round(t * (W * 0.5 + 4)));
                  const rx = Math.floor(W / 2) - hw;
                  const rw = hw * 2;
                  const ry = 3 - spireH + r;
                  const isSeam = (r % 5 === 4);
                  bRect(x0, fy, rx - 1, ry, rw + 2, 1, OUT);
                  bRect(x0, fy, rx, ry, hw, 1, isSeam ? pal.notch : pal.hi);
                  bRect(x0, fy, Math.floor(W / 2), ry, hw, 1, isSeam ? pal.notch : pal.mid);
                  if (hw >= 4) {
                    bRect(x0, fy, rx, ry, 2, 1, '#b87942');
                    bRect(x0, fy, rx + rw - 2, ry, 2, 1, '#875128');
                  }
                }
                bRect(x0, fy, -4, 3, W + 8, 1, OUT);
                for (let gr = 0; gr < 13; gr++) {
                  const gw = 13 - gr;
                  bRect(x0, fy, 24 - gw - 1, -2 - gr, gw * 2 + 2, 1, OUT);
                  bRect(x0, fy, 24 - gw, -2 - gr, gw * 2, 1, gr >= 10 ? '#9e6234' : '#f5e6c6');
                }
                bBox(x0, fy, 19, -12, 10, 10, '#4a2b18');
                if (litNight) {
                  bGlow(x0, fy, 21, -10, 6, 6, 'rgba(255, 224, 132, 0.98)');
                } else {
                  bRect(x0, fy, 21, -10, 6, 6, '#ffd86b');
                }
                bBox(x0, fy, 22, 3 - spireH - 7, 4, 8, '#ffd45e');

              } else {
                const lxOff = hasL ? 0 : -4;
                const rxOff = hasR ? W : (W + 4);
                const rw = rxOff - lxOff;
                const frontH = (hasB && !hasF) ? 34 : 30;
                const ridgeOffY = 3 - frontH;

                if (!hasB) {
                  const inL = hasL ? 0 : 1;
                  const inR = hasR ? 0 : 1;
                  bBox(x0, fy, lxOff + inL, ridgeOffY - 9, rw - inL - inR, 10, pal.back);
                  bBox(x0, fy, lxOff, ridgeOffY - 3, rw, 6, '#a86634');
                  bRect(x0, fy, lxOff + inL, ridgeOffY - 2, rw - inL - inR, 2, '#d9965b');
                }

                drawShingleSlope(x0, fy, lxOff, ridgeOffY + (hasB ? 0 : 2), rw, frontH, v, !hasF);

                if (!hasL) {
                  bBox(x0, fy, lxOff, ridgeOffY - (hasB ? 0 : 3), 5, frontH + (hasB ? 2 : 5), '#b87942');
                  bRect(x0, fy, lxOff + 1, ridgeOffY - 1, 1, frontH + 1, '#de9e5d');
                }
                if (!hasR) {
                  bBox(x0, fy, rxOff - 5, ridgeOffY - (hasB ? 0 : 3), 5, frontH + (hasB ? 2 : 5), '#8f5529');
                }

                if (v >= 1 && !hasF) {
                  for (let drI = 0; drI < 13; drI++) {
                    const dwI = 14 - drI;
                    bRect(x0, fy, 18 - dwI - 1, -11 - drI, dwI * 2 + 2, 1, OUT);
                    bRect(x0, fy, 18 - dwI, -11 - drI, dwI * 2, 1, drI >= 10 ? '#a86634' : '#f5e6c6');
                  }
                  bBox(x0, fy, 8, -11, 20, 12, '#f5e6c6');
                  bBox(x0, fy, 12, -9, 12, 9, '#4a2b18');
                  if (litNight) {
                    bGlow(x0, fy, 14, -7, 8, 5, 'rgba(255, 224, 132, 0.98)');
                  } else {
                    bRect(x0, fy, 14, -7, 8, 5, '#ffd86b');
                  }
                  bRect(x0, fy, 17, -8, 2, 7, '#4a2b18');
                }
                if (v >= 1 && !hasB) {
                  drawStoneBand(x0, fy, 30, ridgeOffY - 19, 13, 21, bx * 19 + 7, false);
                  bBox(x0, fy, 28, ridgeOffY - 22, 17, 5, '#9da398');
                  bRect(x0, fy, 29, ridgeOffY - 21, 15, 1, '#c2c7bc');
                }
              }
            }

            if (blk.windmill) {
              const hx = 24;
              const hy = -20;
              const bladeLen = 78;
              for (let b = 0; b < 4; b++) {
                const ang = state.windmillAngle + b * (Math.PI * 0.5);
                const ca = Math.cos(ang);
                const sa = Math.sin(ang);
                const pxV = -sa;
                const pyV = ca;
                for (let rad = 4; rad <= bladeLen; rad += 2) {
                  const bxr = Math.round(hx + ca * rad);
                  const byr = Math.round(hy + sa * rad);
                  bRect(x0, fy, bxr - 1, byr - 1, 3, 3, OUT);
                  bRect(x0, fy, bxr, byr, 2, 2, '#8c5329');
                  if (rad >= 14 && rad <= bladeLen - 4) {
                    const isRung = (rad % 12 === 0);
                    for (let sw = 2; sw <= 12; sw += 2) {
                      const sxp = Math.round(bxr + pxV * sw);
                      const syp = Math.round(byr + pyV * sw);
                      const isEdge = (rad <= 15 || rad >= bladeLen - 6 || sw >= 10);
                      bRect(x0, fy, sxp - 1, syp - 1, 3, 3, isEdge ? OUT : (isRung ? '#8c5329' : '#f7efdc'));
                    }
                  }
                }
              }
              bBox(x0, fy, hx - 5, hy - 5, 10, 10, '#8c5329');
              bBox(x0, fy, hx - 3, hy - 3, 6, 6, '#ffd45e');
            }
          }
        }
      }

      function drawHomesteadStruct(ctx, s, camX, camY, time, nightMix, subLayer) {
        const layer = subLayer || 'all';
        const pos = tileToWorldCenter(s.tx, s.ty, s.w, s.h);
        const sx = Math.round(pos.wx - camX);
        const footY = Math.round((-HOME_HALF_PX + (s.ty + s.h) * TILE_PX - 3) - camY);
        const sc = Math.max(1, Math.round(CONFIG.structScale || 1));
        if (sx < -220 * sc || sx > lowW + 220 * sc || footY < -80 * sc || footY > lowH + 260 * sc) return;

        // Encode grass occlusion foot depth accurately per sub-layer so front grass never pokes into terrace/benches
        const depthScreenY = (s.type === 'chair' && layer === 'furniture')
          ? (footY - 12 * sc)
          : ((s.type === 'campfire' && layer === 'benches') ? (footY - 10 * sc) : footY);
        const aStr = footAlpha(depthScreenY);
        const OUT = '#361f1a';

        function sRect(ox, oy, w, h, hex) {
          if (w <= 0 || h <= 0) return;
          fillDepthRect(ctx, sx + ox * sc, footY + oy * sc, w * sc, h * sc, hex, aStr);
        }

        function sBox(ox, oy, w, h, fillHex, outHex) {
          if (w <= 0 || h <= 0) return;
          sRect(ox, oy, w, h, outHex || OUT);
          if (w > 2 && h > 2) sRect(ox + 1, oy + 1, w - 2, h - 2, fillHex);
        }

        function sGlowRect(ox, oy, w, h, rgba) {
          ctx.fillStyle = rgba;
          ctx.fillRect(sx + ox * sc, footY + oy * sc, w * sc, h * sc);
        }

        if (s.type === 'chair') {
          if (layer === 'all' || layer === 'terrace') {
            drawGroundShadow(ctx, sx - 44 * sc, footY - 12 * sc, 88 * sc, 16 * sc, 0.26);

            // Stardew beveled stone terrace slab (flat ground layer — characters stand & sit ON TOP of this!)
            sBox(-40, -7, 80, 7, '#7d8479');
            sBox(-38, -11, 76, 5, '#969c91');
            for (let px = -32; px <= 24; px += 14) sRect(px, -9, 10, 2, '#b3baad');
          }

          if (layer === 'all' || layer === 'furniture') {
            // Honey-oak garden bench with sage cushions & #361f1a crisp outlines (sorts BEHIND seated resident!)
            sBox(-35, -30, 40, 14, '#8c5329');
            sBox(-33, -28, 36, 10, '#6a9c78');
            sRect(-32, -27, 34, 2, '#8bbf99');
            sBox(-36, -19, 42, 6, '#ad6e39');
            sRect(-34, -18, 38, 2, '#8bbf99');
            sBox(-33, -14, 5, 7, '#6e3f1d');
            sBox(0, -14, 5, 7, '#6e3f1d');

            // Round oak tea table + teapot & strawberry shortcake
            sBox(12, -15, 5, 9, '#6e3f1d');
            sBox(24, -15, 5, 9, '#6e3f1d');
            sBox(6, -21, 29, 7, '#a86a35');
            sRect(8, -20, 25, 2, '#d49556');
            sBox(12, -27, 7, 7, '#f7f4eb');
            sBox(21, -26, 7, 6, '#fff2df');
            sRect(23, -27, 3, 2, '#e34f66');

            // Parasol wooden mast pole & terracotta rose pot
            sBox(-2, -64, 5, 53, '#7d4922');
            sBox(-43, -14, 8, 8, '#b85c3b');
            sBox(-44, -18, 10, 5, '#4c8743');
            sRect(-42, -19, 3, 2, '#f26b8a');
            sRect(-38, -18, 3, 2, '#ffcf56');
          }

          if (layer === 'all' || layer === 'canopy') {
            // Overhead scalloped coral/cream Stardew striped parasol canopy!
            for (let r = 0; r < 22; r++) {
              const hw = Math.min(44, 8 + Math.round(r * 1.85));
              const oy = -84 + r;
              sRect(-hw - 1, oy, hw * 2 + 2, 1, OUT);
              for (let x = -hw; x < hw; x += 4) {
                const stripe = Math.floor((x + 48) / 11) % 2 === 0;
                const col = r >= 19
                  ? (stripe ? '#b84c39' : '#d6c6a8')
                  : (stripe ? '#e36d56' : '#faefd9');
                sRect(x, oy, Math.min(4, hw - x), 1, col);
              }
            }
            sRect(-44, -62, 88, 1, OUT);
            sBox(-3, -89, 7, 6, '#b87942');
          }

        } else if (s.type === 'campfire') {
          if (layer === 'all' || layer === 'benches') {
            drawGroundShadow(ctx, sx - 46 * sc, footY - 12 * sc, 26 * sc, 8 * sc, 0.24);
            drawGroundShadow(ctx, sx + 20 * sc, footY - 12 * sc, 26 * sc, 8 * sc, 0.24);

            // Left & right chunky split-log benches (sort BEHIND seated residents!)
            sBox(-45, -20, 24, 8, '#9e6234');
            sRect(-44, -19, 22, 2, '#cc8b52');
            sBox(-42, -13, 6, 6, '#6e3f1d');
            sBox(-28, -13, 6, 6, '#6e3f1d');
            sBox(-37, -21, 10, 8, '#bf493f');
            sRect(-35, -20, 2, 6, '#4c8256');

            sBox(21, -20, 24, 8, '#9e6234');
            sRect(22, -19, 22, 2, '#cc8b52');
            sBox(22, -13, 6, 6, '#6e3f1d');
            sBox(36, -13, 6, 6, '#6e3f1d');
          }

          if (layer === 'all' || layer === 'hearth') {
            drawGroundShadow(ctx, sx - 22 * sc, footY - 10 * sc, 44 * sc, 14 * sc, 0.26);

            // Outlined mossy river-boulder fire ring
            const stones = [[-18, -12], [-10, -15], [0, -16], [10, -15], [16, -11], [-16, -5], [-7, -2], [4, -2], [14, -5]];
            for (let si = 0; si < stones.length; si++) {
              const st = stones[si];
              sBox(st[0] - 5, st[1] - 4, 11, 8, si % 2 === 0 ? '#858c82' : '#969c91');
              sRect(st[0] - 4, st[1] - 3, 9, 2, '#b5bcb0');
            }
            sBox(-11, -11, 22, 5, '#6e3f1d');
            sBox(-8, -14, 16, 5, '#875128');

            // Iron tripod & simmering cauldron
            for (let tr = 0; tr < 34; tr++) {
              const off = Math.round(tr * 0.42);
              sRect(8 - off, -45 + tr, 3, 2, OUT);
              sRect(9 - off, -45 + tr, 1, 2, '#8c5329');
              sRect(10 + off, -45 + tr, 3, 2, OUT);
            }
            sRect(9, -40, 2, 10, '#363b42');
            sBox(3, -31, 14, 11, '#363b42');
            sRect(5, -29, 3, 6, '#565e69');
            sGlowRect(6, -30, 8, 2, 'rgba(248, 192, 88, 0.96)');

            const f1 = Math.round(Math.sin(time * 13.0 + s.id) * 3.0);
            const f2 = Math.round(Math.cos(time * 17.5 + s.id * 2.1) * 2.5);
            sGlowRect(-9, -16, 18, 8, 'rgba(242, 108, 38, 1.0)');
            sGlowRect(-6 + Math.round(f2 * 0.4), -26 - Math.abs(f1), 12, 12 + Math.abs(f1), 'rgba(255, 186, 58, 1.0)');
            sGlowRect(-3 + Math.round(f1 * 0.4), -22 - Math.abs(f2), 6, 8 + Math.abs(f2), 'rgba(255, 246, 186, 1.0)');
          }

        } else if (s.type === 'lantern') {
          drawGroundShadow(ctx, sx - 12 * sc, footY - 5 * sc, 24 * sc, 8 * sc, 0.26);

          sBox(-9, -8, 18, 8, '#7d8479');
          sBox(-7, -12, 14, 5, '#9da398');
          sBox(-3, -88, 7, 77, '#875128');
          sRect(-2, -87, 2, 75, '#b87942');
          sBox(-5, -91, 11, 4, '#a86a35');

          sBox(-16, -77, 14, 4, '#3a3e45');
          sBox(-19, -71, 10, 6, '#a85838');
          sBox(-20, -74, 12, 4, '#4c8743');
          sRect(-18, -75, 3, 2, '#f26b8a');
          sRect(-13, -75, 3, 2, '#ffcf56');

          sBox(3, -84, 18, 4, '#3a3e45');
          sBox(11, -78, 12, 4, '#464b54');
          sBox(12, -75, 10, 13, '#ffcf63');
          sGlowRect(13, -74, 8, 11, 'rgba(255, 224, 118, 1.0)');
          sGlowRect(15, -72, 4, 7, 'rgba(255, 252, 220, 1.0)');
          sBox(12, -63, 10, 3, '#464b54');

        } else if (isTreeType(s.type)) {
          renderTreeSprite(ctx, s, sx, footY, sc, time, aStr);
        }
      }


      // =====================================================================
      // LOSSLESS 1.5-HEAD Q-CHIBI ARTICULATED SPRITE RENDERER (DATA-DRIVEN)
      // Strict 1:1 integer pixel grid — zero fractional scaling, zero mixels
      // =====================================================================
      function renderChibiArticulated(ctx, sprite, actor, cxInt, cyInt, scInt, time, blink, alphaStr) {
        if (!sprite) return;
        const anim = (actor.profile && actor.profile.anim) || {};
        const vfx = (actor.profile && actor.profile.vfx) || {};
        const sitting = actor.pose === 'sit_chair' || actor.pose === 'sit_fire' || actor.pose === 'sit_indoor';
        const isBack = !sitting && Boolean(actor.facingUp);
        const gait = sitting ? 0 : (actor.gait || 0);
        const wp = actor.walkPhase || 0;
        const idleT = time * 2.4 + (anim.idlePhase || 0);

        // NO left-right mirror flipping (strictly un-mirrored front/sit sprite for left/right/down, and dedicated back sprite for up!)
        const strideSin = Math.sin(wp);
        const strideCos = Math.cos(wp);
        const strideHop = sitting ? 0 : Math.round(Math.abs(strideSin) * 3.2 * gait);
        const jumpZ = Math.round(actor.z || 0);
        const squash = Math.round((actor.landSquash || 0) * 2.0);
        const sitDrop = sitting ? 2 : 0;

        // Action / Emote arm & posture modifiers
        const slashing = actor.slashTimer > 0;
        const slashProg = slashing ? (1.0 - actor.slashTimer / 0.34) : 0;
        const emoting = (actor.emoteTimer || 0) > 0;

        // Subtle head/torso lean into movement + side-to-side chibi waddle (no horizontal flip!)
        const velLean = sitting ? 0 : Math.max(-1.6, Math.min(1.6, ((actor.vx || 0) / 80) * 1.3));
        const waddle = sitting ? Math.sin(idleT * 0.7) * 0.35 : (strideSin * 1.05 * gait);
        const slashLean = slashing ? (Math.sin(slashProg * Math.PI) * 1.8) : 0;

        const torsoDx = Math.round((velLean + waddle + slashLean) * 0.55);
        const headDx  = Math.round(velLean + waddle + slashLean);

        const idleBreathe = Math.sin(idleT) > 0.35 ? -1 : 0;
        const baseLift = -(strideHop + jumpZ) + sitDrop;
        const torsoDy = baseLift + squash + (gait < 0.15 ? idleBreathe : 0);
        const headDy  = torsoDy + (squash > 0 ? 1 : 0);

        // Lagged secondary follow-through on hat/ahoge & droopy fin-ears/curls (clamped >= 0 so zero 1px seam gap opens!)
        const hatLagY = Math.max(0, Math.round(Math.sin(wp * 2.0 - 0.7) * 1.1 * gait) + (squash > 0 ? 1 : 0));
        const earFlopY = Math.round(Math.sin(wp * 2.0 - 1.05) * 1.2 * gait + Math.sin(idleT - 0.8) * 0.6);
        const skirtSwayX = sitting ? 0 : Math.round(-strideSin * 1.0 * gait);

        // Counter-phase vertical arm swing (zero outward X split so shoulder seams stay 100% watertight!)
        let armLDy = sitting ? 0 : Math.round(strideSin * 2.0 * gait);
        let armRDy = sitting ? 0 : Math.round(-strideSin * 2.0 * gait);
        let armLDx = 0;
        let armRDx = 0;

        if (slashing) {
          const sweep = Math.round(Math.sin(slashProg * Math.PI) * -4.0);
          armRDy += sweep;
          armLDy += 1;
        } else if (emoting) {
          armRDy += -3 + Math.round(Math.sin(time * 22.0) * 1.5);
          armLDy += -1 - Math.round(Math.sin(time * 22.0) * 1.1);
        }

        // Dedicated sitting sprite gentle foot tap OR lively walking foot trajectory!
        let legLDx = 0, legLDy = 0, legRDx = 0, legRDy = 0;
        if (sitting) {
          const tap = Math.sin(time * 3.4 + (anim.tapPhase || 0));
          legLDy = tap > 0.55 ? -1 : 0;
          legRDy = tap < -0.55 ? -1 : 0;
        } else if (jumpZ > 2 && slashing) {
          legLDy = -2; legRDy = -1;
          legLDx = -1; legRDx = 1;
        } else if (isBack) {
          // Upward walk: crisp alternating vertical foot lift seen from behind!
          legLDx = Math.round(strideCos * 0.8 * gait);
          legLDy = Math.round(Math.min(0, -strideSin * 3.6 * gait));
          legRDx = Math.round(-strideCos * 0.8 * gait);
          legRDy = Math.round(Math.min(0, strideSin * 3.6 * gait));
        } else {
          legLDx = Math.round(strideCos * 2.2 * gait);
          legLDy = Math.round(Math.min(0, -strideSin * 3.6 * gait));
          legRDx = Math.round(-strideCos * 2.2 * gait);
          legRDy = Math.round(Math.min(0, strideSin * 3.6 * gait));
        }

        const W = sprite.w;
        const H = sprite.h;
        const midX = Number.isFinite(sprite.anchorX) ? sprite.anchorX : Math.floor(W * 0.5);
        const spans = (blink && sprite.blink) ? sprite.blink : sprite.open;
        const pal = sprite.pal;
        const tailFreq = gait > 0.2 ? 10.5 : 3.4;

        for (let i = 0; i < spans.length; i++) {
          const sp = spans[i];
          const r = sp[0];
          const c = sp[1];
          const len = sp[2];
          const hex = pal[sp[3]];
          const part = sp[4];

          let dxLocal = 0;
          let dy = torsoDy;

          if (part === 0) {
            dxLocal = headDx;
            dy = headDy;
          } else if (part === 1) {
            dxLocal = headDx;
            dy = headDy + hatLagY;
          } else if (part === 2 || part === 3) {
            dxLocal = headDx;
            dy = headDy + earFlopY;
          } else if (part === 4) {
            dxLocal = torsoDx + (r >= 37 ? skirtSwayX : 0);
            dy = torsoDy;
          } else if (part === 5) {
            dxLocal = torsoDx + armLDx;
            dy = torsoDy + armLDy;
          } else if (part === 6) {
            dxLocal = torsoDx + armRDx;
            dy = torsoDy + armRDy;
          } else if (part === 7) {
            dxLocal = (sitting ? torsoDx : 0) + legLDx;
            dy = (sitting ? torsoDy : -jumpZ) + legLDy;
          } else if (part === 8) {
            dxLocal = (sitting ? torsoDx : 0) + legRDx;
            dy = (sitting ? torsoDy : -jumpZ) + legRDy;
          } else if (part === 9) {
            const distFromBase = Math.max(0, c - (midX + 4));
            const amp = sitting ? (0.55 + distFromBase * 0.11) : (0.95 + distFromBase * 0.16);
            const wave = Math.sin(time * tailFreq - distFromBase * 0.36) * amp;
            dxLocal = torsoDx;
            dy = torsoDy + Math.round(wave);
          }

          const ly = (r - H) + dy;
          const ox = (c - midX) + dxLocal;
          const spanW = len * scInt;
          fillDepthRect(ctx, cxInt + ox * scInt, cyInt + ly * scInt, spanW, scInt, hex, alphaStr);
        }

        // Draw cute pixel Speech/Emote Bubble above head when greeting or petted!
        if (emoting) {
          const pop = Math.min(1.0, (1.25 - Math.abs(actor.emoteTimer - 0.625) * 2.0) * 3.0);
          if (pop > 0.15) {
            const bx = cxInt + 8 * scInt;
            const by = cyInt - (H + 9 + jumpZ) * scInt + Math.round(Math.sin(time * 10.0) * 1.5);
            ctx.fillStyle = 'rgba(255, 252, 242, 1.0)';
            ctx.fillRect(bx - 5, by - 5, 11, 9);
            ctx.fillRect(bx - 4, by - 6, 9, 11);
            ctx.fillRect(bx - 1, by + 5, 2, 2);
            drawCharacterBubbleIcon(ctx, bx, by, vfx);
          }
        }
      }

      function drawRanger(ctx, sx, sy, p, time) {
        const sxInt = Math.round(sx);
        const syInt = Math.round(sy);
        const aStr = footAlpha(syInt);
        const sc = Math.max(1, Math.round(CONFIG.charScale || 1));
        const anim = (p.profile && p.profile.anim) || {};
        const vfx = (p.profile && p.profile.vfx) || {};
        const blinkOffset = Number.isFinite(anim.blinkOffset) ? anim.blinkOffset : 0.4;
        const blinkPeriod = Number.isFinite(anim.blinkPeriod) ? anim.blinkPeriod : 3.9;
        const blink = ((time + blinkOffset) % blinkPeriod) > (blinkPeriod - 0.14);

        // Dynamic ground contact shadow shrinks as character hops/leaps into the air!
        const airLift = (p.z || 0) + ((p.pose === 'stand') ? Math.abs(Math.sin(p.walkPhase || 0)) * 3.2 * (p.gait || 0) : 0);
        const shadowScale = Math.max(0.55, 1.0 - airLift * 0.032);
        const shW = Math.round(22 * sc * shadowScale);
        const shH = Math.max(2, Math.round(5 * sc * shadowScale));
        drawGroundShadow(ctx, sxInt - Math.floor(shW * 0.5), syInt - Math.floor(shH * 0.6), shW, shH, 0.26);

        const chosenSprite = charRegistry.selectSprite(p);
        renderChibiArticulated(ctx, chosenSprite, p, sxInt, syInt, sc, time, blink, aStr);

        // Sweeping Tapered Crescent Ribbon + Held Pixel Wand during Wave/Slash!
        if (p.slashTimer > 0) {
          const prog = 1.0 - p.slashTimer / 0.34;
          const baseAng = p.slashAngle;
          const sweepCenter = baseAng + (prog - 0.5) * 2.1;
          const liftY = syInt - (18 + Math.round(p.z || 0)) * sc;
          const tipCol = vfx.wandTip || 'rgba(98, 224, 72, 1.0)';
          const ribCore = vfx.ribbonCore || 'rgba(255, 250, 212, 1.0)';
          const ribPrim = vfx.ribbonPrimary || 'rgba(108, 230, 84, 1.0)';
          const ribSec = vfx.ribbonSecondary || 'rgba(255, 182, 98, 1.0)';

          // Held pixel wand extending toward sweepCenter
          for (let d = 5; d <= 13; d += 2) {
            const wx = Math.round(sxInt + Math.cos(sweepCenter) * d * sc);
            const wy = Math.round(liftY + Math.sin(sweepCenter) * d * 0.72 * sc);
            ctx.fillStyle = d < 11 ? 'rgba(138, 94, 56, 1.0)' : tipCol;
            ctx.fillRect(wx, wy, 2 * sc, 2 * sc);
          }

          // Tapered glowing crescent ribbon trail
          const arcSpan = 1.65;
          for (let i = -9; i <= 9; i++) {
            const frac = i / 9;
            const ang = baseAng + frac * arcSpan * (prog < 0.55 ? 1 : -1) + (prog - 0.5) * 0.6;
            const r = (22 + (1.0 - Math.abs(frac)) * 7.0) * sc;
            const px = Math.round(sxInt + Math.cos(ang) * r);
            const py = Math.round(liftY + Math.sin(ang) * r * 0.68);
            const thick = Math.abs(i) <= 3 ? 3 : (Math.abs(i) <= 6 ? 2 : 1);
            ctx.fillStyle = Math.abs(i) <= 2
              ? ribCore
              : (i % 2 === 0 ? ribPrim : ribSec);
            ctx.fillRect(px, py, thick, thick);
          }
        }
      }

      function drawCritter(ctx, c, camX, camY, time) {
        const sx = Math.round(c.x - camX);
        const sy = Math.round(c.y - camY);
        if (sx < -28 || sx > lowW + 28 || sy < -28 || sy > lowH + 28) return;

        const aStr = footAlpha(sy);
        const moving = Math.hypot(c.vx, c.vy) > 2;
        const hop = moving ? Math.round(Math.abs(Math.sin(c.hopPhase)) * -3) : 0;

        if (c.kind === 0) {
          drawGroundShadow(ctx, sx - 8, sy - 2, 16, 4, 0.22);
          fillDepthRect(ctx, sx - 5, sy - 4, 2, 4, '#2d2724', aStr);
          fillDepthRect(ctx, sx + 3, sy - 4, 2, 4, '#2d2724', aStr);
          fillDepthRect(ctx, sx - 7, sy - 13 + hop, 14, 10, '#e5e2cf', aStr);
          fillDepthRect(ctx, sx - 5, sy - 15 + hop, 10, 8, '#f5f3e4', aStr);
          const hx = c.facing > 0 ? sx + 5 : sx - 9;
          fillDepthRect(ctx, hx, sy - 12 + hop, 5, 5, '#3b332f', aStr);
        } else if (c.kind === 1) {
          drawGroundShadow(ctx, sx - 6, sy - 2, 12, 4, 0.22);
          const squash = hop < 0 ? 1 : 0;
          fillDepthRect(ctx, sx - 6 + squash, sy - 9 + hop, 12 - squash * 2, 8 - squash, '#569878', aStr);
          fillDepthRect(ctx, sx - 5 + squash, sy - 11 + hop, 10 - squash * 2, 6, '#79be96', aStr);
          fillDepthRect(ctx, sx - 3, sy - 9 + hop, 3, 2, '#d8f5df', aStr);
        } else {
          const fy = sy - 14 + Math.round(Math.sin(time * 3.8 + c.hopPhase) * 3.0);
          drawGroundShadow(ctx, sx - 3, sy - 1, 6, 3, 0.16);
          ctx.fillStyle = 'rgba(238, 214, 112, 1.0)';
          ctx.fillRect(sx - 3, fy - 3, 6, 6);
          ctx.fillStyle = 'rgba(255, 250, 218, 1.0)';
          ctx.fillRect(sx - 1, fy - 1, 3, 3);
        }
      }

      // =========================================================================
      // 11. REAL-TIME CLOCK, POMODORO TIMER & SIMULATION LOOP
      // =========================================================================
      let currentDuskMix = 0.0;
      let currentNightMix = 0.0;
      let clockCheckAccum = 1.0;

      function updateAtmosphereAndClock(dt) {
        clockCheckAccum += dt;
        if (clockCheckAccum >= 1.0) {
          clockCheckAccum = 0;
          const now = new Date();
          const fracH = now.getHours() + now.getMinutes() / 60;
          if (CONFIG.lightPreset === -1) {
            let dMix = 0.0;
            let nMix = 0.0;
            if (fracH >= 5.0 && fracH < 7.5) {
              const t = (fracH - 5.0) / 2.5;
              nMix = Math.max(0, 1.0 - t * 1.5);
              dMix = Math.sin(t * Math.PI) * 0.65;
            } else if (fracH >= 7.5 && fracH < 16.5) {
              dMix = 0.0;
              nMix = 0.0;
            } else if (fracH >= 16.5 && fracH < 19.25) {
              const t = (fracH - 16.5) / 2.75;
              dMix = Math.sin(t * Math.PI);
              nMix = Math.max(0, (t - 0.55) / 0.45);
            } else {
              dMix = 0.0;
              nMix = 1.0;
            }
            currentDuskMix = dMix;
            currentNightMix = nMix;
          } else if (CONFIG.lightPreset === 0) {
            currentDuskMix = 0.0;
            currentNightMix = 0.0;
          } else if (CONFIG.lightPreset === 1) {
            currentDuskMix = 1.0;
            currentNightMix = 0.0;
          } else {
            currentDuskMix = 0.0;
            currentNightMix = 1.0;
          }
        }
      }

      function isSpotTakenBy(tx, ty, excludeActor) {
        const tol = 13.5 * Math.max(1, Math.round(CONFIG.structScale || 1));
        for (let i = 0; i < residents.length; i++) {
          const other = residents[i];
          if (other === excludeActor) continue;
          if (Math.hypot(other.x - tx, other.y - ty) < tol) return true;
          if (other.targetX !== null && Math.hypot(other.targetX - tx, other.targetY - ty) < tol) return true;
        }
        return false;
      }

      // =========================================================================
      // SOLID 2.5D ENTITY & ARCHITECTURE COLLISION ENGINE (Wall-Sliding + Push)
      // =========================================================================
      function buildWorldColliders() {
        const sc = Math.max(1, Math.round(CONFIG.structScale || 1));
        const boxes = [];

        // 1. Modular House Block 1F Footprints
        for (let i = 0; i < state.blockCols.length; i++) {
          const col = state.blockCols[i];
          if (!col.stack || col.stack.length === 0) continue;
          const xLeft = -HOME_HALF_PX + col.bx * TILE_PX - (sc - 1) * 24;
          const footY = -HOME_HALF_PX + (col.by + 1) * TILE_PX - 3;
          const b0 = col.stack[0];
          const isPorch = (b0.type === 'blk_porch');
          boxes.push({
            minX: xLeft + 1 * sc,
            maxX: xLeft + (BLK_W_PX - 1) * sc,
            minY: footY - (BLK_D_PX - 1) * sc,
            maxY: isPorch ? (footY - 2 * sc) : footY,
            treeRef: null
          });
        }

        // 2. Trees (Trunk & Roots only — canopy stays walkable behind!) & Yard Props
        for (let i = 0; i < state.structures.length; i++) {
          const s = state.structures[i];
          const pos = tileToWorldCenter(s.tx, s.ty, s.w, s.h);
          const footY = -HOME_HALF_PX + (s.ty + s.h) * TILE_PX - 3;

          if (isTreeType(s.type)) {
            const halfW = (s.type === 'tree' ? 17 : (s.type === 'apple' ? 13 : 11)) * sc;
            const depthH = (s.type === 'tree' ? 14 : 11) * sc;
            boxes.push({
              minX: pos.wx - halfW,
              maxX: pos.wx + halfW,
              minY: footY - depthH,
              maxY: footY - 1 * sc,
              treeRef: s
            });
          } else if (s.type === 'campfire') {
            // Central boulder hearth & stew tripod
            boxes.push({
              minX: pos.wx - 19 * sc,
              maxX: pos.wx + 19 * sc,
              minY: footY - 18 * sc,
              maxY: footY - 2 * sc,
              treeRef: null
            });
            // Unified continuous bench span across hearth (zero V-notch crack between benches and stones!)
            boxes.push({
              minX: pos.wx - 42 * sc,
              maxX: pos.wx + 42 * sc,
              minY: footY - 19 * sc,
              maxY: footY - 15 * sc,
              treeRef: null,
              isSeatFurniture: true
            });
          } else if (s.type === 'chair') {
            // Unified continuous patio set (bench + parasol pole + tea table as ONE smooth rectangle — zero V-notch!)
            boxes.push({
              minX: pos.wx - 32 * sc,
              maxX: pos.wx + 31 * sc,
              minY: footY - 24 * sc,
              maxY: footY - 16 * sc,
              treeRef: null,
              isSeatFurniture: true
            });
          } else if (s.type === 'lantern') {
            boxes.push({
              minX: pos.wx - 8 * sc,
              maxX: pos.wx + 8 * sc,
              minY: footY - 11 * sc,
              maxY: footY - 1 * sc,
              treeRef: null
            });
          }
        }
        return boxes;
      }

      function getActiveSceneColliders() {
        return state.sceneMode === 'indoor' ? buildIndoorColliders() : buildWorldColliders();
      }

      function isPointBlocked(wx, wy, radius, boxes) {
        const list = boxes || getActiveSceneColliders();
        const cx = wx;
        const cy = wy - 2;
        for (let i = 0; i < list.length; i++) {
          const b = list[i];
          const qx = Math.max(b.minX, Math.min(b.maxX, cx));
          const qy = Math.max(b.minY, Math.min(b.maxY, cy));
          const dx = cx - qx;
          const dy = cy - qy;
          if (dx * dx + dy * dy < radius * radius) return true;
        }
        return false;
      }

      function clampTargetOutsideColliders(wx, wy, radius, preferFromX, preferFromY) {
        const boxes = getActiveSceneColliders();
        const minBx = state.sceneMode === 'indoor' ? (-INDOOR_HALF_W + 8) : (-HOME_HALF_PX + 36);
        const maxBx = state.sceneMode === 'indoor' ? ( INDOOR_HALF_W - 8) : ( HOME_HALF_PX - 36);
        const minBy = state.sceneMode === 'indoor' ? (INDOOR_MIN_Y + 4)    : (-HOME_HALF_PX + 36);
        const maxBy = state.sceneMode === 'indoor' ? (INDOOR_MAX_Y + 2)    : ( HOME_HALF_PX - 36);
        let cx = Math.max(minBx, Math.min(maxBx, wx));
        let cy = Math.max(minBy, Math.min(maxBy, wy - 2));
        const r = (radius || 7.0) + 1.2;

        for (let pass = 0; pass < 4; pass++) {
          for (let i = 0; i < boxes.length; i++) {
            const b = boxes[i];
            if (cx < b.minX - r || cx > b.maxX + r || cy < b.minY - r || cy > b.maxY + r) continue;
            const qx = Math.max(b.minX, Math.min(b.maxX, cx));
            const qy = Math.max(b.minY, Math.min(b.maxY, cy));
            const dx = cx - qx;
            const dy = cy - qy;
            const d2 = dx * dx + dy * dy;
            if (d2 > 0.0001 && d2 < r * r) {
              const d = Math.sqrt(d2);
              cx += (dx / d) * (r - d);
              cy += (dy / d) * (r - d);
            } else if (d2 <= 0.0001) {
              const penL = (cx - b.minX) + r;
              const penR = (b.maxX - cx) + r;
              const penT = (cy - b.minY) + r;
              const penB = (b.maxY - cy) + r;
              const m = Math.min(penB, penL, penR, penT);
              if (m === penB) cy = b.maxY + r;
              else if (m === penL) cx = b.minX - r;
              else if (m === penR) cx = b.maxX + r;
              else cy = b.minY - r;
            }
          }
          cx = Math.max(minBx, Math.min(maxBx, cx));
          cy = Math.max(minBy, Math.min(maxBy, cy));
        }

        // Multi-block escape: if still inside adjacent house blocks, ring-search nearest clear spot
        if (isPointBlocked(cx, cy + 2, r * 0.92, boxes)) {
          const origX = Math.max(minBx, Math.min(maxBx, wx));
          const origY = Math.max(minBy + 2, Math.min(maxBy + 2, wy));
          const hasPref = Number.isFinite(preferFromX) && Number.isFinite(preferFromY);
          let bestX = cx;
          let bestY = cy + 2;
          let bestScore = Infinity;
          for (let dist = 8; dist <= 136; dist += 8) {
            const steps = dist <= 32 ? 16 : 24;
            for (let k = 0; k < steps; k++) {
              const ang = (k / steps) * Math.PI * 2;
              const tx = Math.max(minBx, Math.min(maxBx, origX + Math.cos(ang) * dist));
              const ty = Math.max(minBy + 2, Math.min(maxBy + 2, origY + Math.sin(ang) * dist));
              if (!isPointBlocked(tx, ty, r * 0.92, boxes)) {
                let score = Math.hypot(tx - origX, ty - origY);
                if (hasPref) {
                  score += Math.hypot(tx - preferFromX, ty - preferFromY) * 0.08;
                }
                if (score < bestScore) {
                  bestScore = score;
                  bestX = tx;
                  bestY = ty;
                }
              }
            }
            if (bestScore < Infinity) break;
          }
          return { wx: bestX, wy: bestY };
        }
        return { wx: cx, wy: cy + 2 };
      }

      // =========================================================================
      // 2.5D BINARY-HEAP A* NAVIGATION + CAPSULE LINE-OF-SIGHT STRING PULLING
      // =========================================================================
      function hasCapsuleLOS(x0, y0, x1, y1, clearR, seatClearR, boxes, seatGoalX, seatGoalY, avoidActor) {
        const segLen = Math.hypot(x1 - x0, y1 - y0);
        if (segLen < 0.5) return true;
        const steps = Math.max(2, Math.ceil(segLen / 3.5));
        const scChar = Math.max(1, Math.round(CONFIG.charScale || 1));

        for (let s = 1; s <= steps; s++) {
          const t = s / steps;
          const px = x0 + (x1 - x0) * t;
          const py = y0 + (y1 - y0) * t;
          const cy = py - 2;

          for (let i = 0; i < boxes.length; i++) {
            const b = boxes[i];
            if (b.isSeatFurniture && seatGoalX !== null &&
                Math.hypot(px - seatGoalX, py - seatGoalY) < 11 && cy >= b.minY - 1.5) {
              continue;
            }
            const r = b.isSeatFurniture ? seatClearR : clearR;
            if (px < b.minX - r || px > b.maxX + r || cy < b.minY - r || cy > b.maxY + r) continue;
            const qx = Math.max(b.minX, Math.min(b.maxX, px));
            const qy = Math.max(b.minY, Math.min(b.maxY, cy));
            const dx = px - qx;
            const dy = cy - qy;
            if (dx * dx + dy * dy < r * r) return false;
          }

          if (avoidActor) {
            for (let ri = 0; ri < residents.length; ri++) {
              const o = residents[ri];
              if (o === avoidActor) continue;
              if (Math.hypot(x0 - o.x, y0 - o.y) < 15 || Math.hypot(x1 - o.x, y1 - o.y) < 15) continue;
              if (Math.hypot(px - o.x, (py - o.y) * 1.15) < 11.0 * scChar) return false;
            }
          }
        }
        return true;
      }

      function computeSmoothPath(actor, startX, startY, rawGoalX, rawGoalY, isSeatGoal) {
        const scChar = Math.max(1, Math.round(CONFIG.charScale || 1));
        const resRadius = 6.8 * scChar;
        const boxes = getActiveSceneColliders();

        let minX, maxX, minY, maxY, cell;
        if (state.sceneMode === 'indoor') {
          minX = -INDOOR_HALF_W + 6;
          maxX =  INDOOR_HALF_W - 6;
          minY = INDOOR_MIN_Y + 4;
          maxY = INDOOR_MAX_Y + 2;
          cell = 4;
        } else {
          const bound = HOME_HALF_PX - 36;
          rawGoalX = Math.max(-bound, Math.min(bound, rawGoalX));
          rawGoalY = Math.max(-bound, Math.min(bound, rawGoalY));
          minX = Math.max(-bound, Math.floor((Math.min(startX, rawGoalX, -260) - 160) / 8) * 8);
          maxX = Math.min( bound, Math.ceil( (Math.max(startX, rawGoalX,  260) + 160) / 8) * 8);
          minY = Math.max(-bound, Math.floor((Math.min(startY, rawGoalY, -240) - 160) / 8) * 8);
          maxY = Math.min( bound, Math.ceil( (Math.max(startY, rawGoalY,  180) + 160) / 8) * 8);
          const span = Math.max(maxX - minX, maxY - minY);
          cell = span > 1400 ? 12 : 8;
        }

        let searchGoalX = Math.max(minX, Math.min(maxX, rawGoalX));
        let searchGoalY = Math.max(minY, Math.min(maxY, rawGoalY));
        let appendFinalSeat = null;

        // If targeting a chair/bench cushion, stage right in front of the backrest first so approaching from behind never snags!
        if (isSeatGoal) {
          for (let i = 0; i < boxes.length; i++) {
            const b = boxes[i];
            if (!b.isSeatFurniture) continue;
            if (rawGoalX >= b.minX - 8 && rawGoalX <= b.maxX + 8 &&
                (rawGoalY - 2) >= b.minY - 3 && (rawGoalY - 2) <= b.maxY + 12) {
              const stageY = Math.min(maxY, Math.max(rawGoalY, b.maxY + 2 + resRadius + 2.6));
              if (!isPointBlocked(rawGoalX, stageY, resRadius * 0.9, boxes) &&
                  (startY < rawGoalY - 3 || Math.hypot(startX - rawGoalX, startY - rawGoalY) > 10)) {
                searchGoalX = rawGoalX;
                searchGoalY = stageY;
                if (Math.abs(stageY - rawGoalY) > 0.4) {
                  appendFinalSeat = { x: rawGoalX, y: rawGoalY };
                }
              }
              break;
            }
          }
        }

        // Fast direct capsule LOS short-circuit for open ground clicks
        const losR = resRadius + 2.0;
        const losSeatR = Math.min(resRadius, 5.0) + 1.8;
        if (!isPointBlocked(searchGoalX, searchGoalY, resRadius + 0.8, boxes) &&
            hasCapsuleLOS(
              startX, startY, searchGoalX, searchGoalY,
              losR, losSeatR, boxes,
              isSeatGoal ? rawGoalX : null, isSeatGoal ? rawGoalY : null,
              actor
            )) {
          const wps = [{ x: searchGoalX, y: searchGoalY }];
          if (appendFinalSeat) {
            wps.push(appendFinalSeat);
            return { goalX: appendFinalSeat.x, goalY: appendFinalSeat.y, waypoints: wps };
          }
          return { goalX: searchGoalX, goalY: searchGoalY, waypoints: wps };
        }

        const cols = Math.max(4, Math.floor((maxX - minX) / cell) + 1);
        const rows = Math.max(4, Math.floor((maxY - minY) / cell) + 1);
        const total = cols * rows;
        const blocked = new Uint8Array(total);
        const penalty = new Float32Array(total);

        const hardR = resRadius + 0.85;
        const seatHardR = Math.min(resRadius, 5.0) + 0.55;
        const softPad = 6.0;

        for (let i = 0; i < boxes.length; i++) {
          const b = boxes[i];
          const hr = b.isSeatFurniture ? seatHardR : hardR;
          const sr = hr + softPad;
          const ix0 = Math.max(0, Math.floor((b.minX - sr - minX) / cell));
          const ix1 = Math.min(cols - 1, Math.ceil((b.maxX + sr - minX) / cell));
          const iy0 = Math.max(0, Math.floor((b.minY + 2 - sr - minY) / cell));
          const iy1 = Math.min(rows - 1, Math.ceil((b.maxY + 2 + sr - minY) / cell));

          for (let iy = iy0; iy <= iy1; iy++) {
            const cy = (minY + iy * cell) - 2;
            const wy = cy + 2;
            const rowOff = iy * cols;
            const qy = Math.max(b.minY, Math.min(b.maxY, cy));
            const dy = cy - qy;
            const dy2 = dy * dy;
            for (let ix = ix0; ix <= ix1; ix++) {
              const wx = minX + ix * cell;
              if (b.isSeatFurniture && isSeatGoal && !appendFinalSeat &&
                  Math.hypot(wx - rawGoalX, wy - rawGoalY) < 9 && cy >= b.minY - 1.5) {
                continue;
              }
              const qx = Math.max(b.minX, Math.min(b.maxX, wx));
              const dx = wx - qx;
              const d2 = dx * dx + dy2;
              const idx = rowOff + ix;
              if (d2 < hr * hr) {
                blocked[idx] = 1;
              } else if (d2 < sr * sr) {
                const pen = (1.0 - (Math.sqrt(d2) - hr) / softPad) * 0.88;
                if (pen > penalty[idx]) penalty[idx] = pen;
              }
            }
          }
        }

        // Immovable seated companions block their cushion footprint; standing companions add soft avoidance halo
        if (actor) {
          const avoidR = 16.0 * scChar;
          const seatedBlockR = 10.8 * scChar;
          for (let ri = 0; ri < residents.length; ri++) {
            const o = residents[ri];
            if (o === actor) continue;
            const oSeated = o.pose !== 'stand';
            const ix0 = Math.max(0, Math.floor((o.x - avoidR - minX) / cell));
            const ix1 = Math.min(cols - 1, Math.ceil((o.x + avoidR - minX) / cell));
            const iy0 = Math.max(0, Math.floor((o.y - avoidR - minY) / cell));
            const iy1 = Math.min(rows - 1, Math.ceil((o.y + avoidR - minY) / cell));
            for (let iy = iy0; iy <= iy1; iy++) {
              const wy = minY + iy * cell;
              const rowOff = iy * cols;
              for (let ix = ix0; ix <= ix1; ix++) {
                const wx = minX + ix * cell;
                const d = Math.hypot(wx - o.x, (wy - o.y) * 1.2);
                if (oSeated && d < seatedBlockR) {
                  blocked[rowOff + ix] = 1;
                } else if (d < avoidR) {
                  penalty[rowOff + ix] += (1.0 - d / avoidR) * 3.0;
                }
              }
            }
          }
        }

        const clampCellX = (wx) => Math.max(0, Math.min(cols - 1, Math.round((wx - minX) / cell)));
        const clampCellY = (wy) => Math.max(0, Math.min(rows - 1, Math.round((wy - minY) / cell)));

        function findNearestUnblockedCell(cx0, cy0, origWX, origWY, biasWX, biasWY, maxRing) {
          if (!blocked[cy0 * cols + cx0]) return cy0 * cols + cx0;
          const hasBias = Number.isFinite(biasWX) && Number.isFinite(biasWY);
          let bestIdx = -1;
          let bestScore = Infinity;
          for (let r = 1; r <= maxRing; r++) {
            const xMin = Math.max(0, cx0 - r);
            const xMax = Math.min(cols - 1, cx0 + r);
            const yMin = Math.max(0, cy0 - r);
            const yMax = Math.min(rows - 1, cy0 + r);
            for (let iy = yMin; iy <= yMax; iy++) {
              for (let ix = xMin; ix <= xMax; ix++) {
                if (ix !== cx0 - r && ix !== cx0 + r && iy !== cy0 - r && iy !== cy0 + r) continue;
                const idx = iy * cols + ix;
                if (blocked[idx]) continue;
                const wx = minX + ix * cell;
                const wy = minY + iy * cell;
                let sc = Math.hypot(wx - origWX, wy - origWY) + penalty[idx] * 2.5;
                if (hasBias) {
                  sc += Math.hypot(wx - biasWX, wy - biasWY) * 0.07;
                }
                if (sc < bestScore) {
                  bestScore = sc;
                  bestIdx = idx;
                }
              }
            }
            if (bestIdx >= 0 && r >= 2) break;
          }
          return bestIdx;
        }

        const sCellX = clampCellX(startX);
        const sCellY = clampCellY(startY);
        const gCellX = clampCellX(searchGoalX);
        const gCellY = clampCellY(searchGoalY);

        const startIdx = findNearestUnblockedCell(sCellX, sCellY, startX, startY, searchGoalX, searchGoalY, 8);
        const goalIdx = findNearestUnblockedCell(gCellX, gCellY, searchGoalX, searchGoalY, startX, startY, 26);

        if (startIdx < 0 || goalIdx < 0) {
          const fb = clampTargetOutsideColliders(searchGoalX, searchGoalY, resRadius, startX, startY);
          return { goalX: fb.wx, goalY: fb.wy, waypoints: [{ x: fb.wx, y: fb.wy }] };
        }

        const goalCX = goalIdx % cols;
        const goalCY = (goalIdx / cols) | 0;

        // 8-direction Octile binary-heap A*
        const gScore = new Float32Array(total);
        const fScore = new Float32Array(total);
        const parent = new Int32Array(total);
        const visitState = new Uint8Array(total); // 0: unvisited, 1: open, 2: closed
        const heap = new Int32Array(total);
        const heapPos = new Int32Array(total);
        heapPos.fill(-1);
        parent.fill(-1);
        let heapLen = 0;

        const heapSwap = (i, j) => {
          const a = heap[i];
          const b = heap[j];
          heap[i] = b;
          heap[j] = a;
          heapPos[b] = i;
          heapPos[a] = j;
        };
        const heapUp = (i) => {
          while (i > 0) {
            const p = (i - 1) >> 1;
            if (fScore[heap[i]] < fScore[heap[p]]) {
              heapSwap(i, p);
              i = p;
            } else {
              break;
            }
          }
        };
        const heapDown = (i) => {
          while (true) {
            const l = i * 2 + 1;
            const r = l + 1;
            let s = i;
            if (l < heapLen && fScore[heap[l]] < fScore[heap[s]]) s = l;
            if (r < heapLen && fScore[heap[r]] < fScore[heap[s]]) s = r;
            if (s !== i) {
              heapSwap(i, s);
              i = s;
            } else {
              break;
            }
          }
        };
        const heapPushOrDecrease = (node) => {
          const pos = heapPos[node];
          if (pos >= 0) {
            heapUp(pos);
          } else {
            heap[heapLen] = node;
            heapPos[node] = heapLen;
            heapUp(heapLen++);
          }
        };
        const heapPop = () => {
          const top = heap[0];
          heapPos[top] = -1;
          heapLen--;
          if (heapLen > 0) {
            heap[0] = heap[heapLen];
            heapPos[heap[0]] = 0;
            heapDown(0);
          }
          return top;
        };

        const octileH = (ix, iy) => {
          const dx = Math.abs(ix - goalCX);
          const dy = Math.abs(iy - goalCY);
          return (dx + dy) + (Math.SQRT2 - 2) * Math.min(dx, dy);
        };

        gScore[startIdx] = 0;
        fScore[startIdx] = octileH(startIdx % cols, (startIdx / cols) | 0);
        visitState[startIdx] = 1;
        heapPushOrDecrease(startIdx);

        let reachedIdx = -1;
        let bestClosedIdx = startIdx;
        let bestClosedDist = Infinity;

        const DIRS_X = [1, -1, 0, 0, 1, 1, -1, -1];
        const DIRS_Y = [0, 0, 1, -1, 1, -1, 1, -1];
        const DIRS_COST = [1, 1, 1, 1, Math.SQRT2, Math.SQRT2, Math.SQRT2, Math.SQRT2];

        while (heapLen > 0) {
          const cur = heapPop();
          if (cur === goalIdx) {
            reachedIdx = cur;
            break;
          }
          visitState[cur] = 2;

          const cx = cur % cols;
          const cy = (cur / cols) | 0;
          const dGoal = Math.hypot((minX + cx * cell) - searchGoalX, (minY + cy * cell) - searchGoalY);
          if (dGoal < bestClosedDist) {
            bestClosedDist = dGoal;
            bestClosedIdx = cur;
          }

          const curG = gScore[cur];
          for (let d = 0; d < 8; d++) {
            const nx = cx + DIRS_X[d];
            const ny = cy + DIRS_Y[d];
            if (nx < 0 || nx >= cols || ny < 0 || ny >= rows) continue;
            const nIdx = ny * cols + nx;
            if (blocked[nIdx] || visitState[nIdx] === 2) continue;

            // Strict no-corner-cutting on diagonal steps
            if (d >= 4) {
              if (blocked[cy * cols + nx] || blocked[ny * cols + cx]) continue;
            }

            let stepFactor = 1.0 + penalty[nIdx];
            if (state.sceneMode === 'outdoor') {
              const wx = minX + nx * cell;
              const wy = minY + ny * cell;
              const { tx, ty } = worldToTile(wx, wy);
              if (inGrid(tx, ty) && (homeTiles[ty * HOME_GRID + tx] === 1 || homeTiles[ty * HOME_GRID + tx] === 2)) {
                stepFactor = Math.max(0.93, stepFactor - 0.05);
              }
            }

            const candG = curG + DIRS_COST[d] * stepFactor;
            if (visitState[nIdx] === 0 || candG < gScore[nIdx]) {
              parent[nIdx] = cur;
              gScore[nIdx] = candG;
              fScore[nIdx] = candG + octileH(nx, ny);
              visitState[nIdx] = 1;
              heapPushOrDecrease(nIdx);
            }
          }
        }

        const endIdx = reachedIdx >= 0 ? reachedIdx : bestClosedIdx;
        if (reachedIdx < 0) {
          // Unreachable pocket: snap cleanly to the closest reachable cell!
          appendFinalSeat = null;
        }

        const rawCells = [];
        let trace = endIdx;
        let safety = 0;
        while (trace >= 0 && safety++ <= total) {
          rawCells.push({
            x: minX + (trace % cols) * cell,
            y: minY + ((trace / cols) | 0) * cell
          });
          if (trace === startIdx) break;
          trace = parent[trace];
        }
        rawCells.reverse();

        let exactGoalX = minX + (endIdx % cols) * cell;
        let exactGoalY = minY + ((endIdx / cols) | 0) * cell;
        if (reachedIdx >= 0 && goalIdx === gCellY * cols + gCellX &&
            !isPointBlocked(searchGoalX, searchGoalY, resRadius + 0.6, boxes)) {
          exactGoalX = searchGoalX;
          exactGoalY = searchGoalY;
        }

        const pts = [{ x: startX, y: startY }];
        for (let i = 1; i < rawCells.length; i++) {
          pts.push(rawCells[i]);
        }
        const lastPt = pts[pts.length - 1];
        if (Math.hypot(lastPt.x - exactGoalX, lastPt.y - exactGoalY) > 0.5) {
          pts.push({ x: exactGoalX, y: exactGoalY });
        } else {
          lastPt.x = exactGoalX;
          lastPt.y = exactGoalY;
        }

        // Greedy capsule LOS string-pulling with generous corner clearance so curved inertia never clips walls
        const smoothClearR = resRadius + 2.4;
        const smoothSeatR = Math.min(resRadius, 5.0) + 2.0;
        const smoothed = [];
        let curIdx = 0;
        while (curIdx < pts.length - 1) {
          let nextIdx = curIdx + 1;
          for (let j = pts.length - 1; j >= curIdx + 2; j--) {
            if (hasCapsuleLOS(
              pts[curIdx].x, pts[curIdx].y,
              pts[j].x, pts[j].y,
              smoothClearR, smoothSeatR, boxes,
              isSeatGoal ? rawGoalX : null, isSeatGoal ? rawGoalY : null,
              actor
            )) {
              nextIdx = j;
              break;
            }
          }
          smoothed.push(pts[nextIdx]);
          curIdx = nextIdx;
        }

        if (smoothed.length === 0) {
          smoothed.push({ x: exactGoalX, y: exactGoalY });
        }
        if (appendFinalSeat) {
          smoothed.push(appendFinalSeat);
          exactGoalX = appendFinalSeat.x;
          exactGoalY = appendFinalSeat.y;
        }

        return { goalX: exactGoalX, goalY: exactGoalY, waypoints: smoothed };
      }

      function setActorDestination(actor, goalX, goalY, opts) {
        standUpFromSeat(actor);
        clearActorPath(actor);
        actor.manualTarget = Boolean(opts && opts.manual);
        actor.nextPose = (opts && opts.nextPose) || 'stand';
        actor.pendingEnterDoor = (opts && opts.pendingEnterDoor) || null;
        actor.pendingExitHouse = Boolean(opts && opts.pendingExitHouse);

        const plan = computeSmoothPath(
          actor,
          actor.x,
          actor.y,
          goalX,
          goalY,
          actor.nextPose !== 'stand'
        );
        actor.targetX = plan.goalX;
        actor.targetY = plan.goalY;
        actor.waypoints = plan.waypoints;
        actor.wpIdx = 0;
        return plan;
      }

      function computePathVelocity(actor, moveSpd, scChar, boxes) {
        if (actor.targetX === null || actor.targetY === null) {
          actor.waypoints = null;
          actor.wpIdx = 0;
          return null;
        }
        if (!actor.waypoints || actor.waypoints.length === 0) {
          const plan = computeSmoothPath(
            actor,
            actor.x,
            actor.y,
            actor.targetX,
            actor.targetY,
            Boolean(actor.nextPose && actor.nextPose !== 'stand')
          );
          actor.targetX = plan.goalX;
          actor.targetY = plan.goalY;
          actor.waypoints = plan.waypoints;
          actor.wpIdx = 0;
        }

        const resRadius = 6.8 * scChar;
        while (actor.wpIdx < actor.waypoints.length - 1) {
          const wp = actor.waypoints[actor.wpIdx];
          const dWp = Math.hypot(wp.x - actor.x, wp.y - actor.y);
          if (dWp <= 8.5) {
            actor.wpIdx++;
            continue;
          }
          // Lookahead shortcut when clear LOS opens up to the next waypoint
          const nxt = actor.waypoints[actor.wpIdx + 1];
          if (dWp <= 18 && hasCapsuleLOS(
            actor.x, actor.y, nxt.x, nxt.y,
            resRadius + 2.2, Math.min(resRadius, 5.0) + 1.8, boxes,
            actor.nextPose !== 'stand' ? actor.targetX : null,
            actor.nextPose !== 'stand' ? actor.targetY : null,
            actor
          )) {
            actor.wpIdx++;
            continue;
          }
          break;
        }

        const wp = actor.waypoints[Math.min(actor.wpIdx, actor.waypoints.length - 1)];
        const isFinal = actor.wpIdx >= actor.waypoints.length - 1;
        const dx = wp.x - actor.x;
        const dy = wp.y - actor.y;
        const dist = Math.hypot(dx, dy);
        const snapR = isFinal
          ? ((actor.nextPose && actor.nextPose !== 'stand') ? (5.2 * scChar) : 3.2)
          : 8.5;

        if (isFinal && dist <= snapR) {
          return { arrived: true, vx: 0, vy: 0, dirX: 0, dirY: 0 };
        }
        if (isFinal && (!actor.nextPose || actor.nextPose === 'stand') && dist <= 9.0 * scChar) {
          for (let ri = 0; ri < residents.length; ri++) {
            const o = residents[ri];
            if (o === actor) continue;
            if (Math.hypot(wp.x - o.x, wp.y - o.y) < 15.0 * scChar &&
                Math.hypot(actor.x - o.x, (actor.y - o.y) * 1.25) < 15.5 * scChar) {
              actor.targetX = actor.x;
              actor.targetY = actor.y;
              return { arrived: true, vx: 0, vy: 0, dirX: 0, dirY: 0 };
            }
          }
        }

        let dirX = dist > 0.001 ? dx / dist : 0;
        let dirY = dist > 0.001 ? dy / dist : 0;

        // Polite tangential sidestep when passing close to another resident
        for (let ri = 0; ri < residents.length; ri++) {
          const o = residents[ri];
          if (o === actor) continue;
          const ox = o.x - actor.x;
          const oy = o.y - actor.y;
          const od = Math.hypot(ox, oy);
          if (od > 0.5 && od < 22 * scChar && (ox * dirX + oy * dirY) > -2.0) {
            const cross = dirX * oy - dirY * ox;
            const sideSign = cross >= 0 ? -1 : 1;
            const push = (1.0 - od / (22 * scChar)) * 0.55;
            dirX += (-dirY * sideSign) * push;
            dirY += ( dirX * sideSign) * push;
          }
        }
        const nLen = Math.hypot(dirX, dirY) || 1;
        dirX /= nLen;
        dirY /= nLen;

        return {
          arrived: false,
          vx: dirX * moveSpd,
          vy: dirY * moveSpd,
          dirX,
          dirY
        };
      }

      function resolveCircleVsWorld(ent, radius, boxes, isResident) {
        let cx = ent.x;
        let cy = ent.y - 2;
        let hitAny = false;
        let hitNx = 0;
        let hitNy = 0;
        let hitBox = null;
        const scStruct = Math.max(1, Math.round(CONFIG.structScale || 1));
        const hasStandGrace = Boolean(ent && ent.standUpGrace && ent.standUpGrace > 0);
        const nearTargetSeat = Boolean(
          ent && ent.nextPose && ent.nextPose !== 'stand' && ent.targetX !== null &&
          Math.hypot(ent.targetX - ent.x, ent.targetY - ent.y) < 28 * scStruct
        );

        for (let pass = 0; pass < 2; pass++) {
          for (let i = 0; i < boxes.length; i++) {
            const b = boxes[i];
            if (b.isSeatFurniture) {
              if (hasStandGrace) continue;
              // Allow smooth front/side entry onto cushion while keeping backrest solid when approaching from behind!
              if (nearTargetSeat && cy >= b.minY - 1.5) continue;
            }
            const effR = b.isSeatFurniture ? Math.min(radius, 5.0) : radius;
            if (cx < b.minX - effR || cx > b.maxX + effR || cy < b.minY - effR || cy > b.maxY + effR) continue;

            const qx = Math.max(b.minX, Math.min(b.maxX, cx));
            const qy = Math.max(b.minY, Math.min(b.maxY, cy));
            const dx = cx - qx;
            const dy = cy - qy;
            const d2 = dx * dx + dy * dy;

            if (d2 > 0.0001 && d2 < effR * effR) {
              const d = Math.sqrt(d2);
              const nx = dx / d;
              const ny = dy / d;
              cx += nx * (effR - d);
              cy += ny * (effR - d);
              hitAny = true;
              hitNx = nx;
              hitNy = ny;
              hitBox = b;
              const vn = ent.vx * nx + ent.vy * ny;
              if (vn < 0) {
                ent.vx -= vn * nx;
                ent.vy -= vn * ny;
              }
              if (isResident && b.treeRef && Math.hypot(ent.vx, ent.vy) > 78 && (!b.treeRef.shakeTimer || b.treeRef.shakeTimer <= 0)) {
                b.treeRef.shakeTimer = 0.26;
              }
            } else if (d2 <= 0.0001) {
              const penL = (cx - b.minX) + effR;
              const penR = (b.maxX - cx) + effR;
              const penT = (cy - b.minY) + effR;
              const penB = (b.maxY - cy) + effR;
              const m = Math.min(penB, penL, penR, penT);
              let nx = 0;
              let ny = 0;
              if (m === penB) { cy = b.maxY + effR; ny = 1; }
              else if (m === penL) { cx = b.minX - effR; nx = -1; }
              else if (m === penR) { cx = b.maxX + effR; nx = 1; }
              else { cy = b.minY - effR; ny = -1; }
              hitAny = true;
              hitNx = nx;
              hitNy = ny;
              hitBox = b;
              const vn = ent.vx * nx + ent.vy * ny;
              if (vn < 0) {
                ent.vx -= vn * nx;
                ent.vy -= vn * ny;
              }
            }
          }
        }

        if (state.sceneMode === 'indoor') {
          cx = Math.max(-INDOOR_HALF_W + 6, Math.min(INDOOR_HALF_W - 6, cx));
          cy = Math.max(INDOOR_MIN_Y + 2, Math.min(INDOOR_MAX_Y + 4, cy));
        } else {
          const bound = HOME_HALF_PX - 36;
          cx = Math.max(-bound, Math.min(bound, cx));
          cy = Math.max(-bound, Math.min(bound, cy));
        }
        ent.x = cx;
        ent.y = cy + 2;
        return { hit: hitAny, nx: hitNx, ny: hitNy, box: hitBox };
      }

      // Smart non-oscillating obstacle-corner detour fallback (used only if dynamically pushed into an obstacle)
      function steerAroundObstacle(actor, colRes, resRadius, boxes, speed, dt) {
        const b = colRes.box;
        if (!b || actor.targetX === null || actor.targetY === null) return;
        const curWp = (actor.waypoints && actor.waypoints[actor.wpIdx]) || { x: actor.targetX, y: actor.targetY };

        if (!actor.detourTimer || actor.detourTimer <= 0 || !actor.detourSign || actor.detourBox !== b) {
          const pad = resRadius + 5.5;
          if (Math.abs(colRes.ny) >= Math.abs(colRes.nx)) {
            const leftX = b.minX - pad;
            const rightX = b.maxX + pad;
            const midY = (b.minY + b.maxY) * 0.5 + 2;
            const leftClear = !isPointBlocked(leftX, midY, resRadius * 0.82, boxes);
            const rightClear = !isPointBlocked(rightX, midY, resRadius * 0.82, boxes);
            const costL = (leftClear ? 0 : 280) + Math.abs(actor.x - leftX) + Math.abs(curWp.x - leftX);
            const costR = (rightClear ? 0 : 280) + Math.abs(actor.x - rightX) + Math.abs(curWp.x - rightX);
            const wantRight = costR < costL;
            const txSign = (-colRes.ny) >= 0 ? 1 : -1;
            actor.detourSign = (wantRight ? 1 : -1) * txSign;
          } else {
            const topY = b.minY - pad + 2;
            const botY = b.maxY + pad + 2;
            const midX = (b.minX + b.maxX) * 0.5;
            const topClear = !isPointBlocked(midX, topY, resRadius * 0.82, boxes);
            const botClear = !isPointBlocked(midX, botY, resRadius * 0.82, boxes);
            const costT = (topClear ? 0 : 280) + Math.abs(actor.y - topY) + Math.abs(curWp.y - topY);
            const costB = (botClear ? 0 : 280) + Math.abs(actor.y - botY) + Math.abs(curWp.y - botY);
            const wantBot = costB <= costT;
            const tySign = colRes.nx >= 0 ? 1 : -1;
            actor.detourSign = (wantBot ? 1 : -1) * tySign;
          }
          actor.detourBox = b;
          actor.detourTimer = 0.45;
        }

        const txDir = -colRes.ny * actor.detourSign;
        const tyDir =  colRes.nx * actor.detourSign;
        actor.detourDirX = txDir;
        actor.detourDirY = tyDir;
        actor.detourCoast = 0.12;
        actor.vx = txDir * speed * 0.94;
        actor.vy = tyDir * speed * 0.94;
        actor.x += actor.vx * dt;
        actor.y += actor.vy * dt;
        resolveCircleVsWorld(actor, resRadius, boxes, false);
      }

      // Stardew-style WASD manual corner-slide assist so grazing chair/table edges never dead-stops movement!
      function applyManualCornerAssist(actor, ix, iy, colRes, resRadius, boxes, speed, dt) {
        const b = colRes.box;
        if (!b) return;
        const effR = b.isSeatFurniture ? Math.min(resRadius, 5.0) : resRadius;
        const snapRange = b.isSeatFurniture ? Math.max(13.0, resRadius * 1.8) : Math.max(9.5, resRadius * 1.35);
        const slideSpd = speed * 0.82;

        if (Math.abs(ix) < 0.25 && Math.abs(iy) > 0.5 && Math.abs(colRes.ny) > 0.75) {
          const dLeft = actor.x - (b.minX - effR);
          const dRight = (b.maxX + effR) - actor.x;
          const midY = (b.minY + b.maxY) * 0.5 + 2;
          if (dLeft > 0 && dLeft <= snapRange && dLeft <= dRight && !isPointBlocked(b.minX - effR - 3, midY, effR * 0.8, boxes)) {
            actor.x -= slideSpd * dt;
            resolveCircleVsWorld(actor, resRadius, boxes, false);
          } else if (dRight > 0 && dRight <= snapRange && !isPointBlocked(b.maxX + effR + 3, midY, effR * 0.8, boxes)) {
            actor.x += slideSpd * dt;
            resolveCircleVsWorld(actor, resRadius, boxes, false);
          }
        } else if (Math.abs(iy) < 0.25 && Math.abs(ix) > 0.5 && Math.abs(colRes.nx) > 0.75) {
          const cy = actor.y - 2;
          const dTop = cy - (b.minY - effR);
          const dBot = (b.maxY + effR) - cy;
          const midX = (b.minX + b.maxX) * 0.5;
          if (dBot > 0 && dBot <= snapRange && dBot <= dTop && !isPointBlocked(midX, b.maxY + effR + 4, effR * 0.8, boxes)) {
            actor.y += slideSpd * dt;
            resolveCircleVsWorld(actor, resRadius, boxes, false);
          } else if (dTop > 0 && dTop <= snapRange && !isPointBlocked(midX, b.minY - effR, effR * 0.8, boxes)) {
            actor.y -= slideSpd * dt;
            resolveCircleVsWorld(actor, resRadius, boxes, false);
          }
        }
      }

      function nudgeEntitiesOutOfObstacles() {
        const boxes = getActiveSceneColliders();
        const scChar = Math.max(1, Math.round(CONFIG.charScale || 1));
        for (let i = 0; i < residents.length; i++) {
          if (residents[i].pose !== 'stand') continue;
          resolveCircleVsWorld(residents[i], 6.8 * scChar, boxes, true);
        }
        for (let i = 0; i < critters.length; i++) {
          resolveCircleVsWorld(critters[i], 4.5, boxes, false);
        }
      }

      function pickCompanionRestSpot(actor) {
        if (state.sceneMode === 'indoor') {
          const seats = getIndoorSeatSpots();
          if (Math.random() < 0.68) {
            const startIdx = Math.floor(Math.random() * seats.length);
            for (let i = 0; i < seats.length; i++) {
              const st = seats[(startIdx + i) % seats.length];
              if (!isSpotTakenBy(st.x, st.y, actor)) {
                setActorDestination(actor, st.x, st.y, { manual: false, nextPose: 'sit_indoor' });
                return;
              }
            }
          }
          const inBoxes = buildIndoorColliders();
          for (let tries = 0; tries < 10; tries++) {
            const gx = (Math.random() - 0.5) * 190;
            const gy = -38 + Math.random() * 96;
            if (!isSpotTakenBy(gx, gy, actor) && !isPointBlocked(gx, gy, 8.0, inBoxes)) {
              setActorDestination(actor, gx, gy, { manual: false, nextPose: 'stand' });
              return;
            }
          }
          return;
        }
        const chairs = state.structures.filter((s) => s.type === 'chair');
        const fires = state.structures.filter((s) => s.type === 'campfire');
        const roll = Math.random();
        const sc = Math.max(1, Math.round(CONFIG.structScale || 1));

        if (chairs.length > 0 && roll < 0.48) {
          for (let i = 0; i < chairs.length; i++) {
            const ch = chairs[(i + Math.floor(Math.random() * chairs.length)) % chairs.length];
            const pos = tileToWorldCenter(ch.tx, ch.ty, ch.w, ch.h);
            const footWorldY = -HOME_HALF_PX + (ch.ty + ch.h) * TILE_PX - 3;
            const seatSides = [-25 * sc, -9 * sc];
            if (Math.random() < 0.5) seatSides.reverse();
            for (let si = 0; si < seatSides.length; si++) {
              const gx = pos.wx + seatSides[si];
              const gy = footWorldY - 7 * sc;
              if (!isSpotTakenBy(gx, gy, actor)) {
                setActorDestination(actor, gx, gy, { manual: false, nextPose: 'sit_chair' });
                return;
              }
            }
          }
        }

        if (fires.length > 0 && roll < 0.80) {
          const fi = fires[Math.floor(Math.random() * fires.length)];
          const pos = tileToWorldCenter(fi.tx, fi.ty, fi.w, fi.h);
          const footWorldY = -HOME_HALF_PX + (fi.ty + fi.h) * TILE_PX - 3;
          const sides = [-33 * sc, 33 * sc];
          if (Math.random() < 0.5) sides.reverse();
          for (let sIdx = 0; sIdx < sides.length; sIdx++) {
            const gx = pos.wx + sides[sIdx];
            const gy = footWorldY - 7 * sc;
            if (!isSpotTakenBy(gx, gy, actor)) {
              setActorDestination(actor, gx, gy, { manual: false, nextPose: 'sit_fire' });
              return;
            }
          }
        }

        const boxes = buildWorldColliders();
        for (let tries = 0; tries < 10; tries++) {
          const ang = Math.random() * Math.PI * 2;
          const rad = 24 + Math.random() * 76;
          const gx = Math.cos(ang) * rad;
          const gy = Math.sin(ang) * rad * 0.72 + 16;
          if (!isSpotTakenBy(gx, gy, actor) && !isPointBlocked(gx, gy, 8.0, boxes)) {
            setActorDestination(actor, gx, gy, { manual: false, nextPose: 'stand' });
            return;
          }
        }
      }

      seedStarterHomestead();
      syncCritters();

      let lastTime = performance.now();
      let elapsed = 0;
      let fpsFrames = 0;
      let fpsAccum = 0;
      let currentFps = 60;

      function stepSimulation(dt) {
        elapsed += dt;
        updateAtmosphereAndClock(dt);
        state.windmillAngle += dt * (1.1 + CONFIG.windStrength * 2.8);
        if (state.indoorTeaSteam > 1.0) {
          state.indoorTeaSteam = Math.max(1.0, state.indoorTeaSteam - dt * 0.45);
        }

        // Smooth Stardew door fade curtain transition
        if (state.doorFadeDir > 0) {
          state.doorFade += dt * 5.8;
          if (state.doorFade >= 1.0) {
            state.doorFade = 1.0;
            applyPendingSceneSwitch();
            state.doorFadeDir = -1;
          }
          return;
        } else if (state.doorFadeDir < 0) {
          state.doorFade -= dt * 4.6;
          if (state.doorFade <= 0) {
            state.doorFade = 0;
            state.doorFadeDir = 0;
          }
        }

        const pushDecay = Math.pow(0.14, dt);
        const trampleDecay = Math.pow(0.42, dt);
        const gustDecay = Math.pow(0.02, dt);

        for (let i = 0; i < FIELD_SIZE * FIELD_SIZE; i++) {
          fieldPushX[i] *= pushDecay;
          fieldPushY[i] *= pushDecay;
          fieldTrample[i] *= trampleDecay;
          fieldGust[i] *= gustDecay;
        }

        let ix = 0;
        let iy = 0;
        if (keys.has('KeyW') || keys.has('ArrowUp')) iy -= 1;
        if (keys.has('KeyS') || keys.has('ArrowDown')) iy += 1;
        if (keys.has('KeyA') || keys.has('ArrowLeft')) ix -= 1;
        if (keys.has('KeyD') || keys.has('ArrowRight')) ix += 1;

        function advanceResidentSprings(actor, dt, playFootsteps, dashing) {
          if (actor.slashTimer > 0) actor.slashTimer = Math.max(0, actor.slashTimer - dt);
          if (actor.slashCooldown > 0) actor.slashCooldown = Math.max(0, actor.slashCooldown - dt);
          if (actor.emoteTimer > 0) actor.emoteTimer = Math.max(0, actor.emoteTimer - dt);
          if (actor.standUpGrace > 0) actor.standUpGrace = Math.max(0, actor.standUpGrace - dt);
          if (actor.detourTimer > 0) actor.detourTimer = Math.max(0, actor.detourTimer - dt);
          if (actor.detourCoast > 0) actor.detourCoast = Math.max(0, actor.detourCoast - dt);

          // Strict directional rule: NO left-right mirror flip; switch to back sprite ONLY when moving upward!
          const curSpd = Math.hypot(actor.vx, actor.vy);
          if (actor.pose !== 'stand') {
            actor.facingUp = false;
          } else if (curSpd > 5.0) {
            if (actor.vy < -6.0 && actor.vy < -Math.abs(actor.vx) * 0.42) {
              actor.facingUp = true;
            } else if (actor.vy > 5.0 || Math.abs(actor.vx) > 6.5) {
              actor.facingUp = false;
            }
          }

          // Vertical jump / hop physics & soft landing squash cushion
          if (actor.z > 0 || actor.vz !== 0) {
            actor.z += actor.vz * dt;
            actor.vz -= 265 * dt;
            if (actor.z <= 0) {
              const impact = Math.abs(actor.vz);
              actor.z = 0;
              actor.vz = 0;
              if (impact > 24) {
                actor.landSquash = Math.min(1.0, impact / 95);
              }
              if (actor.hopQueued) {
                actor.hopQueued = false;
                actor.vz = 58;
              }
            }
          }
          if (actor.landSquash > 0) {
            actor.landSquash = Math.max(0, actor.landSquash - dt * 6.5);
          }

          const spd = Math.hypot(actor.vx, actor.vy);
          const targetGait = actor.pose === 'stand'
            ? Math.min(dashing ? 1.32 : 1.0, spd / 72)
            : 0;
          actor.gait += (targetGait - actor.gait) * Math.min(1, dt * 12.0);

          if (spd > 4 && actor.pose === 'stand') {
            actor.walkPhase += dt * (dashing ? 15.5 : 10.8);
            actor.stepTimer -= dt;
            if (actor.stepTimer <= 0) {
              actor.stepTimer = dashing ? 0.20 : 0.29;
              if (playFootsteps) {
                if (state.sceneMode === 'indoor') {
                  AudioSys.playStep(true);
                } else {
                  const { tx, ty } = worldToTile(actor.x, actor.y);
                  const onPath = inGrid(tx, ty) && (homeTiles[ty * HOME_GRID + tx] === 1 || homeTiles[ty * HOME_GRID + tx] === 2);
                  AudioSys.playStep(onPath);
                }
                if (dashing && Math.random() < 0.65) {
                  spawnPetalBurst(actor.x, actor.y, 2, 0.38);
                }
              }
            }
          }
        }

        const isDashing = keys.has('ShiftLeft') || keys.has('ShiftRight');
        const baseSpeed = isDashing ? 132 : 82;

        const worldBoxes = getActiveSceneColliders();
        const scCharCol = Math.max(1, Math.round(CONFIG.charScale || 1));
        const resRadius = 6.8 * scCharCol;

        let wantVx = 0;
        let wantVy = 0;
        if (ix !== 0 || iy !== 0) {
          const len = Math.hypot(ix, iy);
          ix /= len;
          iy /= len;
          standUpFromSeat(player);
          player.nextPose = 'stand';
          player.manualTarget = false;
          clearActorPath(player);
          wantVx = ix * baseSpeed;
          wantVy = iy * baseSpeed * 0.78;
          if (Math.abs(ix) > 0.05) player.facingX = ix;
          player.facingY = iy;
        } else if (player.targetX !== null && player.targetY !== null) {
          const moveSpd = (CONFIG.autoRoam && !player.manualTarget) ? 56 : baseSpeed;
          const nav = computePathVelocity(player, moveSpd, scCharCol, worldBoxes);
          if (nav && !nav.arrived) {
            let dirX = nav.dirX;
            let dirY = nav.dirY;
            if (player.detourCoast > 0 && (player.detourDirX || player.detourDirY)) {
              const mix = Math.min(0.48, (player.detourCoast / 0.12) * 0.48);
              dirX = dirX * (1 - mix) + player.detourDirX * mix;
              dirY = dirY * (1 - mix) + player.detourDirY * mix;
              const dLen = Math.hypot(dirX, dirY) || 1;
              dirX /= dLen;
              dirY /= dLen;
            }
            wantVx = dirX * moveSpd;
            wantVy = dirY * moveSpd;
            if (Math.abs(dirX) > 0.2) player.facingX = dirX;
            player.facingY = dirY;
          } else if (nav && nav.arrived) {
            player.x = player.targetX;
            player.y = player.targetY;
            const dTarget = player.pendingEnterDoor;
            const doExit = player.pendingExitHouse;
            const arrivePose = player.nextPose;
            clearActorPath(player);
            player.manualTarget = false;
            if (dTarget) {
              player.facingUp = true;
              requestEnterHouse(dTarget);
              return;
            }
            if (doExit) {
              requestExitHouse();
              return;
            }
            if (arrivePose && arrivePose !== 'stand') {
              player.pose = arrivePose;
              player.vx = 0;
              player.vy = 0;
              player.facingX = 1;
              player.vz = 36;
              player.roamWait = 4.8 + Math.random() * 5.0;
            } else {
              player.roamWait = 1.6 + Math.random() * 2.8;
            }
            player.nextPose = 'stand';
          }
        } else if (CONFIG.autoRoam) {
          if (player.roamWait > 0) {
            player.roamWait -= dt;
          } else {
            player.manualTarget = false;
            standUpFromSeat(player);
            pickCompanionRestSpot(player);
          }
        }

        // Smooth acceleration & deceleration instead of robotic instant velocity snap
        const prevPx = player.x;
        const prevPy = player.y;
        const accel = (wantVx !== 0 || wantVy !== 0) ? 13.5 : 10.5;
        player.vx += (wantVx - player.vx) * Math.min(1, dt * accel);
        player.vy += (wantVy - player.vy) * Math.min(1, dt * accel);
        player.x += player.vx * dt;
        player.y += player.vy * dt;

        if (player.pose === 'stand') {
          const colRes = resolveCircleVsWorld(player, resRadius, worldBoxes, true);
          if (colRes.hit && (ix !== 0 || iy !== 0)) {
            applyManualCornerAssist(player, ix, iy, colRes, resRadius, worldBoxes, baseSpeed, dt);
            player.stuckTimer = 0;
          } else if (player.targetX !== null && ix === 0 && iy === 0) {
            const moveSpd = (CONFIG.autoRoam && !player.manualTarget) ? 58 : baseSpeed;
            if (colRes.hit) {
              steerAroundObstacle(player, colRes, resRadius, worldBoxes, moveSpd, dt);
            }
            if (Math.hypot(player.x - prevPx, player.y - prevPy) < 12 * dt) {
              player.stuckTimer = (player.stuckTimer || 0) + dt;
              if (player.stuckTimer > 0.36 && (player.repathCount || 0) < 3) {
                const rc = (player.repathCount || 0) + 1;
                const plan = computeSmoothPath(
                  player,
                  player.x,
                  player.y,
                  player.targetX,
                  player.targetY,
                  Boolean(player.nextPose && player.nextPose !== 'stand')
                );
                player.targetX = plan.goalX;
                player.targetY = plan.goalY;
                player.waypoints = plan.waypoints;
                player.wpIdx = 0;
                player.repathCount = rc;
                player.stuckTimer = 0;
              } else if (player.stuckTimer > 0.65) {
                clearActorPath(player);
                player.nextPose = 'stand';
                player.manualTarget = false;
              }
            } else {
              player.stuckTimer = Math.max(0, (player.stuckTimer || 0) - dt * 1.5);
            }
          } else {
            player.stuckTimer = 0;
          }
        }

        advanceResidentSprings(player, dt, true, isDashing);

        // Seamless walk-through triggers for House Doors (Outdoor -> Indoor) & Exit Doormat (Indoor -> Outdoor)
        if (state.doorFadeDir === 0) {
          if (state.sceneMode === 'outdoor' && iy < -0.2) {
            const doors = getOutdoorDoorHotspots();
            let pushingDoor = null;
            for (let di = 0; di < doors.length; di++) {
              const d = doors[di];
              if (Math.abs(player.x - d.doorX) < 16 && Math.abs(player.y - d.stepY) < 15) {
                pushingDoor = d;
                break;
              }
            }
            if (pushingDoor) {
              player.facingUp = true;
              state.doorPushTimer += dt;
              if (state.doorPushTimer > 0.12) {
                requestEnterHouse(pushingDoor);
                return;
              }
            } else {
              state.doorPushTimer = 0;
            }
          } else if (state.sceneMode === 'indoor' && Math.abs(player.x) <= 22 && player.y >= 78 && (iy > 0.2 || (player.targetY !== null && player.targetY >= 78))) {
            state.doorPushTimer += dt;
            if (state.doorPushTimer > 0.08) {
              requestExitHouse();
              return;
            }
          } else {
            state.doorPushTimer = 0;
          }
        }

        const speed = Math.hypot(player.vx, player.vy);
        const pNormVx = speed > 1 ? player.vx / speed : 0;
        const pNormVy = speed > 1 ? player.vy / speed : 0;
        stampField(player.x, player.y, speed > 5 ? 18 : 13, speed > 5 ? 0.54 : 0.20, 0.88, pNormVx, pNormVy);

        // Update all co-living companion residents autonomously with full A* pathing & spring motion!
        for (let ri = 0; ri < residents.length; ri++) {
          const partner = residents[ri];
          if (partner === player) continue;

          let pWantVx = 0;
          let pWantVy = 0;
          if (partner.targetX !== null && partner.targetY !== null) {
            const pSpd = 52;
            const pNav = computePathVelocity(partner, pSpd, scCharCol, worldBoxes);
            if (pNav && !pNav.arrived) {
              let pDirX = pNav.dirX;
              let pDirY = pNav.dirY;
              if (partner.detourCoast > 0 && (partner.detourDirX || partner.detourDirY)) {
                const mix = Math.min(0.48, (partner.detourCoast / 0.12) * 0.48);
                pDirX = pDirX * (1 - mix) + partner.detourDirX * mix;
                pDirY = pDirY * (1 - mix) + partner.detourDirY * mix;
                const pLen = Math.hypot(pDirX, pDirY) || 1;
                pDirX /= pLen;
                pDirY /= pLen;
              }
              pWantVx = pDirX * pSpd;
              pWantVy = pDirY * pSpd;
              if (Math.abs(pDirX) > 0.2) partner.facingX = pDirX;
              partner.facingY = pDirY;
            } else if (pNav && pNav.arrived) {
              partner.x = partner.targetX;
              partner.y = partner.targetY;
              const pArrivePose = partner.nextPose;
              clearActorPath(partner);
              if (pArrivePose && pArrivePose !== 'stand') {
                partner.pose = pArrivePose;
                partner.vx = 0;
                partner.vy = 0;
                partner.facingX = (player.x >= partner.x) ? 1 : -1;
                partner.vz = 36;
                partner.roamWait = 5.0 + Math.random() * 5.5;
              } else {
                partner.roamWait = 1.8 + Math.random() * 3.0;
              }
              partner.nextPose = 'stand';
            }
          } else {
            if (partner.roamWait > 0) {
              partner.roamWait -= dt;
            } else {
              standUpFromSeat(partner);
              pickCompanionRestSpot(partner);
            }
          }

          const prevPartX = partner.x;
          const prevPartY = partner.y;
          partner.vx += (pWantVx - partner.vx) * Math.min(1, dt * 10.5);
          partner.vy += (pWantVy - partner.vy) * Math.min(1, dt * 10.5);
          partner.x += partner.vx * dt;
          partner.y += partner.vy * dt;

          if (partner.pose === 'stand') {
            const pCol = resolveCircleVsWorld(partner, resRadius, worldBoxes, true);
            if (partner.targetX !== null) {
              if (pCol.hit) {
                steerAroundObstacle(partner, pCol, resRadius, worldBoxes, 56, dt);
              }
              if (Math.hypot(partner.x - prevPartX, partner.y - prevPartY) < 10 * dt) {
                partner.stuckTimer = (partner.stuckTimer || 0) + dt;
                if (partner.stuckTimer > 0.35 && (partner.repathCount || 0) < 2) {
                  const prc = (partner.repathCount || 0) + 1;
                  const pPlan = computeSmoothPath(
                    partner,
                    partner.x,
                    partner.y,
                    partner.targetX,
                    partner.targetY,
                    Boolean(partner.nextPose && partner.nextPose !== 'stand')
                  );
                  partner.targetX = pPlan.goalX;
                  partner.targetY = pPlan.goalY;
                  partner.waypoints = pPlan.waypoints;
                  partner.wpIdx = 0;
                  partner.repathCount = prc;
                  partner.stuckTimer = 0;
                } else if (partner.stuckTimer > 0.60) {
                  clearActorPath(partner);
                  partner.nextPose = 'stand';
                  partner.roamWait = 0.6;
                }
              } else {
                partner.stuckTimer = Math.max(0, (partner.stuckTimer || 0) - dt * 1.5);
              }
            } else {
              partner.stuckTimer = 0;
            }
          }
        }

        // Solid Resident <-> Resident pairwise body collision (softer radius when seated so 2-seat benches & narrow walkways never pinch!)
        for (let i = 0; i < residents.length; i++) {
          for (let j = i + 1; j < residents.length; j++) {
            const a = residents[i];
            const b = residents[j];
            const aSeated = a.pose !== 'stand';
            const bSeated = b.pose !== 'stand';
            if (aSeated && bSeated) continue;
            const rdx = a.x - b.x;
            const rdy = (a.y - b.y) * 1.25;
            const rDist = Math.hypot(rdx, rdy);
            const minSep = (aSeated || bSeated) ? (10.5 * scCharCol) : (14.5 * scCharCol);
            if (rDist > 0.001 && rDist < minSep) {
              const overlap = minSep - rDist;
              const nx = rdx / rDist;
              const ny = (rdy / rDist) / 1.25;
              let wA = 0.5;
              let wB = 0.5;
              if (aSeated) { wA = 0.0; wB = 1.0; }
              else if (bSeated) { wA = 1.0; wB = 0.0; }
              else if (a === player) { wA = 0.38; wB = 0.62; }
              else if (b === player) { wA = 0.62; wB = 0.38; }
              a.x += nx * overlap * wA;
              a.y += ny * overlap * wA;
              b.x -= nx * overlap * wB;
              b.y -= ny * overlap * wB;
              if (!aSeated) resolveCircleVsWorld(a, resRadius, worldBoxes, false);
              if (!bSeated) resolveCircleVsWorld(b, resRadius, worldBoxes, false);
            }
          }
        }

        for (let ri = 0; ri < residents.length; ri++) {
          const partner = residents[ri];
          if (partner === player) continue;
          advanceResidentSprings(partner, dt, false, false);

          const partSpd = Math.hypot(partner.vx, partner.vy);
          stampField(
            partner.x,
            partner.y,
            partSpd > 3 ? 16 : 12,
            partSpd > 3 ? 0.46 : 0.18,
            0.84,
            partSpd > 1 ? partner.vx / partSpd : 0,
            partSpd > 1 ? partner.vy / partSpd : 0
          );

          // Cheerful mutual greeting hop & speech bubbles when companions meet!
          partner.greetCooldown = Math.max(0, partner.greetCooldown - dt);
          if (partner.greetCooldown <= 0 && Math.hypot(player.x - partner.x, player.y - partner.y) < 34) {
            partner.greetCooldown = 9.0;
            partner.facingX = (player.x >= partner.x) ? 1 : -1;
            partner.emoteTimer = 1.15;
            if (partner.z <= 0.5 && partner.pose === 'stand') partner.vz = 62;
            const greetCols = partner.profile && partner.profile.vfx && partner.profile.vfx.greetBurst;
            spawnPetalBurst(
              (player.x + partner.x) * 0.5,
              (player.y + partner.y) * 0.5 - 6,
              7,
              0.52,
              greetCols
            );
          }
        }

        if (CONFIG.mouseBrush && pointer.active) {
          const mv = Math.hypot(pointer.vx, pointer.vy);
          if (mv > 0.2) {
            stampField(pointer.worldX, pointer.worldY, 19, Math.min(0.62, mv * 0.08), 0.28, pointer.vx / mv, pointer.vy / mv);
            pointer.vx *= 0.5;
            pointer.vy *= 0.5;
          }
        }

        let hasCampfire = false;
        if (state.sceneMode === 'indoor') {
          hasCampfire = state.indoorFireLit;
          // Cozy crackling indoor fireplace embers
          if (state.indoorFireLit && particles.length < 64 && Math.random() < dt * 8.5) {
            particles.push({
              x: -18 + (Math.random() - 0.5) * 14,
              y: -52,
              z: 6 + Math.random() * 10,
              vx: (Math.random() - 0.5) * 6,
              vy: -1,
              vz: 10 + Math.random() * 12,
              gravity: -2,
              life: 0,
              maxLife: 0.75 + Math.random() * 0.5,
              color: Math.random() < 0.55 ? 'rgba(255, 206, 86, 1.0)' : 'rgba(244, 118, 48, 1.0)',
              size: 1,
              vfxTop: true
            });
          }
          // Simmering copper kettle steam puffs in kitchen nook
          if (particles.length < 64 && Math.random() < dt * (2.2 * state.indoorTeaSteam)) {
            particles.push({
              x: -102 + (Math.random() - 0.5) * 3,
              y: -52,
              z: 22 + Math.random() * 4,
              vx: (Math.random() - 0.5) * 4,
              vy: -1,
              vz: 9 + Math.random() * 6,
              gravity: -2,
              life: 0,
              maxLife: 1.1 + Math.random() * 0.6,
              color: 'rgba(250, 246, 238, 1.0)',
              size: 2,
              vfxTop: true
            });
          }
          // Warm golden dust motes drifting inside window sunbeams / moonbeams
          if (particles.length < 64 && Math.random() < dt * 4.5) {
            const winX = Math.random() < 0.5 ? -86 : 82;
            particles.push({
              x: winX + (Math.random() - 0.5) * 28,
              y: -46 + Math.random() * 44,
              z: 8 + Math.random() * 26,
              vx: 3 + (Math.random() - 0.5) * 4,
              vy: 2 + (Math.random() - 0.5) * 3,
              vz: (Math.random() - 0.5) * 3,
              gravity: 0,
              life: 0,
              maxLife: 2.2 + Math.random() * 1.6,
              color: currentNightMix > 0.5 ? 'rgba(196, 222, 255, 1.0)' : 'rgba(255, 240, 178, 1.0)',
              size: 1,
              vfxTop: true
            });
          }
        } else {
        // Critters roam preferentially near flowerbeds & homestead
        for (let i = 0; i < critters.length; i++) {
          const c = critters[i];
          const dx = c.goalX - c.x;
          const dy = c.goalY - c.y;
          const dist = Math.hypot(dx, dy);

          if (c.pauseTimer > 0) {
            c.pauseTimer -= dt;
            c.vx *= 0.85;
            c.vy *= 0.85;
          } else if (dist < 6) {
            c.pauseTimer = 1.0 + Math.random() * 2.6;
            c.goalX = player.x * 0.35 + (Math.random() - 0.5) * (lowW * 0.78);
            c.goalY = player.y * 0.35 + (Math.random() - 0.5) * (lowH * 0.72);
          } else {
            const cSpd = c.kind === 2 ? 30 : (c.kind === 1 ? 24 : 19);
            c.vx += ((dx / dist) * cSpd - c.vx) * Math.min(1, dt * 5);
            c.vy += ((dy / dist) * cSpd - c.vy) * Math.min(1, dt * 5);
          }

          c.x += c.vx * dt;
          c.y += c.vy * dt;

          // Solid Critter <-> World Obstacles collision
          const cHit = resolveCircleVsWorld(c, 4.5, worldBoxes, false);
          if (cHit.hit) {
            c.goalX = c.x + cHit.nx * (24 + Math.random() * 28) + (Math.random() - 0.5) * 30;
            c.goalY = c.y + cHit.ny * (20 + Math.random() * 24) + (Math.random() - 0.5) * 24;
          }

          // Solid Critter <-> Residents & Critter <-> Critter separation
          for (let ri = 0; ri < residents.length; ri++) {
            const res = residents[ri];
            const cdx = c.x - res.x;
            const cdy = c.y - res.y;
            const cd = Math.hypot(cdx, cdy);
            const cMin = 11.5 * scCharCol;
            if (cd > 0.01 && cd < cMin) {
              const nx = cdx / cd;
              const ny = cdy / cd;
              c.x += nx * (cMin - cd);
              c.y += ny * (cMin - cd);
              c.vx += nx * 36;
              c.vy += ny * 28;
              c.pauseTimer = 0;
            }
          }
          for (let cj = 0; cj < i; cj++) {
            const o = critters[cj];
            const odx = c.x - o.x;
            const ody = c.y - o.y;
            const od = Math.hypot(odx, ody);
            if (od > 0.01 && od < 9.0) {
              const push = (9.0 - od) * 0.5;
              const nx = odx / od;
              const ny = ody / od;
              c.x += nx * push;
              c.y += ny * push;
              o.x -= nx * push;
              o.y -= ny * push;
            }
          }

          const cs = Math.hypot(c.vx, c.vy);
          if (cs > 2) {
            c.hopPhase += dt * 10;
            if (Math.abs(c.vx) > 1) c.facing = c.vx > 0 ? 1 : -1;
          }
          stampField(c.x, c.y, c.kind === 0 ? 12 : 9, cs > 2 ? 0.38 : 0.16, c.kind === 2 ? 0.22 : 0.68, cs > 1 ? c.vx / cs : 0, cs > 1 ? c.vy / cs : 0);
        }

        for (let i = activeShockwaves.length - 1; i >= 0; i--) {
          const sw = activeShockwaves[i];
          sw.radius += sw.speed * dt;
          sw.life = Math.max(0, 1.0 - sw.radius / sw.maxRadius);
          stampShockwaveRing(sw.x, sw.y, Math.max(0, sw.radius - 10), sw.radius + 4, sw.life * 0.95);
          if (sw.radius >= sw.maxRadius) {
            activeShockwaves.splice(i, 1);
          }
        }

        // Decay modular block pop-in springs & emit live chimney smoke from roof chimneys!
        const scStruct = Math.max(1, Math.round(CONFIG.structScale || 1));
        for (let ci = 0; ci < state.blockCols.length; ci++) {
          const col = state.blockCols[ci];
          for (let bz = 0; bz < col.stack.length; bz++) {
            const blk = col.stack[bz];
            if (blk.pop > 0) blk.pop = Math.max(0, blk.pop - dt);
            if (blk.type === 'blk_roof' && (blk.variant || 0) >= 1) {
              const backBlk = getBlockAt(col.bx, col.by - 1, bz);
              const hasBackRoof = backBlk && backBlk.type === 'blk_roof';
              if (!hasBackRoof && particles.length < 80 && Math.random() < dt * 3.0) {
                const xLeft = -HOME_HALF_PX + col.bx * TILE_PX - (scStruct - 1) * 24;
                const footWorldY = -HOME_HALF_PX + (col.by + 1) * TILE_PX - 3;
                particles.push({
                  x: xLeft + 36 * scStruct + (Math.random() - 0.5) * 4,
                  y: footWorldY - 4,
                  z: (bz * BLK_H_PX + 48) * scStruct,
                  vx: 7 + CONFIG.windStrength * 16 + (Math.random() - 0.5) * 4,
                  vy: -2 + (Math.random() - 0.5) * 3,
                  vz: 12 + Math.random() * 8,
                  gravity: -3,
                  life: 0,
                  maxLife: 1.9 + Math.random() * 1.1,
                  color: 'rgba(244, 241, 232, 1.0)',
                  size: 3,
                  vfxTop: true
                });
              }
            }
          }
        }

        for (let i = 0; i < state.structures.length; i++) {
          const s = state.structures[i];
          if (isTreeType(s.type)) {
            if (s.shakeTimer > 0) s.shakeTimer = Math.max(0, s.shakeTimer - dt);
            if (s.shakeCooldown > 0) s.shakeCooldown = Math.max(0, s.shakeCooldown - dt);
            if (particles.length < 76 && Math.random() < dt * (0.65 + CONFIG.windStrength * 1.45)) {
              const c = tileToWorldCenter(s.tx, s.ty, s.w, s.h);
              const footWorldY = -HOME_HALF_PX + (s.ty + s.h) * TILE_PX - 3;
              const span = (s.type === 'tree' ? 76 : (s.type === 'apple' ? 54 : 42)) * scStruct;
              const zBase = (s.type === 'tree' ? 82 : 52) * scStruct;
              const leafCol = s.type === 'pine'
                ? (Math.random() < 0.72 ? '#5c8a5e' : '#8f9e58')
                : (s.type === 'apple'
                  ? (Math.random() < 0.78 ? '#7eb84c' : '#c9d65c')
                  : (Math.random() < 0.65 ? '#8fc252' : '#d8b648'));
              particles.push({
                x: c.wx + (Math.random() - 0.5) * span,
                y: footWorldY - 4,
                z: zBase + Math.random() * 28 * scStruct,
                vx: 14 + CONFIG.windStrength * 24,
                vy: 4 + (Math.random() - 0.5) * 8,
                vz: -12,
                gravity: 12,
                life: 0,
                maxLife: 2.2 + Math.random() * 1.2,
                color: leafCol,
                size: 2,
                vfxTop: true
              });
            }
          } else if (s.type === 'campfire') {
            hasCampfire = true;
            if (particles.length < 82 && Math.random() < dt * 9.5) {
              const c = tileToWorldCenter(s.tx, s.ty, s.w, s.h);
              const footWorldY = -HOME_HALF_PX + (s.ty + s.h) * TILE_PX - 3;
              particles.push({
                x: c.wx + (Math.random() - 0.5) * 14 * scStruct,
                y: footWorldY - 4,
                z: (24 + Math.random() * 10) * scStruct,
                vx: (Math.random() - 0.5) * 8 + CONFIG.windStrength * 10,
                vy: -2 + (Math.random() - 0.5) * 4,
                vz: 14 + Math.random() * 16,
                gravity: -4,
                life: 0,
                maxLife: 0.9 + Math.random() * 0.7,
                color: Math.random() < 0.55 ? 'rgba(255, 196, 76, 1.0)' : 'rgba(242, 114, 44, 1.0)',
                size: 1,
                vfxTop: true
              });
            }
          }
        }

        // Moonlit fireflies
        if (currentNightMix > 0.45 && CONFIG.rainMix < 0.4 && particles.length < 56 && Math.random() < dt * 8) {
          particles.push({
            x: camera.x + Math.random() * lowW,
            y: camera.y + Math.random() * lowH,
            z: 4 + Math.random() * 14,
            vx: (Math.random() - 0.5) * 14 + 6 * CONFIG.windStrength,
            vy: (Math.random() - 0.5) * 10,
            vz: (Math.random() - 0.5) * 4,
            gravity: 0,
            life: 0,
            maxLife: 2.4 + Math.random() * 2.0,
            color: 'rgba(232, 245, 140, 1.0)',
            size: 1,
            vfxTop: true
          });
        }

        }

        for (let i = particles.length - 1; i >= 0; i--) {
          const pt = particles[i];
          pt.life += dt;
          if (pt.life >= pt.maxLife) {
            particles.splice(i, 1);
            continue;
          }
          pt.x += (pt.vx + CONFIG.windStrength * 10) * dt;
          pt.y += pt.vy * dt;
          pt.z = Math.max(0, pt.z + pt.vz * dt);
          pt.vz -= (pt.gravity !== undefined ? pt.gravity : 66) * dt;
          if (pt.z <= 0 && pt.gravity > 0) {
            pt.vx *= 0.75;
            pt.vy *= 0.75;
          }
        }

        const targetCamX = state.sceneMode === 'indoor'
          ? (player.x * 0.30 - lowW * 0.5)
          : (player.x - lowW * 0.5);
        const targetCamY = state.sceneMode === 'indoor'
          ? ((player.y - 16) * 0.30 - 12 - lowH * 0.5)
          : (player.y - lowH * 0.67);
        camera.x += (targetCamX - camera.x) * Math.min(1, dt * 6.0);
        camera.y += (targetCamY - camera.y) * Math.min(1, dt * 6.0);

        if (camera.trauma > 0) {
          camera.trauma = Math.max(0, camera.trauma - dt * 2.8);
          const shake = camera.trauma * camera.trauma * 3.0;
          camera.shakeX = (Math.random() * 2 - 1) * shake;
          camera.shakeY = (Math.random() * 2 - 1) * shake;
        } else {
          camera.shakeX = 0;
          camera.shakeY = 0;
        }

        const gustPhase = (elapsed % CONFIG.windPeriod) / CONFIG.windPeriod;
        const gustPulse = Math.pow(0.5 - 0.5 * Math.cos(gustPhase * Math.PI * 2), 2);
        AudioSys.updateAmbience(dt, gustPulse, hasCampfire);
      }

      function drawPixelRainOverlay(ctx) {
        if (CONFIG.rainMix <= 0.03) return;
        const dropCount = Math.floor(CONFIG.rainMix * 52);
        ctx.fillStyle = 'rgba(196, 218, 238, 1.0)';
        for (let i = 0; i < dropCount; i++) {
          const seed = i * 97.31;
          const rx = Math.floor(((seed * 13.7 + elapsed * (95 + CONFIG.windStrength * 45)) % (lowW + 24))) - 12;
          const ry = Math.floor(((seed * 29.1 + elapsed * 215) % (lowH + 24))) - 12;
          ctx.fillRect(rx, ry, 1, 2);
          ctx.fillRect(rx - 1, ry + 2, 1, 2);
        }
      }


      function drawOutdoorDoorIndicators(ctx, camPixX, camPixY, time) {
        const doors = getOutdoorDoorHotspots();
        const bob = Math.round(Math.sin(time * 5.2) * 1.5);
        for (let i = 0; i < doors.length; i++) {
          const d = doors[i];
          const hovered = pointer.active &&
            pointer.worldX >= d.clickMinX && pointer.worldX <= d.clickMaxX &&
            pointer.worldY >= d.clickMinY && pointer.worldY <= d.clickMaxY;
          const nearPlayer = Math.hypot(player.x - d.stepX, player.y - d.stepY) < 34;
          if (!hovered && !nearPlayer) continue;

          const sx = Math.round(d.doorX - camPixX);
          const sy = Math.round(d.doorFootY - 38 * Math.max(1, Math.round(CONFIG.structScale || 1)) - camPixY) + bob;
          // Crisp Stardew warm golden enter-arrow badge above door
          ctx.fillStyle = 'rgba(54, 31, 26, 1.0)';
          ctx.fillRect(sx - 5, sy - 6, 11, 9);
          ctx.fillStyle = 'rgba(255, 236, 152, 1.0)';
          ctx.fillRect(sx - 4, sy - 5, 9, 7);
          ctx.fillStyle = 'rgba(140, 72, 32, 1.0)';
          ctx.fillRect(sx, sy - 4, 1, 5);
          ctx.fillRect(sx - 1, sy - 3, 3, 1);
          ctx.fillRect(sx - 2, sy - 2, 5, 1);
        }
      }

      function renderIndoorCottageScene(ctx, camPixX, camPixY, time) {
        const OUT = '#361f1a';
        const ox = -camPixX;
        const oy = -camPixY;

        function iRect(x, y, w, h, hex) {
          if (w <= 0 || h <= 0) return;
          ctx.fillStyle = hex;
          ctx.fillRect(Math.round(ox + x), Math.round(oy + y), Math.round(w), Math.round(h));
        }

        function iBox(x, y, w, h, fillHex, outHex) {
          if (w <= 0 || h <= 0) return;
          iRect(x, y, w, h, outHex || OUT);
          if (w > 2 && h > 2) iRect(x + 1, y + 1, w - 2, h - 2, fillHex);
        }

        // 1. Cozy Stardew dark hearth void background
        ctx.fillStyle = '#171210';
        ctx.fillRect(0, 0, lowW, lowH);

        // 2. Cutaway Exterior Timber Framing (-156..+156, -134..+92)
        iBox(-156, -134, 312, 226, '#4a2b1a', '#26140e');
        iBox(-152, -130, 304, 218, '#6e4023', OUT);

        // 3. Back Wall Architecture (-148..+148, -126..-68)
        const ws = state.activeHouse.wallStyle || 'cream';
        if (ws === 'log') {
          for (let wy = -126; wy < -82; wy += 7) {
            iRect(-148, wy, 296, 6, '#b87840');
            iRect(-148, wy, 296, 1, '#d99b5e');
            iRect(-148, wy + 6, 296, 1, '#6e3f1d');
          }
        } else if (ws === 'stone') {
          iRect(-148, -126, 296, 44, '#8d9489');
          for (let sy = -124; sy < -84; sy += 8) {
            const off = ((sy + 200) % 16 === 0) ? 0 : 9;
            iRect(-148, sy + 7, 296, 1, '#5e635b');
            for (let sx = -144 + off; sx < 144; sx += 18) {
              iRect(sx, sy, 1, 7, '#5e635b');
              iRect(sx + 2, sy + 1, 8, 2, '#aeb5aa');
            }
          }
        } else {
          // Warm Stardew botanical cream-sage striped wallpaper
          iRect(-148, -126, 296, 44, '#f2e4c9');
          for (let sx = -144; sx < 146; sx += 8) {
            iRect(sx, -125, 3, 42, '#e8d6b5');
            if ((sx + 160) % 16 === 0) {
              iRect(sx + 1, -118, 1, 2, '#9ab584');
              iRect(sx + 1, -102, 1, 2, '#d98c7a');
            }
          }
        }

        // Exposed ceiling rafters & honey-oak wainscoting dado (-82..-68)
        iRect(-148, -126, 296, 5, '#5c3418');
        for (let bx = -140; bx <= 140; bx += 35) {
          iRect(bx - 2, -126, 5, 58, '#6e3f1d');
          iRect(bx - 1, -125, 1, 56, '#965b2c');
        }
        iRect(-148, -83, 296, 2, OUT);
        iRect(-148, -81, 296, 2, '#c9884d');
        iRect(-148, -79, 296, 11, '#965b2c');
        for (let wx = -144; wx < 144; wx += 12) {
          iRect(wx, -77, 9, 7, '#ad6e39');
          iRect(wx + 1, -76, 7, 1, '#c7854a');
        }
        iRect(-148, -68, 296, 1, OUT);

        // 4. Honey-Oak Tongue-and-Groove Floorboards (-148..+148, -67..+84)
        iRect(-148, -67, 296, 151, '#c4874d');
        for (let fy = -67; fy < 84; fy += 6) {
          const rowIdx = Math.floor((fy + 70) / 6);
          iRect(-148, fy + 5, 296, 1, '#8c552b');
          iRect(-148, fy, 296, 1, rowIdx % 2 === 0 ? '#d4985d' : '#cc8f54');
          const shift = (rowIdx % 3) * 14;
          for (let fx = -144 + shift; fx < 144; fx += 38) {
            iRect(fx, fy, 1, 5, '#8c552b');
            iRect(fx + 2, fy + 2, 1, 1, '#6e3f1d');
          }
        }
        // Soft ambient occlusion strip along back & side walls
        ctx.fillStyle = 'rgba(28, 16, 10, 0.22)';
        ctx.fillRect(Math.round(ox - 148), Math.round(oy - 67), 296, 5);
        ctx.fillRect(Math.round(ox - 148), Math.round(oy - 67), 5, 151);
        ctx.fillRect(Math.round(ox + 143), Math.round(oy - 67), 5, 151);

        // 5. Two Live-Sky Cottage Windows on Back Wall (synced with real-time clock & rain!)
        let skyTop = '#7ec8f5', skyBot = '#bce6ff';
        if (currentNightMix > 0.5) {
          skyTop = '#182442'; skyBot = '#293d66';
        } else if (currentDuskMix > 0.35) {
          skyTop = '#d96b52'; skyBot = '#f7be6d';
        }
        const winCenters = [-66, 86];
        for (let wi = 0; wi < winCenters.length; wi++) {
          const wx = winCenters[wi];
          iBox(wx - 15, -115, 30, 31, '#5c3418');
          iRect(wx - 12, -112, 24, 13, skyTop);
          iRect(wx - 12, -99,  24, 12, skyBot);
          if (currentNightMix > 0.5) {
            // Twinkling stars & crescent moon
            iRect(wx - 8, -109, 2, 2, '#fff5ba');
            iRect(wx + 5, -106, 1, 1, '#ffffff');
            iRect(wx - 2, -102, 1, 1, '#cbe0ff');
            if (wi === 1) {
              iRect(wx + 4, -110, 4, 4, '#ffe999');
              iRect(wx + 6, -110, 3, 3, skyTop);
            }
          } else {
            // Drifting pixel cumulus cloud + distant green meadow hill
            const clX = ((Math.floor(time * 2.2) + wi * 9) % 16) - 10;
            iRect(wx + clX, -108, 7, 3, '#ffffff');
            iRect(wx + clX + 2, -110, 4, 2, '#ffffff');
            iRect(wx - 12, -92, 24, 5, currentDuskMix > 0.35 ? '#5e7a48' : '#74ab52');
          }
          // Live raindrops streaking down window glass when raining!
          if (CONFIG.rainMix > 0.05) {
            ctx.fillStyle = 'rgba(205, 230, 255, 0.85)';
            for (let ri = 0; ri < 4; ri++) {
              const rx = wx - 10 + ((ri * 7 + Math.floor(time * 9)) % 20);
              const ry = -111 + ((ri * 11 + Math.floor(time * 28)) % 20);
              ctx.fillRect(Math.round(ox + rx), Math.round(oy + ry), 1, 3);
            }
          }
          // Mullion crossbars, lace curtains & sill flowerbox
          iRect(wx - 1, -112, 2, 25, '#f5e6c6');
          iRect(wx - 12, -100, 24, 2, '#f5e6c6');
          iRect(wx - 13, -113, 4, 24, '#fff7e8');
          iRect(wx + 9,  -113, 4, 24, '#fff7e8');
          iBox(wx - 17, -86, 34, 5, '#c9884d');
        }

        // Framed Meadow Painting & Pendulum Wall Clock
        iBox(8, -114, 18, 16, '#8c5329');
        iRect(11, -111, 12, 6, '#8dd0f7');
        iRect(11, -105, 12, 4, '#6eb04b');
        iRect(15, -109, 3, 3, '#ffe270');
        if ( state.activeHouse.isMill ) {
          // Decorative brass windmill gear emblem above kitchen wall
          iBox(-118, -115, 14, 14, '#d9a441');
          iRect(-113, -110, 4, 4, '#5c3418');
        } else {
          // Stardew pendulum wall clock cleanly mounted on left parlor wall (-118..-106)
          iBox(-118, -117, 12, 18, '#6e3f1d');
          iRect(-115, -114, 6, 6, '#fff8e6');
          iRect(-113, -113, 1, 3, '#361f1a');
          iRect(-113, -111, 2, 1, '#361f1a');
          const pendX = Math.round(Math.sin(time * 3.14) * 1.5);
          iRect(-113 + pendX, -105, 2, 4, '#ffd45e');
        }

        // 6. Woven Parlor Area Rug, Bedroom Rug, Hearth Cushion & Welcome Exit Doormat
        // Central crimson & cream parlor rug (-46..+42, -2..+44)
        iBox(-46, -2, 88, 46, '#8f2d32', '#52181b');
        iBox(-42,  2, 80, 38, '#b54346', '#f2dec0');
        iBox(-34,  8, 64, 26, '#8f2d32', '#e8cfa8');
        for (let fx = -44; fx <= 40; fx += 4) {
          iRect(fx, -4, 2, 2, '#f2dec0');
          iRect(fx, 44, 2, 2, '#f2dec0');
        }

        // Sage bedroom rug (+78..+140, -56..+4)
        iBox(78, -56, 62, 60, '#5e8c6a', '#395742');
        iBox(83, -51, 52, 50, '#78ab84', '#dcebd8');

        // Cozy quilted hearth floor cushion (-29..-7, -40..-26)
        iBox(-29, -40, 22, 13, '#d96b52', OUT);
        iRect(-27, -38, 18, 4, '#f29579');
        iRect(-20, -35, 4, 2, '#ffe596');

        // Bottom Threshold Exit Doormat (-24..+24, +68..+86)
        iRect(-26, 78, 52, 14, '#8c552b');
        iBox(-22, 68, 44, 15, '#b87d4b', OUT);
        iBox(-19, 71, 38, 9,  '#d69e69', '#7d4e27');
        // Subtle animated golden exit chevron on doormat
        const exitBob = Math.round(Math.sin(time * 4.6) * 1.0);
        iRect(-3, 73 + exitBob, 7, 2, '#fff2b2');
        iRect(-2, 75 + exitBob, 5, 2, '#ffd45e');
        iRect(-1, 77 + exitBob, 3, 1, '#d98a2b');

        // Front Cutaway Wall Bottom Border (framing left & right of doorway)
        iBox(-152, 82, 128, 8, '#361f1a', '#22120d');
        iRect(-150, 83, 124, 3, '#6e3f1d');
        iBox(24, 82, 128, 8, '#361f1a', '#22120d');
        iRect(26, 83, 124, 3, '#6e3f1d');

        // 7. Slanted Window Sunbeams / Moonbeams on Floorboards
        const beamRgba = currentNightMix > 0.5
          ? 'rgba(130, 175, 245, 0.11)'
          : (currentDuskMix > 0.35 ? 'rgba(255, 176, 84, 0.16)' : 'rgba(255, 244, 184, 0.15)');
        ctx.fillStyle = beamRgba;
        for (let wi = 0; wi < winCenters.length; wi++) {
          const wx = winCenters[wi];
          for (let s = 0; s < 38; s += 2) {
            ctx.fillRect(Math.round(ox + wx - 12 + s * 0.35), Math.round(oy - 66 + s), 26, 2);
          }
        }
        // Warm flickering hearth floor glow
        if (state.indoorFireLit) {
          const flick = 0.16 + 0.04 * Math.sin(time * 11.0);
          ctx.fillStyle = 'rgba(255, 152, 56, ' + flick.toFixed(3) + ')';
          ctx.fillRect(Math.round(ox - 48), Math.round(oy - 54), 60, 32);
          ctx.fillStyle = 'rgba(255, 200, 96, ' + (flick * 0.7).toFixed(3) + ')';
          ctx.fillRect(Math.round(ox - 36), Math.round(oy - 50), 36, 20);
        }

        // 8. Y-Sorted Furniture & Residents!
        const items = [];
        for (let i = 0; i < residents.length; i++) {
          items.push({ y: residents[i].y, kind: 'resident', ref: residents[i] });
        }

        // Back-row furniture (y ~ -48..-42)
        items.push({
          y: -46,
          kind: 'prop',
          draw() {
            // Country Kitchen Counter & Stove (-142..-84)
            iBox(-142, -84, 58, 40, '#8c5329');
            iRect(-140, -82, 54, 8, '#f5e6c6');
            for (let cx = -138; cx < -88; cx += 6) {
              iRect(cx, -89, 3, 5, '#78a89a');
              iRect(cx + 3, -89, 3, 5, '#f7f2e4');
            }
            // Cabinet doors + brass knobs
            iBox(-139, -72, 23, 24, '#ad6e39');
            iRect(-120, -61, 2, 3, '#ffd45e');
            // Cast-iron stove & copper kettle
            iBox(-114, -74, 28, 28, '#3a3f47');
            iBox(-109, -64, 18, 13, '#26292e');
            iRect(-106, -61, 12, 7, '#ff9d3b');
            // Copper tea kettle + cutting board & honey jar
            iBox(-107, -82, 11, 9, '#d97941');
            iRect(-105, -85, 7, 3, '#8c4422');
            iRect(-136, -81, 11, 5, '#deb078');
            iBox(-122, -84, 6, 7, '#f5b841');
            iRect(-122, -86, 6, 2, '#d94c4c');

            // Brick & Stone Crackling Fireplace (-38..+2)
            iBox(-38, -108, 40, 60, '#8f4738');
            for (let by = -104; by < -52; by += 6) {
              const shift = ((by + 120) % 12 === 0) ? 0 : 5;
              iRect(-36, by + 5, 36, 1, '#5e2b22');
              for (let bx = -34 + shift; bx < -2; bx += 10) {
                iRect(bx, by, 1, 5, '#5e2b22');
              }
            }
            // Oak mantelpiece + potted ivy & candle
            iBox(-42, -112, 48, 7, '#6e3f1d');
            iRect(-40, -111, 44, 2, '#ad6e39');
            iBox(-36, -119, 8, 8, '#b85c3b');
            iRect(-38, -122, 12, 5, '#4c8743');
            iRect(-39, -117, 3, 6, '#5ea152');
            iBox(-8, -120, 5, 9, '#fff6db');
            iRect(-6, -123, 2, 3, '#ffcf56');
            // Hearth firebox & animated flames
            iBox(-31, -76, 26, 28, '#261b18');
            iBox(-27, -55, 18, 5, '#6e3f1d');
            if (state.indoorFireLit) {
              const f1 = Math.round(Math.sin(time * 13.0) * 2.5);
              const f2 = Math.round(Math.cos(time * 17.0) * 2.0);
              iRect(-25, -62, 14, 8, '#f26d29');
              iRect(-23 + Math.round(f2 * 0.4), -69 - Math.abs(f1), 10, 10 + Math.abs(f1), '#ffba3b');
              iRect(-20 + Math.round(f1 * 0.4), -66 - Math.abs(f2), 5, 7 + Math.abs(f2), '#fff6ba');
            }

            // Tall Oak Bookshelf (+28..+68)
            iBox(28, -108, 40, 58, '#7d4922');
            iRect(30, -106, 36, 3, '#b87942');
            const shelfYs = [-94, -80, -66];
            const bookCols = ['#c94c4c', '#4c82a8', '#5e9c60', '#d9a441', '#8e629e', '#d97941'];
            for (let si = 0; si < shelfYs.length; si++) {
              const sy = shelfYs[si];
              iRect(30, sy, 36, 12, '#4a2b18');
              for (let bx = 31; bx < 63; bx += 4) {
                const bh = 8 + ((bx * 7 + si * 3) % 4);
                const bCol = bookCols[(bx + si * 2) % bookCols.length];
                iRect(bx, sy + (12 - bh), 3, bh, bCol);
                iRect(bx, sy + (12 - bh) + 1, 3, 1, '#f5e6c6');
              }
              iRect(29, sy + 12, 38, 2, '#9e6234');
            }
            // Nightstand & amber lamp (+74..+92)
            iBox(74, -68, 17, 20, '#8c5329');
            iRect(76, -66, 13, 3, '#c4844b');
            iRect(81, -59, 3, 2, '#ffd45e');
            iBox(78, -79, 9, 8, '#ffe28a');
            iRect(81, -71, 3, 4, '#6e3f1d');
          }
        });

        // Cottage Patchwork Bed (+94..+142, foot at y = -6)
        items.push({
          y: -6,
          kind: 'prop',
          draw() {
            // Headboard
            iBox(94, -76, 48, 18, '#7d4922');
            iRect(97, -73, 42, 4, '#b87942');
            // Mattress & fluffy cream pillows
            iBox(94, -60, 48, 52, '#f7f2e4');
            iBox(98, -58, 18, 11, '#ffffff', '#bfa98e');
            iBox(119, -58, 18, 11, '#ffffff', '#bfa98e');
            // Cozy patchwork berry & clover quilt
            iBox(95, -45, 46, 35, '#a83b42');
            iRect(97, -43, 42, 5, '#f5e6c6');
            for (let qy = -36; qy < -14; qy += 8) {
              for (let qx = 98; qx < 136; qx += 10) {
                const alt = ((qx + qy) % 20 === 0);
                iRect(qx, qy, 8, 6, alt ? '#6a9c68' : '#d96b52');
              }
            }
            // Footboard
            iBox(94, -13, 48, 9, '#8c5329');
            iRect(96, -12, 44, 2, '#c4844b');
          }
        });

        // Left & Right Cushioned Armchairs (sort y = 14 so seated character at y = 23 always sits cleanly on the cushion!)
        items.push({
          y: 14,
          kind: 'prop',
          draw() {
            // Left velvet armchair (-49..-23)
            iBox(-49, -6, 26, 20, '#8c3b3f');
            iRect(-46, -3, 20, 5, '#b55358');
            iBox(-51, 8, 30, 13, '#a6464b');
            iBox(-47, 9, 22, 8, '#f2dec0');
            iBox(-48, 19, 5, 5, '#5c3418');
            iBox(-28, 19, 5, 5, '#5c3418');

            // Right sage armchair (+21..+47)
            iBox(21, -6, 26, 20, '#4e7d63');
            iRect(24, -3, 20, 5, '#6da184');
            iBox(19, 8, 30, 13, '#5d9174');
            iBox(23, 9, 22, 8, '#f2dec0');
            iBox(22, 19, 5, 5, '#5c3418');
            iBox(42, 19, 5, 5, '#5c3418');
          }
        });

        // Central Round Oak Tea Table (foot at y = 27)
        items.push({
          y: 27,
          kind: 'prop',
          draw() {
            iBox(-11, 16, 5, 11, '#5c3418');
            iBox(6,   16, 5, 11, '#5c3418');
            iBox(-16, 4, 32, 14, '#ad6e39');
            iRect(-13, 6, 26, 3, '#d6985c');
            // Lace runner, porcelain teapot & berry shortcake
            iRect(-8, 7, 16, 8, '#fff8eb');
            iBox(-7, 0, 8, 8, '#f0f5fa');
            iRect(-5, -2, 4, 2, '#78a8d9');
            iBox(3, 3, 8, 6, '#ffe5b8');
            iRect(5, 1, 4, 3, '#e34f66');
          }
        });

        // Study Desk & Banker's Lamp (lower-left, foot at y = 46)
        items.push({
          y: 46,
          kind: 'prop',
          draw() {
            iBox(-142, -2, 30, 48, '#8c5329');
            iRect(-140, 0, 26, 42, '#ad6e39');
            // Open notebook & inkwell
            iBox(-136, 14, 18, 14, '#fff9ed');
            iRect(-128, 15, 1, 12, '#bfa98e');
            iRect(-134, 18, 5, 1, '#7a6a58');
            iRect(-134, 21, 5, 1, '#7a6a58');
            // Classic emerald-shade banker's desk lamp
            iBox(-135, -8, 12, 7, '#3f8c5e');
            iRect(-133, -7, 8, 2, '#68bf8a');
            iRect(-130, -1, 3, 6, '#d9a441');
            ctx.fillStyle = 'rgba(255, 236, 150, 0.24)';
            ctx.fillRect(Math.round(ox - 138), Math.round(oy - 1), 22, 16);
            // Wooden round stool (-110..-98, y=24..36)
            iBox(-111, 21, 14, 9, '#c4844b');
            iBox(-109, 29, 4, 7, '#6e3f1d');
            iBox(-101, 29, 4, 7, '#6e3f1d');
          }
        });

        // Foreground Corner Lush Potted Pixel Plants & Yarn Basket (foot at y = 76)
        items.push({
          y: 76,
          kind: 'prop',
          draw() {
            // Left terracotta pot with multi-leaf pixel Monstera fronds
            iBox(-139, 61, 14, 14, '#b85c3b');
            iBox(-141, 57, 18, 5, '#d1724d');
            iRect(-139, 58, 12, 1, '#e89572');
            const frondsL = [[-145, 47, 9, 9, '#3a7342'], [-130, 46, 10, 10, '#3a7342'], [-141, 40, 11, 11, '#4f9656'], [-133, 37, 10, 11, '#63ad66']];
            for (let fi = 0; fi < frondsL.length; fi++) {
              const f = frondsL[fi];
              iBox(f[0], f[1], f[2], f[3], f[4]);
            }
            iRect(-138, 42, 4, 2, '#8cd487');
            iRect(-131, 39, 4, 2, '#8cd487');
            iRect(-133, 52, 2, 6, '#365e38');

            // Right woven planter with cascading Boston fern + wool yarn basket
            iBox(123, 60, 15, 15, '#a87240');
            iBox(122, 57, 17, 5, '#c48a54');
            iBox(118, 49, 10, 9, '#3e7d48');
            iBox(132, 49, 10, 9, '#3e7d48');
            iBox(122, 43, 16, 11, '#559e5c');
            iBox(125, 39, 10, 7, '#72bf74');
            iRect(127, 41, 5, 2, '#9ce096');

            // Cozy knitting yarn basket beside right fern
            iBox(104, 64, 15, 11, '#c99663');
            iRect(106, 66, 11, 2, '#9e6d3e');
            iBox(106, 59, 6, 6, '#f26b8a');
            iBox(111, 60, 6, 5, '#6da8f7');
          }
        });

        items.sort((a, b) => a.y - b.y);
        for (let i = 0; i < items.length; i++) {
          const it = items[i];
          if (it.kind === 'resident') {
            drawRanger(ctx, it.ref.x - camPixX, it.ref.y - camPixY, it.ref, time);
          } else {
            it.draw();
          }
        }
      }

      function renderScene() {
        const camPixX = Math.floor(camera.x + camera.shakeX);
        const camPixY = Math.floor(camera.y + camera.shakeY);

        for (let i = 0; i < FIELD_SIZE * FIELD_SIZE; i++) {
          const o = i * 4;
          fieldBytes[o]     = Math.max(0, Math.min(255, Math.round((fieldPushX[i] * 0.5 + 0.5) * 255)));
          fieldBytes[o + 1] = Math.max(0, Math.min(255, Math.round((fieldPushY[i] * 0.5 + 0.5) * 255)));
          fieldBytes[o + 2] = Math.max(0, Math.min(255, Math.round(fieldTrample[i] * 255)));
          fieldBytes[o + 3] = Math.max(0, Math.min(255, Math.round(fieldGust[i] * 255)));
        }
        gl.activeTexture(gl.TEXTURE0);
        gl.bindTexture(gl.TEXTURE_2D, interactTex);
        gl.pixelStorei(gl.UNPACK_FLIP_Y_WEBGL, false);
        gl.texSubImage2D(gl.TEXTURE_2D, 0, 0, 0, FIELD_SIZE, FIELD_SIZE, gl.RGBA, gl.UNSIGNED_BYTE, fieldBytes);

        entCtx.clearRect(0, 0, lowW, lowH);

        if (player.targetX !== null && player.targetY !== null && !CONFIG.autoRoam) {
          const tx = Math.round(player.targetX - camPixX);
          const ty = Math.round(player.targetY - camPixY);
          entCtx.fillStyle = 'rgba(235, 224, 148, 0.99)';
          entCtx.fillRect(tx - 3, ty, 2, 1);
          entCtx.fillRect(tx + 2, ty, 2, 1);
          entCtx.fillRect(tx, ty - 2, 1, 2);
          entCtx.fillRect(tx, ty + 1, 1, 2);
        }

        if (state.sceneMode === 'indoor') {
          renderIndoorCottageScene(entCtx, camPixX, camPixY, elapsed);
          for (let i = 0; i < particles.length; i++) {
            const pt = particles[i];
            const px = Math.round(pt.x - camPixX);
            const py = Math.round(pt.y - pt.z - camPixY);
            if (px < 0 || px >= lowW || py < 0 || py >= lowH) continue;
            entCtx.fillStyle = pt.color;
            entCtx.fillRect(px, py, pt.size, pt.size);
          }
        } else {
          // Back-to-front isometric Y-sort across structures, both chibi residents, and critters
          const drawList = [];
          for (let i = 0; i < residents.length; i++) {
            drawList.push({ y: residents[i].y, kind: 'resident', ref: residents[i] });
          }
          for (let i = 0; i < critters.length; i++) {
            drawList.push({ y: critters[i].y, kind: 'critter', ref: critters[i] });
          }
          const seenBlockRows = new Set();
          for (let i = 0; i < state.blockCols.length; i++) {
            const col = state.blockCols[i];
            if (col.stack.length > 0 && !seenBlockRows.has(col.by)) {
              seenBlockRows.add(col.by);
              const rowFootY = -HOME_HALF_PX + (col.by + 1) * TILE_PX - 2;
              drawList.push({ y: rowFootY, kind: 'block_row', by: col.by });
            }
          }
          const scSort = Math.max(1, Math.round(CONFIG.structScale || 1));
          for (let i = 0; i < state.structures.length; i++) {
            const s = state.structures[i];
            const footY = -HOME_HALF_PX + (s.ty + s.h) * TILE_PX - 3;
            if (s.type === 'chair') {
              drawList.push({ y: footY - 30 * scSort, kind: 'struct', ref: s, layer: 'terrace' });
              drawList.push({ y: footY - 14 * scSort, kind: 'struct', ref: s, layer: 'furniture' });
              drawList.push({ y: footY + 4 * scSort,  kind: 'struct', ref: s, layer: 'canopy' });
            } else if (s.type === 'campfire') {
              drawList.push({ y: footY - 14 * scSort, kind: 'struct', ref: s, layer: 'benches' });
              drawList.push({ y: footY - 2 * scSort,  kind: 'struct', ref: s, layer: 'hearth' });
            } else {
              drawList.push({ y: footY + 1, kind: 'struct', ref: s, layer: 'all' });
            }
          }
          drawList.sort((a, b) => a.y - b.y);

          // Pass 0: Render all ground contact shadows onto empty entCtx first so shadows NEVER darken or corrupt sprite alpha!
          outdoorShadowPass = true;
          const scSh = Math.max(1, Math.round(CONFIG.structScale || 1));
          const scChSh = Math.max(1, Math.round(CONFIG.charScale || 1));
          for (let i = 0; i < state.blockCols.length; i++) {
            const col = state.blockCols[i];
            if (!col.stack || col.stack.length === 0) continue;
            const xLeft = Math.round(-HOME_HALF_PX + col.bx * TILE_PX - (scSh - 1) * 24 - camPixX);
            const bfy = Math.round((-HOME_HALF_PX + (col.by + 1) * TILE_PX - 3) - camPixY);
            drawGroundShadow(entCtx, xLeft - 4 * scSh, bfy - 5 * scSh, (BLK_W_PX + 8) * scSh, 9 * scSh, 0.27);
          }
          for (let i = 0; i < state.structures.length; i++) {
            const s = state.structures[i];
            const pos = tileToWorldCenter(s.tx, s.ty, s.w, s.h);
            const sx = Math.round(pos.wx - camPixX);
            const fy = Math.round((-HOME_HALF_PX + (s.ty + s.h) * TILE_PX - 3) - camPixY);
            if (s.type === 'chair') {
              drawGroundShadow(entCtx, sx - 44 * scSh, fy - 12 * scSh, 88 * scSh, 16 * scSh, 0.26);
            } else if (s.type === 'campfire') {
              drawGroundShadow(entCtx, sx - 46 * scSh, fy - 12 * scSh, 26 * scSh, 8 * scSh, 0.24);
              drawGroundShadow(entCtx, sx + 20 * scSh, fy - 12 * scSh, 26 * scSh, 8 * scSh, 0.24);
              drawGroundShadow(entCtx, sx - 22 * scSh, fy - 10 * scSh, 44 * scSh, 14 * scSh, 0.26);
            } else if (s.type === 'lantern') {
              drawGroundShadow(entCtx, sx - 12 * scSh, fy - 5 * scSh, 24 * scSh, 8 * scSh, 0.26);
            } else if (isTreeType(s.type)) {
              const shHalfW = s.type === 'tree' ? 46 : (s.type === 'apple' ? 32 : 25);
              drawGroundShadow(entCtx, sx - (shHalfW - 6) * scSh, fy - 11 * scSh, (shHalfW * 2 - 12) * scSh, 15 * scSh, 0.25);
              drawGroundShadow(entCtx, sx - shHalfW * scSh, fy - 8 * scSh, shHalfW * 2 * scSh, 10 * scSh, 0.25);
            }
          }
          for (let i = 0; i < residents.length; i++) {
            const p = residents[i];
            const airLift = (p.z || 0) + ((p.pose === 'stand') ? Math.abs(Math.sin(p.walkPhase || 0)) * 3.2 * (p.gait || 0) : 0);
            const shadowScale = Math.max(0.55, 1.0 - airLift * 0.032);
            const shW = Math.round(22 * scChSh * shadowScale);
            const shH = Math.max(2, Math.round(5 * scChSh * shadowScale));
            const rxS = Math.round(p.x - camPixX);
            const ryS = Math.round(p.y - camPixY);
            drawGroundShadow(entCtx, rxS - Math.floor(shW * 0.5), ryS - Math.floor(shH * 0.6), shW, shH, 0.26);
          }
          for (let i = 0; i < critters.length; i++) {
            const c = critters[i];
            const csx = Math.round(c.x - camPixX);
            const csy = Math.round(c.y - camPixY);
            if (c.kind === 0) drawGroundShadow(entCtx, csx - 8, csy - 2, 16, 4, 0.22);
            else if (c.kind === 1) drawGroundShadow(entCtx, csx - 6, csy - 2, 12, 4, 0.22);
            else drawGroundShadow(entCtx, csx - 3, csy - 1, 6, 3, 0.16);
          }
          outdoorShadowPass = false;

          for (let i = 0; i < drawList.length; i++) {
            const item = drawList[i];
            if (item.kind === 'resident') {
              drawRanger(entCtx, item.ref.x - camPixX, item.ref.y - camPixY, item.ref, elapsed);
            } else if (item.kind === 'critter') {
              drawCritter(entCtx, item.ref, camPixX, camPixY, elapsed);
            } else if (item.kind === 'block_row') {
              drawBlockRow(entCtx, item.by, camPixX, camPixY, elapsed, currentNightMix);
            } else {
              drawHomesteadStruct(entCtx, item.ref, camPixX, camPixY, elapsed, currentNightMix, item.layer);
            }
          }

          drawOutdoorDoorIndicators(entCtx, camPixX, camPixY, elapsed);

          for (let i = 0; i < particles.length; i++) {
            const pt = particles[i];
            const px = Math.round(pt.x - camPixX);
            const py = Math.round(pt.y - pt.z - camPixY);
            if (px < 0 || px >= lowW || py < 0 || py >= lowH) continue;
            entCtx.fillStyle = pt.color;
            entCtx.fillRect(px, py, pt.size, pt.size);
          }

          drawPixelRainOverlay(entCtx);
        }

        gl.activeTexture(gl.TEXTURE1);
        gl.bindTexture(gl.TEXTURE_2D, entityTex);
        gl.pixelStorei(gl.UNPACK_FLIP_Y_WEBGL, true);
        gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, entCanvas);

        gl.uniform2f(U.uRes, lowW, lowH);
        gl.uniform2f(U.uCamPix, camPixX, camPixY);
        gl.uniform1f(U.uTime, elapsed);
        gl.uniform1f(U.uGrassDensity, CONFIG.grassDensity);
        gl.uniform1f(U.uFlowerDensity, CONFIG.flowerDensity);
        gl.uniform1f(U.uWindStrength, CONFIG.windStrength);
        gl.uniform1f(U.uWindPeriod, CONFIG.windPeriod);
        gl.uniform1f(U.uCloudShadow, CONFIG.cloudShadow);
        gl.uniform1f(U.uRainAmount, CONFIG.rainMix);
        gl.uniform1f(U.uDuskMix, currentDuskMix);
        gl.uniform1f(U.uNightMix, currentNightMix);
        gl.uniform1f(U.uIndoorMix, state.sceneMode === 'indoor' ? 1.0 : 0.0);
        gl.uniform1f(U.uTransitionFade, state.doorFade);

        gl.drawArrays(gl.TRIANGLES, 0, 3);
      }

      let rafId = 0;
      function frame(now) {
        const rawDt = Math.max(0, (now - lastTime) / 1000);
        lastTime = now;
        const dt = Math.min(0.05, rawDt);

        fpsFrames++;
        fpsAccum += rawDt;
        if (fpsAccum >= 0.5) {
          currentFps = Math.round(fpsFrames / fpsAccum);
          fpsFrames = 0;
          fpsAccum = 0;
        }

        stepSimulation(dt);
        renderScene();
        rafId = requestAnimationFrame(frame);
      }

      // =========================================================================
      // 12. PROGRAMMATIC ENGINE API & AUTOMATED PLAYABILITY SELF-TEST
      // =========================================================================
      window.MeadowDemo = {
        config: CONFIG,
        state,
        residents,
        registry: charRegistry,
        getRoster: getCharacterRoster,
        getCharacters: () => getCharacterRoster().characters,
        selectCharacter: (idOrIdx, opts) => switchActiveCharacter(idOrIdx, opts),
        switchCharacter: () => switchActiveCharacter((state.activeCharIdx + 1) % residents.length),
        registerCharacter: registerRuntimeCharacter,
        registerCharacterFromUrls: registerRuntimeCharacterFromUrls,
        updateCharacter: updateRuntimeCharacter,
        unregisterCharacter: unregisterRuntimeCharacter,
        enterHouse: () => requestEnterHouse(null),
        exitHouse: () => requestExitHouse(),
        setPixelScale: (sc) => {
          CONFIG.pixelScale = Math.max(1, Math.min(4, Math.round(sc)));
          updateViewportSize();
        },
        setLighting: (preset) => {
          CONFIG.lightPreset = preset; // -1: real-time clock, 0: day, 1: dusk, 2: night
          clockCheckAccum = 1.0;
        },
        setRain: (amount) => {
          CONFIG.rainMix = Math.max(0, Math.min(1, Number(amount) || 0));
        },
        walkTo: (gx, gy, opts) => setActorDestination(player, gx, gy, Object.assign({ manual: true, nextPose: 'stand' }, opts || {})),
        findPath: (gx, gy, isSeat) => computeSmoothPath(player, player.x, player.y, gx, gy, Boolean(isSeat)),
        stepSim: (dt) => stepSimulation(dt)
      };

      window.__gameSelfTest = function () {
        const finitePlayer = residents.every((r) => Number.isFinite(r.x) && Number.isFinite(r.y));
        const finiteCritters = critters.every((c) => Number.isFinite(c.x) && Number.isFinite(c.y));
        const glErr = gl.getError();
        return {
          ok: Boolean(program) && finitePlayer && finiteCritters && glErr === gl.NO_ERROR,
          glError: glErr,
          lowRes: [lowW, lowH],
          structures: state.structures.length,
          blockCols: state.blockCols.length,
          sceneMode: state.sceneMode,
          doorsCount: getOutdoorDoorHotspots().length,
          critterCount: critters.length,
          fps: currentFps,
          enterHouse: () => { requestEnterHouse(null); },
          exitHouse: () => { requestExitHouse(); },
          getResidents: () => residents.map((r) => ({ id: r.charId, name: r.name, x: r.x, y: r.y, pose: r.pose, facingUp: r.facingUp })),
          worldToClient: (wx, wy) => ({
            clientX: (wx - Math.floor(camera.x)) * Math.round(CONFIG.pixelScale),
            clientY: (wy - Math.floor(camera.y)) * Math.round(CONFIG.pixelScale)
          })
        };
      };

      emitRosterChange();

      window.addEventListener('load', () => {
        if (rafId) cancelAnimationFrame(rafId);
        activeShockwaves.push({ x: 0, y: 12, radius: 4, maxRadius: 44, speed: 135, life: 0.8 });
        lastTime = performance.now();
        stepSimulation(0.016);
        renderScene();
        emitRosterChange();
        rafId = requestAnimationFrame(frame);
      });
}

bootMeadowDemo();

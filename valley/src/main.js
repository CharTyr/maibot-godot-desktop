// Mai Valley · Wave 3 核心场景与系统总集成引擎 (main.js)
// 串联 18 个模块化源码：WebGL2 HD-2D 双通道管线、整栋房屋与晴日浅水海岸、7 套切面室内、
// 10 部位关节弹簧物理、多居民自治模拟、像素捏人工坊、绘本手账 HUD 与 MaiBot/Hermes 大脑。

import {
  DEFAULTS, CONFIG, HOME_GRID, TILE_PX, HOME_HALF_PX, isTreeType, state
} from './config.js';
import { AudioSys } from './audio.js';
import { createHd2dPipeline, HD2D_QUALITY } from './shaders.js';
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
import {
  HOUSE_SPRITES,
  drawSoftTreeShadow,
  renderHouseSprite
} from './sprites-houses.js';
import {
  FURNITURE_CATALOG,
  renderFurnitureSprite
} from './sprites-furniture.js';
import {
  ITEMS_CATALOG,
  renderItemIcon,
  renderCropStage
} from './sprites-items.js';
import {
  HOUSE_TYPES,
  RESIDENT_PRESETS,
  ISLAND_LOTS,
  ISLAND_TOWN_SCENERY,
  ISLAND_SURFACE_ZONES,
  ISLAND_TREES_LAYOUT,
  getHouseIndoorLayout,
  getHouseExteriorSpec,
  buildRoomColliders,
  getRoomSeatSpots
} from './world-data.js';
import { SAVE_STORAGE_KEY } from './save-system.js';
import { MaiBotBrain } from './agent-brain.js';
import {
  GAMEPLAY_PRESETS,
  createGameplayEngine
} from './gameplay.js';
import {
  renderHouseInteriorScene,
  hitTestIndoorScene,
  isPointInsideRoom
} from './indoor-renderer.js';
import {
  openCharacterAtelierModal,
  compilePaperDollRecipe
} from './char-customizer.js';
import { createValleyHud } from './ui-hud.js';

export function bootMeadowDemo() {
      // =========================================================================
      // 1. URL PARAMETERS & WEBGL2 + HD-2D 2-PASS PIPELINE SETUP
      // =========================================================================
      const urlParams = (typeof URLSearchParams !== 'undefined')
        ? new URLSearchParams(window.location.search)
        : null;
      const paramMode = urlParams ? urlParams.get('mode') : null; // 'slice' | 'full' | 'new'
      const paramSkipTitle = urlParams ? (urlParams.get('skipTitle') === '1' || urlParams.get('skipTitle') === 'true') : false;
      const paramChar = urlParams ? urlParams.get('char') : null;
      const paramHd2d = urlParams ? urlParams.get('hd2d') : null;
      const paramLighting = urlParams ? urlParams.get('lighting') : null;

      if (paramHd2d !== null && Number.isFinite(Number(paramHd2d))) {
        CONFIG.hd2dQuality = Math.max(0, Math.min(2, Math.round(Number(paramHd2d))));
      }
      if (paramLighting !== null && Number.isFinite(Number(paramLighting))) {
        CONFIG.lightPreset = Math.max(-1, Math.min(2, Math.round(Number(paramLighting))));
      }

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
        if (errorBanner) errorBanner.style.display = 'flex';
        window.__gameSelfTest = () => ({ ok: false, reason: 'WebGL2 unavailable' });
        return;
      }

      let lowW = 480;
      let lowH = 270;
      let hd2d = null;
      try {
        hd2d = createHd2dPipeline(gl, { width: lowW, height: lowH, quality: CONFIG.hd2dQuality });
      } catch (err) {
        if (errorBanner) errorBanner.style.display = 'flex';
        const errText = document.getElementById('errorText');
        if (errText) errText.textContent = err.message || String(err);
        window.__gameSelfTest = () => ({ ok: false, reason: err.message || String(err) });
        return;
      }

      // =========================================================================
      // 2. TEXTURES: TOROIDAL GRASS FIELD, ENTITY DEPTH CANVAS & HOMESTEAD MAP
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

      // Dedicated Pass-0 outdoor shadow compositor canvas (composited once onto entCtx at globalAlpha <= 0.33 so
      // overlapping building/tree/furniture/resident shadows deepen naturally with ZERO lighter halo rings & NEVER exceed 0.40!)
      const shadowCanvas = document.createElement('canvas');
      const shadowCtx = shadowCanvas.getContext('2d', { willReadFrequently: false });
      shadowCtx.imageSmoothingEnabled = false;

      const entityTex = gl.createTexture();
      gl.activeTexture(gl.TEXTURE1);
      gl.bindTexture(gl.TEXTURE_2D, entityTex);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.NEAREST);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.NEAREST);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);

      // 128x128 Homestead Data: R=tileType (0=grass,1=cobble,2=oak_deck,3=garden,4=water), G=seed, B=warmLight, A=breeze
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
        shadowCanvas.width = lowW;
        shadowCanvas.height = lowH;
        shadowCtx.imageSmoothingEnabled = false;
        gl.viewport(0, 0, lowW, lowH);
        if (hd2d) hd2d.resize(lowW, lowH);
      }
      window.addEventListener('resize', updateViewportSize);
      updateViewportSize();

      // =========================================================================
      // 3. GRID HELPERS, GAMEPLAY ENGINE & CHARACTER REGISTRY SYNC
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
        return tx >= 0 && tx < HOME_GRID && ty >= 0 && ty < HOME_GRID;
      }

      const charRegistry = createCharacterRegistry(CHARACTER_MANIFEST, CHARACTER_SPRITE_PACKS);
      const chatLogsByResident = {};   // rid -> [{ from, text, time }]
      const brainConfigsByResident = {}; // rid -> { backend, maibot, hermes }
      const speechBubbles = new Map(); // rid -> { text, timer, maxTimer, delay, thinking?, caption? }
      const portraitCache = new Map(); // rid -> crisp 3x pixel headshot PNG dataURL
      let lastOverheadBubbles = [];
      let hud = null;

      function invalidatePortraitCache(residentId) {
        if (residentId) portraitCache.delete(residentId);
        else portraitCache.clear();
      }

      function getResidentPortraitUrl(residentId) {
        if (!residentId || typeof document === 'undefined') return '';
        if (portraitCache.has(residentId)) return portraitCache.get(residentId);
        const pack = charRegistry.getSprites(residentId);
        const sp = pack && (pack.front || pack.sit);
        if (!sp || !Array.isArray(sp.open) || !Array.isArray(sp.pal)) return '';

        const sc = 3;
        const cropW = 30;
        const cropH = 30;
        const cv = document.createElement('canvas');
        cv.width = cropW * sc;
        cv.height = cropH * sc;
        const pctx = cv.getContext('2d');
        pctx.imageSmoothingEnabled = false;

        // Crop upper headshot rows 0..30 centered around anchorX so hat, hair, eyes & blush fill the badge!
        const anchorX = Number.isFinite(sp.anchorX) ? sp.anchorX : Math.floor((sp.w || 32) * 0.5);
        const srcX0 = Math.round(anchorX - cropW * 0.5);
        const spans = sp.open;
        const pal = sp.pal;
        for (let i = 0; i < spans.length; i++) {
          const run = spans[i];
          const r = run[0];
          if (r < 0 || r >= cropH) continue;
          const x0 = run[1] - srcX0;
          const len = run[2];
          if (x0 + len <= 0 || x0 >= cropW) continue;
          const cx0 = Math.max(0, x0);
          const cx1 = Math.min(cropW, x0 + len);
          pctx.fillStyle = pal[run[3]] || '#422a2d';
          pctx.fillRect(cx0 * sc, r * sc, (cx1 - cx0) * sc, sc);
        }
        let url = '';
        try { url = cv.toDataURL('image/png'); } catch (_) { url = ''; }
        if (url) portraitCache.set(residentId, url);
        return url;
      }

      // Wildflower foraging spots scattered across the lush west/east/north meadow grass sea (tile == 0!)
      const meadowWildflowers = [
        { id: 'wf_0', itemId: 'flower_daisy',          wx: -412, wy: 24,   pickedUntil: 0 },
        { id: 'wf_1', itemId: 'flower_clover',         wx: -396, wy: 128,  pickedUntil: 0 },
        { id: 'wf_2', itemId: 'flower_lavender',       wx: 404,  wy: 22,   pickedUntil: 0 },
        { id: 'wf_3', itemId: 'flower_sunflower',      wx: 392,  wy: 132,  pickedUntil: 0 },
        { id: 'wf_4', itemId: 'flower_tulip',          wx: -582, wy: 76,   pickedUntil: 0 },
        { id: 'wf_5', itemId: 'flower_bluebell',       wx: 576,  wy: 74,   pickedUntil: 0 },
        { id: 'wf_6', itemId: 'flower_rose',           wx: -352, wy: -348, pickedUntil: 0 },
        { id: 'wf_7', itemId: 'flower_chamomile_wild', wx: 348,  wy: -348, pickedUntil: 0 }
      ];

      // Determine startup preset & title screen visibility from URL / localStorage
      let hasExistingSave = false;
      try {
        hasExistingSave = Boolean(typeof localStorage !== 'undefined' && localStorage.getItem(SAVE_STORAGE_KEY));
      } catch (_) {
        hasExistingSave = false;
      }
      const startPreset = paramMode === 'full'
        ? GAMEPLAY_PRESETS.FULL_COZY_ISLAND
        : (paramMode === 'new' ? GAMEPLAY_PRESETS.FRESH_NEW_ISLAND : GAMEPLAY_PRESETS.PLAYABLE_SLICE_P55);

      const gameplay = createGameplayEngine({
        preset: startPreset,
        onEvent: (evName, payload) => handleGameplayEvent(evName, payload)
      });

      // Physical 2.5D resident actors synced 1:1 with gameplay.getState().residents
      const residents = [];
      let player = null;

      function createPhysicalActorFromResident(gpRes, idx, total) {
        // Ensure charRegistry has sprite pack for this resident (compiled paper-doll OR built-in preset!)
        if (!charRegistry.has(gpRes.id)) {
          if (gpRes.outfitRecipe && gpRes.outfitRecipe.sprites) {
            charRegistry.register({
              id: gpRes.id,
              name: gpRes.name,
              shortLabel: gpRes.shortLabel || gpRes.name,
              hasTail: Boolean(gpRes.outfitRecipe.hasTail),
              vfx: gpRes.outfitRecipe.vfx || undefined
            }, gpRes.outfitRecipe.sprites);
          } else if (gpRes.outfitRecipe && gpRes.outfitRecipe.skin) {
            const compiled = compilePaperDollRecipe(gpRes.outfitRecipe);
            charRegistry.register({
              id: gpRes.id,
              name: gpRes.name,
              shortLabel: gpRes.shortLabel || gpRes.name,
              hasTail: compiled.hasTail,
              vfx: compiled.vfx
            }, { front: compiled.sprites.front, back: compiled.sprites.back, sit: compiled.sprites.sit });
          } else {
            const fallbackPack = charRegistry.getSprites(gpRes.id);
            charRegistry.register({
              id: gpRes.id,
              name: gpRes.name,
              shortLabel: gpRes.shortLabel || gpRes.name
            }, fallbackPack);
          }
        }
        const spec = charRegistry.get(gpRes.id);
        const startX = (gpRes.arrivalState === 'dock_walking')
          ? ISLAND_LOTS.harbor_dock.arrivalSpawnWx
          : (idx === 0 ? -32 : (idx === 1 ? 42 : (idx === 2 ? -108 : 108)));
        const startY = (gpRes.arrivalState === 'dock_walking')
          ? ISLAND_LOTS.harbor_dock.arrivalSpawnWy
          : (idx === 0 ? 34 : (idx === 1 ? 42 : (idx === 2 ? 108 : 114)));

        const actor = {
          charId: gpRes.id,
          name: gpRes.name,
          profile: spec,
          x: startX,
          y: startY,
          z: 0,
          vz: 0,
          vx: 0,
          vy: 0,
          facingX: idx % 2 === 0 ? 1 : -1,
          facingY: 0.4,
          facingUp: false,
          pendingEnterDoor: null,
          pendingExitHouse: false,
          standUpGrace: 0,
          detourSign: 0,
          detourTimer: 0,
          detourCoast: 0,
          detourDirX: 0,
          detourDirY: 0,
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
          roamWait: 1.0 + idx * 0.7,
          pose: 'stand',
          nextPose: 'stand',
          greetCooldown: 2.5,
          carryingSuitcase: gpRes.arrivalState === 'dock_walking'
        };
        if (gpRes.arrivalState === 'dock_walking') {
          actor.targetX = -10;
          actor.targetY = 18;
        }
        return actor;
      }

      function syncResidentsFromGameplay(preferredActiveId) {
        const gpList = gameplay.getState().residents || [];
        const prevMap = new Map(residents.map((r) => [r.charId, r]));
        residents.length = 0;

        for (let i = 0; i < gpList.length; i++) {
          const gpR = gpList[i];
          if (!brainConfigsByResident[gpR.id]) {
            brainConfigsByResident[gpR.id] = {
              backend: 'rule',
              maibot: { hostUrl: 'http://127.0.0.1:8001', botId: '', mode: 'auto' },
              hermes: { baseUrl: 'http://127.0.0.1:8642/v1', apiKey: '', sessionId: 'mai-' + gpR.id }
            };
          }
          if (!chatLogsByResident[gpR.id]) {
            const preset = RESIDENT_PRESETS[gpR.id];
            chatLogsByResident[gpR.id] = preset
              ? [{ from: gpR.shortLabel || gpR.name, text: preset.catchphrases[0], time: gameplay.getClock().formattedTime }]
              : [];
          }
          const existing = prevMap.get(gpR.id);
          if (existing) {
            existing.name = gpR.name;
            existing.profile = charRegistry.get(gpR.id) || existing.profile;
            residents.push(existing);
          } else {
            residents.push(createPhysicalActorFromResident(gpR, i, gpList.length));
          }
        }

        const wantId = preferredActiveId || (player && player.charId) || paramChar || (gpList[0] && gpList[0].id);
        const foundIdx = residents.findIndex((r) => r.charId === wantId);
        state.activeCharIdx = foundIdx >= 0 ? foundIdx : 0;
        player = residents[state.activeCharIdx] || residents[0];
        if (player) gameplay.selectResident(player.charId);
        emitRosterChange();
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
        window.dispatchEvent(new CustomEvent('meadow:rosterchange', { detail: getCharacterRoster() }));
      }

      // =========================================================================
      // 4. ISLAND WHOLE-HOUSE LAYOUT, HOMESTEAD TEXTURE & COLLIDERS
      // =========================================================================
      function buildOutdoorBuildingsList() {
        const gp = gameplay.getState();
        const list = [];

        // 1) Main House (Lv1..Lv3)
        const mhLot = ISLAND_LOTS.main_house;
        const mhLv = gp.mainHouse.level || 1;
        const mhSpriteId = 'main_house_lv' + mhLv;
        list.push({
          id: 'main_house',
          spaceId: 'main_house',
          houseType: 'main_house',
          spriteId: mhSpriteId,
          level: mhLv,
          ownerId: null,
          colorSchemeId: gp.mainHouse.colorScheme || 'main_house_classic',
          wx: mhLot.wx,
          wy: mhLot.wy,
          label: '岛屿主屋 Lv.' + mhLv,
          isEnterable: true
        });

        // 2) Occupied Resident Cottages (1..4)
        for (let i = 0; i < gp.residents.length; i++) {
          const r = gp.residents[i];
          const lot = ISLAND_LOTS[r.houseLotId] || ISLAND_LOTS['resident_lot_' + (i + 1)];
          if (!lot) continue;
          const hType = HOUSE_TYPES[r.houseType] ? r.houseType : 'wood_cottage';
          list.push({
            id: 'cottage_' + r.id,
            spaceId: r.id,
            houseType: hType,
            spriteId: hType,
            level: 1,
            ownerId: r.id,
            colorSchemeId: r.colorSchemeId || r.colorScheme,
            wx: lot.wx,
            wy: lot.wy,
            label: (r.shortLabel || r.name) + '的小屋',
            isEnterable: true
          });
        }

        // 3) 4 Island Landmarks (Shop Stall, Mailbox+Board, Harbor Dock, Observatory)
        list.push({
          id: 'island_shop',
          spaceId: null,
          houseType: 'island_shop',
          spriteId: 'island_shop',
          wx: ISLAND_LOTS.shop_stall.wx,
          wy: ISLAND_LOTS.shop_stall.wy,
          label: '岛上小摊',
          interactive: 'open_shop',
          isEnterable: false
        });
        list.push({
          id: 'mailbox_board',
          spaceId: null,
          houseType: 'mailbox_board',
          spriteId: 'mailbox_board',
          wx: ISLAND_LOTS.mailbox_board.wx,
          wy: ISLAND_LOTS.mailbox_board.wy,
          label: '邮筒与布告栏',
          interactive: 'open_mailbox',
          isEnterable: false
        });
        list.push({
          id: 'harbor_dock',
          spaceId: null,
          houseType: 'harbor_dock',
          spriteId: 'harbor_dock',
          wx: ISLAND_LOTS.harbor_dock.wx,
          wy: ISLAND_LOTS.harbor_dock.wy,
          label: '晴空码头',
          interactive: 'harbor_dock',
          isEnterable: false
        });
        list.push({
          id: 'observatory_deck',
          spaceId: null,
          houseType: 'observatory_deck',
          spriteId: 'observatory_deck',
          wx: ISLAND_LOTS.observatory.wx,
          wy: ISLAND_LOTS.observatory.wy,
          label: '山谷观星台',
          interactive: 'stargaze',
          isEnterable: false
        });

        return list;
      }

      function seedIslandTerrainAndTrees() {
        homeTiles.fill(0);
        state.blockCols = [];
        state.structures = [];
        state.nextStructId = 1;

        // Paint cobblestone courtyard, oak harbor terrace, 6-plot garden soil, AND sunlit shoreline water (tile == 4)!
        for (let z = 0; z < ISLAND_SURFACE_ZONES.length; z++) {
          const zone = ISLAND_SURFACE_ZONES[z];
          for (let ty = zone.y0; ty <= zone.y1; ty++) {
            for (let tx = zone.x0; tx <= zone.x1; tx++) {
              if (inGrid(tx, ty)) homeTiles[ty * HOME_GRID + tx] = zone.tile;
            }
          }
        }

        // Seed framing oak, apple, and pine trees from world-data.js
        for (let i = 0; i < ISLAND_TREES_LAYOUT.length; i++) {
          const t = ISLAND_TREES_LAYOUT[i];
          state.structures.push({
            id: state.nextStructId++,
            type: t.type,
            tx: t.tx,
            ty: t.ty,
            w: 3,
            h: 3,
            shakeTimer: 0,
            shakeCooldown: 0
          });
        }

        rebuildHomesteadTexture();
      }

      function rebuildHomesteadTexture() {
        const buildings = buildOutdoorBuildingsList();
        state.housesRendered = buildings.length;
        const outFurn = gameplay.getState().outdoorFurniture || [];

        for (let ty = 0; ty < HOME_GRID; ty++) {
          for (let tx = 0; tx < HOME_GRID; tx++) {
            const idx = ty * HOME_GRID + tx;
            const wx = -HOME_HALF_PX + (tx + 0.5) * TILE_PX;
            const wy = -HOME_HALF_PX + (ty + 0.5) * TILE_PX;
            let warm = 0.0;
            let breeze = 0.0;

            for (let i = 0; i < buildings.length; i++) {
              const b = buildings[i];
              const dx = (wx - b.wx) / TILE_PX;
              const dy = (wy - (b.wy - 20)) / TILE_PX;
              const d2 = dx * dx + dy * dy;
              if (d2 < 42.0) {
                const rNorm = Math.sqrt(d2) / 6.5;
                const att = Math.max(0.0, (1.0 - rNorm) / (1.0 + 2.2 * rNorm * rNorm));
                warm = Math.min(1.0, warm + att * 0.65);
              }
              if (b.houseType === 'windmill_tower' && d2 < 140.0) {
                breeze = Math.min(1.0, breeze + Math.max(0.0, 1.0 - Math.sqrt(d2) / 12.0) * 0.85);
              }
            }

            for (let i = 0; i < ISLAND_TOWN_SCENERY.length; i++) {
              const scItem = ISLAND_TOWN_SCENERY[i];
              if (scItem.spriteId !== 'utility_lantern_pole') continue;
              const dx = (wx - (scItem.wx + 12)) / TILE_PX;
              const dy = (wy - (scItem.wy - 96)) / TILE_PX;
              const d2 = dx * dx + dy * dy;
              if (d2 < 48.0) {
                const rNorm = Math.sqrt(d2) / 6.9;
                const att = Math.max(0.0, (1.0 - rNorm) / (1.0 + 2.2 * rNorm * rNorm));
                warm = Math.min(1.0, warm + att * 0.78);
              }
            }

            for (let i = 0; i < outFurn.length; i++) {
              const pf = outFurn[i];
              const def = FURNITURE_CATALOG[pf.itemId];
              if (!def || !def.lightSource) continue;
              const dx = (wx - pf.x) / TILE_PX;
              const dy = (wy - pf.y) / TILE_PX;
              const d2 = dx * dx + dy * dy;
              const maxD = pf.itemId === 'campfire_stone' ? 95.0 : 48.0;
              if (d2 < maxD) {
                const rNorm = Math.sqrt(d2) / Math.sqrt(maxD);
                const att = Math.max(0.0, (1.0 - rNorm) / (1.0 + 2.0 * rNorm * rNorm));
                warm = Math.min(1.0, warm + att * (pf.itemId === 'campfire_stone' ? 1.2 : 0.85));
              }
            }

            for (let i = 0; i < state.structures.length; i++) {
              const s = state.structures[i];
              if (!isTreeType(s.type)) continue;
              const c = tileToWorldCenter(s.tx, s.ty, s.w, s.h);
              const dx = (wx - c.wx) / TILE_PX;
              const dy = (wy - c.wy) / TILE_PX;
              const d2 = dx * dx + dy * dy;
              if (d2 < 48.0) {
                breeze = Math.min(1.0, breeze + Math.max(0.0, 1.0 - Math.sqrt(d2) / 7.0) * 0.42);
              }
            }

            homeBytes[idx * 4] = homeTiles[idx];
            homeBytes[idx * 4 + 2] = Math.round(warm * 255);
            homeBytes[idx * 4 + 3] = Math.round(breeze * 255);
          }
        }

        gl.activeTexture(gl.TEXTURE2);
        gl.bindTexture(gl.TEXTURE_2D, homesteadTex);
        gl.pixelStorei(gl.UNPACK_FLIP_Y_WEBGL, false);
        gl.texSubImage2D(gl.TEXTURE_2D, 0, 0, 0, HOME_GRID, HOME_GRID, gl.RGBA, gl.UNSIGNED_BYTE, homeBytes);
      }

      // =========================================================================
      // 5. INTERACTION FIELD STAMPS, CRITTERS & PARTICLES
      // =========================================================================
      function stampField(wx, wy, radiusPx, strengthPush, strengthTrample, velX, velY) {
        const cx = wx / FIELD_SCALE;
        const cy = wy / FIELD_SCALE;
        const rCells = Math.ceil(radiusPx / FIELD_SCALE);
        const ix0 = Math.floor(cx);
        const iy0 = Math.floor(cy);
        const r2Max = (radiusPx / FIELD_SCALE) * (radiusPx / FIELD_SCALE);

        for (let dy = -rCells; dy <= rCells; dy++) {
          for (let dx = -rCells; dx <= rCells; dx++) {
            const d2 = dx * dx + dy * dy;
            if (d2 > r2Max) continue;
            const d = Math.sqrt(d2);
            const falloff = 1.0 - d / (radiusPx / FIELD_SCALE);
            const smooth = falloff * falloff * (3.0 - 2.0 * falloff);
            const gx = ((ix0 + dx) % FIELD_SIZE + FIELD_SIZE) % FIELD_SIZE;
            const gy = ((iy0 + dy) % FIELD_SIZE + FIELD_SIZE) % FIELD_SIZE;
            const idx = gy * FIELD_SIZE + gx;

            let rx = 0;
            let ry = 0;
            if (d > 0.05) { rx = dx / d; ry = dy / d; }
            const px = (rx * 0.65 + (velX || 0) * 0.7) * smooth * strengthPush;
            const py = (ry * 0.65 + (velY || 0) * 0.7) * smooth * strengthPush;
            fieldPushX[idx] = Math.max(-1, Math.min(1, fieldPushX[idx] + px));
            fieldPushY[idx] = Math.max(-1, Math.min(1, fieldPushY[idx] + py));
            fieldTrample[idx] = Math.min(1, fieldTrample[idx] + smooth * strengthTrample);
          }
        }
      }

      const camera = {
        x: -lowW * 0.5,
        y: -lowH * 0.5,
        shakeX: 0,
        shakeY: 0,
        trauma: 0,
        panOffsetX: 0,
        panOffsetY: 0,
        panning: false,
        panStartClientX: 0,
        panStartClientY: 0,
        panOriginX: 0,
        panOriginY: 0
      };

      const critters = [];
      const particles = [];
      const meteorStreaks = [];

      function syncCritters() {
        while (critters.length < CONFIG.critterCount) {
          const angle = Math.random() * Math.PI * 2;
          const dist = 48 + Math.random() * 140;
          const kindRoll = Math.random();
          const kind = kindRoll < 0.45 ? 0 : (kindRoll < 0.80 ? 1 : 2);
          critters.push({
            kind,
            x: Math.cos(angle) * dist,
            y: Math.sin(angle) * dist * 0.65 - 10,
            vx: 0,
            vy: 0,
            targetX: 0,
            targetY: 0,
            wait: 0.4 + Math.random() * 2.2,
            hopPhase: Math.random() * 6.28,
            facing: Math.random() < 0.5 ? 1 : -1
          });
        }
        if (critters.length > CONFIG.critterCount) critters.length = CONFIG.critterCount;
      }

      function spawnPetalBurst(wx, wy, count, speedScale, customColors) {
        const colors = customColors || ['#f8d56b', '#fff5bd', '#9ec868', '#fcc6b3'];
        for (let i = 0; i < count; i++) {
          const ang = Math.random() * Math.PI * 2;
          const spd = (18 + Math.random() * 34) * (speedScale || 1);
          particles.push({
            x: wx + (Math.random() - 0.5) * 8,
            y: wy + (Math.random() - 0.5) * 6,
            z: 6 + Math.random() * 8,
            vx: Math.cos(ang) * spd,
            vy: Math.sin(ang) * spd * 0.65,
            vz: 24 + Math.random() * 34,
            gravity: 78,
            life: 0,
            maxLife: 0.55 + Math.random() * 0.45,
            color: colors[i % colors.length],
            size: Math.random() < 0.55 ? 2 : 1
          });
        }
      }

      let lastBubbleBurstMs = 0;
      let bubbleBurstRank = 0;

      function showSpeechBubble(residentId, text, durationSec, opts) {
        if (!residentId || !text) return;
        const nowMs = performance.now();
        let delaySec = (opts && Number.isFinite(opts.delay)) ? Math.max(0, opts.delay) : 0;
        if (!(opts && opts.noStagger)) {
          if (nowMs - lastBubbleBurstMs < 220) {
            bubbleBurstRank += 1;
            delaySec = Math.max(delaySec, bubbleBurstRank * 0.35);
          } else {
            bubbleBurstRank = 0;
          }
          lastBubbleBurstMs = nowMs;
        }
        speechBubbles.set(residentId, {
          text: String(text).slice(0, 60),
          timer: durationSec || 5.4,
          maxTimer: durationSec || 5.4,
          delay: delaySec,
          thinking: false,
          caption: ''
        });
      }

      function showThinkingBubble(residentId, caption) {
        if (!residentId) return;
        speechBubbles.set(residentId, {
          text: '',
          timer: 14.0,
          maxTimer: 14.0,
          delay: 0,
          thinking: true,
          caption: String(caption || '思考中').slice(0, 20)
        });
      }

      function clearThinkingBubble(residentId) {
        const cur = speechBubbles.get(residentId);
        if (cur && cur.thinking) speechBubbles.delete(residentId);
      }

      function resetSceneToOutdoor() {
        state.sceneMode = 'outdoor';
        state.doorFade = 0;
        state.doorFadeDir = 0;
        state.doorPendingMode = null;
        state.placementMode = { active: false, itemId: null };
        state.focusModeMix = 0;
        camera.panOffsetX = 0;
        camera.panOffsetY = 0;
        speechBubbles.clear();
        lastOverheadBubbles = [];
        if (hud) {
          hud.setFocusModeUI(false);
          hud.updateOverheadBubbles([]);
        }
      }

      function triggerEmote(actor) {
        if (!actor) return;
        actor.emoteTimer = 1.25;
        if (actor.z <= 0.5) actor.vz = 68;
        actor.hopQueued = true;
        const burst = (actor.profile && actor.profile.vfx && actor.profile.vfx.emoteBurst) || null;
        spawnPetalBurst(actor.x, actor.y - 10, 7, 0.72, burst);
        AudioSys.playHeadpat();
      }

      function triggerSlash() {
        if (!player || player.slashCooldown > 0) return;
        standUpFromSeat(player);
        player.slashTimer = 0.34;
        player.slashCooldown = 0.42;
        player.slashAngle = Math.atan2(player.facingY || 0.2, player.facingX || 1);
        if (player.z <= 0.5) player.vz = 56;
        AudioSys.playSlash();
        const burst = (player.profile && player.profile.vfx && player.profile.vfx.slashBurst) || null;
        spawnPetalBurst(player.x + Math.cos(player.slashAngle) * 14, player.y + Math.sin(player.slashAngle) * 10, 9, 0.9, burst);
      }

      function shakeTreeVisualAndForage(s) {
        if (!s || (s.shakeCooldown && s.shakeCooldown > 0)) return;
        s.shakeTimer = 0.55;
        s.shakeCooldown = 0.42;
        const pos = tileToWorldCenter(s.tx, s.ty, s.w, s.h);
        const footY = -HOME_HALF_PX + (s.ty + s.h) * TILE_PX - 3;
        const leafPal = s.type === 'apple'
          ? ['#6ea258', '#9ec868', '#ee7b78', '#f8d56b']
          : (s.type === 'pine' ? ['#487956', '#6ea258', '#a96b42'] : ['#9ec868', '#6ea258', '#e0ac46']);
        spawnPetalBurst(pos.wx, footY - 34, 14, 1.05, leafPal);
        AudioSys.playHarvest();
        const drop = gameplay.shakeTree('tree_' + s.id, s.type, player ? player.charId : undefined);
        if (drop && drop.ok && hud) {
          hud.showToast('摇晃树冠收获了「' + drop.itemName + '」');
          refreshHud();
        }
      }

      // =========================================================================
      // 6. DOORS, 7-ROOM CUTAWAY INTERIOR SWITCHING, SEATS & COLLIDERS
      // =========================================================================
      function getOutdoorDoorHotspots() {
        const sc = Math.max(1, Math.round(CONFIG.structScale || 1));
        const buildings = buildOutdoorBuildingsList();
        const doors = [];
        for (let i = 0; i < buildings.length; i++) {
          const b = buildings[i];
          if (!b.isEnterable) continue;
          const sp = HOUSE_SPRITES[b.spriteId];
          if (!sp || !sp.door) continue;
          const baseX = b.wx - Math.floor(sp.w * 0.5) * sc;
          const baseY = b.wy - sp.h * sc;
          const doorX = baseX + sp.door.x * sc;
          const doorY = baseY + sp.door.y * sc;
          doors.push({
            spaceId: b.spaceId,
            houseType: b.houseType,
            level: b.level,
            colorSchemeId: b.colorSchemeId,
            ownerId: b.ownerId,
            label: b.label,
            doorX,
            doorFootY: b.wy,
            stepX: doorX,
            stepY: b.wy + 12,
            clickMinX: doorX - Math.max(14, sp.door.w * 0.65) * sc,
            clickMaxX: doorX + Math.max(14, sp.door.w * 0.65) * sc,
            clickMinY: doorY - Math.max(28, sp.door.h) * sc,
            clickMaxY: b.wy + 10 * sc
          });
        }
        return doors;
      }

      function resolveSpaceDescriptor(spaceIdOrHouseType) {
        const gp = gameplay.getState();
        const key = String(spaceIdOrHouseType || 'main_house');
        if (key === 'main_house') {
          return {
            spaceId: 'main_house',
            houseType: 'main_house',
            level: gp.mainHouse.level || 1,
            colorSchemeId: gp.mainHouse.colorScheme || 'main_house_classic',
            ownerId: null,
            returnX: ISLAND_LOTS.main_house.wx,
            returnY: ISLAND_LOTS.main_house.wy + 14
          };
        }
        const clean = key.replace(/^cottage_/, '').replace(/^cottage:/, '');
        const byRes = gp.residents.find((r) => r.id === clean || r.houseLotId === clean);
        if (byRes) {
          const lot = ISLAND_LOTS[byRes.houseLotId] || ISLAND_LOTS.resident_lot_1;
          return {
            spaceId: byRes.id,
            houseType: byRes.houseType,
            level: 1,
            colorSchemeId: byRes.colorSchemeId || byRes.colorScheme,
            ownerId: byRes.id,
            returnX: lot.wx,
            returnY: lot.wy + 14
          };
        }
        // Also allow inspecting any of the 6 resident house types directly (e.g. from Decorate Drawer / QA)!
        if (HOUSE_TYPES[clean]) {
          const matchingRes = gp.residents.find((r) => r.houseType === clean);
          if (matchingRes) return resolveSpaceDescriptor(matchingRes.id);
          const ht = HOUSE_TYPES[clean];
          return {
            spaceId: 'preview_' + clean,
            houseType: clean,
            level: 1,
            colorSchemeId: ht.colorSchemes[0],
            ownerId: null,
            returnX: ISLAND_LOTS.main_house.wx,
            returnY: ISLAND_LOTS.main_house.wy + 16
          };
        }
        return resolveSpaceDescriptor('main_house');
      }

      function getCurrentIndoorFurniture() {
        const gp = gameplay.getState();
        if (state.activeSpaceId === 'main_house') return gp.mainHouse.furniture;
        const owner = gp.residents.find((r) => r.id === state.activeOwnerId || r.id === state.activeSpaceId);
        if (owner) return owner.room.furniture;
        const layout = getHouseIndoorLayout(state.activeHouseType, state.activeHouseLevel);
        return layout.starterFurniture || [];
      }

      function getCurrentIndoorThemes() {
        const gp = gameplay.getState();
        if (state.activeSpaceId === 'main_house') {
          return { wallpaperId: gp.mainHouse.wallpaper, floorId: gp.mainHouse.floor };
        }
        const owner = gp.residents.find((r) => r.id === state.activeOwnerId || r.id === state.activeSpaceId);
        if (owner) return { wallpaperId: owner.room.wallpaper, floorId: owner.room.floor };
        return { wallpaperId: null, floorId: null };
      }

      function requestEnterHouse(doorOrSpace, opts) {
        const forceInstant = Boolean(opts && opts.instant);
        if (!forceInstant && state.doorFadeDir !== 0) return;
        let desc = null;
        if (typeof doorOrSpace === 'string') {
          desc = resolveSpaceDescriptor(doorOrSpace);
        } else if (doorOrSpace && doorOrSpace.spaceId) {
          desc = resolveSpaceDescriptor(doorOrSpace.spaceId);
          desc.returnX = doorOrSpace.stepX ?? desc.returnX;
          desc.returnY = (doorOrSpace.stepY ?? desc.returnY) + 4;
        } else {
          const doors = getOutdoorDoorHotspots();
          if (doors.length === 0) {
            desc = resolveSpaceDescriptor('main_house');
          } else {
            doors.sort((a, b) => Math.hypot(player.x - a.stepX, player.y - a.stepY) - Math.hypot(player.x - b.stepX, player.y - b.stepY));
            desc = resolveSpaceDescriptor(doors[0].spaceId);
            desc.returnX = doors[0].stepX;
            desc.returnY = doors[0].stepY + 4;
          }
        }

        state.activeSpaceId = desc.spaceId;
        state.activeHouseType = desc.houseType;
        state.activeHouseLevel = desc.level;
        state.activeColorSchemeId = desc.colorSchemeId;
        state.activeOwnerId = desc.ownerId;
        state.activeHouse = Object.assign({}, state.activeHouse, desc);

        AudioSys.unlock();
        AudioSys.playDoor(true);
        state.doorPendingMode = 'indoor';
        if (forceInstant) {
          applyPendingSceneSwitch();
          state.doorFade = 0;
          state.doorFadeDir = 0;
        } else {
          state.doorFadeDir = 1;
          state.doorPushTimer = 0;
        }
        clearActorPath(player);
      }

      function requestExitHouse(opts) {
        if (state.sceneMode !== 'indoor') return;
        const forceInstant = Boolean(opts && opts.instant);
        if (!forceInstant && state.doorFadeDir !== 0) return;
        AudioSys.unlock();
        AudioSys.playDoor(false);
        state.doorPendingMode = 'outdoor';
        if (forceInstant) {
          applyPendingSceneSwitch();
          state.doorFade = 0;
          state.doorFadeDir = 0;
        } else {
          state.doorFadeDir = 1;
          state.doorPushTimer = 0;
        }
        clearActorPath(player);
      }

      function getIndoorSeatSpots() {
        return getRoomSeatSpots(state.activeHouseType, getCurrentIndoorFurniture(), state.activeHouseLevel);
      }

      function buildIndoorColliders() {
        return buildRoomColliders(state.activeHouseType, getCurrentIndoorFurniture(), state.activeHouseLevel);
      }

      function seatFocusCompanionAtDesk() {
        const focusSess = gameplay.getFocusSession();
        if (!focusSess || !focusSess.active || state.sceneMode !== 'indoor') return false;
        const target = residents.find((r) => r.charId === focusSess.residentId) || player;
        if (!target) return false;

        const placed = getCurrentIndoorFurniture();
        const seats = getIndoorSeatSpots();
        const desk = placed.find((f) => f.itemId === 'desk_study' || f.itemId === 'table_round');
        let bestSeat = seats.find((s) => s.itemId === 'desk_study') || null;
        if (!bestSeat && desk && seats.length > 0) {
          let bestDist = Infinity;
          for (let i = 0; i < seats.length; i++) {
            const d = Math.hypot(seats[i].x - desk.x, seats[i].y - desk.y);
            if (d < bestDist) {
              bestDist = d;
              bestSeat = seats[i];
            }
          }
        }
        if (!bestSeat && seats.length > 0) bestSeat = seats[0];

        if (bestSeat) {
          target.x = bestSeat.x;
          target.y = bestSeat.y;
          target.pose = bestSeat.pose || 'sit_indoor';
        } else if (desk) {
          target.x = desk.x;
          target.y = desk.y + 10;
          target.pose = 'sit_indoor';
        } else {
          target.x = 0;
          target.y = 6;
          target.pose = 'sit_indoor';
        }
        target.vx = 0;
        target.vy = 0;
        target.z = 0;
        target.vz = 0;
        target.facingUp = false;
        target.nextPose = 'sit_indoor';
        clearActorPath(target);
        return true;
      }

      function getActiveSceneResidents() {
        if (state.sceneMode !== 'indoor') return residents;
        const focusSess = gameplay.getFocusSession();
        if (focusSess && focusSess.active) {
          const comp = residents.find((r) => r.charId === focusSess.residentId) || player || residents[0];
          return comp ? [comp] : [];
        }
        if (state.activeOwnerId) {
          const owner = residents.find((r) => r.charId === state.activeOwnerId);
          const ctrlMode = gameplay.getHudSnapshot().controlMode;
          const list = [];
          if (owner) list.push(owner);
          if (ctrlMode === 'takeover' && player && (!owner || player.charId !== owner.charId)) {
            list.push(player);
          }
          if (list.length > 0) return list;
        }
        return residents;
      }

      function computeIndoorCameraCenter(layout, focusActor, focusActive) {
        const b = layout.bounds;
        const wallH = layout.wallHeight || 54;
        const roomW = (b.maxX - b.minX) + 28;
        const roomH = (b.maxY - (b.minY - wallH)) + 28;
        const roomCenterX = (b.minX + b.maxX) * 0.5;
        const roomCenterY = ((b.minY - wallH) + (b.maxY + 8)) * 0.5;
        const fx = focusActor ? focusActor.x : roomCenterX;
        const fy = focusActor ? (focusActor.y - 16) : roomCenterY;
        const camX = (roomW <= lowW - 24)
          ? (roomCenterX - lowW * 0.5)
          : (fx * (focusActive ? 0.5 : 0.3) - lowW * 0.5);
        const camY = (roomH <= lowH - 24)
          ? (roomCenterY - lowH * 0.5)
          : (fy * (focusActive ? 0.5 : 0.3) - lowH * 0.5);
        return { x: camX, y: camY };
      }

      function applyPendingSceneSwitch() {
        camera.panOffsetX = 0;
        camera.panOffsetY = 0;
        if (state.doorPendingMode === 'indoor') {
          state.sceneMode = 'indoor';
          particles.length = 0;
          const layout = getHouseIndoorLayout(state.activeHouseType, state.activeHouseLevel);
          const spawnX = layout.doorway ? layout.doorway.spawnX : 0;
          const spawnY = layout.doorway ? layout.doorway.spawnY : 60;

          if (player) {
            player.x = spawnX;
            player.y = spawnY;
            player.vx = 0; player.vy = 0; player.z = 0; player.vz = 0;
            player.pose = 'stand'; player.nextPose = 'stand'; player.facingUp = true;
            clearActorPath(player);
          }

          const focusSeated = seatFocusCompanionAtDesk();
          const focusSessNow = gameplay.getFocusSession();
          const focusRid = (focusSessNow && focusSessNow.active) ? focusSessNow.residentId : null;

          const indoorSeats = getIndoorSeatSpots();
          const visibleList = getActiveSceneResidents();
          let slot = 0;
          for (let i = 0; i < visibleList.length; i++) {
            const partner = visibleList[i];
            if (focusSeated && partner.charId === focusRid) continue;
            if (partner === player && (!state.activeOwnerId || state.activeOwnerId !== player.charId)) continue;
            const seat = indoorSeats[slot % Math.max(1, indoorSeats.length)];
            slot++;
            if (seat) {
              partner.x = seat.x;
              partner.y = seat.y;
              partner.vx = 0; partner.vy = 0; partner.z = 0; partner.vz = 0;
              partner.pose = seat.pose || 'sit_indoor';
              partner.facingUp = false;
              clearActorPath(partner);
              partner.roamWait = 6.0 + slot * 1.5;
            } else {
              const plan = autoIndoorCompanionPlan(slot - 1, indoorSeats);
              const clamped = clampTargetOutsideColliders(plan.x, plan.y, 7.0);
              partner.x = clamped.wx;
              partner.y = clamped.wy;
              partner.vx = 0; partner.vy = 0; partner.z = 0; partner.vz = 0;
              partner.pose = 'stand'; partner.facingUp = false;
              setActorDestination(partner, plan.tx, plan.ty, { manual: false, nextPose: plan.nextPose });
              partner.roamWait = 3.5 + slot * 0.9;
            }
          }
          const camFocus = (focusSeated && residents.find((r) => r.charId === focusRid)) || visibleList[0] || player;
          const icam = computeIndoorCameraCenter(layout, camFocus, focusSeated);
          camera.x = icam.x;
          camera.y = icam.y;
        } else if (state.doorPendingMode === 'outdoor') {
          state.sceneMode = 'outdoor';
          particles.length = 0;
          const rx = state.activeHouse.returnX || 0;
          const ry = state.activeHouse.returnY || 24;
          if (player) {
            const outClamped = clampTargetOutsideColliders(rx, ry, 7.6);
            player.x = outClamped.wx;
            player.y = outClamped.wy;
            player.vx = 0; player.vy = 0; player.z = 0; player.vz = 0;
            player.pose = 'stand'; player.nextPose = 'stand'; player.facingUp = false;
            clearActorPath(player);
          }
          let slot = 0;
          for (let i = 0; i < residents.length; i++) {
            const partner = residents[i];
            if (partner === player) continue;
            const off = autoOutdoorReturnOffset(slot);
            slot++;
            const pClamped = clampTargetOutsideColliders(rx + off[0], ry + off[1], 7.6);
            partner.x = pClamped.wx;
            partner.y = pClamped.wy;
            partner.vx = 0; partner.vy = 0; partner.z = 0; partner.vz = 0;
            partner.pose = 'stand'; partner.nextPose = 'stand'; partner.facingUp = false;
            clearActorPath(partner);
            partner.roamWait = 1.2 + slot * 0.6;
          }
          if (player) {
            camera.x = player.x - lowW * 0.5;
            camera.y = player.y - lowH * 0.64;
          }
        }
        state.doorPendingMode = null;
        refreshHud();
      }

      function standUpFromSeat(actor) {
        if (actor && actor.pose !== 'stand') {
          actor.pose = 'stand';
          actor.standUpGrace = 0.65;
          if (actor.z <= 0.5) actor.vz = 36;
        }
      }

      function isSeatOccupiedByOther(sx, sy, actor, radius) {
        for (let i = 0; i < residents.length; i++) {
          const o = residents[i];
          if (o === actor || o.pose === 'stand') continue;
          if (Math.hypot(o.x - sx, o.y - sy) < radius) return true;
        }
        return false;
      }

      function findOutdoorSeatAtPoint(wx, wy, actor) {
        const outFurn = gameplay.getState().outdoorFurniture || [];
        for (let i = outFurn.length - 1; i >= 0; i--) {
          const pf = outFurn[i];
          const def = FURNITURE_CATALOG[pf.itemId];
          if (!def || !def.seats || !Array.isArray(def.seatOffsets)) continue;
          const hitW = Math.max(22, (def.footprint ? def.footprint.w : 26) * 0.7);
          const hitH = Math.max(18, (def.footprint ? def.footprint.h : 16) * 1.1);
          if (Math.abs(wx - pf.x) <= hitW && wy >= pf.y - hitH - 12 && wy <= pf.y + 8) {
            const slots = def.seatOffsets.map((off) => ({
              x: pf.x + off.dx,
              y: pf.y + off.dy,
              pose: off.pose || 'sit_chair'
            })).sort((a, b) => Math.hypot(wx - a.x, wy - a.y) - Math.hypot(wx - b.x, wy - b.y));
            for (let k = 0; k < slots.length; k++) {
              const s = slots[k];
              if (actor && actor.pose !== 'stand' && Math.hypot(actor.x - s.x, actor.y - s.y) < 12) {
                return { stepOff: true, x: s.x, y: pf.y + 12 };
              }
              if (!isSeatOccupiedByOther(s.x, s.y, actor, 13)) {
                return { x: s.x, y: s.y, pose: s.pose, label: def.name };
              }
            }
            return { occupiedByOther: true, x: pf.x, y: pf.y + 12 };
          }
        }
        return null;
      }

      function buildWorldColliders() {
        const sc = Math.max(1, Math.round(CONFIG.structScale || 1));
        const boxes = [];

        // 1) Whole-House & Landmark Footprints
        const buildings = buildOutdoorBuildingsList();
        for (let i = 0; i < buildings.length; i++) {
          const b = buildings[i];
          if (b.houseType === 'harbor_dock') continue; // Walkable oak pier!
          if (b.houseType === 'observatory_deck') continue; // Walkable stargazing platform!
          const ext = HOUSE_TYPES[b.houseType] ? getHouseExteriorSpec(b.houseType, b.level) : null;
          if (ext && ext.footprint) {
            const fp = ext.footprint;
            boxes.push({
              minX: b.wx + fp.offsetX * sc,
              maxX: b.wx + (fp.offsetX + fp.w) * sc,
              minY: b.wy + fp.offsetY * sc,
              maxY: b.wy + (fp.offsetY + fp.h) * sc - 2,
              treeRef: null
            });
          } else {
            const sp = HOUSE_SPRITES[b.spriteId];
            const hw = Math.round(((sp && sp.w) || 72) * 0.36) * sc;
            boxes.push({
              minX: b.wx - hw,
              maxX: b.wx + hw,
              minY: b.wy - 22 * sc,
              maxY: b.wy - 2 * sc,
              treeRef: null
            });
          }
        }

        // 2) Trees (Trunk only — canopy stays walkable behind!)
        for (let i = 0; i < state.structures.length; i++) {
          const s = state.structures[i];
          if (!isTreeType(s.type)) continue;
          const pos = tileToWorldCenter(s.tx, s.ty, s.w, s.h);
          const footY = -HOME_HALF_PX + (s.ty + s.h) * TILE_PX - 3;
          const halfW = (s.type === 'tree' ? 16 : (s.type === 'apple' ? 12 : 10)) * sc;
          const depthH = (s.type === 'tree' ? 13 : 10) * sc;
          boxes.push({
            minX: pos.wx - halfW,
            maxX: pos.wx + halfW,
            minY: footY - depthH,
            maxY: footY - 1 * sc,
            treeRef: s
          });
        }

        // 3) Outdoor Placed Furniture (solid & anti-stuck backrests)
        const outFurn = gameplay.getState().outdoorFurniture || [];
        for (let i = 0; i < outFurn.length; i++) {
          const pf = outFurn[i];
          const def = FURNITURE_CATALOG[pf.itemId];
          if (!def || def.layer === 'floor') continue;
          const hw = Math.max(8, Math.round((def.footprint ? def.footprint.w : 20) * 0.42));
          const hh = Math.max(5, Math.round((def.footprint ? def.footprint.h : 12) * 0.45));
          if (def.isSeatFurniture) {
            boxes.push({ minX: pf.x - hw, maxX: pf.x + hw, minY: pf.y - hh - 4, maxY: pf.y - 2, isSeatFurniture: true, treeRef: null });
          } else {
            boxes.push({ minX: pf.x - hw, maxX: pf.x + hw, minY: pf.y - hh * 1.8, maxY: pf.y - 1, isSeatFurniture: false, treeRef: null });
          }
        }

        // 4) Eastward Town Scenery Connectors (Retaining Walls, Waterfront Railings, Alley Fences, Utility Poles)
        // Walkable stone stairs (isStairs / walkable) intentionally leave wide open gaps for smooth A* pathfinding!
        for (let i = 0; i < ISLAND_TOWN_SCENERY.length; i++) {
          const scItem = ISLAND_TOWN_SCENERY[i];
          if (!scItem.solid || scItem.walkable) continue;
          const sp = HOUSE_SPRITES[scItem.spriteId];
          const fp = sp && sp.footprint;
          if (scItem.spriteId === 'terrace_wall_stone' || scItem.spriteId === 'terrace_wall_corner_l' || scItem.spriteId === 'terrace_wall_corner_r') {
            const hw = Math.round(((sp && sp.w) || 72) * 0.5) * sc;
            boxes.push({
              minX: scItem.wx - hw,
              maxX: scItem.wx + hw,
              minY: scItem.wy - 46 * sc,
              maxY: scItem.wy - 2 * sc,
              treeRef: null
            });
          } else if (scItem.spriteId === 'waterfront_railing') {
            const hw = Math.round(((sp && sp.w) || 72) * 0.5) * sc;
            boxes.push({
              minX: scItem.wx - hw,
              maxX: scItem.wx + hw,
              minY: scItem.wy - 30 * sc,
              maxY: scItem.wy + 4 * sc,
              treeRef: null
            });
          } else if (fp) {
            boxes.push({
              minX: scItem.wx + fp.offsetX * sc,
              maxX: scItem.wx + (fp.offsetX + fp.w) * sc,
              minY: scItem.wy + fp.offsetY * sc,
              maxY: scItem.wy + (fp.offsetY + fp.h) * sc - 1,
              treeRef: null
            });
          }
        }

        // 5) South Shoreline Water Boundary (tile == 4 starts at c + 11, leaving wide Harbor Dock pier open!)
        const c = HOME_GRID / 2;
        const waterTopY = -HOME_HALF_PX + (c + 11) * TILE_PX + 2;
        const dockX = ISLAND_LOTS.harbor_dock.wx;
        boxes.push({ minX: -HOME_HALF_PX, maxX: dockX - 88, minY: waterTopY, maxY: waterTopY + 260, treeRef: null });
        boxes.push({ minX: dockX + 88, maxX: HOME_HALF_PX, minY: waterTopY, maxY: waterTopY + 260, treeRef: null });
        boxes.push({ minX: dockX - 92, maxX: dockX + 92, minY: waterTopY + 56, maxY: waterTopY + 260, treeRef: null });

        return boxes;
      }

      function getActiveSceneColliders() {
        return state.sceneMode === 'indoor' ? buildIndoorColliders() : buildWorldColliders();
      }

      function getActiveSceneBounds() {
        if (state.sceneMode === 'indoor') {
          const layout = getHouseIndoorLayout(state.activeHouseType, state.activeHouseLevel);
          const b = layout.bounds;
          return { minX: b.minX + 6, maxX: b.maxX - 6, minY: b.minY + 4, maxY: b.maxY + 2 };
        }
        return { minX: -HOME_HALF_PX + 48, maxX: HOME_HALF_PX - 48, minY: -HOME_HALF_PX + 48, maxY: HOME_HALF_PX - 48 };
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

      function clampTargetOutsideColliders(wx, wy, radius) {
        const boxes = getActiveSceneColliders();
        const bnd = getActiveSceneBounds();
        let cx = Math.max(bnd.minX, Math.min(bnd.maxX, wx));
        let cy = Math.max(bnd.minY, Math.min(bnd.maxY, wy - 2));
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
            if (d2 >= r * r) continue;
            if (d2 > 1e-4) {
              const d = Math.sqrt(d2);
              cx = qx + (dx / d) * r;
              cy = qy + (dy / d) * r;
            } else {
              const dL = Math.abs(cx - b.minX);
              const dR = Math.abs(b.maxX - cx);
              const dT = Math.abs(cy - b.minY);
              const dB = Math.abs(b.maxY - cy);
              const m = Math.min(dL, dR, dT, dB);
              if (m === dB) cy = b.maxY + r;
              else if (m === dT) cy = b.minY - r;
              else if (m === dL) cx = b.minX - r;
              else cx = b.maxX + r;
            }
          }
          cx = Math.max(bnd.minX, Math.min(bnd.maxX, cx));
          cy = Math.max(bnd.minY, Math.min(bnd.maxY, cy));
        }
        return { wx: cx, wy: cy + 2 };
      }

      // =========================================================================
      // 7. SMOOTH A* + LOS PATHFINDING & WALL-SLIDING CIRCLE PHYSICS
      // =========================================================================
      function hasCapsuleLOS(x0, y0, x1, y1, clearR, boxes, isSeatGoal) {
        const dist = Math.hypot(x1 - x0, y1 - y0);
        if (dist < 1) return true;
        const steps = Math.max(2, Math.ceil(dist / 6));
        for (let s = 1; s < steps; s++) {
          const t = s / steps;
          const px = x0 + (x1 - x0) * t;
          const py = y0 + (y1 - y0) * t;
          for (let i = 0; i < boxes.length; i++) {
            const b = boxes[i];
            if (isSeatGoal && b.isSeatFurniture && t > 0.72) continue;
            const qx = Math.max(b.minX, Math.min(b.maxX, px));
            const qy = Math.max(b.minY, Math.min(b.maxY, py - 2));
            const dx = px - qx;
            const dy = (py - 2) - qy;
            if (dx * dx + dy * dy < clearR * clearR) return false;
          }
        }
        return true;
      }

      function computeSmoothPath(actor, startX, startY, rawGoalX, rawGoalY, isSeatGoal) {
        const boxes = getActiveSceneColliders();
        const sc = Math.max(1, Math.round(CONFIG.charScale || 1));
        const clearR = 7.4 * sc;
        const clampedGoal = isSeatGoal ? { wx: rawGoalX, wy: rawGoalY } : clampTargetOutsideColliders(rawGoalX, rawGoalY, clearR);
        const gx = clampedGoal.wx;
        const gy = clampedGoal.wy;

        if (hasCapsuleLOS(startX, startY, gx, gy, clearR, boxes, isSeatGoal)) {
          return { goalX: gx, goalY: gy, waypoints: [{ x: gx, y: gy }] };
        }

        const cell = state.sceneMode === 'indoor' ? 12 : 16;
        const pad = cell * 6;
        const minX = Math.min(startX, gx) - pad;
        const maxX = Math.max(startX, gx) + pad;
        const minY = Math.min(startY, gy) - pad;
        const maxY = Math.max(startY, gy) + pad;
        const cols = Math.min(54, Math.max(8, Math.ceil((maxX - minX) / cell)));
        const rows = Math.min(54, Math.max(8, Math.ceil((maxY - minY) / cell)));

        const toCell = (wx, wy) => ({
          cx: Math.max(0, Math.min(cols - 1, Math.floor((wx - minX) / cell))),
          cy: Math.max(0, Math.min(rows - 1, Math.floor((wy - minY) / cell)))
        });
        const toWorld = (cx, cy) => ({ x: minX + (cx + 0.5) * cell, y: minY + (cy + 0.5) * cell });
        const scell = toCell(startX, startY);
        const gcell = toCell(gx, gy);

        const blocked = new Uint8Array(cols * rows);
        for (let cy = 0; cy < rows; cy++) {
          for (let cx = 0; cx < cols; cx++) {
            const p = toWorld(cx, cy);
            if (isPointBlocked(p.x, p.y, clearR * 0.92, boxes)) blocked[cy * cols + cx] = 1;
          }
        }
        blocked[scell.cy * cols + scell.cx] = 0;
        blocked[gcell.cy * cols + gcell.cx] = 0;

        const gScore = new Float32Array(cols * rows).fill(1e9);
        const fScore = new Float32Array(cols * rows).fill(1e9);
        const cameFrom = new Int32Array(cols * rows).fill(-1);
        const closed = new Uint8Array(cols * rows);
        const open = [scell.cy * cols + scell.cx];
        const sIdx = scell.cy * cols + scell.cx;
        const gIdx = gcell.cy * cols + gcell.cx;
        gScore[sIdx] = 0;
        fScore[sIdx] = Math.hypot(gcell.cx - scell.cx, gcell.cy - scell.cy);

        const dirs = [
          [1, 0, 1], [-1, 0, 1], [0, 1, 1], [0, -1, 1],
          [1, 1, 1.414], [-1, 1, 1.414], [1, -1, 1.414], [-1, -1, 1.414]
        ];
        let bestIdx = sIdx;
        let bestH = fScore[sIdx];
        let iters = 0;

        while (open.length > 0 && iters++ < 650) {
          let bi = 0;
          for (let i = 1; i < open.length; i++) {
            if (fScore[open[i]] < fScore[open[bi]]) bi = i;
          }
          const cur = open.splice(bi, 1)[0];
          if (cur === gIdx) { bestIdx = cur; break; }
          closed[cur] = 1;
          const ccx = cur % cols;
          const ccy = (cur - ccx) / cols;
          const h = Math.hypot(gcell.cx - ccx, gcell.cy - ccy);
          if (h < bestH) { bestH = h; bestIdx = cur; }

          for (let d = 0; d < dirs.length; d++) {
            const nx = ccx + dirs[d][0];
            const ny = ccy + dirs[d][1];
            if (nx < 0 || nx >= cols || ny < 0 || ny >= rows) continue;
            const nIdx = ny * cols + nx;
            if (closed[nIdx] || blocked[nIdx]) continue;
            if (dirs[d][0] !== 0 && dirs[d][1] !== 0) {
              if (blocked[ccy * cols + nx] || blocked[ny * cols + ccx]) continue;
            }
            const tent = gScore[cur] + dirs[d][2];
            if (tent < gScore[nIdx]) {
              cameFrom[nIdx] = cur;
              gScore[nIdx] = tent;
              fScore[nIdx] = tent + Math.hypot(gcell.cx - nx, gcell.cy - ny);
              if (open.indexOf(nIdx) < 0) open.push(nIdx);
            }
          }
        }

        const rawPts = [];
        let trace = bestIdx;
        while (trace !== -1 && trace !== sIdx) {
          const tx = trace % cols;
          const ty = (trace - tx) / cols;
          rawPts.push(toWorld(tx, ty));
          trace = cameFrom[trace];
        }
        rawPts.reverse();
        if (bestIdx === gIdx) rawPts.push({ x: gx, y: gy });
        if (rawPts.length === 0) rawPts.push({ x: gx, y: gy });

        // String-pull smoothing
        const smooth = [];
        let anchorX = startX;
        let anchorY = startY;
        let idx = 0;
        while (idx < rawPts.length) {
          let furthest = idx;
          for (let j = rawPts.length - 1; j > idx; j--) {
            if (hasCapsuleLOS(anchorX, anchorY, rawPts[j].x, rawPts[j].y, clearR * 0.92, boxes, isSeatGoal && j === rawPts.length - 1)) {
              furthest = j;
              break;
            }
          }
          smooth.push(rawPts[furthest]);
          anchorX = rawPts[furthest].x;
          anchorY = rawPts[furthest].y;
          idx = furthest + 1;
        }
        const finalPt = smooth[smooth.length - 1];
        return { goalX: finalPt.x, goalY: finalPt.y, waypoints: smooth };
      }

      function setActorDestination(actor, goalX, goalY, opts) {
        if (!actor) return { goalX, goalY };
        const o = opts || {};
        standUpFromSeat(actor);
        const isSeat = Boolean(o.nextPose && o.nextPose !== 'stand');
        const plan = computeSmoothPath(actor, actor.x, actor.y, goalX, goalY, isSeat);
        actor.targetX = plan.goalX;
        actor.targetY = plan.goalY;
        actor.waypoints = plan.waypoints;
        actor.wpIdx = 0;
        actor.repathCount = 0;
        actor.stuckTimer = 0;
        actor.manualTarget = Boolean(o.manual);
        actor.nextPose = o.nextPose || 'stand';
        actor.pendingEnterDoor = o.pendingEnterDoor || null;
        actor.pendingExitHouse = Boolean(o.pendingExitHouse);
        return plan;
      }

      function computePathVelocity(actor) {
        if (!actor.waypoints || actor.wpIdx >= actor.waypoints.length) {
          const dx = actor.targetX - actor.x;
          const dy = actor.targetY - actor.y;
          const d = Math.hypot(dx, dy);
          if (d < 4.5) return { arrived: true, dirX: 0, dirY: 0 };
          return { arrived: false, dirX: dx / d, dirY: dy / d };
        }
        while (actor.wpIdx < actor.waypoints.length) {
          const wp = actor.waypoints[actor.wpIdx];
          const dx = wp.x - actor.x;
          const dy = wp.y - actor.y;
          const d = Math.hypot(dx, dy);
          const thresh = actor.wpIdx === actor.waypoints.length - 1 ? 4.5 : 8.5;
          if (d <= thresh) {
            actor.wpIdx += 1;
            continue;
          }
          return { arrived: false, dirX: dx / d, dirY: dy / d };
        }
        return { arrived: true, dirX: 0, dirY: 0 };
      }

      function resolveCircleVsWorld(ent, radius, boxes) {
        let hit = false;
        let hitTree = null;
        let normalX = 0;
        let normalY = 0;
        const bnd = getActiveSceneBounds();

        for (let pass = 0; pass < 3; pass++) {
          for (let i = 0; i < boxes.length; i++) {
            const b = boxes[i];
            if (b.isSeatFurniture && ent.standUpGrace > 0) continue;
            const cy = ent.y - 2;
            if (ent.x < b.minX - radius || ent.x > b.maxX + radius || cy < b.minY - radius || cy > b.maxY + radius) continue;
            const qx = Math.max(b.minX, Math.min(b.maxX, ent.x));
            const qy = Math.max(b.minY, Math.min(b.maxY, cy));
            const dx = ent.x - qx;
            const dy = cy - qy;
            const d2 = dx * dx + dy * dy;
            if (d2 >= radius * radius) continue;
            hit = true;
            if (b.treeRef) hitTree = b.treeRef;
            if (d2 > 1e-4) {
              const d = Math.sqrt(d2);
              const nx = dx / d;
              const ny = dy / d;
              ent.x = qx + nx * radius;
              ent.y = qy + ny * radius + 2;
              normalX += nx;
              normalY += ny;
            } else {
              ent.y = b.maxY + radius + 2;
              normalY += 1;
            }
          }
          ent.x = Math.max(bnd.minX, Math.min(bnd.maxX, ent.x));
          ent.y = Math.max(bnd.minY, Math.min(bnd.maxY, ent.y));
        }
        return { hit, hitTree, normalX, normalY };
      }

      function pickCompanionRestSpot(actor) {
        if (state.sceneMode === 'indoor') {
          const seats = getIndoorSeatSpots();
          const freeSeats = seats.filter((s) => !isSeatOccupiedByOther(s.x, s.y, actor, 14));
          if (freeSeats.length > 0 && Math.random() < 0.65) {
            const chosen = freeSeats[Math.floor(Math.random() * freeSeats.length)];
            setActorDestination(actor, chosen.x, chosen.y, { manual: false, nextPose: chosen.pose || 'sit_indoor' });
            return;
          }
          const bnd = getActiveSceneBounds();
          const rx = bnd.minX + 18 + Math.random() * Math.max(20, (bnd.maxX - bnd.minX) - 36);
          const ry = bnd.minY + 18 + Math.random() * Math.max(20, (bnd.maxY - bnd.minY) - 36);
          setActorDestination(actor, rx, ry, { manual: false, nextPose: 'stand' });
          return;
        }

        // Outdoor cozy spots: bench, campfire, shop, garden, mailbox, courtyard stroll
        const outFurn = gameplay.getState().outdoorFurniture || [];
        const seatCandidates = [];
        for (let i = 0; i < outFurn.length; i++) {
          const pf = outFurn[i];
          const def = FURNITURE_CATALOG[pf.itemId];
          if (!def || !def.seats || !def.seatOffsets) continue;
          for (let s = 0; s < def.seatOffsets.length; s++) {
            const off = def.seatOffsets[s];
            const sx = pf.x + off.dx;
            const sy = pf.y + off.dy;
            if (!isSeatOccupiedByOther(sx, sy, actor, 14)) {
              seatCandidates.push({ x: sx, y: sy, pose: off.pose || 'sit_chair' });
            }
          }
        }

        if (seatCandidates.length > 0 && Math.random() < 0.48) {
          const pick = seatCandidates[Math.floor(Math.random() * seatCandidates.length)];
          setActorDestination(actor, pick.x, pick.y, { manual: false, nextPose: pick.pose });
          return;
        }

        const landmarks = [
          { x: ISLAND_LOTS.central_campfire.wx + (Math.random() - 0.5) * 48, y: ISLAND_LOTS.central_campfire.wy + 20 },
          { x: ISLAND_LOTS.shop_stall.wx + (Math.random() - 0.5) * 32, y: ISLAND_LOTS.shop_stall.wy + 18 },
          { x: ISLAND_LOTS.garden_patch.wx + (Math.random() - 0.5) * 36, y: ISLAND_LOTS.garden_patch.wy + 20 },
          { x: ISLAND_LOTS.mailbox_board.wx, y: ISLAND_LOTS.mailbox_board.wy + 16 },
          { x: (Math.random() - 0.5) * 180, y: -24 + Math.random() * 110 }
        ];
        const spot = landmarks[Math.floor(Math.random() * landmarks.length)];
        setActorDestination(actor, spot.x, spot.y, { manual: false, nextPose: 'stand' });
      }

      // =========================================================================
      // 8. CHARACTER SWITCHING, KEYBOARD, POINTER & CAMERA PANNING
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
        if (typeof idOrIdx === 'string') nextIdx = residents.findIndex((r) => r.charId === idOrIdx);
        if (nextIdx < 0) {
          const num = Number(idOrIdx);
          nextIdx = Number.isFinite(num) ? (((Math.round(num) % n) + n) % n) : 0;
        }
        state.activeCharIdx = nextIdx;
        player = residents[state.activeCharIdx];
        camera.panOffsetX = 0;
        camera.panOffsetY = 0;
        if (player) gameplay.selectResident(player.charId);
        if (!(opts && opts.silent)) triggerEmote(player);
        emitRosterChange();
        refreshHud();
        return player;
      }

      function registerRuntimeCharacter(rawSpec, spritePack, opts) {
        const spec = charRegistry.register(rawSpec, spritePack);
        invalidatePortraitCache(spec.id);
        const existingIdx = residents.findIndex((r) => r.charId === spec.id);
        if (existingIdx >= 0) {
          residents[existingIdx].name = spec.name;
          residents[existingIdx].profile = spec;
        } else {
          const gpR = gameplay.getState().residents.find((r) => r.id === spec.id);
          const actor = createPhysicalActorFromResident(gpR || { id: spec.id, name: spec.name, shortLabel: spec.shortLabel }, residents.length, residents.length + 1);
          residents.push(actor);
        }
        if (opts && opts.select) switchActiveCharacter(spec.id, opts);
        else emitRosterChange();
        return spec;
      }

      window.addEventListener('keydown', (e) => {
        if (e.target && (e.target.tagName === 'INPUT' || e.target.tagName === 'SELECT' || e.target.tagName === 'TEXTAREA' || e.target.isContentEditable)) return;
        AudioSys.unlock();

        if (e.code === 'Tab') {
          e.preventDefault();
          switchActiveCharacter((state.activeCharIdx + 1) % Math.max(1, residents.length));
          return;
        }
        if (e.code === 'KeyE') {
          e.preventDefault();
          if (state.sceneMode === 'indoor') requestExitHouse();
          else requestEnterHouse(null);
          return;
        }
        if (e.code === 'KeyB' || e.code === 'KeyI') {
          e.preventDefault();
          if (hud && typeof hud.toggleBackpackModal === 'function') {
            AudioSys.playPageTurn();
            hud.toggleBackpackModal(player ? player.charId : null, 'pocket');
          } else if (hud && typeof hud.openBackpackModal === 'function') {
            AudioSys.playPageTurn();
            hud.openBackpackModal(player ? player.charId : null, 'pocket');
          }
          return;
        }
        if (e.code === 'Escape') {
          if (state.placementMode.active) {
            state.placementMode = { active: false, itemId: null };
            refreshHud();
            return;
          }
          if (state.sceneMode === 'indoor') {
            requestExitHouse();
            return;
          }
        }
        if (e.code === 'KeyM') {
          AudioSys.setEnabled(!CONFIG.audioEnabled);
          refreshHud();
          return;
        }
        if (OPPOSITES[e.code]) {
          keys.delete(OPPOSITES[e.code]);
          if (gameplay.getHudSnapshot().controlMode === 'takeover' && player) {
            clearActorPath(player);
            standUpFromSeat(player);
          }
        }
        keys.add(e.code);
        if (e.code === 'Space' || e.code === 'KeyF' || e.code === 'KeyJ') {
          e.preventDefault();
          triggerSlash();
        }
      });

      window.addEventListener('keyup', (e) => keys.delete(e.code));
      window.addEventListener('blur', () => keys.clear());
      document.addEventListener('visibilitychange', () => { if (document.hidden) keys.clear(); });

      const pointer = { active: false, down: false, button: 0, worldX: 0, worldY: 0, screenX: 0, screenY: 0, vx: 0, vy: 0 };

      function updatePointerWorld(clientX, clientY) {
        const rect = canvas.getBoundingClientRect();
        const sx = ((clientX - rect.left) / Math.max(1, rect.width)) * lowW;
        const sy = ((clientY - rect.top) / Math.max(1, rect.height)) * lowH;
        const wx = sx + Math.floor(camera.x);
        const wy = sy + Math.floor(camera.y);
        pointer.screenX = sx;
        pointer.screenY = sy;
        pointer.vx = wx - pointer.worldX;
        pointer.vy = wy - pointer.worldY;
        pointer.worldX = wx;
        pointer.worldY = wy;
        pointer.active = true;
      }

      canvas.addEventListener('pointermove', (e) => {
        updatePointerWorld(e.clientX, e.clientY);
        if (camera.panning) {
          const ps = Math.max(1, Math.round(CONFIG.pixelScale));
          camera.panOffsetX = Math.max(-360, Math.min(360, camera.panOriginX - (e.clientX - camera.panStartClientX) / ps));
          camera.panOffsetY = Math.max(-240, Math.min(240, camera.panOriginY - (e.clientY - camera.panStartClientY) / ps));
        }
      });

      canvas.addEventListener('pointerdown', (e) => {
        AudioSys.unlock();
        updatePointerWorld(e.clientX, e.clientY);
        pointer.down = true;
        pointer.button = e.button;

        // Middle-drag (or right-drag in hands_off) pans camera smoothly across the island!
        if (e.button === 1 || (e.button === 2 && gameplay.getHudSnapshot().controlMode === 'hands_off')) {
          camera.panning = true;
          camera.panStartClientX = e.clientX;
          camera.panStartClientY = e.clientY;
          camera.panOriginX = camera.panOffsetX;
          camera.panOriginY = camera.panOffsetY;
          return;
        }

        if (e.button === 2) {
          if (state.placementMode.active) {
            state.placementMode = { active: false, itemId: null };
            refreshHud();
            return;
          }
          if (player) {
            player.facingX = pointer.worldX - player.x;
            player.facingY = pointer.worldY - player.y;
            triggerSlash();
          }
          return;
        }

        // Interactive click-to-place furniture (indoors & outdoors!)
        if (state.placementMode.active && state.placementMode.itemId) {
          const spaceId = state.sceneMode === 'indoor' ? state.activeSpaceId : 'outdoor';
          const gpCur = gameplay.getState();
          const placeRid = state.placementMode.residentId || (player ? player.charId : null);
          const placeRes = gpCur && gpCur.residents && gpCur.residents.find((r) => r.id === placeRid);
          const hasInPocketFurn = Boolean(
            placeRes && placeRes.pocketGrid && Array.isArray(placeRes.pocketGrid.items) &&
            placeRes.pocketGrid.items.some((it) => it.kind === 'furniture' && it.itemId === state.placementMode.itemId)
          );
          const shouldConsume = Boolean(
            state.placementMode.consumeFromStorage ||
            (gpCur && gpCur.furnitureStorage && gpCur.furnitureStorage[state.placementMode.itemId] > 0) ||
            (state.placementMode.sourceContainer && hasInPocketFurn)
          );
          const placed = gameplay.placeFurniture(spaceId, state.placementMode.itemId, pointer.worldX, pointer.worldY, {
            consumeFromStorage: shouldConsume,
            residentId: placeRid
          });
          if (placed.ok) {
            AudioSys.playBuildTap('struct');
            spawnPetalBurst(placed.furniture.x, placed.furniture.y - 6, 10, 0.72, ['#f8d56b', '#fff5bd', '#9ec868']);
            if (state.sceneMode === 'outdoor') rebuildHomesteadTexture();
            if (placed.critique && hud) hud.showToast(placed.critique.text);
            state.placementMode = { active: false, itemId: null };
            gameplay.save();
            refreshHud();
          } else if (hud) {
            hud.showToast(placed.error || '这里暂时摆不下哦');
          }
          return;
        }

        // Petting / tapping any visible resident -> triggers Caretaker poke interaction!
        const clickableRes = getActiveSceneResidents();
        for (let i = 0; i < clickableRes.length; i++) {
          const r = clickableRes[i];
          if (Math.hypot(pointer.worldX - r.x, pointer.worldY - (r.y - 22)) < 16) {
            triggerEmote(r);
            gameplay.interactCaretaker(r.charId, 'poke').then(() => refreshHud());
            return;
          }
        }

        // INDOOR INTERACTIONS via hitTestIndoorScene (all 7 room shapes!)
        if (state.sceneMode === 'indoor') {
          const hit = hitTestIndoorScene(pointer.worldX, pointer.worldY, {
            houseTypeId: state.activeHouseType,
            level: state.activeHouseLevel,
            placedFurniture: getCurrentIndoorFurniture(),
            actorY: player ? player.y : 0
          });
          if (!hit) return;

          if (hit.kind === 'exit') {
            if (player && Math.hypot(player.x - hit.x, player.y - hit.y) < 30) {
              requestExitHouse();
            } else if (player) {
              setActorDestination(player, hit.x, hit.y, { manual: true, nextPose: 'stand', pendingExitHouse: true });
            }
            return;
          }
          if (hit.kind === 'ladder' && player) {
            AudioSys.playBuildTap('tile');
            player.x = hit.x;
            player.y = hit.y;
            player.vz = 42;
            clearActorPath(player);
            spawnPetalBurst(hit.x, hit.y, 6, 0.5, ['#f8d56b', '#fff5bd']);
            return;
          }
          if (hit.kind === 'furniture') {
            if (hit.itemId === 'fireplace_brick') {
              state.indoorFireLit = !state.indoorFireLit;
              AudioSys.playBuildTap('struct');
              if (state.indoorFireLit) spawnPetalBurst(hit.x, hit.y - 10, 10, 0.6, ['#f8d56b', '#cf744c', '#fff5bd']);
              return;
            }
            if (hit.itemId === 'kettle_copper') {
              state.indoorTeaSteam = 2.6;
              AudioSys.playKettleSteam();
              spawnPetalBurst(hit.x, hit.y - 12, 8, 0.45, ['#fffbf0', '#f8d56b']);
              if (hud && typeof hud.openBackpackModal === 'function') {
                hud.openBackpackModal(player ? player.charId : null, 'craft');
              }
              return;
            }
            if (hit.itemId === 'chest_treasure') {
              AudioSys.playPageTurn();
              if (hud && typeof hud.openBackpackModal === 'function') {
                hud.openBackpackModal(player ? player.charId : null, 'storage');
              }
              return;
            }
            if (hit.itemId === 'music_box') {
              const playing = AudioSys.toggleMusicBox();
              if (hud) hud.showToast(playing ? '八音盒轻轻响起了晚安小曲' : '八音盒静了下来');
              return;
            }
            if (hit.itemId === 'photo_wall' || hit.itemId === 'gift_shelf') {
              if (hud) hud.openJournal(player ? player.charId : null, 'diary');
              AudioSys.playPageTurn();
              return;
            }
            if (hit.isSeat && hit.seatSpot && player) {
              const st = hit.seatSpot;
              const alreadyHere = player.pose !== 'stand' && Math.hypot(player.x - st.x, player.y - st.y) < 14;
              if (alreadyHere) {
                setActorDestination(player, st.x, st.y + 14, { manual: true, nextPose: 'stand' });
              } else if (!isSeatOccupiedByOther(st.x, st.y, player, 13)) {
                setActorDestination(player, st.x, st.y, { manual: true, nextPose: st.pose || 'sit_indoor' });
                spawnPetalBurst(st.x, st.y, 4, 0.35, ['#f8d56b', '#f3e8d8']);
              }
              return;
            }
          }
          if (hit.kind === 'feature' && hit.isSeat && hit.seatSpot && player) {
            setActorDestination(player, hit.seatSpot.x, hit.seatSpot.y, { manual: true, nextPose: 'sit_indoor' });
            return;
          }
          if (hit.kind === 'floor' && player) {
            const inPlan = setActorDestination(player, hit.x, hit.y, { manual: true, nextPose: 'stand' });
            spawnPetalBurst(inPlan.goalX, inPlan.goalY, 3, 0.35, ['#f3e8d8', '#f8d56b']);
          }
          return;
        }

        // OUTDOOR INTERACTIONS:
        // 1) Click house door -> walk over & enter house
        const doors = getOutdoorDoorHotspots();
        for (let di = 0; di < doors.length; di++) {
          const d = doors[di];
          if (pointer.worldX >= d.clickMinX && pointer.worldX <= d.clickMaxX &&
              pointer.worldY >= d.clickMinY && pointer.worldY <= d.clickMaxY) {
            if (player && Math.hypot(player.x - d.stepX, player.y - d.stepY) < 32) {
              requestEnterHouse(d);
            } else if (player) {
              setActorDestination(player, d.stepX, d.stepY, { manual: true, nextPose: 'stand', pendingEnterDoor: d });
              spawnPetalBurst(d.stepX, d.stepY - 4, 5, 0.42, ['#f8d56b', '#f3e8d8']);
            }
            return;
          }
        }

        // 2) Click Island Shop / Mailbox / Observatory landmarks
        const shopLot = ISLAND_LOTS.shop_stall;
        if (Math.abs(pointer.worldX - shopLot.wx) <= 84 && pointer.worldY >= shopLot.wy - 146 && pointer.worldY <= shopLot.wy + 10) {
          AudioSys.playPageTurn();
          if (hud) hud.openShopModal();
          return;
        }
        const mailLot = ISLAND_LOTS.mailbox_board;
        if (Math.abs(pointer.worldX - mailLot.wx) <= 56 && pointer.worldY >= mailLot.wy - 82 && pointer.worldY <= mailLot.wy + 10) {
          AudioSys.playPageTurn();
          if (hud) hud.openMailboxModal();
          return;
        }

        // 3) Click any of the 6 Garden Plots -> open radial garden popover!
        const plots = gameplay.getState().gardenPlots || [];
        for (let pi = 0; pi < plots.length; pi++) {
          const pl = plots[pi];
          const pPos = tileToWorldCenter(pl.tx, pl.ty, 1, 1);
          if (Math.abs(pointer.worldX - pPos.wx) <= 13 && Math.abs(pointer.worldY - pPos.wy) <= 13) {
            if (hud) hud.openGardenPopover(pl.id, e.clientX, e.clientY);
            return;
          }
        }

        // 4) Click meadow wildflower -> pick!
        const nowMs = Date.now();
        for (let fi = 0; fi < meadowWildflowers.length; fi++) {
          const wf = meadowWildflowers[fi];
          if (nowMs < wf.pickedUntil) continue;
          if (Math.hypot(pointer.worldX - wf.wx, pointer.worldY - wf.wy) <= 12) {
            wf.pickedUntil = nowMs + 60_000;
            const res = gameplay.pickWildflower(wf.id, player ? player.charId : undefined);
            if (res.ok) {
              spawnPetalBurst(wf.wx, wf.wy, 8, 0.65, ['#fcc9d6', '#f8d56b', '#9ec868']);
              if (hud) hud.showToast('摘下了一朵「' + res.itemName + '」');
              refreshHud();
            }
            return;
          }
        }

        // 5) Click outdoor seat furniture (bench_garden, campfire_stone, swing_wood, hammock_cloth)
        const outSeat = findOutdoorSeatAtPoint(pointer.worldX, pointer.worldY, player);
        if (outSeat && player) {
          if (outSeat.stepOff || outSeat.occupiedByOther) {
            setActorDestination(player, outSeat.x, outSeat.y, { manual: true, nextPose: 'stand' });
          } else {
            setActorDestination(player, outSeat.x, outSeat.y, { manual: true, nextPose: outSeat.pose });
            spawnPetalBurst(outSeat.x, outSeat.y, 4, 0.38, ['#f8d56b', '#9ec868']);
          }
          return;
        }

        // 6) Click tree canopy -> shake & forage fruit/pinecone
        const scClick = Math.max(1, Math.round(CONFIG.structScale || 1));
        for (let i = state.structures.length - 1; i >= 0; i--) {
          const s = state.structures[i];
          if (!isTreeType(s.type)) continue;
          const pos = tileToWorldCenter(s.tx, s.ty, s.w, s.h);
          const footY = -HOME_HALF_PX + (s.ty + s.h) * TILE_PX - 3;
          const halfW = (s.type === 'tree' ? 34 : (s.type === 'apple' ? 26 : 20)) * scClick;
          const topH = (s.type === 'tree' ? 124 : (s.type === 'apple' ? 82 : 78)) * scClick;
          if (Math.abs(pointer.worldX - pos.wx) <= halfW && pointer.worldY <= footY - 18 * scClick && pointer.worldY >= footY - topH) {
            shakeTreeVisualAndForage(s);
            return;
          }
        }

        // 7) Walk active resident to clicked meadow/path spot (in takeover mode, or nudge gently!)
        if (player) {
          const outPlan = setActorDestination(player, pointer.worldX, pointer.worldY, { manual: true, nextPose: 'stand' });
          spawnPetalBurst(outPlan.goalX, outPlan.goalY, 4, 0.42);
        }
      });

      window.addEventListener('pointerup', () => {
        pointer.down = false;
        camera.panning = false;
      });
      canvas.addEventListener('contextmenu', (e) => e.preventDefault());
      canvas.addEventListener('wheel', (e) => {
        e.preventDefault();
        const dir = e.deltaY < 0 ? 1 : -1;
        const nextScale = Math.max(1, Math.min(4, Math.round(CONFIG.pixelScale) + dir));
        if (nextScale !== CONFIG.pixelScale) {
          CONFIG.pixelScale = nextScale;
          updateViewportSize();
          refreshHud();
        }
      }, { passive: false });

      // =========================================================================
      // 9. PIXEL SPRITE RENDERERS (DEPTH PROTOCOL, TREES, ARTICULATED CHIBI, BUBBLES)
      // =========================================================================
      let outdoorShadowPass = false;
      function drawGroundShadow(ctx, x, y, w, h, alphaVal) {
        const rx = Math.round(x);
        const ry = Math.round(y);
        const rw = Math.round(w);
        const rh = Math.round(h);
        if (rw <= 0 || rh <= 0) return;
        if (state.sceneMode === 'indoor') {
          ctx.fillStyle = 'rgba(24, 18, 16, ' + alphaVal + ')';
          ctx.fillRect(rx, ry, rw, rh);
          return;
        }
        if (!outdoorShadowPass) return;
        ctx.clearRect(rx, ry, rw, rh);
        ctx.fillStyle = 'rgba(24, 30, 26, ' + alphaVal + ')';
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
        const clean = hex && hex.charAt(0) === '#' ? hex.slice(1) : (hex || '422a2d');
        const r = parseInt(clean.slice(0, 2), 16) || 0;
        const g = parseInt(clean.slice(2, 4), 16) || 0;
        const b = parseInt(clean.slice(4, 6), 16) || 0;
        if (alphaStr !== '1.0') ctx.clearRect(rx, ry, rw, rh);
        ctx.fillStyle = 'rgba(' + r + ',' + g + ',' + b + ',' + alphaStr + ')';
        ctx.fillRect(rx, ry, rw, rh);
      }

      function renderTreeSprite(ctx, s, sx, footY, sc, time, aStr) {
        const sprite = s.type === 'apple'
          ? TREE_APPLE_SPRITE
          : (s.type === 'pine' ? TREE_PINE_SPRITE : TREE_OAK_SPRITE);
        prepTreePalette(sprite);

        const phase = time * 1.95 + s.id * 1.73;
        const wAmt = 0.55 + CONFIG.windStrength * 1.85;
        const shakeOsc = s.shakeTimer > 0 ? Math.sin(s.shakeTimer * 36.0) * (s.shakeTimer * 2.8) : 0.0;
        const sway1 = Math.round(Math.sin(phase) * (0.75 * wAmt) + shakeOsc * 0.65);
        const sway2 = Math.round(Math.sin(phase - 0.48) * (1.25 * wAmt) + shakeOsc * 0.95);
        const sway3 = Math.round(Math.sin(phase - 0.95) * (1.75 * wAmt) + shakeOsc * 1.25);
        const swayBird = Math.round(Math.sin(time * 2.7 + s.id * 2.1 - 0.6) * (0.7 + CONFIG.windStrength * 1.5) + shakeOsc * 1.1);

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

      // 10-Part Articulated Q-Chibi Renderer (strict 46px height, NO horizontal flip)
      function renderChibiArticulated(ctx, sprite, actor, cxInt, cyInt, scInt, time, blink, alphaStr) {
        if (!sprite) return;
        const anim = (actor.profile && actor.profile.anim) || {};
        const vfx = (actor.profile && actor.profile.vfx) || {};
        const sitting = actor.pose === 'sit_chair' || actor.pose === 'sit_fire' || actor.pose === 'sit_indoor' || actor.pose === 'sit';
        const isBack = !sitting && Boolean(actor.facingUp);
        const gait = sitting ? 0 : (actor.gait || 0);
        const wp = actor.walkPhase || 0;
        const idleT = time * 2.4 + (anim.idlePhase || 0);

        const strideSin = Math.sin(wp);
        const strideCos = Math.cos(wp);
        const strideHop = sitting ? 0 : Math.round(Math.abs(strideSin) * 3.2 * gait);
        const jumpZ = Math.round(actor.z || 0);
        const squash = Math.round((actor.landSquash || 0) * 2.0);
        const sitDrop = sitting ? 2 : 0;

        const slashing = actor.slashTimer > 0;
        const slashProg = slashing ? (1.0 - actor.slashTimer / 0.34) : 0;
        const emoting = (actor.emoteTimer || 0) > 0;

        const velLean = sitting ? 0 : Math.max(-1.6, Math.min(1.6, ((actor.vx || 0) / 80) * 1.3));
        const waddle = sitting ? Math.sin(idleT * 0.7) * 0.35 : (strideSin * 1.05 * gait);
        const slashLean = slashing ? (Math.sin(slashProg * Math.PI) * 1.8) : 0;

        const torsoDx = Math.round((velLean + waddle + slashLean) * 0.55);
        const headDx = Math.round(velLean + waddle + slashLean);
        const idleBreathe = Math.sin(idleT) > 0.35 ? -1 : 0;
        const baseLift = -(strideHop + jumpZ) + sitDrop;
        const torsoDy = baseLift + squash + (gait < 0.15 ? idleBreathe : 0);
        const headDy = torsoDy + (squash > 0 ? 1 : 0);

        const hatLagY = Math.max(0, Math.round(Math.sin(wp * 2.0 - 0.7) * 1.1 * gait) + (squash > 0 ? 1 : 0));
        const earFlopY = Math.round(Math.sin(wp * 2.0 - 1.05) * 1.2 * gait + Math.sin(idleT - 0.8) * 0.6);
        const skirtSwayX = sitting ? 0 : Math.round(-strideSin * 1.0 * gait);

        let armLDy = sitting ? 0 : Math.round(strideSin * 2.0 * gait);
        let armRDy = sitting ? 0 : Math.round(-strideSin * 2.0 * gait);
        if (slashing) {
          armRDy += Math.round(Math.sin(slashProg * Math.PI) * -4.0);
          armLDy += 1;
        } else if (emoting) {
          armRDy += -3 + Math.round(Math.sin(time * 22.0) * 1.5);
          armLDy += -1 - Math.round(Math.sin(time * 22.0) * 1.1);
        }

        let legLDx = 0, legLDy = 0, legRDx = 0, legRDy = 0;
        if (sitting) {
          const tap = Math.sin(time * 3.4 + (anim.tapPhase || 0));
          legLDy = tap > 0.55 ? -1 : 0;
          legRDy = tap < -0.55 ? -1 : 0;
        } else if (jumpZ > 2 && slashing) {
          legLDy = -2; legRDy = -1; legLDx = -1; legRDx = 1;
        } else if (isBack) {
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
          if (part === 0) { dxLocal = headDx; dy = headDy; }
          else if (part === 1) { dxLocal = headDx; dy = headDy + hatLagY; }
          else if (part === 2 || part === 3) { dxLocal = headDx; dy = headDy + earFlopY; }
          else if (part === 4) { dxLocal = torsoDx + (r >= 37 ? skirtSwayX : 0); dy = torsoDy; }
          else if (part === 5) { dxLocal = torsoDx; dy = torsoDy + armLDy; }
          else if (part === 6) { dxLocal = torsoDx; dy = torsoDy + armRDy; }
          else if (part === 7) { dxLocal = (sitting ? torsoDx : 0) + legLDx; dy = (sitting ? torsoDy : -jumpZ) + legLDy; }
          else if (part === 8) { dxLocal = (sitting ? torsoDx : 0) + legRDx; dy = (sitting ? torsoDy : -jumpZ) + legRDy; }
          else if (part === 9) {
            const distFromBase = Math.max(0, c - (midX + 4));
            const amp = sitting ? (0.55 + distFromBase * 0.11) : (0.95 + distFromBase * 0.16);
            dxLocal = torsoDx;
            dy = torsoDy + Math.round(Math.sin(time * tailFreq - distFromBase * 0.36) * amp);
          }

          fillDepthRect(ctx, cxInt + ((c - midX) + dxLocal) * scInt, cyInt + ((r - H) + dy) * scInt, len * scInt, scInt, hex, alphaStr);
        }

        // Cute tiny suitcase pixel prop when walking up from Harbor Dock on arrival!
        if (actor.carryingSuitcase) {
          const sx = cxInt + 11 * scInt;
          const sy = cyInt - 10 * scInt + torsoDy * scInt;
          fillDepthRect(ctx, sx, sy, 8 * scInt, 7 * scInt, '#422a2d', alphaStr);
          fillDepthRect(ctx, sx + scInt, sy + scInt, 6 * scInt, 5 * scInt, '#cf925b', alphaStr);
          fillDepthRect(ctx, sx + 2 * scInt, sy - scInt, 4 * scInt, scInt, '#422a2d', alphaStr);
        }

        // Cute overhead emote bubble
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
        const blinkOffset = Number.isFinite(anim.blinkOffset) ? anim.blinkOffset : 0.4;
        const blinkPeriod = Number.isFinite(anim.blinkPeriod) ? anim.blinkPeriod : 3.9;
        const blink = ((time + blinkOffset) % blinkPeriod) > (blinkPeriod - 0.14);

        const airLift = (p.z || 0) + ((p.pose === 'stand') ? Math.abs(Math.sin(p.walkPhase || 0)) * 3.2 * (p.gait || 0) : 0);
        const shadowScale = Math.max(0.55, 1.0 - airLift * 0.032);
        const shW = Math.round(22 * sc * shadowScale);
        const shH = Math.max(2, Math.round(5 * sc * shadowScale));
        drawGroundShadow(ctx, sxInt - Math.floor(shW * 0.5), syInt - Math.floor(shH * 0.6), shW, shH, 0.25);

        const chosenSprite = charRegistry.selectSprite(p);
        renderChibiArticulated(ctx, chosenSprite, p, sxInt, syInt, sc, time, blink, aStr);
      }

      // 60fps Crisp DOM Overhead Speech & MaiBot Thinking Bubble Sync (via ui-hud.js .mv-overhead-layer!)
      function syncDomOverheadBubbles(camPixX, camPixY, time) {
        if (!hud || typeof hud.updateOverheadBubbles !== 'function') return;
        if (speechBubbles.size === 0) {
          if (lastOverheadBubbles.length > 0) {
            lastOverheadBubbles = [];
            hud.updateOverheadBubbles(lastOverheadBubbles);
          }
          return;
        }
        const rect = canvas.getBoundingClientRect();
        const scaleX = rect.width / Math.max(1, lowW);
        const scaleY = rect.height / Math.max(1, lowH);
        const visibleBubRes = getActiveSceneResidents();
        const out = [];

        for (let i = 0; i < visibleBubRes.length; i++) {
          const r = visibleBubRes[i];
          const bub = speechBubbles.get(r.charId);
          if (!bub || bub.timer <= 0 || (bub.delay && bub.delay > 0)) continue;
          const headYWorld = r.y - 48 - (r.z || 0) + Math.sin(time * 3.0 + i) * 0.7;
          const sx = rect.left + (r.x - camPixX) * scaleX;
          const sy = rect.top + (headYWorld - camPixY) * scaleY;
          if (sx < -80 || sx > rect.right + 80 || sy < -60 || sy > rect.bottom + 60) continue;
          const fadeOut = !bub.thinking && bub.timer < 0.45;
          const opacity = fadeOut ? Math.max(0.08, bub.timer / 0.45) : 1.0;
          out.push({
            id: r.charId,
            residentId: r.charId,
            screenX: Math.round(sx),
            screenY: Math.round(sy),
            kind: bub.thinking ? 'thinking' : 'speech',
            thinking: Boolean(bub.thinking),
            text: bub.thinking ? '' : bub.text,
            caption: bub.thinking ? (bub.caption || '思考中') : '',
            opacity,
            fadeOut
          });
        }
        // Lightweight anti-overlap nudge when sisters stand close together so every bubble stays 100% readable!
        out.sort((a, b) => b.screenY - a.screenY);
        for (let i = 0; i < out.length; i++) {
          for (let j = 0; j < i; j++) {
            const dx = Math.abs(out[i].screenX - out[j].screenX);
            const dy = out[j].screenY - out[i].screenY;
            if (dx < 215 && dy >= -14 && dy < 56) {
              out[i].screenY = Math.max(58, out[j].screenY - 58);
            }
          }
        }
        lastOverheadBubbles = out;
        hud.updateOverheadBubbles(out);
      }

      function drawCritter(ctx, c, camX, camY, time) {
        const sx = Math.round(c.x - camX);
        const sy = Math.round(c.y - camY);
        if (sx < -28 || sx > lowW + 28 || sy < -28 || sy > lowH + 28) return;
        const aStr = footAlpha(sy);
        const moving = Math.hypot(c.vx, c.vy) > 2;
        const hop = moving ? Math.round(Math.abs(Math.sin(c.hopPhase)) * -3) : 0;

        if (c.kind === 0) {
          fillDepthRect(ctx, sx - 5, sy - 4, 2, 4, '#422a2d', aStr);
          fillDepthRect(ctx, sx + 3, sy - 4, 2, 4, '#422a2d', aStr);
          fillDepthRect(ctx, sx - 7, sy - 13 + hop, 14, 10, '#e5e2cf', aStr);
          fillDepthRect(ctx, sx - 5, sy - 15 + hop, 10, 8, '#f5f3e4', aStr);
          fillDepthRect(ctx, c.facing > 0 ? sx + 5 : sx - 9, sy - 12 + hop, 5, 5, '#4b2d2c', aStr);
        } else if (c.kind === 1) {
          const squash = hop < 0 ? 1 : 0;
          fillDepthRect(ctx, sx - 6 + squash, sy - 9 + hop, 12 - squash * 2, 8 - squash, '#58977d', aStr);
          fillDepthRect(ctx, sx - 5 + squash, sy - 11 + hop, 10 - squash * 2, 6, '#88c3a4', aStr);
          fillDepthRect(ctx, sx - 3, sy - 9 + hop, 3, 2, '#d8f5df', aStr);
        } else {
          const fy = sy - 14 + Math.round(Math.sin(time * 3.8 + c.hopPhase) * 3.0);
          ctx.fillStyle = 'rgba(248, 213, 107, 1.0)';
          ctx.fillRect(sx - 3, fy - 3, 6, 6);
          ctx.fillStyle = 'rgba(255, 250, 218, 1.0)';
          ctx.fillRect(sx - 1, fy - 1, 3, 3);
        }
      }

      function drawOutdoorDoorIndicators(ctx, camPixX, camPixY, time) {
        if (!player) return;
        const doors = getOutdoorDoorHotspots();
        const bob = Math.round(Math.sin(time * 5.2) * 1.5);
        for (let i = 0; i < doors.length; i++) {
          const d = doors[i];
          const near = Math.hypot(player.x - d.stepX, player.y - d.stepY) < 42;
          if (!near) continue;
          const sx = Math.round(d.doorX - camPixX);
          const sy = Math.round(d.doorFootY - 38 + bob - camPixY);
          ctx.fillStyle = 'rgba(66, 42, 45, 0.99)';
          ctx.fillRect(sx - 5, sy - 4, 10, 9);
          ctx.fillStyle = 'rgba(250, 244, 230, 0.99)';
          ctx.fillRect(sx - 4, sy - 3, 8, 7);
          ctx.fillStyle = 'rgba(207, 116, 76, 0.99)';
          ctx.fillRect(sx - 2, sy - 1, 4, 2);
          ctx.fillRect(sx - 1, sy + 1, 2, 1);
        }
      }

      function drawPixelRainOverlay(ctx) {
        if (CONFIG.rainMix <= 0.03) return;
        const dropCount = Math.floor(CONFIG.rainMix * 52);
        ctx.fillStyle = 'rgba(196, 218, 238, 0.96)';
        for (let i = 0; i < dropCount; i++) {
          const seed = i * 97.31;
          const rx = Math.floor(((seed * 13.7 + elapsed * (95 + CONFIG.windStrength * 45)) % (lowW + 24))) - 12;
          const ry = Math.floor(((seed * 29.1 + elapsed * 215) % (lowH + 24))) - 12;
          ctx.fillRect(rx, ry, 1, 2);
          ctx.fillRect(rx - 1, ry + 2, 1, 2);
        }
      }

      function drawMeteorShowerOverlay(ctx) {
        if (state.meteorMix <= 0.05) return;
        for (let i = 0; i < meteorStreaks.length; i++) {
          const m = meteorStreaks[i];
          const alpha = Math.min(1, m.life / 0.2, (m.maxLife - m.life) / 0.25) * state.meteorMix;
          if (alpha <= 0.05) continue;
          for (let t = 0; t < 12; t++) {
            const px = Math.round(m.x - m.vx * t * 0.008);
            const py = Math.round(m.y - m.vy * t * 0.008);
            ctx.fillStyle = t < 2 ? 'rgba(255, 252, 230, 0.99)' : (t < 6 ? 'rgba(248, 213, 107, 0.92)' : 'rgba(167, 204, 240, 0.72)');
            ctx.fillRect(px, py, t < 2 ? 2 : 1, t < 2 ? 2 : 1);
          }
        }
      }

      // =========================================================================
      // 10. SIMULATION LOOP, CLOCK, FOCUS MODE & WEATHER
      // =========================================================================
      let elapsed = 0;
      let lastTime = performance.now();
      let fpsFrames = 0;
      let fpsAccum = 0;
      let currentFps = 60;
      let currentDuskMix = 0.0;
      let currentNightMix = 0.0;
      let clockCheckAccum = 1.0;
      let hudRefreshAccum = 0;
      let lastIndoorMeta = null;

      function updateAtmosphereAndClock(dt) {
        clockCheckAccum += dt;
        if (clockCheckAccum >= 0.4) {
          clockCheckAccum = 0;
          const clk = gameplay.getClock();
          if (CONFIG.lightPreset === -1) {
            currentDuskMix = clk.duskMix;
            currentNightMix = clk.nightMix;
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
        const gpHud = gameplay.getHudSnapshot();
        const targetFocus = gpHud.focusSession.active ? 1.0 : 0.0;
        state.focusModeMix += (targetFocus - state.focusModeMix) * Math.min(1, dt * 3.2);
        const targetRainbow = gpHud.weather === 'rainbow' ? 1.0 : 0.0;
        state.rainbowMix += (targetRainbow - state.rainbowMix) * Math.min(1, dt * 1.8);
        const targetMeteor = gpHud.weather === 'meteor_shower' ? 1.0 : 0.0;
        state.meteorMix += (targetMeteor - state.meteorMix) * Math.min(1, dt * 1.8);
      }

      function stepSimulation(dt) {
        elapsed += dt;
        updateAtmosphereAndClock(dt);
        gameplay.stepSimulation(dt);
        state.windmillAngle += dt * (0.95 + CONFIG.windStrength * 2.2);
        if (state.indoorTeaSteam > 1.0) state.indoorTeaSteam = Math.max(1.0, state.indoorTeaSteam - dt * 0.45);

        // Update speech bubbles countdown (honoring staggered entry delay!)
        for (const [rid, bub] of speechBubbles.entries()) {
          if (bub.delay && bub.delay > 0) {
            bub.delay = Math.max(0, bub.delay - dt);
          } else {
            bub.timer -= dt;
            if (bub.timer <= 0) speechBubbles.delete(rid);
          }
        }

        // Smooth door fade transition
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

        const gpHudSnap = gameplay.getHudSnapshot();
        const isHandsOff = gpHudSnap.controlMode === 'hands_off' || CONFIG.autoRoam;
        const focusActive = gpHudSnap.focusSession.active;

        let ix = 0;
        let iy = 0;
        if (keys.has('KeyW') || keys.has('ArrowUp')) iy -= 1;
        if (keys.has('KeyS') || keys.has('ArrowDown')) iy += 1;
        if (keys.has('KeyA') || keys.has('ArrowLeft')) ix -= 1;
        if (keys.has('KeyD') || keys.has('ArrowRight')) ix += 1;

        // In hands_off mode, Arrow keys gently pan the caretaker camera!
        if (isHandsOff && (ix !== 0 || iy !== 0) && !focusActive) {
          camera.panOffsetX = Math.max(-360, Math.min(360, camera.panOffsetX + ix * 165 * dt));
          camera.panOffsetY = Math.max(-240, Math.min(240, camera.panOffsetY + iy * 135 * dt));
          ix = 0;
          iy = 0;
        }

        const worldBoxes = getActiveSceneColliders();
        const scCharCol = Math.max(1, Math.round(CONFIG.charScale || 1));
        const resRadius = 6.8 * scCharCol;
        const isDashing = keys.has('ShiftLeft') || keys.has('ShiftRight');
        const baseSpeed = isDashing ? 128 : 80;

        function advanceResidentSprings(actor, playFootsteps, dashing) {
          if (actor.slashTimer > 0) actor.slashTimer = Math.max(0, actor.slashTimer - dt);
          if (actor.slashCooldown > 0) actor.slashCooldown = Math.max(0, actor.slashCooldown - dt);
          if (actor.emoteTimer > 0) actor.emoteTimer = Math.max(0, actor.emoteTimer - dt);
          if (actor.standUpGrace > 0) actor.standUpGrace = Math.max(0, actor.standUpGrace - dt);

          const curSpd = Math.hypot(actor.vx, actor.vy);
          if (actor.pose !== 'stand') {
            actor.facingUp = false;
          } else if (curSpd > 5.0) {
            if (actor.vy < -6.0 && actor.vy < -Math.abs(actor.vx) * 0.42) actor.facingUp = true;
            else if (actor.vy > 5.0 || Math.abs(actor.vx) > 6.5) actor.facingUp = false;
          }

          if (actor.z > 0 || actor.vz !== 0) {
            actor.z += actor.vz * dt;
            actor.vz -= 265 * dt;
            if (actor.z <= 0) {
              const impact = Math.abs(actor.vz);
              actor.z = 0; actor.vz = 0;
              if (impact > 24) actor.landSquash = Math.min(1.0, impact / 95);
              if (actor.hopQueued) { actor.hopQueued = false; actor.vz = 54; }
            }
          }
          if (actor.landSquash > 0) actor.landSquash = Math.max(0, actor.landSquash - dt * 6.5);

          const targetGait = actor.pose === 'stand' ? Math.min(dashing ? 1.32 : 1.0, curSpd / 72) : 0;
          actor.gait += (targetGait - actor.gait) * Math.min(1, dt * 12.0);
          if (curSpd > 4 && actor.pose === 'stand') {
            actor.walkPhase += dt * (dashing ? 15.5 : 10.8);
            actor.stepTimer -= dt;
            if (actor.stepTimer <= 0) {
              actor.stepTimer = dashing ? 0.20 : 0.29;
              if (playFootsteps) {
                if (state.sceneMode === 'indoor') AudioSys.playStep(true);
                else {
                  const { tx, ty } = worldToTile(actor.x, actor.y);
                  const onPath = inGrid(tx, ty) && (homeTiles[ty * HOME_GRID + tx] === 1 || homeTiles[ty * HOME_GRID + tx] === 2);
                  AudioSys.playStep(onPath);
                }
              }
            }
          }
        }

        // Advance all co-living residents (player manual in takeover; autonomous roam in hands_off & companions)
        for (let ri = 0; ri < residents.length; ri++) {
          const actor = residents[ri];
          const isPlayerActor = (actor === player);
          const isFocusCompanion = focusActive && gpHudSnap.focusSession.residentId === actor.charId;

          let wantVx = 0;
          let wantVy = 0;

          if (isFocusCompanion) {
            actor.pose = 'sit_indoor';
            clearActorPath(actor);
          } else if (isPlayerActor && !isHandsOff && (ix !== 0 || iy !== 0)) {
            const len = Math.hypot(ix, iy);
            standUpFromSeat(actor);
            actor.nextPose = 'stand';
            actor.manualTarget = false;
            clearActorPath(actor);
            wantVx = (ix / len) * baseSpeed;
            wantVy = (iy / len) * baseSpeed * 0.78;
            if (Math.abs(ix) > 0.05) actor.facingX = ix;
            actor.facingY = iy;
            camera.panOffsetX *= Math.pow(0.04, dt);
            camera.panOffsetY *= Math.pow(0.04, dt);
          } else if (actor.targetX !== null && actor.targetY !== null) {
            const spd = (isPlayerActor && actor.manualTarget) ? baseSpeed : 54;
            const nav = computePathVelocity(actor);
            if (nav && !nav.arrived) {
              wantVx = nav.dirX * spd;
              wantVy = nav.dirY * spd;
              if (Math.abs(nav.dirX) > 0.2) actor.facingX = nav.dirX;
              actor.facingY = nav.dirY;
            } else if (nav && nav.arrived) {
              actor.x = actor.targetX;
              actor.y = actor.targetY;
              const dTarget = actor.pendingEnterDoor;
              const doExit = actor.pendingExitHouse;
              const arrivePose = actor.nextPose;
              clearActorPath(actor);
              actor.manualTarget = false;
              actor.carryingSuitcase = false;
              if (isPlayerActor && dTarget) {
                actor.facingUp = true;
                requestEnterHouse(dTarget);
                return;
              }
              if (isPlayerActor && doExit) {
                requestExitHouse();
                return;
              }
              if (arrivePose && arrivePose !== 'stand') {
                actor.pose = arrivePose;
                actor.vx = 0; actor.vy = 0; actor.vz = 34;
                actor.roamWait = 5.0 + Math.random() * 5.0;
              } else {
                actor.roamWait = 2.0 + Math.random() * 3.2;
              }
              actor.nextPose = 'stand';
            }
          } else if (!isPlayerActor || isHandsOff) {
            if (actor.roamWait > 0) actor.roamWait -= dt;
            else {
              standUpFromSeat(actor);
              pickCompanionRestSpot(actor);
            }
          }

          const prevX = actor.x;
          const prevY = actor.y;
          const accel = (wantVx !== 0 || wantVy !== 0) ? 13.0 : 10.5;
          actor.vx += (wantVx - actor.vx) * Math.min(1, dt * accel);
          actor.vy += (wantVy - actor.vy) * Math.min(1, dt * accel);
          actor.x += actor.vx * dt;
          actor.y += actor.vy * dt;

          if (actor.pose === 'stand') {
            const col = resolveCircleVsWorld(actor, resRadius, worldBoxes);
            if (col.hit && actor.targetX !== null && Math.hypot(actor.x - prevX, actor.y - prevY) < 10 * dt) {
              actor.stuckTimer = (actor.stuckTimer || 0) + dt;
              if (actor.stuckTimer > 0.45) {
                clearActorPath(actor);
                actor.roamWait = 0.8;
              }
            } else {
              actor.stuckTimer = Math.max(0, (actor.stuckTimer || 0) - dt * 1.5);
            }
          }

          advanceResidentSprings(actor, isPlayerActor, isPlayerActor && isDashing);
          if (state.sceneMode === 'outdoor') {
            // Subtle rhythmic stair-step elevation feel when ascending/descending Eastward stone stairs
            let onStairs = false;
            for (let si = 0; si < ISLAND_TOWN_SCENERY.length; si++) {
              const st = ISLAND_TOWN_SCENERY[si];
              if (!st.isStairs) continue;
              if (Math.abs(actor.x - st.wx) <= 46 && actor.y >= st.wy - 68 && actor.y <= st.wy) {
                onStairs = true;
                break;
              }
            }
            if (onStairs && Math.abs(actor.vy) > 6 && actor.z < 0.5) {
              actor.z = Math.abs(Math.sin(actor.y * 0.48)) * 1.45;
            }
            const sp = Math.hypot(actor.vx, actor.vy);
            stampField(actor.x, actor.y, sp > 5 ? 18 : 13, sp > 5 ? 0.52 : 0.2, 0.85, sp > 1 ? actor.vx / sp : 0, sp > 1 ? actor.vy / sp : 0);
          }
        }

        // Gentle resident <-> resident body separation
        for (let i = 0; i < residents.length; i++) {
          for (let j = i + 1; j < residents.length; j++) {
            const a = residents[i];
            const b = residents[j];
            if (a.pose !== 'stand' && b.pose !== 'stand') continue;
            const rdx = a.x - b.x;
            const rdy = (a.y - b.y) * 1.25;
            const dist = Math.hypot(rdx, rdy);
            const minSep = (a.pose !== 'stand' || b.pose !== 'stand') ? 10.5 : 14.5;
            if (dist > 0.001 && dist < minSep) {
              const ov = minSep - dist;
              const nx = rdx / dist;
              const ny = (rdy / dist) / 1.25;
              const wA = a.pose !== 'stand' ? 0 : (b.pose !== 'stand' ? 1 : 0.5);
              a.x += nx * ov * wA;
              a.y += ny * ov * wA;
              b.x -= nx * ov * (1 - wA);
              b.y -= ny * ov * (1 - wA);
            }
          }
        }

        // Critter roaming (outdoors)
        if (state.sceneMode === 'outdoor') {
          syncCritters();
          for (let i = 0; i < critters.length; i++) {
            const c = critters[i];
            if (c.wait > 0) {
              c.wait -= dt;
              c.vx *= Math.pow(0.05, dt);
              c.vy *= Math.pow(0.05, dt);
              if (c.wait <= 0) {
                const ang = Math.random() * Math.PI * 2;
                const d = 28 + Math.random() * 68;
                c.targetX = Math.max(-220, Math.min(220, c.x + Math.cos(ang) * d));
                c.targetY = Math.max(-140, Math.min(130, c.y + Math.sin(ang) * d));
              }
            } else {
              const dx = c.targetX - c.x;
              const dy = c.targetY - c.y;
              const dist = Math.hypot(dx, dy);
              if (dist < 6) {
                c.wait = 1.2 + Math.random() * 2.5;
              } else {
                const spd = c.kind === 2 ? 28 : (c.kind === 1 ? 22 : 18);
                c.vx = (dx / dist) * spd;
                c.vy = (dy / dist) * spd;
                c.facing = c.vx >= 0 ? 1 : -1;
                c.x += c.vx * dt;
                c.y += c.vy * dt;
                c.hopPhase += dt * (c.kind === 2 ? 8 : 11);
              }
            }
          }

          // Cozy chimney smoke wisps rising from houses with chimneys (main house, cottages, library, mushroom, caravan)
          const smokeBuildings = buildOutdoorBuildingsList();
          const scSm = Math.max(1, Math.round(CONFIG.structScale || 1));
          for (let bi = 0; bi < smokeBuildings.length; bi++) {
            const b = smokeBuildings[bi];
            const sp = HOUSE_SPRITES[b.spriteId];
            if (!sp || !sp.chimney) continue;
            if (particles.length < 76 && Math.random() < dt * (0.42 + currentNightMix * 0.45)) {
              const chX = b.wx - Math.floor(sp.w * 0.5) * scSm + sp.chimney.x * scSm;
              const chZ = (sp.h - sp.chimney.y) * scSm;
              particles.push({
                x: chX + (Math.random() - 0.5) * 3,
                y: b.wy - 4,
                z: chZ,
                vx: 5 + CONFIG.windStrength * 12 + (Math.random() - 0.5) * 3,
                vy: -1.5,
                vz: 11 + Math.random() * 4,
                gravity: -2.2,
                life: 0,
                maxLife: 2.1 + Math.random() * 0.7,
                color: currentNightMix > 0.45 ? 'rgba(218, 224, 240, 0.55)' : 'rgba(250, 244, 230, 0.65)',
                size: Math.random() < 0.5 ? 2 : 3
              });
            }
          }

          // Tree leaves & campfire embers
          for (let i = 0; i < state.structures.length; i++) {
            const s = state.structures[i];
            if (s.shakeTimer > 0) s.shakeTimer = Math.max(0, s.shakeTimer - dt);
            if (s.shakeCooldown > 0) s.shakeCooldown = Math.max(0, s.shakeCooldown - dt);
            if (isTreeType(s.type) && particles.length < 64 && Math.random() < dt * (0.45 + CONFIG.windStrength)) {
              const c = tileToWorldCenter(s.tx, s.ty, s.w, s.h);
              const fy = -HOME_HALF_PX + (s.ty + s.h) * TILE_PX - 3;
              particles.push({
                x: c.wx + (Math.random() - 0.5) * 52,
                y: fy - 4,
                z: 48 + Math.random() * 24,
                vx: 12 + CONFIG.windStrength * 20,
                vy: 3 + (Math.random() - 0.5) * 6,
                vz: -11,
                gravity: 10,
                life: 0,
                maxLife: 2.2,
                color: s.type === 'pine' ? '#487956' : '#9ec868',
                size: 2
              });
            }
          }

          // Shooting stars during meteor_shower weather
          if (state.meteorMix > 0.2 && meteorStreaks.length < 4 && Math.random() < dt * 2.2) {
            meteorStreaks.push({
              x: lowW * (0.2 + Math.random() * 0.75),
              y: lowH * (0.04 + Math.random() * 0.24),
              vx: -145 - Math.random() * 65,
              vy: 62 + Math.random() * 34,
              life: 0,
              maxLife: 0.75 + Math.random() * 0.35
            });
          }
          for (let i = meteorStreaks.length - 1; i >= 0; i--) {
            const m = meteorStreaks[i];
            m.life += dt;
            m.x += m.vx * dt;
            m.y += m.vy * dt;
            if (m.life >= m.maxLife) meteorStreaks.splice(i, 1);
          }
        }

        // Advance particles
        for (let i = particles.length - 1; i >= 0; i--) {
          const pt = particles[i];
          pt.life += dt;
          if (pt.life >= pt.maxLife) { particles.splice(i, 1); continue; }
          pt.x += (pt.vx + CONFIG.windStrength * 8) * dt;
          pt.y += pt.vy * dt;
          pt.z = Math.max(0, pt.z + pt.vz * dt);
          pt.vz -= (pt.gravity !== undefined ? pt.gravity : 66) * dt;
        }

        // Smooth camera tracking (symmetrical diorama centering indoors, smooth follow outdoors!)
        const focusTargetActor = (focusActive && residents.find((r) => r.charId === gpHudSnap.focusSession.residentId)) || player;
        let targetCamX = 0;
        let targetCamY = 0;
        if (state.sceneMode === 'indoor') {
          const layoutNow = getHouseIndoorLayout(state.activeHouseType, state.activeHouseLevel);
          const icam = computeIndoorCameraCenter(layoutNow, focusTargetActor, focusActive);
          targetCamX = icam.x + camera.panOffsetX * 0.25;
          targetCamY = icam.y + camera.panOffsetY * 0.25;
        } else {
          const fx = focusTargetActor ? focusTargetActor.x : 0;
          const fy = focusTargetActor ? focusTargetActor.y : 0;
          targetCamX = fx - lowW * 0.5 + camera.panOffsetX;
          targetCamY = fy - lowH * 0.62 + camera.panOffsetY;
        }
        camera.x += (targetCamX - camera.x) * Math.min(1, dt * 5.8);
        camera.y += (targetCamY - camera.y) * Math.min(1, dt * 5.8);

        if (camera.trauma > 0) {
          camera.trauma = Math.max(0, camera.trauma - dt * 2.8);
          const sh = camera.trauma * camera.trauma * 3.0;
          camera.shakeX = (Math.random() * 2 - 1) * sh;
          camera.shakeY = (Math.random() * 2 - 1) * sh;
        } else {
          camera.shakeX = 0; camera.shakeY = 0;
        }

        const gustPhase = (elapsed % CONFIG.windPeriod) / CONFIG.windPeriod;
        const gustPulse = Math.pow(0.5 - 0.5 * Math.cos(gustPhase * Math.PI * 2), 2);
        AudioSys.updateAmbience(dt, gustPulse, state.sceneMode === 'outdoor' || state.indoorFireLit);

        hudRefreshAccum += dt;
        if (hudRefreshAccum >= 1.0) {
          hudRefreshAccum = 0;
          refreshHud();
        }
      }

      // =========================================================================
      // 11. MAIN SCENE RENDER (WHOLE-HOUSE EXTERIOR + 7 INTERIORS + HD-2D 2-PASS)
      // =========================================================================
      function renderScene() {
        const camPixX = Math.floor(camera.x + camera.shakeX);
        const camPixY = Math.floor(camera.y + camera.shakeY);

        for (let i = 0; i < FIELD_SIZE * FIELD_SIZE; i++) {
          const o = i * 4;
          fieldBytes[o] = Math.max(0, Math.min(255, Math.round((fieldPushX[i] * 0.5 + 0.5) * 255)));
          fieldBytes[o + 1] = Math.max(0, Math.min(255, Math.round((fieldPushY[i] * 0.5 + 0.5) * 255)));
          fieldBytes[o + 2] = Math.max(0, Math.min(255, Math.round(fieldTrample[i] * 255)));
          fieldBytes[o + 3] = Math.max(0, Math.min(255, Math.round(fieldGust[i] * 255)));
        }
        gl.activeTexture(gl.TEXTURE0);
        gl.bindTexture(gl.TEXTURE_2D, interactTex);
        gl.pixelStorei(gl.UNPACK_FLIP_Y_WEBGL, false);
        gl.texSubImage2D(gl.TEXTURE_2D, 0, 0, 0, FIELD_SIZE, FIELD_SIZE, gl.RGBA, gl.UNSIGNED_BYTE, fieldBytes);

        entCtx.clearRect(0, 0, lowW, lowH);

        const pointLights = [];
        const treeCanopies = [];
        const gpState = gameplay.getState();
        const focusSess = gameplay.getFocusSession();

        if (state.sceneMode === 'indoor') {
          const themes = getCurrentIndoorThemes();
          const placedFurn = getCurrentIndoorFurniture();
          const placementPreview = (state.placementMode.active && state.placementMode.itemId)
            ? { itemId: state.placementMode.itemId, hoverWorldX: pointer.worldX, hoverWorldY: pointer.worldY, gridVisible: true, valid: isPointInsideRoom(state.activeHouseType, pointer.worldX, pointer.worldY, state.activeHouseLevel) }
            : null;

          const focusDurMs = Math.max(1, ((focusSess.durationMin || 25) * 60000));
          const focusProg = focusSess.active
            ? Math.max(0.05, Math.min(1, (focusSess.elapsedMs || 0) / focusDurMs))
            : 0;
          const ownerRes = gpState.residents.find((r) => r.id === state.activeOwnerId) || gpState.residents[0];

          const indoorVisibleResidents = getActiveSceneResidents();
          lastIndoorMeta = renderHouseInteriorScene(entCtx, fillDepthRect, {
            houseTypeId: state.activeHouseType,
            level: state.activeHouseLevel,
            colorSchemeId: state.activeColorSchemeId,
            wallpaperId: themes.wallpaperId,
            floorId: themes.floorId,
            placedFurniture: placedFurn,
            residents: indoorVisibleResidents,
            renderResidentCallback: (ctx2, resRef, rx, ry) => drawRanger(ctx2, rx, ry, resRef, elapsed),
            viewW: lowW,
            viewH: lowH,
            camPixX,
            camPixY,
            time: elapsed,
            duskMix: currentDuskMix,
            nightMix: currentNightMix,
            rainMix: CONFIG.rainMix,
            windmillAngle: state.windmillAngle,
            indoorFireLit: state.indoorFireLit,
            focusProgress: focusProg,
            starCount: gpState.starJar.stars,
            kettleState: focusSess.onBreak ? 'steaming' : (state.indoorTeaSteam > 1.05 ? 'steaming' : 'brewing'),
            photos: gpState.photoWall || [],
            gifts: (ownerRes && ownerRes.giftShelf) || [],
            placementPreview
          });
          if (lastIndoorMeta && Array.isArray(lastIndoorMeta.pointLights)) {
            for (let i = 0; i < lastIndoorMeta.pointLights.length && pointLights.length < 16; i++) {
              pointLights.push(lastIndoorMeta.pointLights[i]);
            }
          }
        } else {
          const buildings = buildOutdoorBuildingsList();
          state.housesRendered = buildings.length;
          const outFurn = gpState.outdoorFurniture || [];
          const plots = gpState.gardenPlots || [];
          const scSh = Math.max(1, Math.round(CONFIG.structScale || 1));
          const scChSh = Math.max(1, Math.round(CONFIG.charScale || 1));

          // Pass 0: Unified Zero-Halo Ground Shadow Compositor on shadowCanvas (composited once at alpha <= 0.33 < 0.40!)
          // Ensures overlapping architectural cast shadows, tree canopies, furniture & residents deepen smoothly
          // without ever punching lighter halo rings or crossing the 0.40 solid-entity alpha boundary!
          shadowCtx.clearRect(0, 0, lowW, lowH);
          outdoorShadowPass = true;
          for (let i = 0; i < buildings.length; i++) {
            const b = buildings[i];
            renderHouseSprite(shadowCtx, fillDepthRect, b.spriteId, b.wx - camPixX, b.wy - camPixY, '1.0', {
              shadowPass: true,
              blendShadow: true,
              alphaScale: 2.6,
              scale: scSh
            });
          }
          for (let i = 0; i < ISLAND_TOWN_SCENERY.length; i++) {
            const scItem = ISLAND_TOWN_SCENERY[i];
            renderHouseSprite(shadowCtx, fillDepthRect, scItem.spriteId, scItem.wx - camPixX, scItem.wy - camPixY, '1.0', {
              shadowPass: true,
              blendShadow: true,
              alphaScale: 2.5,
              scale: scSh
            });
          }
          for (let i = 0; i < state.structures.length; i++) {
            const s = state.structures[i];
            if (!isTreeType(s.type)) continue;
            const pos = tileToWorldCenter(s.tx, s.ty, s.w, s.h);
            const fy = -HOME_HALF_PX + (s.ty + s.h) * TILE_PX - 3;
            const rx = s.type === 'tree' ? 38 : (s.type === 'apple' ? 28 : 22);
            const ry = s.type === 'tree' ? 12 : 9;
            drawSoftTreeShadow(shadowCtx, pos.wx - camPixX, fy - 4 - camPixY, rx, ry, {
              scale: scSh,
              time: elapsed,
              seed: s.id,
              dappled: true,
              blendShadow: true,
              alphaScale: 2.4
            });
            if (treeCanopies.length < 16) {
              treeCanopies.push({ x: pos.wx, y: fy - 12, rx: rx * 1.15, ry: ry * 1.4 });
            }
          }
          for (let i = 0; i < outFurn.length; i++) {
            const pf = outFurn[i];
            const def = FURNITURE_CATALOG[pf.itemId];
            if (!def || def.layer === 'wall') continue;
            // Dual-pass blend on shadowCanvas lifts furniture contact/cast shadows cleanly inside the 0.33 ceiling
            const fShadowOpts = { shadowPass: true, blendShadow: true, shadowAlphaScale: 1.45, time: elapsed };
            renderFurnitureSprite(shadowCtx, fillDepthRect, pf.itemId, pf.x - camPixX, pf.y - camPixY, '1.0', fShadowOpts);
            if (def.layer !== 'floor') {
              renderFurnitureSprite(shadowCtx, fillDepthRect, pf.itemId, pf.x - camPixX, pf.y - camPixY, '1.0', fShadowOpts);
            }
          }
          for (let i = 0; i < residents.length; i++) {
            const p = residents[i];
            const airLift = (p.z || 0) + ((p.pose === 'stand') ? Math.abs(Math.sin(p.walkPhase || 0)) * 3.2 * (p.gait || 0) : 0);
            const sScale = Math.max(0.55, 1.0 - airLift * 0.032);
            drawSoftTreeShadow(shadowCtx, Math.round(p.x - camPixX), Math.round(p.y - camPixY - 1), Math.round(10 * scChSh * sScale), Math.max(2, Math.round(3.5 * scChSh * sScale)), {
              scale: 1,
              dappled: false,
              blendShadow: true,
              alphaScale: 2.5,
              coreAlpha: 0.28,
              midAlpha: 0.22,
              edgeAlpha: 0.14
            });
          }
          outdoorShadowPass = false;

          entCtx.save();
          entCtx.globalCompositeOperation = 'source-over';
          entCtx.globalAlpha = 0.33;
          entCtx.drawImage(shadowCanvas, 0, 0);
          entCtx.restore();

          // Build back-to-front Y-sorted draw queue (buildings + Eastward town connectors + furniture + crops + trees + actors)
          const drawList = [];
          for (let i = 0; i < buildings.length; i++) {
            const b = buildings[i];
            // Walkable platform landmarks (harbor_dock pier & observatory_deck terrace) sort at deck entry so actors stand ON them!
            const sortY = b.houseType === 'harbor_dock'
              ? (b.wy - 118)
              : (b.houseType === 'observatory_deck' ? (b.wy - 108) : b.wy);
            drawList.push({ y: sortY, kind: 'building', ref: b });
          }
          for (let i = 0; i < ISLAND_TOWN_SCENERY.length; i++) {
            const scItem = ISLAND_TOWN_SCENERY[i];
            // Walkable wide stone stairs sort at their top edge so residents climbing stairs ALWAYS draw cleanly on top!
            const sortY = scItem.isStairs ? (scItem.wy - 68) : scItem.wy;
            drawList.push({ y: sortY, kind: 'scenery', ref: scItem });
          }
          for (let i = 0; i < outFurn.length; i++) {
            const pf = outFurn[i];
            if (pf.itemId === 'campfire_stone') {
              drawList.push({ y: pf.y - 10, kind: 'furniture', ref: pf, subLayer: 0 });
              drawList.push({ y: pf.y + 1, kind: 'furniture', ref: pf, subLayer: 2 });
            } else {
              drawList.push({ y: pf.y, kind: 'furniture', ref: pf, subLayer: null });
            }
          }
          for (let i = 0; i < plots.length; i++) {
            const pl = plots[i];
            const pos = tileToWorldCenter(pl.tx, pl.ty, 1, 1);
            drawList.push({ y: pos.wy - 4, kind: 'crop', ref: pl, wx: pos.wx, wy: pos.wy });
          }
          const nowMs = Date.now();
          for (let i = 0; i < meadowWildflowers.length; i++) {
            const wf = meadowWildflowers[i];
            if (nowMs >= wf.pickedUntil) drawList.push({ y: wf.wy - 2, kind: 'wildflower', ref: wf });
          }
          for (let i = 0; i < state.structures.length; i++) {
            const s = state.structures[i];
            if (!isTreeType(s.type)) continue;
            const fy = -HOME_HALF_PX + (s.ty + s.h) * TILE_PX - 3;
            drawList.push({ y: fy + 1, kind: 'tree', ref: s });
          }
          for (let i = 0; i < residents.length; i++) {
            drawList.push({ y: residents[i].y, kind: 'resident', ref: residents[i] });
          }
          for (let i = 0; i < critters.length; i++) {
            drawList.push({ y: critters[i].y, kind: 'critter', ref: critters[i] });
          }
          drawList.sort((a, b) => a.y - b.y);

          const candidateLights = [];
          const pushViewportLight = (lx, ly, radius, color, intensity, flickerSeed, priority) => {
            const lsx = lx - camPixX;
            const lsy = ly - camPixY;
            if (lsx < -110 || lsx > lowW + 110 || lsy < -110 || lsy > lowH + 110) return;
            candidateLights.push({
              x: lx,
              y: ly,
              radius,
              color,
              intensity,
              flickerSeed,
              priority: priority || 0
            });
          };

          for (let i = 0; i < drawList.length; i++) {
            const item = drawList[i];
            if (item.kind === 'building') {
              const b = item.ref;
              const sx = Math.round(b.wx - camPixX);
              const sy = Math.round(b.wy - camPixY);
              const aStr = (b.houseType === 'harbor_dock' || b.houseType === 'observatory_deck')
                ? footAlpha(Math.round((b.wy - 114) - camPixY))
                : footAlpha(sy);
              const meta = renderHouseSprite(entCtx, fillDepthRect, b.spriteId, sx, sy, aStr, {
                scale: scSh,
                colorSchemeId: b.colorSchemeId,
                nightMix: currentNightMix,
                time: elapsed,
                windmillAngle: state.windmillAngle,
                mailFlagUp: Boolean(gpState.mailbox && gpState.mailbox.unread)
              });
              if (meta && meta.glowEmitters) {
                for (let gi = 0; gi < meta.glowEmitters.length; gi++) {
                  const ge = meta.glowEmitters[gi];
                  pushViewportLight(
                    ge.x + camPixX,
                    ge.y + camPixY,
                    ge.radius || 52,
                    [1.0, 0.78, 0.42],
                    ge.intensity || currentNightMix,
                    i * 1.9 + gi,
                    b.houseType === 'main_house' ? 2 : 1
                  );
                }
              }
              // Draw mini icons of today's 6 shop items on Island Shop display slots!
              if (b.houseType === 'island_shop' && meta && Array.isArray(meta.displaySlotsScreen)) {
                const shopItems = (gpState.shop && gpState.shop.items) || [];
                for (let si = 0; si < meta.displaySlotsScreen.length && si < shopItems.length; si++) {
                  const slotItem = shopItems[si];
                  if (!slotItem || slotItem.sold) continue;
                  const slotPos = meta.displaySlotsScreen[si];
                  if (ITEMS_CATALOG[slotItem.itemId]) {
                    renderItemIcon(entCtx, slotItem.itemId, slotPos.x - 6, slotPos.y - 8, 1);
                  } else if (FURNITURE_CATALOG[slotItem.itemId]) {
                    entCtx.fillStyle = 'rgba(248, 213, 107, 0.99)';
                    entCtx.fillRect(Math.round(slotPos.x - 3), Math.round(slotPos.y - 4), 6, 6);
                    entCtx.fillStyle = 'rgba(66, 42, 45, 0.99)';
                    entCtx.fillRect(Math.round(slotPos.x - 2), Math.round(slotPos.y - 3), 4, 4);
                  }
                }
              }
            } else if (item.kind === 'scenery') {
              const scItem = item.ref;
              const sx = Math.round(scItem.wx - camPixX);
              const sy = Math.round(scItem.wy - camPixY);
              const aStr = scItem.isStairs ? footAlpha(Math.round((scItem.wy - 68) - camPixY)) : footAlpha(sy);
              const meta = renderHouseSprite(entCtx, fillDepthRect, scItem.spriteId, sx, sy, aStr, {
                scale: scSh,
                nightMix: Math.max(currentNightMix, currentDuskMix * 0.65),
                time: elapsed
              });
              if (meta && meta.glowEmitters) {
                for (let gi = 0; gi < meta.glowEmitters.length; gi++) {
                  const ge = meta.glowEmitters[gi];
                  pushViewportLight(
                    ge.x + camPixX,
                    ge.y + camPixY,
                    ge.radius || 54,
                    [1.0, 0.80, 0.44],
                    Math.max(ge.intensity || 0, currentDuskMix * 0.55 + currentNightMix * 0.95),
                    i * 2.3 + gi,
                    3
                  );
                }
              }
            } else if (item.kind === 'furniture') {
              const pf = item.ref;
              const sx = Math.round(pf.x - camPixX);
              const sy = Math.round(pf.y - camPixY);
              const fOpts = Object.assign({ time: elapsed }, pf.state || {});
              if (item.subLayer !== null) fOpts.subLayer = item.subLayer;
              if (pf.itemId === 'star_jar') fOpts.stars = gpState.starJar.stars;
              if (pf.itemId === 'mailbox_home') fOpts.flagUp = Boolean(gpState.mailbox && gpState.mailbox.unread);
              renderFurnitureSprite(entCtx, fillDepthRect, pf.itemId, sx, sy, footAlpha(sy), fOpts);
              const def = FURNITURE_CATALOG[pf.itemId];
              if (def && def.lightSource && item.subLayer !== 0) {
                pushViewportLight(
                  pf.x + (def.lightSource.dx || 0),
                  pf.y + (def.lightSource.dy || -8),
                  def.lightSource.radius || 64,
                  def.lightSource.color || [1.0, 0.72, 0.34],
                  pf.itemId === 'campfire_stone' ? (0.75 + currentNightMix * 0.45) : (0.35 + currentNightMix * 0.65),
                  (def.lightSource.flicker || 0.2) * 10 + i,
                  pf.itemId === 'campfire_stone' ? 5 : 4
                );
              }
            } else if (item.kind === 'crop') {
              const pl = item.ref;
              const sx = Math.round(item.wx - camPixX);
              const sy = Math.round(item.wy - camPixY);
              if (pl.cropId) {
                renderCropStage(entCtx, fillDepthRect, pl.cropId, pl.stage || 0, sx, sy, footAlpha(sy), { watered: pl.watered, time: elapsed });
              } else {
                fillDepthRect(entCtx, sx - 6, sy - 3, 12, 5, '#8d6e5d', footAlpha(sy));
                fillDepthRect(entCtx, sx - 4, sy - 2, 8, 3, '#a96b42', footAlpha(sy));
              }
            } else if (item.kind === 'wildflower') {
              const wf = item.ref;
              renderItemIcon(entCtx, wf.itemId, Math.round(wf.wx - camPixX - 9), Math.round(wf.wy - camPixY - 14), 1);
            } else if (item.kind === 'tree') {
              const s = item.ref;
              const pos = tileToWorldCenter(s.tx, s.ty, s.w, s.h);
              const fy = Math.round((-HOME_HALF_PX + (s.ty + s.h) * TILE_PX - 3) - camPixY);
              renderTreeSprite(entCtx, s, Math.round(pos.wx - camPixX), fy, scSh, elapsed, footAlpha(fy));
            } else if (item.kind === 'resident') {
              drawRanger(entCtx, item.ref.x - camPixX, item.ref.y - camPixY, item.ref, elapsed);
            } else if (item.kind === 'critter') {
              drawCritter(entCtx, item.ref, camPixX, camPixY, elapsed);
            }
          }

          // Prioritize visible campfire, streetlamps, and closest building glow emitters into the 16-slot HD-2D light array
          candidateLights.sort((a, b) => b.priority - a.priority);
          for (let li = 0; li < candidateLights.length && pointLights.length < 16; li++) {
            pointLights.push(candidateLights[li]);
          }

          // Outdoor furniture placement ghost preview
          if (state.placementMode.active && state.placementMode.itemId) {
            const gsX = Math.round(pointer.worldX - camPixX);
            const gsY = Math.round(pointer.worldY - camPixY);
            entCtx.save();
            entCtx.globalAlpha = 0.72;
            renderFurnitureSprite(entCtx, fillDepthRect, state.placementMode.itemId, gsX, gsY, '0.95', { time: elapsed });
            entCtx.restore();
            entCtx.strokeStyle = '#9ec868';
            entCtx.strokeRect(gsX - 12, gsY - 12, 24, 16);
          }

          drawOutdoorDoorIndicators(entCtx, camPixX, camPixY, elapsed);
          drawMeteorShowerOverlay(entCtx);
          drawPixelRainOverlay(entCtx);
        }

        // Particles overlay
        for (let i = 0; i < particles.length; i++) {
          const pt = particles[i];
          const px = Math.round(pt.x - camPixX);
          const py = Math.round(pt.y - pt.z - camPixY);
          if (px < 0 || px >= lowW || py < 0 || py >= lowH) continue;
          entCtx.fillStyle = pt.color;
          entCtx.fillRect(px, py, pt.size, pt.size);
        }

        // Upload Entity Canvas -> WebGL2 TEXTURE1
        gl.activeTexture(gl.TEXTURE1);
        gl.bindTexture(gl.TEXTURE_2D, entityTex);
        gl.pixelStorei(gl.UNPACK_FLIP_Y_WEBGL, true);
        gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, entCanvas);

        // Compute focal plane Y centered on active resident (strictly 0 blur in focal band!)
        const focusActor = player || residents[0];
        const focusScreenY = focusActor
          ? Math.max(0.22, Math.min(0.84, (focusActor.y - 16 - camPixY) / Math.max(1, lowH)))
          : 0.62;

        hd2d.render({
          width: lowW,
          height: lowH,
          camPixX,
          camPixY,
          time: elapsed,
          grassDensity: CONFIG.grassDensity,
          flowerDensity: CONFIG.flowerDensity,
          windStrength: CONFIG.windStrength,
          windPeriod: CONFIG.windPeriod,
          cloudShadow: CONFIG.cloudShadow,
          rainAmount: CONFIG.rainMix,
          duskMix: currentDuskMix,
          nightMix: currentNightMix,
          indoorMix: state.sceneMode === 'indoor' ? 1.0 : 0.0,
          transitionFade: state.doorFade,
          hd2dQuality: CONFIG.hd2dQuality,
          focusScreenY,
          focusModeMix: state.focusModeMix,
          rainbowMix: state.rainbowMix,
          pointLights,
          treeCanopies,
          interactTex,
          entityTex,
          homesteadTex
        });

        // Update crisp DOM overhead speech & thinking bubbles every frame at 60fps
        syncDomOverheadBubbles(camPixX, camPixY, elapsed);
      }

      // =========================================================================
      // 12. GAMEPLAY <-> HUD BRIDGE & ALL 36 STORYBOOK HUD HOOKS
      // =========================================================================
      function handleGameplayEvent(evName, payload) {
        if (evName === 'residentSay' && payload) {
          showSpeechBubble(payload.residentId, payload.text, 5.5);
          const gpR = gameplay.getState().residents.find((r) => r.id === payload.residentId);
          if (!chatLogsByResident[payload.residentId]) chatLogsByResident[payload.residentId] = [];
          chatLogsByResident[payload.residentId].push({
            from: (gpR && (gpR.shortLabel || gpR.name)) || payload.residentId,
            text: payload.text,
            time: gameplay.getClock().formattedTime
          });
          if (chatLogsByResident[payload.residentId].length > 30) chatLogsByResident[payload.residentId].shift();
          refreshHud();
        } else if (evName === 'residentEmote' && payload) {
          const act = residents.find((r) => r.charId === payload.residentId);
          if (act) triggerEmote(act);
        } else if (evName === 'focusStarted' && payload) {
          speechBubbles.clear();
          lastOverheadBubbles = [];
          if (hud && typeof hud.updateOverheadBubbles === 'function') hud.updateOverheadBubbles([]);
          if (state.sceneMode !== 'indoor') {
            requestEnterHouse(payload.residentId || 'main_house', { instant: false });
          } else {
            seatFocusCompanionAtDesk();
          }
          if (hud) hud.setFocusModeUI(true);
          refreshHud();
        } else if (evName === 'focusBreak') {
          AudioSys.playKettleSteam();
          if (hud && payload && payload.message) hud.showToast(payload.message);
          refreshHud();
        } else if (evName === 'focusCompleted' && payload) {
          AudioSys.playStarDrop(payload.starsEarned || 0);
          if (hud) hud.setFocusModeUI(false);
          refreshHud();
        } else if (evName === 'residentPurchased' && payload) {
          AudioSys.playChime();
          rebuildHomesteadTexture();
          refreshHud();
        } else if (evName === 'gardenUpdated' && payload) {
          if (payload.action === 'water') AudioSys.playWatering();
          else if (payload.action === 'harvest') AudioSys.playHarvest();
          else AudioSys.playBuildTap('tile');
          refreshHud();
        } else if (evName === 'weatherChanged' && payload) {
          if (payload.weather === 'rain' || payload.weather === 'light_rain') CONFIG.rainMix = 0.65;
          else CONFIG.rainMix = 0.0;
          if (payload.weather === 'rainbow' || payload.weather === 'meteor_shower') AudioSys.playMeteorShimmer();
          refreshHud();
        } else if (evName === 'residentArrived' && payload) {
          syncResidentsFromGameplay();
          rebuildHomesteadTexture();
          AudioSys.playChime();
          if (hud && payload.resident) hud.showToast('新伙伴「' + payload.resident.shortLabel + '」提着行李箱登上晴空码头啦！');
          refreshHud();
        } else if (evName === 'mainHouseUpgraded') {
          AudioSys.playChime();
          rebuildHomesteadTexture();
          refreshHud();
        }
      }

      const ACTIVITY_LABELS_ZH = {
        strolling: '林间散步中',
        morning_cozy: '晨间闲适',
        browse_shop_or_garden: '逛小摊与菜园',
        tea_and_rest: '午后饮茶小憩',
        social_courtyard: '庭院围炉聊天',
        evening_hobby: '傍晚自由爱好',
        write_diary_and_rest: '灯下写日记',
        afternoon_sun: '草坪晒太阳',
        evening_hearth: '围炉暖聊',
        reading: '安静看书',
        focus_companion: '书桌陪伴中',
        focus_break_stretch: '中场伸懒腰',
        focus_finished: '刚收好小星星',
        shopping: '逛岛上小摊',
        browsing_shop: '逛岛上小摊',
        resting: '窝着小憩',
        gardening: '照料小菜园',
        tea_time: '泡花茶中',
        stargazing: '仰望星空',
        sleeping: '香甜入梦',
        awake: '精神饱满醒来',
        chatting: '轻声聊天',
        visiting: '串门做客',
        visit_cottage: '串门做客',
        sit_together: '和伙伴并肩坐着',
        bedtime_goodnight: '互道晚安中',
        share_tea: '和伙伴喝茶',
        exchange_gift: '和伙伴送小礼',
        water_garden_together: '一起给菜园浇水',
        stargaze_or_rainbow: '一起仰望天象',
        foraging: '采集花果',
        arriving: '刚登晴空码头',
        idle: '悠闲自在'
      };
      const LANDMARK_LABELS_ZH = {
        main_house: '主屋',
        shop_stall: '岛上小摊',
        island_shop: '岛上小摊',
        garden_patch: '小菜园',
        campfire_stone: '庭院篝火',
        central_campfire: '庭院篝火',
        observatory: '山谷观星台',
        observatory_deck: '山谷观星台',
        harbor_dock: '晴空码头',
        mailbox_board: '邮筒旁',
        meadow: '晴日草坪'
      };
      const ACTION_VERBS_ZH = {
        sit: '小坐',
        read: '看书',
        use: '摆弄',
        sleep: '小睡',
        warm: '烤火',
        tea: '喝茶',
        brew: '泡茶',
        cook: '做点心',
        write: '写日记',
        play: '玩耍',
        water: '浇水',
        admire: '欣赏',
        rest: '小憩'
      };
      function resolvePlaceOrPeerZh(token, gpResidents) {
        if (!token) return '';
        if (LANDMARK_LABELS_ZH[token]) return LANDMARK_LABELS_ZH[token];
        if (FURNITURE_CATALOG[token]) return FURNITURE_CATALOG[token].name;
        if (ITEMS_CATALOG[token]) return ITEMS_CATALOG[token].name;
        const peer = Array.isArray(gpResidents)
          ? gpResidents.find((r) => r.id === token)
          : null;
        if (peer) return peer.shortLabel || peer.name;
        if (RESIDENT_PRESETS[token]) return RESIDENT_PRESETS[token].shortLabel || RESIDENT_PRESETS[token].name;
        return '';
      }
      function formatActivityZh(act, gpResidents) {
        if (!act) return '悠闲自在';
        const raw = String(act).trim();
        if (ACTIVITY_LABELS_ZH[raw]) return ACTIVITY_LABELS_ZH[raw];
        if (raw.indexOf(':') > 0) {
          const parts = raw.split(':');
          const prefix = parts[0];
          const target = parts.slice(1).join(':');
          const targetZh = resolvePlaceOrPeerZh(target, gpResidents);
          if (prefix === 'going_to') return targetZh ? ('前往' + targetZh) : '林间散步中';
          if (prefix === 'visiting' || prefix === 'visit_cottage') return targetZh ? ('去' + targetZh + '家串门') : '串门做客';
          if (prefix === 'bedtime_goodnight') return targetZh ? ('和' + targetZh + '道晚安') : '互道晚安中';
          const verbZh = ACTION_VERBS_ZH[prefix];
          if (verbZh && targetZh) return '在' + targetZh + verbZh;
          if (verbZh) return '悠闲' + verbZh + '中';
          if (targetZh) return '在' + targetZh + '旁';
        }
        // Prevent any raw English snake_case key from ever leaking into the UI!
        if (/^[a-z0-9_:-]+$/i.test(raw)) return '岛上悠闲中';
        return raw;
      }

      function buildHudSnapshot() {
        const gp = gameplay.getState();
        const hudCore = gameplay.getHudSnapshot();
        const tele = gameplay.brainScheduler.getDebugTelemetry();
        const connStatuses = {};
        for (let i = 0; i < gp.residents.length; i++) {
          const rid = gp.residents[i].id;
          connStatuses[rid] = gameplay.brainScheduler.getConnectionStatus(rid);
        }
        const curThemes = getCurrentIndoorThemes();
        const nextUpgradeLv = Math.min(3, (gp.mainHouse.level || 1) + 1);
        const upgradeCost = (HOUSE_TYPES.main_house.levels[nextUpgradeLv] && HOUSE_TYPES.main_house.levels[nextUpgradeLv].upgradeCost) || 18;

        return {
          clock: hudCore.clock,
          weather: hudCore.weather,
          lightingPreset: CONFIG.lightPreset,
          sceneMode: state.sceneMode,
          activeRoom: {
            spaceId: state.activeSpaceId,
            houseType: state.activeHouseType,
            level: state.activeHouseLevel,
            ownerId: state.activeOwnerId,
            wallpaper: curThemes.wallpaperId || gp.mainHouse.wallpaper,
            floor: curThemes.floorId || gp.mainHouse.floor,
            furniture: getCurrentIndoorFurniture()
          },
          controlMode: hudCore.controlMode,
          activeResidentId: player ? player.charId : hudCore.activeResidentId,
          residents: gp.residents.map((r) => {
            const hudRes = (hudCore.residents || []).find((hr) => hr.id === r.id);
            return {
              id: r.id,
              name: r.name,
              shortLabel: r.shortLabel || r.name,
              portraitUrl: getResidentPortraitUrl(r.id),
              traits: r.traits.slice(),
              mood: r.mood,
              energy: r.energy,
              affinity: r.intimacy,
              stars: r.stars,
              houseType: r.houseType,
              houseLotId: r.houseLotId,
              currentActivity: formatActivityZh(r.currentActivity, gp.residents),
              sleeping: r.sleeping,
              inventory: r.inventory,
              bag: r.bag,
              pocketGrid: (hudRes && hudRes.pocketGrid) || r.pocketGrid,
              satchelGrid: (hudRes && hudRes.satchelGrid) || r.satchelGrid,
              diary: r.diaries,
              chatLog: chatLogsByResident[r.id] || [],
              giftsReceived: (r.giftShelf || []).map((g) => ({
                itemId: g.itemId,
                fromName: g.fromName,
                note: g.message,
                dateKey: gameplay.getClock().dateKey
              }))
            };
          }),
          relationships: Object.fromEntries(Object.entries(gp.relationships || {}).map(([k, v]) => [
            k, { score: v.score, level: v.level, memories: v.history || [] }
          ])),
          starJar: gp.starJar,
          focusSession: Object.assign({}, hudCore.focusSession, {
            elapsedMinutes: Math.floor((hudCore.focusSession.elapsedMs || 0) / 60000)
          }),
          shop: Object.assign({}, hudCore.shop, {
            suggestedItemId: (gp.residents.find((r) => r.id === (player && player.charId))?.playerSuggestion?.itemId) || null
          }),
          mailbox: gp.mailbox,
          gardenPlots: gp.gardenPlots,
          islandInventory: gp.islandInventory,
          furnitureStorage: gp.furnitureStorage || {},
          gridSpecs: hudCore.gridSpecs,
          storageGrid: hudCore.storageGrid || gp.storageGrid,
          photoWall: gp.photoWall.map((ph) => ({
            id: ph.id,
            title: ph.residentName || '晴日合影',
            dateKey: gameplay.getClock().dateKey,
            caption: ph.caption,
            dataUrl: ph.dataUrl || null,
            sky: currentNightMix > 0.4 ? '#3c4d78' : '#a7ccf0',
            hill: '#6ea258'
          })),
          mainHouse: {
            level: gp.mainHouse.level,
            colorScheme: gp.mainHouse.colorScheme,
            upgradeCost
          },
          onboarding: {
            active: Boolean(gp.onboarding && !gp.onboarding.completed),
            completed: Boolean(gp.onboarding && gp.onboarding.completed),
            step: (gp.onboarding && gp.onboarding.step) || 0
          },
          settings: {
            hd2dQuality: CONFIG.hd2dQuality,
            pixelScale: CONFIG.pixelScale,
            audioEnabled: CONFIG.audioEnabled,
            windMix: CONFIG.windMix,
            rainMix: CONFIG.rainMix,
            fireMix: CONFIG.fireMix,
            timeSpeed: hudCore.clock.timeSpeed || 1
          },
          brainConfigs: brainConfigsByResident,
          connectionStatuses: connStatuses,
          telemetry: tele,
          placementMode: state.placementMode,
          overheadBubbles: lastOverheadBubbles
        };
      }

      function refreshHud() {
        if (hud) hud.render(buildHudSnapshot());
      }

      function openAtelierForResident(opts) {
        const mode = (opts && opts.mode) || 'create';
        const targetRes = (mode === 'wardrobe' && opts && opts.residentId)
          ? gameplay.getState().residents.find((r) => r.id === opts.residentId)
          : null;

        openCharacterAtelierModal({
          mode,
          resident: targetRes ? {
            id: targetRes.id,
            name: targetRes.name,
            traits: targetRes.traits,
            recipe: targetRes.outfitRecipe || undefined,
            presetId: RESIDENT_PRESETS[targetRes.id] ? targetRes.id : undefined
          } : null,
          onConfirm: (payload) => {
            if (!payload) return;
            const spritePack = payload.sprites
              ? { front: payload.sprites.front, back: payload.sprites.back, sit: payload.sprites.sit }
              : null;

            if (mode === 'wardrobe' && targetRes) {
              if (spritePack) {
                charRegistry.register({
                  id: targetRes.id,
                  name: payload.name,
                  shortLabel: payload.shortLabel,
                  hasTail: payload.hasTail,
                  vfx: payload.vfx
                }, spritePack);
                invalidatePortraitCache(targetRes.id);
              }
              targetRes.name = payload.name;
              targetRes.shortLabel = payload.shortLabel;
              targetRes.traits = payload.traits.slice(0, 2);
              gameplay.interactCaretaker(targetRes.id, 'changeOutfit', {
                outfitName: payload.name + '的新穿搭',
                outfitRecipe: Object.assign({}, payload.recipe || {}, { sprites: spritePack, hasTail: payload.hasTail, vfx: payload.vfx })
              });
              syncResidentsFromGameplay(targetRes.id);
              if (hud) hud.showToast('已为「' + targetRes.shortLabel + '」换上新造型！');
              refreshHud();
            } else {
              // Create / welcome new daughter (or customize 1st daughter during onboarding!)
              const gp = gameplay.getState();
              if (opts && opts.onboarding && gp.residents.length === 1) {
                const first = gp.residents[0];
                if (spritePack) {
                  charRegistry.register({
                    id: first.id,
                    name: payload.name,
                    shortLabel: payload.shortLabel,
                    hasTail: payload.hasTail,
                    vfx: payload.vfx
                  }, spritePack);
                  invalidatePortraitCache(first.id);
                }
                first.name = payload.name;
                first.shortLabel = payload.shortLabel;
                first.traits = payload.traits.slice(0, 2);
                first.outfitRecipe = Object.assign({}, payload.recipe || {}, { sprites: spritePack, hasTail: payload.hasTail, vfx: payload.vfx });
                syncResidentsFromGameplay(first.id);
                if (hud) hud.showToast('欢迎「' + first.shortLabel + '」来到晴日麦谷！');
              } else {
                const newId = payload.presetId && !gp.residents.some((r) => r.id === payload.presetId)
                  ? payload.presetId
                  : payload.id;
                if (spritePack) {
                  charRegistry.register({
                    id: newId,
                    name: payload.name,
                    shortLabel: payload.shortLabel,
                    hasTail: payload.hasTail,
                    vfx: payload.vfx
                  }, spritePack);
                  invalidatePortraitCache(newId);
                }
                const welcome = gameplay.welcomeNewResident({
                  id: newId,
                  presetId: payload.presetId || undefined,
                  name: payload.name,
                  shortLabel: payload.shortLabel,
                  traits: payload.traits,
                  outfitRecipe: Object.assign({}, payload.recipe || {}, { sprites: spritePack, hasTail: payload.hasTail, vfx: payload.vfx })
                });
                if (!welcome.ok && hud) hud.showToast(welcome.message || '小岛已经住满 4 位居民啦');
              }
              refreshHud();
            }
          }
        });
      }

      // Mount Storybook Hand-Journal HUD with all 36 hooks wired!
      const showTitleInitially = !paramSkipTitle && !paramMode;
      hud = createValleyHud({
        mountTo: document.body,
        showTitleOnStart: showTitleInitially,
        hasSave: hasExistingSave,
        getSnapshot: buildHudSnapshot,

        onStartNewIsland: () => {
          resetSceneToOutdoor();
          gameplay.applyPreset(GAMEPLAY_PRESETS.FRESH_NEW_ISLAND);
          const gp = gameplay.getState();
          if (gp.onboarding && !gp.onboarding.completed && (gp.onboarding.step || 0) < 1) {
            gp.onboarding.step = 1;
          }
          invalidatePortraitCache();
          syncResidentsFromGameplay();
          rebuildHomesteadTexture();
          refreshHud();
        },
        onContinueSave: () => {
          resetSceneToOutdoor();
          const loaded = gameplay.load();
          invalidatePortraitCache();
          syncResidentsFromGameplay();
          rebuildHomesteadTexture();
          if (loaded.offlineCatchUp && loaded.offlineCatchUp.events.length > 0) {
            hud.openOfflineCatchUpModal(loaded.offlineCatchUp);
          }
          refreshHud();
        },
        onStartSliceMode: () => {
          resetSceneToOutdoor();
          gameplay.applyPreset(GAMEPLAY_PRESETS.PLAYABLE_SLICE_P55);
          invalidatePortraitCache();
          syncResidentsFromGameplay();
          rebuildHomesteadTexture();
          refreshHud();
        },
        onStartFullFourMode: () => {
          resetSceneToOutdoor();
          gameplay.applyPreset(GAMEPLAY_PRESETS.FULL_COZY_ISLAND);
          invalidatePortraitCache();
          syncResidentsFromGameplay();
          rebuildHomesteadTexture();
          refreshHud();
        },
        onSelectResident: (rid) => {
          switchActiveCharacter(rid);
        },
        onToggleControlMode: (mode) => {
          gameplay.setControlMode(mode, player ? player.charId : undefined);
          CONFIG.autoRoam = (mode === 'hands_off');
          refreshHud();
        },
        onOpenCharacterCreator: (opts) => openAtelierForResident(opts),

        onInteract: async (rid, actionId, payload) => {
          if (actionId === 'chat') {
            const text = (payload && payload.text) || '今天开心吗？';
            if (!chatLogsByResident[rid]) chatLogsByResident[rid] = [];
            chatLogsByResident[rid].push({ from: '你', text, time: gameplay.getClock().formattedTime });
            await gameplay.interactCaretaker(rid, 'chat', { text });
          } else if (actionId === 'sleep_wake') {
            await gameplay.interactCaretaker(rid, 'tuckInOrWake');
          } else if (actionId === 'suggest') {
            await gameplay.interactCaretaker(rid, 'suggestActivity', {
              activity: payload && payload.activity,
              text: (payload && (payload.label || payload.text)) || '去逛逛'
            });
          } else if (actionId === 'pack_bag') {
            await gameplay.packResidentBag(rid, [payload && payload.itemId]);
          } else if (actionId === 'photo') {
            AudioSys.playShutter();
            let snapUrl = null;
            try { snapUrl = canvas.toDataURL('image/png'); } catch (_) {}
            await gameplay.interactCaretaker(rid, 'takePhoto', { dataUrl: snapUrl });
            if (hud) hud.showToast('咔嚓！已钉上照片墙');
          } else {
            await gameplay.interactCaretaker(rid, actionId, payload || {});
          }
          gameplay.save();
          refreshHud();
        },

        onCraftRecipe: (recId, rid) => {
          const res = gameplay.craftRecipe(recId, rid);
          if (res.ok) {
            AudioSys.playKettleSteam();
            hud.showToast('亲手做好了「' + res.name + '」！');
          } else {
            hud.showToast(res.error || '食材还差一点点');
          }
          refreshHud();
        },
        onExchangeTreatForStar: (itemId, rid) => {
          const res = gameplay.exchangeTreatForStars(itemId, rid);
          if (res.ok) {
            AudioSys.playStarDrop(res.starsEarned);
            hud.showToast('用「' + res.itemName + '」换到了 ' + res.starsEarned + ' 颗口袋星星！');
          } else {
            hud.showToast(res.error || '暂时无法兑换');
          }
          refreshHud();
        },

        onMoveGridItem: (payload) => {
          const res = gameplay.moveContainerItem(payload || {});
          if (res.ok) {
            AudioSys.playBuildTap('wood');
            gameplay.save();
          } else if (hud && res.reason) {
            hud.showToast(res.reason);
          }
          refreshHud();
          return res;
        },
        onRotateGridItem: (payload) => {
          const res = gameplay.rotateContainerItem(payload || {});
          if (res.ok) {
            AudioSys.playPageTurn();
            gameplay.save();
          } else if (hud && res.reason) {
            hud.showToast(res.reason);
          }
          refreshHud();
          return res;
        },
        onAutoSortGrid: (payload) => {
          const res = gameplay.autoSortContainer(payload || {});
          if (res.ok) {
            AudioSys.playBuildTap('tile');
            gameplay.save();
          } else if (hud && res.reason) {
            hud.showToast(res.reason);
          }
          refreshHud();
          return res;
        },
        onQuickTransferGridItem: (payload) => {
          const res = gameplay.quickTransferContainerItem(payload || {});
          if (res.ok) {
            AudioSys.playBuildTap('wood');
            gameplay.save();
          } else if (hud && res.reason) {
            hud.showToast(res.reason);
          }
          refreshHud();
          return res;
        },
        onUseGridItem: async (payload) => {
          const p = payload || {};
          if (p.action === 'place_furniture') {
            let fid = p.itemId || null;
            if (!fid && p.uid) {
              const allC = gameplay.getGridContainers(p.residentId || (player ? player.charId : null));
              const pools = [allC.storage, allC.pocket, allC.satchel].filter(Boolean);
              for (const g of pools) {
                const hitIt = (g.items || []).find((it) => it.uid === p.uid);
                if (hitIt) { fid = hitIt.itemId; break; }
              }
            }
            if (!fid) return { ok: false, reason: '找不到要摆放的家具' };
            state.placementMode = {
              active: true,
              itemId: fid,
              consumeFromStorage: p.container === 'storage' || p.container === 'storage:island',
              sourceContainer: p.container || 'storage',
              sourceUid: p.uid || null,
              residentId: p.residentId || (player ? player.charId : null)
            };
            AudioSys.playPageTurn();
            refreshHud();
            return { ok: true, placementMode: state.placementMode };
          }
          const res = await gameplay.useContainerItem(p);
          if (res && res.ok) {
            if (p.action === 'exchange_star') {
              AudioSys.playStarDrop(res.starsEarned || 1);
              if (hud && res.itemName) hud.showToast('用「' + res.itemName + '」换到了 ' + (res.starsEarned || 0) + ' 颗口袋星星！');
            } else if (p.action === 'pack_satchel') {
              AudioSys.playBuildTap('wood');
              if (hud) hud.showToast('已经装进出门小包啦！');
            } else if (p.action === 'feed' || p.action === 'gift') {
              AudioSys.playChime();
            }
            gameplay.save();
          } else if (hud && res && (res.reason || res.error)) {
            hud.showToast(res.reason || res.error);
          }
          refreshHud();
          return res;
        },

        onStartFocus: (payload) => {
          gameplay.startFocusSession(payload || {});
          refreshHud();
        },
        onPokeDuringFocus: (rid) => {
          const act = residents.find((r) => r.charId === rid);
          if (act) triggerEmote(act);
          gameplay.interactCaretaker(rid, 'poke').then(() => refreshHud());
        },
        onFinishFocus: (opts) => {
          gameplay.completeFocusSession({
            quickDemo: Boolean(opts && opts.instantDemo),
            stoppedEarly: Boolean(opts && opts.early)
          });
          gameplay.save();
          refreshHud();
        },
        onSetAmbienceMix: (patch) => {
          if (patch.windMix !== undefined) CONFIG.windMix = Number(patch.windMix);
          if (patch.rainMix !== undefined) CONFIG.rainMix = Number(patch.rainMix);
          if (patch.fireMix !== undefined) CONFIG.fireMix = Number(patch.fireMix);
        },

        onStartPlaceFurniture: (fid) => {
          state.placementMode = { active: true, itemId: fid };
          refreshHud();
        },
        onCancelPlaceFurniture: () => {
          state.placementMode = { active: false, itemId: null };
          refreshHud();
        },
        onSetRoomTheme: ({ spaceId, wallpaperId, floorId }) => {
          gameplay.setRoomTheme(spaceId || state.activeSpaceId, wallpaperId, floorId);
          AudioSys.playBuildTap('tile');
          gameplay.save();
          refreshHud();
        },
        onUpgradeMainHouse: () => {
          const res = gameplay.upgradeMainHouse();
          hud.showToast(res.ok ? ('主屋升级至 ' + res.name + '！') : (res.message || '暂未满足升级条件'));
          gameplay.save();
          refreshHud();
        },
        onEnterHouse: (ht) => requestEnterHouse(ht),
        onExitHouse: () => requestExitHouse(),

        onSuggestShopItem: (rid, itemId) => {
          gameplay.suggestShopItem(rid || (player && player.charId), itemId).then(() => refreshHud());
        },
        onSendResidentToShop: (rid) => {
          const res = gameplay.residentBrowseShop(rid || (player && player.charId), { autoPlace: false });
          if (res.bought) {
            hud.showToast('她花自己的星星买下了「' + res.itemName + '」！');
          } else {
            hud.showToast(res.line || res.reason || '她逛了一圈决定先攒着星星');
          }
          gameplay.save();
          refreshHud();
        },
        onReadLetter: (lid) => {
          const gp = gameplay.getState();
          const letter = gp.mailbox.letters.find((l) => l.id === lid);
          if (letter) {
            letter.read = true;
            AudioSys.playPageTurn();
          }
          gp.mailbox.unread = gp.mailbox.letters.some((l) => !l.read);
          refreshHud();
        },

        onPlantCrop: (plotId, cropId) => {
          const r = gameplay.plantCrop(plotId, cropId, player ? player.charId : undefined);
          if (r.ok) hud.showToast('播下了「' + r.cropName + '」种子');
          refreshHud();
        },
        onWaterPlot: (plotId) => {
          gameplay.waterCrop(plotId, player ? player.charId : undefined);
          hud.showToast('浇上了清凉井水，小芽精神多啦');
          refreshHud();
        },
        onHarvestPlot: (plotId) => {
          const r = gameplay.harvestCrop(plotId, player ? player.charId : undefined);
          if (r.ok) {
            hud.showToast('收获了 ' + r.qty + ' 份新鲜「' + r.itemName + '」' + (r.overflowedToStorage ? '（口袋满啦，已自动收进大木箱）' : '！'));
            gameplay.save();
          } else hud.showToast(r.error || '作物还在慢慢长大');
          refreshHud();
        },

        onUpdateSettings: (patch) => {
          if (patch.hd2dQuality !== undefined) {
            CONFIG.hd2dQuality = Math.max(0, Math.min(2, Math.round(Number(patch.hd2dQuality))));
            if (hd2d) hd2d.setQuality(CONFIG.hd2dQuality);
          }
          if (patch.pixelScale !== undefined) {
            CONFIG.pixelScale = Math.max(1, Math.min(4, Math.round(Number(patch.pixelScale))));
            updateViewportSize();
          }
          if (patch.audioEnabled !== undefined) AudioSys.setEnabled(Boolean(patch.audioEnabled));
          if (patch.windMix !== undefined) CONFIG.windMix = Number(patch.windMix);
          if (patch.rainMix !== undefined) CONFIG.rainMix = Number(patch.rainMix);
          if (patch.fireMix !== undefined) CONFIG.fireMix = Number(patch.fireMix);
          refreshHud();
        },
        onExportSaveJson: () => gameplay.exportJson(true),
        onImportSaveJson: (str) => {
          const r = gameplay.importJson(str);
          if (r.ok) {
            resetSceneToOutdoor();
            invalidatePortraitCache();
            syncResidentsFromGameplay();
            rebuildHomesteadTexture();
            refreshHud();
          }
          return r;
        },
        onResetSave: () => {
          resetSceneToOutdoor();
          gameplay.clearSave();
          gameplay.applyPreset(GAMEPLAY_PRESETS.FRESH_NEW_ISLAND);
          invalidatePortraitCache();
          syncResidentsFromGameplay();
          rebuildHomesteadTexture();
          refreshHud();
        },

        onMaiBotLoginAndListBots: async (hostUrl, password) => {
          try {
            const client = new MaiBotBrain({ baseUrl: hostUrl, password });
            return await client.login(password);
          } catch (err) {
            hud.showToast('MaiBot 登录失败：' + (err.message || err));
            return [];
          }
        },
        onConfigureBrain: async (rid, cfg) => {
          brainConfigsByResident[rid] = Object.assign({}, brainConfigsByResident[rid] || {}, cfg);
          if (cfg.backend === 'maibot' && cfg.maibot && cfg.maibot.hostUrl && cfg.maibot.botId) {
            const mb = gameplay.brainScheduler.configureResident(rid, {
              backend: 'maibot',
              baseUrl: cfg.maibot.hostUrl,
              password: cfg.maibot.password || '',
              botId: cfg.maibot.botId,
              protocolMode: cfg.maibot.mode || 'auto',
              onCommand: (cmd) => {
                if (cmd.type === 'thinking') showThinkingBubble(rid, '思考中');
                else if (cmd.type === 'thinking_caption') showThinkingBubble(rid, cmd.caption || cmd.text);
                else if (cmd.type === 'idle') clearThinkingBubble(rid);
                else if (cmd.type === 'show') switchActiveCharacter(rid, { silent: true });
              }
            });
            try {
              if (cfg.maibot.password) await mb.login(cfg.maibot.password);
              await mb.connect();
              hud.showToast('MaiBot 已成功连接！');
            } catch (err) {
              hud.showToast('MaiBot 连接中/回退本地：' + (err.message || err));
            }
          } else if (cfg.backend === 'hermes' && cfg.hermes) {
            gameplay.brainScheduler.configureResident(rid, {
              backend: 'hermes',
              baseUrl: cfg.hermes.baseUrl || 'http://127.0.0.1:8642/v1',
              apiKey: cfg.hermes.apiKey || '',
              sessionId: cfg.hermes.sessionId || ('mai-' + rid)
            });
            hud.showToast('已切换为 Hermes Agent 后端');
          } else {
            gameplay.brainScheduler.configureResident(rid, { backend: 'rule' });
            hud.showToast('已切换为本地灵魂 RuleBrain');
          }
          refreshHud();
        },

        onOnboardingAdvance: (step) => {
          const gp = gameplay.getState();
          if (gp.onboarding) {
            gp.onboarding.step = Math.min(7, (Number(step) || 0) + 1);
            if (step >= 7) gp.onboarding.completed = true;
          }
          refreshHud();
        },
        onOnboardingSkipStep: (step) => {
          const gp = gameplay.getState();
          if (gp.onboarding) {
            gp.onboarding.step = Math.min(7, (Number(step) || 0) + 1);
            if (step >= 7) gp.onboarding.completed = true;
          }
          refreshHud();
        },
        onOnboardingSkipAll: () => {
          const gp = gameplay.getState();
          if (gp.onboarding) {
            gp.onboarding.completed = true;
            gp.onboarding.step = 8;
          }
          refreshHud();
        },

        onDebugAction: async (dact, dval) => {
          if (dact === 'lighting_day') { CONFIG.lightPreset = 0; gameplay.jumpToTimePreset('morning'); clockCheckAccum = 1.0; }
          else if (dact === 'lighting_dusk') { CONFIG.lightPreset = 1; gameplay.jumpToTimePreset('dusk'); clockCheckAccum = 1.0; }
          else if (dact === 'lighting_night') { CONFIG.lightPreset = 2; gameplay.jumpToTimePreset('night'); clockCheckAccum = 1.0; }
          else if (dact === 'weather_rain') { await gameplay.triggerWeatherChange(CONFIG.rainMix > 0.2 ? 'sunny' : 'light_rain'); }
          else if (dact === 'event_rainbow') { await gameplay.triggerWeatherChange('rainbow'); }
          else if (dact === 'event_meteor') { CONFIG.lightPreset = 2; gameplay.jumpToTimePreset('night'); clockCheckAccum = 1.0; await gameplay.triggerWeatherChange('meteor_shower'); }
          else if (dact === 'trigger_morning_plan') { await gameplay.triggerMorningRoutine(); hud.showToast('已触发今日早安规划'); }
          else if (dact === 'trigger_night_diary') { await gameplay.triggerNightDiary(); hud.showToast('今晚的灯下日记写好啦'); }
          else if (dact === 'time_speed') { gameplay.setTimeSpeed(Number(dval) || 1); }
          else if (dact === 'time_next_day') { gameplay.jumpToTimePreset('next_day'); gameplay.ensureDailyShopFresh(); hud.showToast('已跳转至次日清晨'); }
          refreshHud();
        }
      });

      // Boot initial island geometry, actors & camera
      seedIslandTerrainAndTrees();
      syncResidentsFromGameplay(paramChar);
      syncCritters();
      if (player) {
        camera.x = player.x - lowW * 0.5;
        camera.y = player.y - lowH * 0.62;
      }
      refreshHud();

      // =========================================================================
      // 13. MAIN RAF LOOP, RUNTIME API (window.MeadowDemo) & SELF-TEST
      // =========================================================================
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

      window.MeadowDemo = {
        config: CONFIG,
        state,
        residents,
        registry: charRegistry,
        gameplay,
        hud,
        getRoster: getCharacterRoster,
        getCharacters: () => getCharacterRoster().characters,
        selectCharacter: (idOrIdx, opts) => switchActiveCharacter(idOrIdx, opts),
        switchCharacter: () => switchActiveCharacter((state.activeCharIdx + 1) % Math.max(1, residents.length)),
        registerCharacter: registerRuntimeCharacter,
        enterHouse: (spaceOrDoor, opts) => requestEnterHouse(spaceOrDoor || null, opts),
        enterSpace: (spaceIdOrHouseType, opts) => requestEnterHouse(spaceIdOrHouseType, opts),
        exitHouse: (opts) => requestExitHouse(opts),
        applyPreset: (presetName) => {
          resetSceneToOutdoor();
          gameplay.applyPreset(presetName);
          invalidatePortraitCache();
          syncResidentsFromGameplay();
          rebuildHomesteadTexture();
          if (hud) hud.showTitleScreen(false, hasExistingSave);
          refreshHud();
        },
        openAtelier: (opts) => openAtelierForResident(opts),
        setHd2dQuality: (q) => {
          const val = q === 'high' ? 2 : (q === 'low' ? 1 : (q === 'off' ? 0 : Math.max(0, Math.min(2, Math.round(Number(q))))));
          CONFIG.hd2dQuality = val;
          if (hd2d) hd2d.setQuality(val);
          refreshHud();
        },
        setPixelScale: (sc) => {
          CONFIG.pixelScale = Math.max(1, Math.min(4, Math.round(sc)));
          updateViewportSize();
          refreshHud();
        },
        setLighting: (preset) => {
          CONFIG.lightPreset = preset;
          if (preset === 0) gameplay.jumpToTimePreset('morning');
          else if (preset === 1) gameplay.jumpToTimePreset('dusk');
          else if (preset === 2) gameplay.jumpToTimePreset('night');
          clockCheckAccum = 1.0;
          updateAtmosphereAndClock(0.5);
          refreshHud();
        },
        setRain: (amount) => {
          CONFIG.rainMix = Math.max(0, Math.min(1, Number(amount) || 0));
          refreshHud();
        },
        setWeather: (w) => gameplay.triggerWeatherChange(w),
        walkTo: (gx, gy, opts) => setActorDestination(player, gx, gy, Object.assign({ manual: true, nextPose: 'stand' }, opts || {})),
        findPath: (gx, gy, isSeat) => computeSmoothPath(player, player.x, player.y, gx, gy, Boolean(isSeat)),
        stepSim: (dt) => stepSimulation(dt)
      };

      window.__gameSelfTest = function () {
        const finiteResidents = residents.every((r) => Number.isFinite(r.x) && Number.isFinite(r.y));
        const finiteCritters = critters.every((c) => Number.isFinite(c.x) && Number.isFinite(c.y));
        const glErr = gl.getError();
        const hd2dReady = Boolean(hd2d && hd2d.isReady());
        const furnCount = Object.keys(FURNITURE_CATALOG).length;
        const itemCount = Object.keys(ITEMS_CATALOG).length;
        return {
          ok: hd2dReady && finiteResidents && finiteCritters && glErr === gl.NO_ERROR && state.housesRendered >= 2,
          glError: glErr,
          hd2dReady,
          hd2dQuality: CONFIG.hd2dQuality,
          lowRes: [lowW, lowH],
          housesRendered: state.housesRendered,
          furnitureCatalogCount: furnCount,
          itemCatalogCount: itemCount,
          structures: state.structures.length,
          sceneMode: state.sceneMode,
          activeSpaceId: state.activeSpaceId,
          activeHouseType: state.activeHouseType,
          doorsCount: getOutdoorDoorHotspots().length,
          critterCount: critters.length,
          residents: residents.length,
          fps: currentFps,
          enterHouse: (sp) => requestEnterHouse(sp || null),
          exitHouse: () => requestExitHouse(),
          getResidents: () => residents.map((r) => ({ id: r.charId, name: r.name, x: r.x, y: r.y, pose: r.pose, facingUp: r.facingUp })),
          worldToClient: (wx, wy) => ({
            clientX: (wx - Math.floor(camera.x)) * Math.round(CONFIG.pixelScale),
            clientY: (wy - Math.floor(camera.y)) * Math.round(CONFIG.pixelScale)
          })
        };
      };

      function startLoop() {
        if (rafId) cancelAnimationFrame(rafId);
        lastTime = performance.now();
        stepSimulation(0.016);
        renderScene();
        emitRosterChange();
        rafId = requestAnimationFrame(frame);
      }
      if (document.readyState === 'complete') startLoop();
      else window.addEventListener('load', startLoop);
}

bootMeadowDemo();

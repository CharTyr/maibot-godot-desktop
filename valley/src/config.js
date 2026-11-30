// 全局配置、网格尺度常量与运行期场景状态
// =========================================================================
      // 1. ENGINE CONFIG & SCENE STATE (Config-First Starter Architecture)
      // =========================================================================
      export const DEFAULTS = {
        pixelScale: 2,
        grassDensity: 0.72,
        flowerDensity: 0.56,
        windStrength: 0.62,
        windPeriod: 4.8,
        cloudShadow: 0.42,
        critterCount: 6,
        lightPreset: -1, // -1: Real-time local clock cycle, 0: Day, 1: Dusk, 2: Night
        autoRoam: false, // Active character obeys direct WASD / click; companion AI roams autonomously
        mouseBrush: true,
        audioEnabled: true,
        windMix: 0.48,
        rainMix: 0.0,
        fireMix: 0.48,
        structScale: 1,
        charScale: 1
      };

      export const CONFIG = Object.assign({}, DEFAULTS);

      export const HOME_GRID = 128;      // 128x128 world tiles
      export const TILE_PX = 24;         // 1 tile = 24x24 logical art pixels
      export const HOME_HALF_PX = (HOME_GRID * TILE_PX) / 2; // 1536px radius from origin

      // Modular 3D House Block ('房块') unit constants (1 block = 2x1 tiles = 48w x 24d x 44h art px)
      export const BLK_W_TILES = 2;
      export const BLK_D_TILES = 1;
      export const BLK_W_PX = 48;
      export const BLK_D_PX = 24;
      export const BLK_H_PX = 44;

      export function isTreeType(t) {
        return t === 'tree' || t === 'apple' || t === 'pine';
      }

      export const state = {
        activeCharIdx: 0,
        blockCols: [],          // { bx, by, stack: [{ type, variant, explicitDoor, windmill, pop }] }
        structures: [],         // { id, type, tx, ty, w, h }
        nextStructId: 1,
        windmillAngle: 0,
        sceneMode: 'outdoor',   // 'outdoor' | 'indoor'
        doorFade: 0,
        doorFadeDir: 0,         // 0: idle, 1: fading out, -1: fading in
        doorPendingMode: null,  // 'indoor' | 'outdoor'
        doorPushTimer: 0,
        indoorFireLit: true,
        indoorTeaSteam: 1.0,
        activeHouse: {
          doorBx: 62,
          doorBy: 60,
          returnX: -24,
          returnY: -54,
          wallStyle: 'cream',   // 'cream' | 'log' | 'stone'
          isMill: false,
          blocksCount: 12,
          floors: 3
        }
      };

// 全局配置、网格尺度常量与运行期场景状态
// =========================================================================
      // 1. ENGINE CONFIG & SCENE STATE (Config-First Architecture)
      // =========================================================================
      export const DEFAULTS = {
        pixelScale: 2,
        hd2dQuality: 2,   // 2: High (DoF + Bloom + Motes + Fireflies), 1: Low, 0: Off (Crisp Nearest)
        grassDensity: 0.72,
        flowerDensity: 0.56,
        windStrength: 0.62,
        windPeriod: 4.8,
        cloudShadow: 0.42,
        critterCount: 6,
        lightPreset: -1,  // -1: Real-time local clock cycle, 0: Day, 1: Dusk, 2: Night
        autoRoam: false,  // Active character obeys direct WASD / click in takeover; autonomous in hands_off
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

      // Legacy modular block unit constants (retained for full backward compatibility)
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
        blockCols: [],          // Legacy compatibility array
        structures: [],         // Trees & legacy outdoor props: { id, type, tx, ty, w, h }
        nextStructId: 1,
        windmillAngle: 0,
        sceneMode: 'outdoor',   // 'outdoor' | 'indoor'
        doorFade: 0,
        doorFadeDir: 0,         // 0: idle, 1: fading out, -1: fading in
        doorPendingMode: null,  // 'indoor' | 'outdoor'
        doorPushTimer: 0,
        indoorFireLit: true,
        indoorTeaSteam: 1.0,
        focusModeMix: 0.0,
        rainbowMix: 0.0,
        meteorMix: 0.0,
        housesRendered: 0,
        activeSpaceId: 'main_house',
        activeHouseType: 'main_house',
        activeHouseLevel: 1,
        activeColorSchemeId: 'main_house_classic',
        activeOwnerId: null,
        placementMode: {
          active: false,
          itemId: null
        },
        activeHouse: {
          spaceId: 'main_house',
          houseType: 'main_house',
          level: 1,
          colorSchemeId: 'main_house_classic',
          ownerId: null,
          doorBx: 62,
          doorBy: 60,
          returnX: 0,
          returnY: -56,
          wallStyle: 'cream',
          isMill: false,
          blocksCount: 1,
          floors: 1
        }
      };

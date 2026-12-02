// Mai Valley · 世界核心数据表：8 种性格标签、主屋(Lv1-3) + 6 种居民房型与室内布局、4 位预设居民、岛屿地块规划
// 注意：为兼容 valley/tools/bundle_single_html.py 的单文件 IIFE 打包，所有导出使用 `export const` / `export function`，
// 模块私有辅助符号统一使用 `wd` 前缀，避免命名冲突。

import { FURNITURE_CATALOG } from './sprites-furniture.js';

const WD_HOME_GRID = 128;
const WD_TILE_PX = 24;
const WD_HALF_PX = (WD_HOME_GRID * WD_TILE_PX) / 2; // 1536

function wdTileCenterToWorld(tx, ty, wTiles, hTiles) {
  return {
    wx: Math.round(-WD_HALF_PX + (tx + (wTiles || 1) * 0.5) * WD_TILE_PX),
    wy: Math.round(-WD_HALF_PX + (ty + (hTiles || 1)) * WD_TILE_PX - 3)
  };
}

// =========================================================================
// 1. 8 种居民性格标签（TRAITS_DEFS）
// =========================================================================
export const TRAITS_DEFS = {
  '爱读书': {
    id: '爱读书',
    slug: 'bookworm',
    name: '爱读书',
    badgeColor: '#5874a8',
    summary: '喜欢在安静的窗边翻书、记笔记，也最享受一起专注的时光。',
    scheduleWeights: {
      read: 2.2, focus: 2.0, write_diary: 1.8, drink_tea: 1.4,
      stargaze: 1.2, organize: 1.2, roam: 0.7, nap: 0.9, socialize: 0.9
    },
    preferredFurniture: [
      'bookshelf_tall', 'desk_study', 'lamp_banker', 'armchair_plush',
      'hourglass_wood', 'globe_vintage', 'painting_valley'
    ],
    preferredItems: [
      'gift_feather_bookmark', 'tea_chamomile', 'tea_mint', 'gift_pocket_watch', 'gift_clover_press'
    ],
    preferredHouses: ['stone_library', 'windmill_tower'],
    offlineEventTemplates: [
      '{name}泡了一杯清茶，在窗边安静读完了半本绘本。',
      '{name}给书架上的旧书重新夹上了干花书签。',
      '{name}在书桌前写下几行灵感，还给你留了一张小字条。'
    ]
  },

  '贪吃': {
    id: '贪吃',
    slug: 'foodie',
    name: '贪吃',
    badgeColor: '#d86e68',
    summary: '对一切刚出炉的点心、果茶和菜园熟果毫无抵抗力，最爱分享美味。',
    scheduleWeights: {
      eat: 2.3, brew_tea: 2.0, garden: 1.6, campfire: 1.6,
      socialize: 1.5, roam: 1.1, nap: 1.1, focus: 0.9, organize: 0.7
    },
    preferredFurniture: [
      'kettle_copper', 'snack_stand', 'fruit_basket', 'table_tea',
      'picnic_mat', 'campfire_stone', 'clock_tomato'
    ],
    preferredItems: [
      'snack_strawberry_cake', 'snack_pumpkin_pie', 'snack_apple_cookie',
      'crop_strawberry', 'fruit_peach', 'tea_berry'
    ],
    preferredHouses: ['caravan_wagon', 'wood_cottage'],
    offlineEventTemplates: [
      '{name}偷偷烤了一盘小饼干，特意把最圆的一块留给了你。',
      '{name}围着果树转了两圈，摇下几颗香喷喷的成熟果子。',
      '{name}在篝火铁锅旁闻着炖汤香气，开心得直晃脚丫。'
    ]
  },

  '好动': {
    id: '好动',
    slug: 'active',
    name: '好动',
    badgeColor: '#6ea258',
    summary: '精力充沛的阳光派，喜欢荡秋千、浇菜园、爬树屋梯子和满岛探索。',
    scheduleWeights: {
      roam: 2.2, garden: 1.9, swing: 2.1, socialize: 1.7,
      campfire: 1.4, music: 1.3, read: 0.7, nap: 0.6, focus: 0.9
    },
    preferredFurniture: [
      'swing_wood', 'hammock_cloth', 'flower_stand', 'bench_garden',
      'campfire_stone', 'plant_potted', 'trophy_little'
    ],
    preferredItems: [
      'gift_kaleidoscope', 'gift_glass_marbles', 'crop_carrot',
      'fruit_apple', 'flower_sunflower', 'gift_ocarina'
    ],
    preferredHouses: ['tree_house', 'wood_cottage'],
    offlineEventTemplates: [
      '{name}沿着石板路跑了一圈，顺手帮菜园浇透了水。',
      '{name}在藤蔓秋千上荡得好高，差点碰到低垂的树叶。',
      '{name}在树林边捡到漂亮的小石子和四叶草，宝贝地收进了包里。'
    ]
  },

  '怕冷': {
    id: '怕冷',
    slug: 'cozy',
    name: '怕冷',
    badgeColor: '#cf744c',
    summary: '最爱暖烘烘的壁炉、软乎乎的拼布被窝和捧在手心的热茶。',
    scheduleWeights: {
      warm_fire: 2.4, brew_tea: 2.0, nap: 1.8, indoor: 1.9,
      read: 1.3, focus: 1.3, roam: 0.6, swing: 0.5, socialize: 1.1
    },
    preferredFurniture: [
      'fireplace_brick', 'bed_patchwork', 'armchair_plush', 'cushion_floor',
      'rug_woven', 'cat_bed', 'kettle_copper', 'candle_timer'
    ],
    preferredItems: [
      'gift_wool_warmer', 'gift_knit_scarf', 'tea_citrus',
      'tea_chamomile', 'snack_pumpkin_pie', 'mat_twig'
    ],
    preferredHouses: ['wood_cottage', 'caravan_wagon'],
    offlineEventTemplates: [
      '{name}往壁炉添了一根松木柴，裹着小毯子暖洋洋地打了会儿盹。',
      '{name}泡了热腾腾的暖橘蜂蜜茶，双手捧着杯子取暖。',
      '{name}把拼布被子晒得蓬松暖和，屋里都是太阳的味道。'
    ]
  },

  '浪漫': {
    id: '浪漫',
    slug: 'romantic',
    name: '浪漫',
    badgeColor: '#aa8cc6',
    summary: '喜欢晚霞、流星、风铃与照片墙，总能从微小的日常里发现诗意。',
    scheduleWeights: {
      stargaze: 2.3, music: 1.9, flowers: 1.9, view_memory: 1.8,
      drink_tea: 1.5, focus: 1.3, socialize: 1.4, organize: 0.8, nap: 1.0
    },
    preferredFurniture: [
      'vase_flowers', 'music_box', 'wind_chime', 'star_jar',
      'candle_timer', 'painting_valley', 'photo_wall', 'lantern_paper'
    ],
    preferredItems: [
      'flower_rose', 'flower_lavender', 'gift_shell_chime',
      'gift_star_brooch', 'gift_ocarina', 'tea_peach', 'keepsake_polaroid'
    ],
    preferredHouses: ['mushroom_house', 'windmill_tower'],
    offlineEventTemplates: [
      '{name}把刚摘下的野玫瑰插进蓝瓷花瓶，对着阳光看了很久。',
      '{name}在观星台听着风铃声，数着飘过山谷的云朵。',
      '{name}拧动八音盒，轻轻哼着歌把照片墙擦得亮晶晶。'
    ]
  },

  '整洁': {
    id: '整洁',
    slug: 'tidy',
    name: '整洁',
    badgeColor: '#487956',
    summary: '喜欢井井有条的小屋、清香的薄荷茶和闪亮亮的陈列架。',
    scheduleWeights: {
      organize: 2.2, water_plant: 1.9, focus: 1.8, mirror: 1.6,
      read: 1.5, garden: 1.4, nap: 0.7, roam: 1.0, socialize: 1.1
    },
    preferredFurniture: [
      'wardrobe_oak', 'bookshelf_tall', 'mirror_standing', 'clock_tomato',
      'plant_potted', 'desk_study', 'gift_shelf', 'chair_wood'
    ],
    preferredItems: [
      'tea_mint', 'gift_blue_teacup', 'gift_clover_press',
      'flower_daisy', 'snack_tomato_tart', 'crop_mint'
    ],
    preferredHouses: ['stone_library', 'wood_cottage'],
    offlineEventTemplates: [
      '{name}把小屋的地板擦得一尘不染，还按颜色排好了书架。',
      '{name}给每一盆绿植都仔细修剪了嫩叶、浇了清水。',
      '{name}把礼物架上的小摆件擦拭一新，满意地点了点头。'
    ]
  },

  '迷糊': {
    id: '迷糊',
    slug: 'daydreamer',
    name: '迷糊',
    badgeColor: '#7ba4d6',
    summary: '软软糯糯的放空专家，看着小鱼吐泡泡或者摇吊床都能幸福一整天。',
    scheduleWeights: {
      nap: 2.2, watch_fish: 2.1, roam: 1.4, music: 1.5,
      drink_tea: 1.4, stargaze: 1.5, focus: 0.9, organize: 0.6, socialize: 1.2
    },
    preferredFurniture: [
      'tent_indoor', 'beanbag_lazy', 'hammock_cloth', 'fishbowl_glass',
      'cat_bed', 'music_box', 'cushion_floor', 'star_jar'
    ],
    preferredItems: [
      'snack_carrot_muffin', 'gift_whale_carving', 'flower_bluebell',
      'tea_peach', 'fruit_berry', 'gift_glass_marbles'
    ],
    preferredHouses: ['mushroom_house', 'caravan_wagon'],
    offlineEventTemplates: [
      '{name}趴在小鱼缸前看金鱼吐泡泡，不知不觉发呆了一整个午后。',
      '{name}在懒人沙发里卷成一团小毛球，梦见了飘满云朵的草坪。',
      '{name}本来想去摘花，结果跟着蝴蝶散步到码头吹了半天海风。'
    ]
  },

  '热心': {
    id: '热心',
    slug: 'warmhearted',
    name: '热心',
    badgeColor: '#e0ac46',
    summary: '岛上的小太阳，最喜欢串门聊天、收信、准备茶点招待大家。',
    scheduleWeights: {
      socialize: 2.4, campfire: 2.0, brew_tea: 1.9, check_mail: 1.8,
      view_memory: 1.7, garden: 1.4, roam: 1.4, focus: 1.1, nap: 0.8
    },
    preferredFurniture: [
      'bench_garden', 'table_round', 'campfire_stone', 'mailbox_home',
      'gift_shelf', 'photo_wall', 'snack_stand', 'trophy_little'
    ],
    preferredItems: [
      'gift_blue_teacup', 'tea_berry', 'snack_apple_cookie',
      'flower_sunflower', 'keepsake_bestie_badge', 'letter_arrival'
    ],
    preferredHouses: ['wood_cottage', 'main_house'],
    offlineEventTemplates: [
      '{name}早早去邮筒看了一圈，还顺便把公共客厅的茶壶烧热了。',
      '{name}在花园长椅上和路过的伙伴聊了好久，笑声传遍草坪。',
      '{name}帮大家整理了点心架，期待着你回来一起喝下午茶。'
    ]
  }
};

export const TRAITS_LIST = Object.values(TRAITS_DEFS);

export function getTraitDef(nameOrSlug) {
  if (!nameOrSlug) return null;
  if (TRAITS_DEFS[nameOrSlug]) return TRAITS_DEFS[nameOrSlug];
  const lower = String(nameOrSlug).toLowerCase();
  return TRAITS_LIST.find((t) => t.slug === lower) || null;
}

// =========================================================================
// 2. 房屋类型定义（HOUSE_TYPES）：主屋 Lv1-3 + 6 种特色居民房型
// 外观尺寸/门位/烟囱/配色方案严格对齐 palette.js 与 sprites-houses.js
// =========================================================================

function wdMakeRectWalls(minX, maxX, minY, maxY, doorHalfW) {
  const dw = doorHalfW || 24;
  return [
    { minX: minX - 40, maxX: maxX + 40, minY: minY - 40, maxY: minY, treeRef: null, kind: 'wall_n' },
    { minX: minX - 40, maxX: minX,      minY: minY - 40, maxY: maxY + 32, treeRef: null, kind: 'wall_w' },
    { minX: maxX,      maxX: maxX + 40, minY: minY - 40, maxY: maxY + 32, treeRef: null, kind: 'wall_e' },
    { minX: minX - 40, maxX: -dw,       minY: maxY,      maxY: maxY + 40, treeRef: null, kind: 'wall_sw' },
    { minX: dw,        maxX: maxX + 40, minY: maxY,      maxY: maxY + 40, treeRef: null, kind: 'wall_se' }
  ];
}

// Rounded mushroom room boundary approximated by stepped anti-stuck perimeter colliders (zero sharp traps!)
function wdMakeRoundWalls(cx, cy, rx, ry, doorHalfW) {
  const dw = doorHalfW || 24;
  const boxes = [
    { minX: cx - rx - 40, maxX: cx + rx + 40, minY: cy - ry - 40, maxY: cy - ry + 6, treeRef: null, kind: 'wall_n' },
    { minX: cx - rx - 40, maxX: cx - rx + 4,  minY: cy - ry - 40, maxY: cy + ry + 32, treeRef: null, kind: 'wall_w' },
    { minX: cx + rx - 4,  maxX: cx + rx + 40, minY: cy - ry - 40, maxY: cy + ry + 32, treeRef: null, kind: 'wall_e' },
    { minX: cx - rx - 40, maxX: cx - dw,      minY: cy + ry - 4,  maxY: cy + ry + 40, treeRef: null, kind: 'wall_sw' },
    { minX: cx + dw,      maxX: cx + rx + 40, minY: cy + ry - 4,  maxY: cy + ry + 40, treeRef: null, kind: 'wall_se' },
    // Soft diagonal corner chamfers so actors smoothly trace the circular mushroom wall
    { minX: cx - rx - 10, maxX: cx - rx + 26, minY: cy - ry - 10, maxY: cy - ry + 26, treeRef: null, kind: 'arc_nw' },
    { minX: cx + rx - 26, maxX: cx + rx + 10, minY: cy - ry - 10, maxY: cy - ry + 26, treeRef: null, kind: 'arc_ne' },
    { minX: cx - rx - 10, maxX: cx - rx + 22, minY: cy + ry - 22, maxY: cy + ry + 10, treeRef: null, kind: 'arc_sw' },
    { minX: cx + rx - 22, maxX: cx + rx + 10, minY: cy + ry - 22, maxY: cy + ry + 10, treeRef: null, kind: 'arc_se' }
  ];
  return boxes;
}

const wdMainHouseLevels = {
  1: {
    level: 1,
    spriteId: 'main_house_lv1',
    name: '主屋 Lv.1 · 暖心起居小屋',
    upgradeCost: 0,
    maxFurniture: 16,
    exterior: {
      w: 192, h: 186,
      door: { x: 96, y: 171, w: 36, h: 58 },
      chimney: { x: 146, y: 7 },
      footprint: { offsetX: -76, offsetY: -48, w: 152, h: 50 },
      hasWindmill: false
    },
    indoor: {
      roomShape: 'rect',
      width: 260,
      height: 152,
      wallHeight: 54,
      bounds: { minX: -130, maxX: 130, minY: -68, maxY: 80 },
      doorway: { minX: -24, maxX: 24, y: 80, spawnX: 0, spawnY: 62 },
      defaultWallpaper: 'wall_cream_floral',
      defaultFloor: 'floor_honey_oak',
      windows: [
        { x: -64, y: -108, w: 30, h: 30, shape: 'rect' },
        { x: 64,  y: -108, w: 30, h: 30, shape: 'rect' }
      ],
      fixedFeatures: [
        { id: 'main_hearth', kind: 'fireplace_hearth', label: '公共壁炉', x: 0, y: -64, w: 42, h: 18, interactive: 'toggle_fire', collider: { minX: -21, maxX: 21, minY: -68, maxY: -48 } }
      ],
      placeableGrid: { cellSize: 16, originX: -120, originY: -48, cols: 15, rows: 7, allowedZones: [{ minX: -124, maxX: 124, minY: -50, maxY: 66 }] },
      colliders: [
        ...wdMakeRectWalls(-130, 130, -68, 80, 24),
        { minX: -21, maxX: 21, minY: -68, maxY: -48, treeRef: null, kind: 'fixed_hearth' }
      ],
      starterFurniture: [
        { itemId: 'rug_woven', x: 0, y: 24 },
        { itemId: 'fireplace_brick', x: 0, y: -50, state: { lit: true } },
        { itemId: 'desk_study', x: -94, y: 24 },
        { itemId: 'star_jar', x: -110, y: 12, state: { stars: 0 } },
        { itemId: 'armchair_plush', x: -38, y: 16 },
        { itemId: 'table_round', x: 0, y: 20 },
        { itemId: 'armchair_plush', x: 38, y: 16 },
        { itemId: 'chair_wood', x: 76, y: 34 },
        { itemId: 'kettle_copper', x: 88, y: -44, state: { kettleState: 'steaming' } },
        { itemId: 'plant_potted', x: 112, y: 66 }
      ]
    }
  },
  2: {
    level: 2,
    spriteId: 'main_house_lv2',
    name: '主屋 Lv.2 · 晴日聚会客厅',
    upgradeCost: 18,
    maxFurniture: 24,
    exterior: {
      w: 228, h: 162,
      door: { x: 119, y: 152, w: 40, h: 58 },
      chimney: { x: 153, y: 10 },
      footprint: { offsetX: -96, offsetY: -48, w: 192, h: 50 },
      hasWindmill: false
    },
    indoor: {
      roomShape: 'rect',
      width: 296,
      height: 164,
      wallHeight: 58,
      bounds: { minX: -148, maxX: 148, minY: -72, maxY: 84 },
      doorway: { minX: -24, maxX: 24, y: 84, spawnX: 0, spawnY: 64 },
      defaultWallpaper: 'wall_cream_floral',
      defaultFloor: 'floor_honey_oak',
      windows: [
        { x: -72, y: -114, w: 30, h: 31, shape: 'rect' },
        { x: 76,  y: -114, w: 30, h: 31, shape: 'rect' }
      ],
      fixedFeatures: [
        { id: 'main_kitchen', kind: 'stove_counter', label: '晴日茶水台', x: -112, y: -62, w: 56, h: 24, interactive: 'brew_tea', collider: { minX: -144, maxX: -84, minY: -72, maxY: -46 } },
        { id: 'main_hearth', kind: 'fireplace_hearth', label: '公共壁炉', x: -12, y: -66, w: 42, h: 18, interactive: 'toggle_fire', collider: { minX: -34, maxX: 10, minY: -72, maxY: -50 } }
      ],
      placeableGrid: { cellSize: 16, originX: -136, originY: -48, cols: 17, rows: 8, allowedZones: [{ minX: -140, maxX: 140, minY: -52, maxY: 70 }] },
      colliders: [
        ...wdMakeRectWalls(-148, 148, -72, 84, 24),
        { minX: -144, maxX: -84, minY: -72, maxY: -46, treeRef: null, kind: 'fixed_kitchen' },
        { minX: -34, maxX: 10, minY: -72, maxY: -50, treeRef: null, kind: 'fixed_hearth' }
      ],
      starterFurniture: [
        { itemId: 'rug_woven', x: 0, y: 26 },
        { itemId: 'fireplace_brick', x: -12, y: -52, state: { lit: true } },
        { itemId: 'bookshelf_tall', x: 46, y: -50 },
        { itemId: 'photo_wall', x: 108, y: -88, state: { photos: 2 } },
        { itemId: 'gift_shelf', x: 112, y: -46, state: { gifts: 2 } },
        { itemId: 'desk_study', x: -112, y: 26 },
        { itemId: 'hourglass_wood', x: -128, y: 14, state: { progress: 0.35 } },
        { itemId: 'star_jar', x: -96, y: 14, state: { stars: 6 } },
        { itemId: 'armchair_plush', x: -40, y: 18 },
        { itemId: 'table_round', x: 0, y: 20 },
        { itemId: 'armchair_plush', x: 40, y: 18 },
        { itemId: 'chair_wood', x: 74, y: 40 },
        { itemId: 'kettle_copper', x: -108, y: -56, state: { kettleState: 'steaming' } },
        { itemId: 'snack_stand', x: 104, y: 24 },
        { itemId: 'plant_potted', x: -132, y: 68 },
        { itemId: 'plant_potted', x: 132, y: 68 }
      ]
    }
  },
  3: {
    level: 3,
    spriteId: 'main_house_lv3',
    name: '主屋 Lv.3 · 钟楼花廊公馆',
    upgradeCost: 36,
    maxFurniture: 32,
    exterior: {
      w: 248, h: 229,
      door: { x: 124, y: 211, w: 42, h: 60 },
      chimney: { x: 35, y: 37 },
      footprint: { offsetX: -106, offsetY: -56, w: 212, h: 58 },
      hasWindmill: false
    },
    indoor: {
      roomShape: 'rect',
      width: 332,
      height: 176,
      wallHeight: 60,
      bounds: { minX: -166, maxX: 166, minY: -78, maxY: 88 },
      doorway: { minX: -26, maxX: 26, y: 88, spawnX: 0, spawnY: 68 },
      defaultWallpaper: 'wall_sage_wainscot',
      defaultFloor: 'floor_birch_herringbone',
      windows: [
        { x: -96, y: -120, w: 32, h: 32, shape: 'arch' },
        { x: 0,   y: -120, w: 34, h: 32, shape: 'arch' },
        { x: 96,  y: -120, w: 32, h: 32, shape: 'arch' }
      ],
      fixedFeatures: [
        { id: 'main_kitchen', kind: 'stove_counter', label: '花廊茶歇吧台', x: -130, y: -66, w: 60, h: 24, interactive: 'brew_tea', collider: { minX: -162, maxX: -98, minY: -78, maxY: -50 } },
        { id: 'main_hearth', kind: 'fireplace_hearth', label: '钟楼壁炉', x: -42, y: -70, w: 42, h: 18, interactive: 'toggle_fire', collider: { minX: -64, maxX: -20, minY: -78, maxY: -54 } }
      ],
      placeableGrid: { cellSize: 16, originX: -152, originY: -54, cols: 19, rows: 8, allowedZones: [{ minX: -158, maxX: 158, minY: -56, maxY: 74 }] },
      colliders: [
        ...wdMakeRectWalls(-166, 166, -78, 88, 26),
        { minX: -162, maxX: -98, minY: -78, maxY: -50, treeRef: null, kind: 'fixed_kitchen' },
        { minX: -64, maxX: -20, minY: -78, maxY: -54, treeRef: null, kind: 'fixed_hearth' }
      ],
      starterFurniture: [
        { itemId: 'rug_woven', x: 0, y: 26 },
        { itemId: 'fireplace_brick', x: -42, y: -56, state: { lit: true } },
        { itemId: 'bookshelf_tall', x: 52, y: -56 },
        { itemId: 'gift_shelf', x: 118, y: -54, state: { gifts: 4 } },
        { itemId: 'photo_wall', x: -102, y: -96, state: { photos: 4 } },
        { itemId: 'painting_valley', x: 52, y: -106 },
        { itemId: 'desk_study', x: -124, y: 28 },
        { itemId: 'lamp_banker', x: -140, y: 16, state: { lit: true } },
        { itemId: 'star_jar', x: -108, y: 16, state: { stars: 12 } },
        { itemId: 'armchair_plush', x: -44, y: 18 },
        { itemId: 'table_round', x: 0, y: 20 },
        { itemId: 'armchair_plush', x: 44, y: 18 },
        { itemId: 'chair_wood', x: 76, y: 40 },
        { itemId: 'bench_garden', x: 114, y: 28 },
        { itemId: 'kettle_copper', x: -126, y: -62, state: { kettleState: 'steaming' } },
        { itemId: 'snack_stand', x: 114, y: 0 },
        { itemId: 'radio_retro', x: 140, y: -44 },
        { itemId: 'flower_stand', x: -142, y: 74 },
        { itemId: 'plant_potted', x: 146, y: 74 }
      ]
    }
  }
};

export const HOUSE_TYPES = {
  main_house: {
    id: 'main_house',
    name: '岛屿主屋（公共客厅）',
    subtitle: '大家一起喝茶、烤火与专注陪伴的温暖客厅，可升级至 3 级',
    isMainHouse: true,
    spriteId: 'main_house_lv1',
    levelSprites: { 1: 'main_house_lv1', 2: 'main_house_lv2', 3: 'main_house_lv3' },
    colorSchemes: ['main_house_classic', 'main_house_meadow', 'main_house_harbor'],
    colorSchemeThemes: {
      main_house_classic: { wallpaper: 'wall_cream_floral', floor: 'floor_honey_oak' },
      main_house_meadow:  { wallpaper: 'wall_sage_wainscot', floor: 'floor_terracotta_tile' },
      main_house_harbor:  { wallpaper: 'wall_sky_cloud', floor: 'floor_birch_herringbone' }
    },
    preferredTraits: ['热心', '怕冷', '爱读书'],
    levels: wdMainHouseLevels,
    exterior: wdMainHouseLevels[1].exterior,
    indoor: wdMainHouseLevels[1].indoor
  },

  // 1. 木屋（方正单间，壁炉居中，床靠窗）
  wood_cottage: {
    id: 'wood_cottage',
    name: '暖阳木屋',
    subtitle: '坡顶木墙带门廊；方正温馨单间，壁炉居中、拼布床靠窗',
    isMainHouse: false,
    spriteId: 'wood_cottage',
    buildCost: 0,
    colorSchemes: ['wood_cottage_terracotta', 'wood_cottage_moss', 'wood_cottage_slate'],
    colorSchemeThemes: {
      wood_cottage_terracotta: { wallpaper: 'wall_honey_log', floor: 'floor_honey_oak' },
      wood_cottage_moss:       { wallpaper: 'wall_sage_wainscot', floor: 'floor_terracotta_tile' },
      wood_cottage_slate:      { wallpaper: 'wall_cream_floral', floor: 'floor_honey_oak' }
    },
    preferredTraits: ['怕冷', '热心'],
    exterior: {
      w: 192, h: 150,
      door: { x: 83, y: 132, w: 34, h: 54 },
      chimney: { x: 148, y: 6 },
      footprint: { offsetX: -78, offsetY: -44, w: 156, h: 46 },
      hasWindmill: false
    },
    indoor: {
      roomShape: 'rect',
      width: 256,
      height: 162,
      wallHeight: 54,
      bounds: { minX: -128, maxX: 128, minY: -72, maxY: 82 },
      doorway: { minX: -24, maxX: 24, y: 82, spawnX: 0, spawnY: 62 },
      defaultWallpaper: 'wall_honey_log',
      defaultFloor: 'floor_honey_oak',
      windows: [
        { x: -72, y: -110, w: 28, h: 28, shape: 'rect' },
        { x: 78,  y: -110, w: 28, h: 28, shape: 'rect' }
      ],
      fixedFeatures: [
        { id: 'cottage_hearth', kind: 'fireplace_hearth', label: '居中红砖壁炉', x: 0, y: -66, w: 42, h: 18, interactive: 'toggle_fire', collider: { minX: -21, maxX: 21, minY: -72, maxY: -50 } }
      ],
      placeableGrid: { cellSize: 16, originX: -116, originY: -50, cols: 14, rows: 7, allowedZones: [{ minX: -122, maxX: 122, minY: -52, maxY: 68 }] },
      colliders: [
        ...wdMakeRectWalls(-128, 128, -72, 82, 24),
        { minX: -21, maxX: 21, minY: -72, maxY: -50, treeRef: null, kind: 'fixed_hearth' }
      ],
      starterFurniture: [
        { itemId: 'rug_woven', x: -4, y: 18 },
        { itemId: 'fireplace_brick', x: 0, y: -52, state: { lit: true } },
        { itemId: 'cushion_floor', x: 0, y: -26 },
        { itemId: 'bed_patchwork', x: 96, y: -24 },
        { itemId: 'armchair_plush', x: -46, y: 18 },
        { itemId: 'table_round', x: -6, y: 20 },
        { itemId: 'chair_wood', x: 32, y: 22 },
        { itemId: 'kettle_copper', x: -86, y: -46, state: { kettleState: 'steaming' } },
        { itemId: 'star_jar', x: -102, y: -44, state: { stars: 4 } },
        { itemId: 'plant_potted', x: -110, y: 66 }
      ]
    }
  },

  // 2. 石砌书屋（一面整墙书架，阅读角，小书桌）
  stone_library: {
    id: 'stone_library',
    name: '石砌书屋',
    subtitle: '矮石墙配大烟囱；一整面顶天立地嵌入式书墙、安静阅读角与专注书桌',
    isMainHouse: false,
    spriteId: 'stone_library',
    buildCost: 0,
    colorSchemes: ['stone_library_slate', 'stone_library_moss', 'stone_library_lavender'],
    colorSchemeThemes: {
      stone_library_slate:    { wallpaper: 'wall_moss_stone', floor: 'floor_honey_oak' },
      stone_library_moss:     { wallpaper: 'wall_cream_floral', floor: 'floor_cobble_moss' },
      stone_library_lavender: { wallpaper: 'wall_sage_wainscot', floor: 'floor_birch_herringbone' }
    },
    preferredTraits: ['爱读书', '整洁'],
    exterior: {
      w: 169, h: 173,
      door: { x: 47, y: 163, w: 36, h: 56 },
      chimney: { x: 139, y: 7 },
      footprint: { offsetX: -68, offsetY: -46, w: 136, h: 48 },
      hasWindmill: false
    },
    indoor: {
      roomShape: 'rect',
      width: 272,
      height: 168,
      wallHeight: 58,
      bounds: { minX: -136, maxX: 136, minY: -74, maxY: 84 },
      doorway: { minX: -24, maxX: 24, y: 84, spawnX: 0, spawnY: 64 },
      defaultWallpaper: 'wall_moss_stone',
      defaultFloor: 'floor_birch_herringbone',
      windows: [
        { x: -96, y: -114, w: 28, h: 32, shape: 'arch' },
        { x: 96,  y: -114, w: 28, h: 32, shape: 'arch' }
      ],
      fixedFeatures: [
        { id: 'library_full_wall', kind: 'wall_bookshelves', label: '整墙木书架', x: 0, y: -74, w: 140, h: 48, interactive: 'read', collider: { minX: -72, maxX: 72, minY: -74, maxY: -50 } },
        { id: 'reading_nook_carpet', kind: 'reading_nook', label: '拱窗阅读角', x: -96, y: -38, w: 52, h: 40, interactive: 'read' }
      ],
      placeableGrid: { cellSize: 16, originX: -124, originY: -46, cols: 15, rows: 7, allowedZones: [{ minX: -130, maxX: 130, minY: -48, maxY: 70 }] },
      colliders: [
        ...wdMakeRectWalls(-136, 136, -74, 84, 24),
        { minX: -72, maxX: 72, minY: -74, maxY: -50, treeRef: null, kind: 'fixed_wall_bookshelves' }
      ],
      starterFurniture: [
        { itemId: 'rug_woven', x: -8, y: 20 },
        { itemId: 'bookshelf_tall', x: -50, y: -50 },
        { itemId: 'bookshelf_tall', x: 0, y: -50 },
        { itemId: 'bookshelf_tall', x: 50, y: -50 },
        { itemId: 'armchair_plush', x: -96, y: -24 },
        { itemId: 'lamp_banker', x: -114, y: -38, state: { lit: true } },
        { itemId: 'desk_study', x: -96, y: 34 },
        { itemId: 'hourglass_wood', x: -113, y: 22, state: { progress: 0.4 } },
        { itemId: 'globe_vintage', x: -79, y: 22 },
        { itemId: 'bed_patchwork', x: 102, y: -20 },
        { itemId: 'table_tea', x: 12, y: 20 },
        { itemId: 'chair_wood', x: 44, y: 22 },
        { itemId: 'vase_flowers', x: 12, y: 12 }
      ]
    }
  },

  // 3. 蘑菇屋（圆形房间，中央圆桌，床沿弧墙摆）
  mushroom_house: {
    id: 'mushroom_house',
    name: '童话蘑菇屋',
    subtitle: '圆顶波点伞盖；柔润圆形房间、中央橡木圆桌、床榻沿北东弧墙安放',
    isMainHouse: false,
    spriteId: 'mushroom_house',
    buildCost: 0,
    colorSchemes: ['mushroom_house_berry', 'mushroom_house_sky', 'mushroom_house_lavender'],
    colorSchemeThemes: {
      mushroom_house_berry:    { wallpaper: 'wall_berry_gingham', floor: 'floor_honey_oak' },
      mushroom_house_sky:      { wallpaper: 'wall_sky_cloud', floor: 'floor_birch_herringbone' },
      mushroom_house_lavender: { wallpaper: 'wall_sky_cloud', floor: 'floor_starry_carpet' }
    },
    preferredTraits: ['浪漫', '迷糊'],
    exterior: {
      w: 180, h: 177,
      door: { x: 90, y: 159, w: 38, h: 52 },
      chimney: { x: 146, y: 18 },
      footprint: { offsetX: -64, offsetY: -44, w: 128, h: 46 },
      hasWindmill: false
    },
    indoor: {
      roomShape: 'round',
      width: 244,
      height: 172,
      wallHeight: 50,
      roundRadius: { cx: 0, cy: 2, rx: 118, ry: 82 },
      bounds: { minX: -118, maxX: 118, minY: -80, maxY: 84 },
      doorway: { minX: -24, maxX: 24, y: 82, spawnX: 0, spawnY: 62 },
      defaultWallpaper: 'wall_berry_gingham',
      defaultFloor: 'floor_honey_oak',
      windows: [
        { x: -58, y: -102, w: 24, h: 24, shape: 'round' },
        { x: 58,  y: -102, w: 24, h: 24, shape: 'round' }
      ],
      fixedFeatures: [
        { id: 'mushroom_arc_trim', kind: 'round_mushroom_wall', label: '弧形蘑菇壁檐', x: 0, y: -74, w: 236, h: 24 }
      ],
      placeableGrid: { cellSize: 16, originX: -96, originY: -54, cols: 12, rows: 7, allowedZones: [{ shape: 'ellipse', cx: 0, cy: 4, rx: 102, ry: 68 }] },
      colliders: wdMakeRoundWalls(0, 2, 118, 82, 24),
      starterFurniture: [
        { itemId: 'table_round', x: 0, y: 12 },
        { itemId: 'cushion_floor', x: -34, y: 16 },
        { itemId: 'cushion_floor', x: 34, y: 16 },
        { itemId: 'bed_patchwork', x: 64, y: -26 },
        { itemId: 'lantern_paper', x: -64, y: -40, state: { lit: true } },
        { itemId: 'fishbowl_glass', x: -74, y: 16 },
        { itemId: 'music_box', x: 0, y: 2 },
        { itemId: 'vase_flowers', x: -24, y: -50 },
        { itemId: 'cat_bed', x: 68, y: 34 },
        { itemId: 'star_jar', x: 34, y: -46, state: { stars: 5 } }
      ]
    }
  },

  // 4. 树屋（两层：楼下起居，爬梯上阁楼睡觉）
  tree_house: {
    id: 'tree_house',
    name: '林间树屋',
    subtitle: '架在古橡树冠上的双层木屋；楼下起居玩耍，爬木梯上阁楼睡觉',
    isMainHouse: false,
    spriteId: 'tree_house',
    buildCost: 0,
    colorSchemes: ['tree_house_moss', 'tree_house_thatch', 'tree_house_berry'],
    colorSchemeThemes: {
      tree_house_moss:   { wallpaper: 'wall_honey_log', floor: 'floor_honey_oak' },
      tree_house_thatch: { wallpaper: 'wall_sage_wainscot', floor: 'floor_woven_tatami' },
      tree_house_berry:  { wallpaper: 'wall_cream_floral', floor: 'floor_honey_oak' }
    },
    preferredTraits: ['好动'],
    exterior: {
      w: 212, h: 222,
      door: { x: 106, y: 211, w: 36, h: 52 },
      chimney: null,
      footprint: { offsetX: -62, offsetY: -48, w: 124, h: 50 },
      hasWindmill: false
    },
    indoor: {
      roomShape: 'two_floor',
      width: 260,
      height: 194,
      wallHeight: 46,
      bounds: { minX: -130, maxX: 130, minY: -102, maxY: 90 },
      loftFloorY: -18,
      groundFloorY: 10,
      doorway: { minX: -24, maxX: 24, y: 90, spawnX: 0, spawnY: 70 },
      defaultWallpaper: 'wall_honey_log',
      defaultFloor: 'floor_honey_oak',
      windows: [
        { x: -78, y: -126, w: 26, h: 24, shape: 'round' },
        { x: 78,  y: -126, w: 26, h: 24, shape: 'round' },
        { x: 86,  y: 26,   w: 24, h: 22, shape: 'round' }
      ],
      fixedFeatures: [
        { id: 'tree_loft_deck', kind: 'sleeping_loft', label: '树屋睡眠阁楼', x: 0, y: -60, w: 256, h: 84 },
        { id: 'tree_ladder', kind: 'wooden_ladder', label: '阁楼爬梯', x: -12, y: -4, w: 26, h: 34, interactive: 'climb_loft', climbZone: { minX: -26, maxX: 4, minY: -24, maxY: 18 } },
        { id: 'tree_trunk_pillar', kind: 'tree_trunk_pillar', label: '穿屋橡树主干', x: 96, y: -6, w: 28, h: 34, collider: { minX: 82, maxX: 112, minY: -22, maxY: 10 } },
        { id: 'loft_railing_l', kind: 'loft_railing', label: '阁楼木栏杆（左）', x: -78, y: -12, w: 96, h: 12, collider: { minX: -130, maxX: -28, minY: -18, maxY: -4 } },
        { id: 'loft_railing_r', kind: 'loft_railing', label: '阁楼木栏杆（右）', x: 42, y: -12, w: 72, h: 12, collider: { minX: 6, maxX: 82, minY: -18, maxY: -4 } }
      ],
      placeableGrid: {
        cellSize: 16, originX: -120, originY: -92, cols: 15, rows: 10,
        allowedZones: [
          { id: 'loft',   minX: -120, maxX: 78,  minY: -94, maxY: -26 },
          { id: 'ground', minX: -120, maxX: 120, minY: 16,  maxY: 74 }
        ]
      },
      colliders: [
        ...wdMakeRectWalls(-130, 130, -102, 90, 24),
        // Loft balustrade with generous 34px open ladder gap at x=-28..+6 so climbing is effortless!
        { minX: -130, maxX: -28, minY: -18, maxY: -4, treeRef: null, kind: 'loft_rail_l' },
        { minX: 6,    maxX: 112, minY: -18, maxY: -4, treeRef: null, kind: 'loft_rail_r' },
        { minX: 82,   maxX: 112, minY: -22, maxY: 10, treeRef: null, kind: 'tree_trunk' }
      ],
      starterFurniture: [
        // Upstairs Sleeping Loft
        { itemId: 'bed_patchwork', x: -84, y: -56, floorLevel: 2 },
        { itemId: 'lantern_paper', x: -46, y: -76, floorLevel: 2, state: { lit: true } },
        { itemId: 'chest_treasure', x: 46, y: -72, floorLevel: 2 },
        // Downstairs Living Area
        { itemId: 'beanbag_lazy', x: -82, y: 42, floorLevel: 1 },
        { itemId: 'table_tea', x: -10, y: 46, floorLevel: 1 },
        { itemId: 'clock_tomato', x: -12, y: 38, floorLevel: 1, state: { progress: 0.25 } },
        { itemId: 'wind_chime', x: 56, y: 26, floorLevel: 1 },
        { itemId: 'plant_potted', x: 108, y: 70, floorLevel: 1 },
        { itemId: 'fruit_basket', x: 44, y: 52, floorLevel: 1 }
      ]
    }
  },

  // 5. 风车屋（窄长竖向，螺旋楼梯，窗边小桌）
  windmill_tower: {
    id: 'windmill_tower',
    name: '晴空风车塔',
    subtitle: '细高塔身加旋转四叶风车；窄长竖向布局、西墙螺旋木梯与观景窗边书桌',
    isMainHouse: false,
    spriteId: 'windmill_tower',
    buildCost: 0,
    colorSchemes: ['windmill_tower_slate', 'windmill_tower_terracotta', 'windmill_tower_lavender'],
    colorSchemeThemes: {
      windmill_tower_slate:      { wallpaper: 'wall_sky_cloud', floor: 'floor_cobble_moss' },
      windmill_tower_terracotta: { wallpaper: 'wall_cream_floral', floor: 'floor_honey_oak' },
      windmill_tower_lavender:   { wallpaper: 'wall_sky_cloud', floor: 'floor_starry_carpet' }
    },
    preferredTraits: ['浪漫', '爱读书'],
    exterior: {
      w: 147, h: 218,
      door: { x: 74, y: 209, w: 34, h: 52 },
      chimney: null,
      footprint: { offsetX: -50, offsetY: -46, w: 100, h: 48 },
      hasWindmill: true
    },
    indoor: {
      roomShape: 'tall_narrow',
      width: 184,
      height: 220,
      wallHeight: 56,
      bounds: { minX: -92, maxX: 92, minY: -114, maxY: 104 },
      doorway: { minX: -22, maxX: 22, y: 104, spawnX: 0, spawnY: 84 },
      defaultWallpaper: 'wall_sky_cloud',
      defaultFloor: 'floor_birch_herringbone',
      windows: [
        { x: 0,  y: -150, w: 46, h: 34, shape: 'bay' },
        { x: 64, y: -32,  w: 22, h: 28, shape: 'arch' }
      ],
      fixedFeatures: [
        { id: 'windmill_spiral_stair', kind: 'spiral_stair', label: '旋转木楼梯', x: -64, y: -22, w: 44, h: 72, interactive: 'admire', collider: { minX: -90, maxX: -46, minY: -64, maxY: 14 } },
        { id: 'windmill_gear_emblem', kind: 'windmill_gear', label: '黄铜风车齿轮', x: -62, y: -146, w: 20, h: 20 }
      ],
      placeableGrid: { cellSize: 16, originX: -80, originY: -96, cols: 10, rows: 11, allowedZones: [{ minX: -84, maxX: 84, minY: -98, maxY: 88 }] },
      colliders: [
        ...wdMakeRectWalls(-92, 92, -114, 104, 22),
        { minX: -90, maxX: -46, minY: -64, maxY: 14, treeRef: null, kind: 'fixed_spiral_stair' }
      ],
      starterFurniture: [
        { itemId: 'desk_study', x: 0, y: -88 },
        { itemId: 'candle_timer', x: -16, y: -100, state: { progress: 0.3, lit: true } },
        { itemId: 'globe_vintage', x: 16, y: -100 },
        { itemId: 'bookshelf_tall', x: 62, y: -88 },
        { itemId: 'bed_patchwork', x: 56, y: 8 },
        { itemId: 'chair_wood', x: 44, y: 54 },
        { itemId: 'rug_woven', x: 6, y: 58 },
        { itemId: 'star_jar', x: -64, y: 58, state: { stars: 9 } },
        { itemId: 'painting_valley', x: 46, y: -144 }
      ]
    }
  },

  // 6. 旅行篷车（极小紧凑，床兼沙发，入住初期的过渡房）
  caravan_wagon: {
    id: 'caravan_wagon',
    name: '旅行篷车',
    subtitle: '带着木轮与遮阳棚的精致小车；极小紧凑布局、内置沙发床与折叠茶台',
    isMainHouse: false,
    spriteId: 'caravan_wagon',
    buildCost: 0,
    colorSchemes: ['caravan_wagon_teal', 'caravan_wagon_berry', 'caravan_wagon_sage'],
    colorSchemeThemes: {
      caravan_wagon_teal:  { wallpaper: 'wall_honey_log', floor: 'floor_terracotta_tile' },
      caravan_wagon_berry: { wallpaper: 'wall_berry_gingham', floor: 'floor_honey_oak' },
      caravan_wagon_sage:  { wallpaper: 'wall_sage_wainscot', floor: 'floor_birch_herringbone' }
    },
    preferredTraits: ['贪吃', '迷糊'],
    exterior: {
      w: 181, h: 149,
      door: { x: 134, y: 128, w: 32, h: 52 },
      chimney: { x: 52, y: 6 },
      footprint: { offsetX: -74, offsetY: -42, w: 148, h: 44 },
      hasWindmill: false
    },
    indoor: {
      roomShape: 'compact',
      width: 204,
      height: 118,
      wallHeight: 48,
      bounds: { minX: -102, maxX: 102, minY: -54, maxY: 62 },
      doorway: { minX: -22, maxX: 22, y: 62, spawnX: 0, spawnY: 46 },
      defaultWallpaper: 'wall_honey_log',
      defaultFloor: 'floor_terracotta_tile',
      windows: [
        { x: -56, y: -86, w: 28, h: 22, shape: 'rect' },
        { x: 56,  y: -86, w: 28, h: 22, shape: 'rect' }
      ],
      fixedFeatures: [
        {
          id: 'wagon_bunk_sofa',
          kind: 'bunk_sofa',
          label: '篷车沙发小床',
          x: -54, y: -42, w: 72, h: 26,
          interactive: 'sleep',
          seats: [{ dx: -14, dy: 8, pose: 'sit_indoor' }, { dx: 14, dy: 8, pose: 'sit_indoor' }],
          collider: { minX: -94, maxX: -18, minY: -54, maxY: -34, isSeatFurniture: true }
        },
        {
          id: 'wagon_tea_fold',
          kind: 'fold_counter',
          label: '折叠煮茶台',
          x: 62, y: -44, w: 56, h: 22,
          interactive: 'brew_tea',
          collider: { minX: 34, maxX: 96, minY: -54, maxY: -34 }
        }
      ],
      placeableGrid: { cellSize: 16, originX: -92, originY: -30, cols: 11, rows: 5, allowedZones: [{ minX: -94, maxX: 94, minY: -32, maxY: 48 }] },
      colliders: [
        ...wdMakeRectWalls(-102, 102, -54, 62, 22),
        { minX: -94, maxX: -18, minY: -54, maxY: -34, treeRef: null, kind: 'fixed_bunk_sofa', isSeatFurniture: true },
        { minX: 34,  maxX: 96,  minY: -54, maxY: -34, treeRef: null, kind: 'fixed_tea_fold' }
      ],
      starterFurniture: [
        { itemId: 'table_tea', x: -46, y: 12 },
        { itemId: 'cushion_floor', x: -46, y: 34 },
        { itemId: 'kettle_copper', x: 52, y: -44, state: { kettleState: 'steaming' } },
        { itemId: 'snack_stand', x: 78, y: -42 },
        { itemId: 'chest_treasure', x: 68, y: 24 },
        { itemId: 'lantern_paper', x: 8, y: -44, state: { lit: true } },
        { itemId: 'radio_retro', x: 68, y: 10 }
      ]
    }
  }
};

export const RESIDENT_HOUSE_TYPE_IDS = [
  'wood_cottage',
  'stone_library',
  'mushroom_house',
  'tree_house',
  'windmill_tower',
  'caravan_wagon'
];

export function getHouseIndoorLayout(houseTypeId, level) {
  const ht = HOUSE_TYPES[houseTypeId] || HOUSE_TYPES.wood_cottage;
  if (ht.isMainHouse && ht.levels) {
    const lv = Math.max(1, Math.min(3, Math.floor(Number(level) || 1)));
    return ht.levels[lv].indoor;
  }
  return ht.indoor;
}

export function getHouseExteriorSpec(houseTypeId, level) {
  const ht = HOUSE_TYPES[houseTypeId] || HOUSE_TYPES.wood_cottage;
  if (ht.isMainHouse && ht.levels) {
    const lv = Math.max(1, Math.min(3, Math.floor(Number(level) || 1)));
    return Object.assign({ spriteId: ht.levels[lv].spriteId, level: lv }, ht.levels[lv].exterior);
  }
  return Object.assign({ spriteId: ht.spriteId, level: 1 }, ht.exterior);
}

// 动态合成某房间全部防卡死碰撞盒（墙体 + 固定建筑设施 + 已摆放实体家具）
export function buildRoomColliders(houseTypeId, placedFurniture, level) {
  const layout = getHouseIndoorLayout(houseTypeId, level);
  const boxes = layout.colliders.map((b) => Object.assign({}, b));
  const list = Array.isArray(placedFurniture) ? placedFurniture : layout.starterFurniture;
  for (let i = 0; i < list.length; i++) {
    const pf = list[i];
    const def = FURNITURE_CATALOG[pf.itemId];
    if (!def) continue;
    if (def.layer === 'floor' || def.layer === 'wall' || def.layer === 'tabletop') continue;
    const hw = Math.max(6, Math.round((def.footprint ? def.footprint.w : 18) * 0.42));
    const hh = Math.max(4, Math.round((def.footprint ? def.footprint.h : 12) * 0.45));
    // Seat furniture uses a slim backrest collider tagged isSeatFurniture so sitting/standing NEVER snags!
    if (def.isSeatFurniture) {
      boxes.push({
        minX: Math.round(pf.x - hw),
        maxX: Math.round(pf.x + hw),
        minY: Math.round(pf.y - hh - 4),
        maxY: Math.round(pf.y - 2),
        treeRef: null,
        isSeatFurniture: true,
        furnitureRef: pf
      });
    } else {
      boxes.push({
        minX: Math.round(pf.x - hw),
        maxX: Math.round(pf.x + hw),
        minY: Math.round(pf.y - hh * 2),
        maxY: Math.round(pf.y),
        treeRef: null,
        isSeatFurniture: false,
        furnitureRef: pf
      });
    }
  }
  return boxes;
}

// 动态生成某房间的全部可落座交互点（兼容 main.js getIndoorSeatSpots 格式）
export function getRoomSeatSpots(houseTypeId, placedFurniture, level) {
  const layout = getHouseIndoorLayout(houseTypeId, level);
  const spots = [];
  // Fixed built-in seats (e.g. caravan bunk sofa)
  const feats = layout.fixedFeatures || [];
  for (let i = 0; i < feats.length; i++) {
    const f = feats[i];
    if (!Array.isArray(f.seats)) continue;
    for (let s = 0; s < f.seats.length; s++) {
      const st = f.seats[s];
      const sx = Math.round(f.x + st.dx);
      const sy = Math.round(f.y + st.dy);
      spots.push({
        id: f.id + '_seat_' + s,
        label: f.label,
        x: sx,
        y: sy,
        pose: st.pose || 'sit_indoor',
        hitMinX: sx - 14,
        hitMaxX: sx + 14,
        hitMinY: sy - 20,
        hitMaxY: sy + 8
      });
    }
  }
  const list = Array.isArray(placedFurniture) ? placedFurniture : layout.starterFurniture;
  for (let i = 0; i < list.length; i++) {
    const pf = list[i];
    const def = FURNITURE_CATALOG[pf.itemId];
    if (!def || !def.seats || !Array.isArray(def.seatOffsets)) continue;
    for (let s = 0; s < def.seatOffsets.length; s++) {
      const off = def.seatOffsets[s];
      const offX = Number.isFinite(off.dx) ? off.dx : (Number(off.ox) || 0);
      const offY = Number.isFinite(off.dy) ? off.dy : (Number(off.oy) || 0);
      const sx = Math.round(pf.x + offX);
      const sy = Math.round(pf.y + offY);
      spots.push({
        id: pf.itemId + '_' + i + '_' + s,
        itemId: pf.itemId,
        label: def.name,
        x: sx,
        y: sy,
        pose: off.pose || 'sit_indoor',
        hitMinX: sx - 13,
        hitMaxX: sx + 13,
        hitMinY: sy - 22,
        hitMaxY: sy + 8
      });
    }
  }
  return spots;
}

export function recommendHouseForTraits(traits) {
  const tList = Array.isArray(traits) ? traits : [];
  let bestId = 'wood_cottage';
  let bestScore = -1;
  for (let i = 0; i < RESIDENT_HOUSE_TYPE_IDS.length; i++) {
    const hid = RESIDENT_HOUSE_TYPE_IDS[i];
    const ht = HOUSE_TYPES[hid];
    let score = 0;
    for (let j = 0; j < tList.length; j++) {
      if (ht.preferredTraits.includes(tList[j])) score += 2;
    }
    if (score > bestScore) {
      bestScore = score;
      bestId = hid;
    }
  }
  return bestId;
}

export function pickDistinctColorScheme(houseTypeId, usedSchemes) {
  const ht = HOUSE_TYPES[houseTypeId] || HOUSE_TYPES.wood_cottage;
  const used = new Set(Array.isArray(usedSchemes) ? usedSchemes : []);
  for (let i = 0; i < ht.colorSchemes.length; i++) {
    if (!used.has(ht.colorSchemes[i])) return ht.colorSchemes[i];
  }
  return ht.colorSchemes[0];
}

// =========================================================================
// 3. 4 位内置预设居民（RESIDENT_PRESETS：marina, asya, clover, whale）
// 4 人完整覆盖全部 8 个性格标签，无重叠
// =========================================================================
export const RESIDENT_PRESETS = {
  marina: {
    id: 'marina',
    name: 'Marina',
    shortLabel: 'Marina',
    traits: ['爱读书', '浪漫'],
    defaultHouseType: 'stone_library',
    defaultColorScheme: 'stone_library_lavender',
    favoriteItems: ['gift_feather_bookmark', 'tea_chamomile', 'flower_lavender', 'gift_pocket_watch'],
    favoriteFurniture: ['bookshelf_tall', 'desk_study', 'lamp_banker', 'music_box', 'star_jar'],
    starterBag: ['flower_lavender', 'tea_chamomile', 'gift_feather_bookmark'],
    catchphrases: [
      '今天的云飘得好慢，刚好够读完这一章。',
      '风铃响的时候，总觉得会有温柔的事发生呢。',
      '要一起在书桌旁静静待一会儿吗？'
    ],
    bio: '系着紫罗兰色围巾的温柔女孩，喜欢收藏压花书签、写夜晚日记，总能从微风里听出故事。',
    arrivalLetter: '你好呀！听说麦谷有一片阳光很好、书页不会被风吹乱的草坪。我收拾好心爱的旧书和茶壶，明天就坐小船登岛啦，请多关照！—— Marina'
  },

  asya: {
    id: 'asya',
    name: 'Asya',
    shortLabel: 'Asya',
    traits: ['贪吃', '热心'],
    defaultHouseType: 'wood_cottage',
    defaultColorScheme: 'wood_cottage_terracotta',
    favoriteItems: ['snack_strawberry_cake', 'snack_pumpkin_pie', 'tea_berry', 'gift_blue_teacup'],
    favoriteFurniture: ['kettle_copper', 'snack_stand', 'campfire_stone', 'bench_garden', 'fireplace_brick'],
    starterBag: ['fruit_apple', 'snack_apple_cookie', 'tea_berry'],
    catchphrases: [
      '刚泡好的果茶冒着热气呢，快趁热尝一口！',
      '大家围在篝火旁分点心的时候最幸福啦～',
      '今天菜园的草莓好像又红了一点点！'
    ],
    bio: '背着斜挎小包的暖心女孩，厨艺与热情同样满分，总在心里惦记着给伙伴们准备下午茶。',
    arrivalLetter: '嗨！我听说这座小岛有能炖热汤的石砌篝火，还有可以种草莓和南瓜的菜园！我已经带好曲奇铁盒和围裙，马上就从码头来找你们玩～ —— Asya'
  },

  clover: {
    id: 'clover',
    name: '四叶草伙伴',
    shortLabel: '四叶草',
    traits: ['好动', '整洁'],
    defaultHouseType: 'tree_house',
    defaultColorScheme: 'tree_house_moss',
    favoriteItems: ['flower_clover', 'crop_carrot', 'tea_mint', 'gift_kaleidoscope', 'gift_clover_press'],
    favoriteFurniture: ['swing_wood', 'flower_stand', 'plant_potted', 'clock_tomato', 'wardrobe_oak'],
    starterBag: ['flower_clover', 'crop_mint', 'gift_clover_press'],
    catchphrases: [
      '早起给小花浇完水，整个人都精神满满！',
      '要不要比赛谁先跑到码头看小船？',
      '树屋阁楼收拾得亮晶晶的，欢迎随时上来玩！'
    ],
    bio: '戴着四叶草贝雷帽的元气少女，喜欢打理花架、爬树屋梯子，房间永远清爽又充满生机。',
    arrivalLetter: '哈喽！顺着清新的青草味，我找到麦谷小岛啦！听说岛上有超酷的双层树屋和一大片花圃，等我搬进来就帮大家把花架收拾得漂漂亮亮！—— 四叶草'
  },

  whale: {
    id: 'whale',
    name: '蓝鲸伙伴',
    shortLabel: '蓝鲸',
    traits: ['怕冷', '迷糊'],
    defaultHouseType: 'mushroom_house',
    defaultColorScheme: 'mushroom_house_sky',
    favoriteItems: ['gift_wool_warmer', 'gift_whale_carving', 'snack_carrot_muffin', 'tea_peach', 'flower_bluebell'],
    favoriteFurniture: ['fireplace_brick', 'fishbowl_glass', 'beanbag_lazy', 'cat_bed', 'bed_patchwork'],
    starterBag: ['flower_bluebell', 'gift_whale_carving', 'tea_citrus'],
    catchphrases: [
      '呼……壁炉旁边暖融融的，尾巴都不自觉摇起来了。',
      '刚刚看着小鱼吐泡泡，不小心忘了本来要去做什么啦……',
      '可以借我一点阳光和软绵绵的坐垫吗？'
    ],
    bio: '摇着蓝色小鱼尾的软萌伙伴，最爱暖烘烘的火光、圆滚滚的蘑菇屋和软乎乎的午后小憩。',
    arrivalLetter: '呜哇，听说麦谷的蘑菇屋里面圆圆暖暖的，晚上还能听见篝火噼啪响。我带上了最厚实的毛绒围巾和小鱼缸，慢慢游向码头啦～ —— 小蓝鲸'
  }
};

export const RESIDENT_PRESET_LIST = Object.values(RESIDENT_PRESETS);

// =========================================================================
// 4. 岛屿地块 masterplan（ISLAND_LOTS）
// 以 HOME_GRID = 128, c = 64 为中心，确保所有建筑、路径、菜园、码头无重叠且动线流畅
// =========================================================================
const WD_C = WD_HOME_GRID / 2; // 64

function wdMakeLot(id, name, kind, tx, ty, wTiles, hTiles, extra) {
  const pos = wdTileCenterToWorld(tx, ty, wTiles, hTiles);
  return Object.assign({
    id,
    name,
    kind,
    tx,
    ty,
    wTiles,
    hTiles,
    wx: pos.wx,
    wy: pos.wy
  }, extra || {});
}

export const ISLAND_LOTS = {
  // ===== 上层石灰岩高台（tile == 6，主屋居中 + 东西高台小屋 + 东端观星岬角） =====
  main_house: wdMakeLot('main_house', '主屋公共客厅', 'main_house', WD_C - 4, WD_C - 13, 8, 6, {
    wx: 0,
    wy: -148,
    defaultHouseType: 'main_house',
    spriteId: 'main_house_lv1',
    doorWx: 0,
    doorWy: -140
  }),

  resident_lot_1: wdMakeLot('resident_lot_1', '高台西街地块', 'resident_house', WD_C - 16, WD_C - 13, 7, 6, {
    wx: -296,
    wy: -148,
    slotIndex: 0,
    suggestedHouseType: 'stone_library'
  }),

  resident_lot_2: wdMakeLot('resident_lot_2', '高台东街地块', 'resident_house', WD_C + 9, WD_C - 13, 7, 6, {
    wx: 296,
    wy: -148,
    slotIndex: 1,
    suggestedHouseType: 'wood_cottage'
  }),

  // ===== 中层草坪林间与花径（紧邻棋盘格广场东西两翼） =====
  resident_lot_3: wdMakeLot('resident_lot_3', '西南橡树林地块', 'resident_house', WD_C - 24, WD_C + 1, 7, 6, {
    wx: -496,
    wy: 176,
    slotIndex: 2,
    suggestedHouseType: 'tree_house'
  }),

  resident_lot_4: wdMakeLot('resident_lot_4', '东南花径草坪地块', 'resident_house', WD_C + 16, WD_C + 1, 7, 6, {
    wx: 476,
    wy: 172,
    slotIndex: 3,
    suggestedHouseType: 'mushroom_house'
  }),

  // ===== 中层棋盘格小镇广场（tile == 5）地标 =====
  shop_stall: wdMakeLot('shop_stall', '岛上小摊', 'landmark', WD_C + 6, WD_C + 1, 7, 5, {
    wx: 216,
    wy: 128,
    spriteId: 'island_shop',
    interactive: 'open_shop'
  }),

  mailbox_board: wdMakeLot('mailbox_board', '邮筒与布告栏', 'landmark', WD_C - 9, WD_C + 1, 5, 3, {
    wx: -162,
    wy: 88,
    spriteId: 'mailbox_board',
    interactive: 'open_mailbox'
  }),

  // ===== 南部海滨护栏缺口与晴空码头（tile == 4 浅水海湾） =====
  harbor_dock: wdMakeLot('harbor_dock', '晴空码头', 'landmark', WD_C - 4, WD_C + 11, 8, 5, {
    wx: 0,
    wy: 372,
    spriteId: 'harbor_dock',
    interactive: 'harbor_arrival',
    arrivalSpawnWx: 0,
    arrivalSpawnWy: 292
  }),

  // ===== 上层东翼观星高台 =====
  observatory: wdMakeLot('observatory', '山谷观星台', 'landmark', WD_C + 17, WD_C - 13, 7, 6, {
    wx: 488,
    wy: -142,
    spriteId: 'observatory_deck',
    interactive: 'stargaze'
  }),

  // ===== 西侧阳光菜园（紧靠西石阶与橡树林草地） =====
  garden_patch: wdMakeLot('garden_patch', '阳光小菜园', 'garden', WD_C - 16, WD_C + 2, 3, 2, {
    interactive: 'garden',
    plots: [
      { id: 'plot_0', tx: WD_C - 16, ty: WD_C + 2, ...wdTileCenterToWorld(WD_C - 16, WD_C + 2, 1, 1) },
      { id: 'plot_1', tx: WD_C - 15, ty: WD_C + 2, ...wdTileCenterToWorld(WD_C - 15, WD_C + 2, 1, 1) },
      { id: 'plot_2', tx: WD_C - 14, ty: WD_C + 2, ...wdTileCenterToWorld(WD_C - 14, WD_C + 2, 1, 1) },
      { id: 'plot_3', tx: WD_C - 16, ty: WD_C + 3, ...wdTileCenterToWorld(WD_C - 16, WD_C + 3, 1, 1) },
      { id: 'plot_4', tx: WD_C - 15, ty: WD_C + 3, ...wdTileCenterToWorld(WD_C - 15, WD_C + 3, 1, 1) },
      { id: 'plot_5', tx: WD_C - 14, ty: WD_C + 3, ...wdTileCenterToWorld(WD_C - 14, WD_C + 3, 1, 1) }
    ]
  }),

  central_campfire: wdMakeLot('central_campfire', '广场石砌篝火圈', 'outdoor_hub', WD_C - 1, WD_C + 4, 2, 2, {
    wx: 0,
    wy: 128,
    furnitureId: 'campfire_stone',
    interactive: 'campfire'
  })
};

// 默认户外庭院开局家具布局（错落融入棋盘格广场与西侧草坪，严禁阻挡石阶/门廊/码头通道）
export const STARTER_OUTDOOR_FURNITURE = [
  { itemId: 'campfire_stone', x: ISLAND_LOTS.central_campfire.wx, y: ISLAND_LOTS.central_campfire.wy, state: { lit: true } },
  { itemId: 'bench_garden', x: -62, y: 134 },
  { itemId: 'flower_stand', x: 334, y: 140 },
  { itemId: 'picnic_mat', x: -276, y: 178 },
  { itemId: 'star_jar', x: 64, y: 114, state: { stars: 3 } }
];

export const RESIDENT_LOT_IDS = [
  'resident_lot_1',
  'resident_lot_2',
  'resident_lot_3',
  'resident_lot_4'
];

// 风来之国风格三层纪念碑高台城镇街景衔接件布局（72×58 挡土墙、三处 120×68 宽石阶、72×42 临海护栏、72×42 街巷花篱与 38×142 复古路灯电线杆）
// 所有挡土墙/护栏横向按 36/72/120px 精确无缝拼合，完全锁定 TILE_PX=24 网格（-576..+576）；石阶 walkable=true 不阻挡寻路与上下穿行
export const ISLAND_TOWN_SCENERY = [
  // 1) 上层高台挡土墙与 3 处纪念碑宽石阶（y_wall = -36, y_stairs = -28，无缝横跨 x = -576 .. +576）
  { id: 'tw_w_end',     spriteId: 'terrace_wall_corner_l', wx: -558, wy: -36, solid: true },
  { id: 'tw_w_2',       spriteId: 'terrace_wall_stone',    wx: -504, wy: -36, solid: true },
  { id: 'tw_w_1',       spriteId: 'terrace_wall_stone',    wx: -432, wy: -36, solid: true },
  { id: 'stairs_west',  spriteId: 'terrace_stairs_wide',   wx: -336, wy: -28, solid: false, walkable: true, isStairs: true },
  { id: 'tw_m_w_3',     spriteId: 'terrace_wall_stone',    wx: -240, wy: -36, solid: true },
  { id: 'tw_m_w_2',     spriteId: 'terrace_wall_stone',    wx: -168, wy: -36, solid: true },
  { id: 'tw_m_w_1',     spriteId: 'terrace_wall_stone',    wx: -96,  wy: -36, solid: true },
  { id: 'stairs_main',  spriteId: 'terrace_stairs_wide',   wx: 0,    wy: -28, solid: false, walkable: true, isStairs: true },
  { id: 'tw_m_e_1',     spriteId: 'terrace_wall_stone',    wx: 96,   wy: -36, solid: true },
  { id: 'tw_m_e_2',     spriteId: 'terrace_wall_stone',    wx: 168,  wy: -36, solid: true },
  { id: 'tw_m_e_3',     spriteId: 'terrace_wall_stone',    wx: 240,  wy: -36, solid: true },
  { id: 'stairs_east',  spriteId: 'terrace_stairs_wide',   wx: 336,  wy: -28, solid: false, walkable: true, isStairs: true },
  { id: 'tw_e_1',       spriteId: 'terrace_wall_stone',    wx: 432,  wy: -36, solid: true },
  { id: 'tw_e_2',       spriteId: 'terrace_wall_stone',    wx: 504,  wy: -36, solid: true },
  { id: 'tw_e_end',     spriteId: 'terrace_wall_corner_r', wx: 558,  wy: -36, solid: true },

  // 2) 上层街巷花木围栏（串联主屋与东西两翼小屋，形成连续街景）
  { id: 'hedge_u_w',    spriteId: 'alley_hedge_fence',     wx: -456, wy: -152, solid: true },
  { id: 'hedge_u_ml',   spriteId: 'alley_hedge_fence',     wx: -168, wy: -152, solid: true },
  { id: 'hedge_u_mr',   spriteId: 'alley_hedge_fence',     wx: 168,  wy: -152, solid: true },

  // 3) 南部海滨护栏与石堤（wy = +282，在 x = -96 .. +96 处为 188px 宽晴空码头敞开严丝合缝的入口）
  { id: 'rail_w_7',     spriteId: 'waterfront_railing',    wx: -564, wy: 282, solid: true },
  { id: 'rail_w_6',     spriteId: 'waterfront_railing',    wx: -492, wy: 282, solid: true },
  { id: 'rail_w_5',     spriteId: 'waterfront_railing',    wx: -420, wy: 282, solid: true },
  { id: 'rail_w_4',     spriteId: 'waterfront_railing',    wx: -348, wy: 282, solid: true },
  { id: 'rail_w_3',     spriteId: 'waterfront_railing',    wx: -276, wy: 282, solid: true },
  { id: 'rail_w_2',     spriteId: 'waterfront_railing',    wx: -204, wy: 282, solid: true },
  { id: 'rail_w_1',     spriteId: 'waterfront_railing',    wx: -132, wy: 282, solid: true },
  { id: 'rail_e_1',     spriteId: 'waterfront_railing',    wx: 132,  wy: 282, solid: true },
  { id: 'rail_e_2',     spriteId: 'waterfront_railing',    wx: 204,  wy: 282, solid: true },
  { id: 'rail_e_3',     spriteId: 'waterfront_railing',    wx: 276,  wy: 282, solid: true },
  { id: 'rail_e_4',     spriteId: 'waterfront_railing',    wx: 348,  wy: 282, solid: true },
  { id: 'rail_e_5',     spriteId: 'waterfront_railing',    wx: 420,  wy: 282, solid: true },
  { id: 'rail_e_6',     spriteId: 'waterfront_railing',    wx: 492,  wy: 282, solid: true },
  { id: 'rail_e_7',     spriteId: 'waterfront_railing',    wx: 564,  wy: 282, solid: true },

  // 4) 复古小镇木质路灯电线杆（错开建筑窗面、小摊苹果箱与长椅视线，黄昏与夜晚自动点亮暖金街灯并投射点光源）
  { id: 'pole_upper_w', spriteId: 'utility_lantern_pole',  wx: -152, wy: -104, solid: true },
  { id: 'pole_upper_e', spriteId: 'utility_lantern_pole',  wx: 152,  wy: -104, solid: true },
  { id: 'pole_plaza_w', spriteId: 'utility_lantern_pole',  wx: -256, wy: 88,   solid: true },
  { id: 'pole_plaza_e', spriteId: 'utility_lantern_pole',  wx: 332,  wy: 88,   solid: true },
  { id: 'pole_pier_w',  spriteId: 'utility_lantern_pole',  wx: -104, wy: 254,  solid: true },
  { id: 'pole_pier_e',  spriteId: 'utility_lantern_pole',  wx: 104,  wy: 254,  solid: true }
];

// 岛屿三层地表铺装分区：
//   tile 0: 繁密晴日草坪, 1: 花园鹅卵石小径, 2: 橡木码头入口甲板,
//   3: 菜园翻土, 4: 晴日浅水海湾, 5: 风来之国 12×12 棋盘格小镇广场, 6: 上层暖灰岩高台露台
export const ISLAND_SURFACE_ZONES = [
  // 1. Upper North Limestone Terrace (tile == 6: bright elevated stone slabs behind the 58px retaining wall, framed by lush meadow behind!)
  { tile: 6, x0: WD_C - 24, y0: WD_C - 13, x1: WD_C + 23, y1: WD_C - 4 },
  // 2. Central Eastward Checkered Flagstone Town Plaza (tile == 5: calm sandstone & cool-sage square!)
  { tile: 5, x0: WD_C - 13, y0: WD_C - 3,  x1: WD_C + 14, y1: WD_C + 10 },
  // 3. West & East Checkered Waterfront Promenade wings running along the seawall railing (clear of Treehouse & Mushroom House grass groves!)
  { tile: 5, x0: WD_C - 24, y0: WD_C + 8,  x1: WD_C - 14, y1: WD_C + 10 },
  { tile: 5, x0: WD_C + 15, y0: WD_C + 8,  x1: WD_C + 23, y1: WD_C + 10 },
  // 4. Cozy Garden Cobblestone Connectors from West/East Stairs into the surrounding lush meadow groves
  { tile: 1, x0: WD_C - 16, y0: WD_C - 3,  x1: WD_C - 14, y1: WD_C + 1 },
  { tile: 1, x0: WD_C + 15, y0: WD_C + 2,  x1: WD_C + 18, y1: WD_C + 4 },
  // 5. Oak Plank Deck Apron welcoming onto 188px-wide Harbor Dock pier (exact -96..+96 seawall gap!)
  { tile: 2, x0: WD_C - 4,  y0: WD_C + 10, x1: WD_C + 3,  y1: WD_C + 10 },
  // 6. Tilled Soil Garden Patch (6 plots on sunlit west meadow right below West Stairs)
  { tile: 3, x0: WD_C - 16, y0: WD_C + 2,  x1: WD_C - 14, y1: WD_C + 3 },
  // 7. Sparkling Sunlit Shoreline Water along the south seawall embankment (shader tile == 4)
  { tile: 4, x0: WD_C - 28, y0: WD_C + 11, x1: WD_C + 28, y1: WD_C + 22 }
];

// 错落框景树林（环抱上层高台北缘、西侧橡树林与东侧花径，严禁遮挡门廊、石阶、招牌或海景）
export const ISLAND_TREES_LAYOUT = [
  { type: 'tree',  tx: WD_C - 27, ty: WD_C - 16 },
  { type: 'tree',  tx: WD_C - 9,  ty: WD_C - 18 },
  { type: 'tree',  tx: WD_C + 7,  ty: WD_C - 18 },
  { type: 'tree',  tx: WD_C + 25, ty: WD_C - 15 },
  { type: 'apple', tx: WD_C - 26, ty: WD_C - 6 },
  { type: 'apple', tx: WD_C + 25, ty: WD_C - 3 },
  { type: 'pine',  tx: WD_C - 28, ty: WD_C + 5 },
  { type: 'pine',  tx: WD_C + 26, ty: WD_C + 5 }
];

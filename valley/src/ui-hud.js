// Mai Valley · 动森克制极简绘本 HUD 交互层 (ui-hud.js)
// 设计原则：99% 纯净视口、极简克制操作、零数值条与任务催促、零系统 Emoji、零纯黑（统一 #422A2D 暖褐描边）。
// 兼容 valley/tools/bundle_single_html.py 单文件 IIFE 打包：全部私有辅助符号统一以 `ui` 为前缀。

import {
  FURNITURE_CATALOG,
  FURNITURE_CATEGORIES,
  FURNITURE_LIST,
  WALL_FLOOR_THEMES,
  WALLPAPER_THEMES,
  FLOOR_THEMES,
  furnitureToDataUrl,
  wallFloorToDataUrl
} from './sprites-furniture.js';

import {
  ITEMS_CATALOG,
  CROP_LIST,
  RECIPES_CATALOG,
  canCraftRecipe,
  itemToDataUrl
} from './sprites-items.js';

import {
  GRID_CONTAINER_SPECS,
  ITEM_GRID_SIZES,
  getGridItemMeta,
  getGridFootprint,
  canPlaceInGrid,
  canContainerAcceptItem
} from './grid-inventory.js';

import {
  TRAITS_DEFS,
  HOUSE_TYPES,
  RESIDENT_PRESETS
} from './world-data.js';

import { CONNECTION_STATE_LABELS } from './agent-brain.js';

// 保留导出以维持外部引用兼容（动森克制模式不在画面上渲染任何任务引导横幅）
export const ONBOARDING_STEPS = [
  { step: 0, title: '原野小筑', desc: '', ctaLabel: '进入', iconKind: 'furniture', iconId: 'mailbox_home' },
  { step: 1, title: '新伙伴', desc: '', ctaLabel: '欢迎', iconKind: 'item', iconId: 'gift_star_brooch' },
  { step: 2, title: '晴空码头', desc: '', ctaLabel: '迎接', iconKind: 'item', iconId: 'letter_arrival' },
  { step: 3, title: '自由陪伴', desc: '', ctaLabel: '放手', iconKind: 'furniture', iconId: 'campfire_stone' },
  { step: 4, title: '摆把木椅', desc: '', ctaLabel: '布置', iconKind: 'furniture', iconId: 'chair_wood' },
  { step: 5, title: '安静专注', desc: '', ctaLabel: '专注', iconKind: 'furniture', iconId: 'hourglass_wood' },
  { step: 6, title: '岛上小摊', desc: '', ctaLabel: '小摊', iconKind: 'furniture', iconId: 'lamp_banker' },
  { step: 7, title: '夜晚日记', desc: '', ctaLabel: '日记', iconKind: 'item', iconId: 'keepsake_polaroid' }
];

const uiStyleTagId = 'mv-valley-hud-styles';

const uiDecoShortLabels = {
  seating: '坐具',
  beds: '睡具',
  tables: '桌台',
  storage: '收纳',
  lighting: '灯火',
  focus: '计时',
  sound: '声音',
  tea: '茶点',
  decor: '绿植',
  display: '回忆',
  outdoor: '庭院'
};

// =========================================================================
// 1. 内部工具与零 Emoji 图标渲染（全部 `ui` 前缀）
// =========================================================================
function uiEsc(str) {
  return String(str === undefined || str === null ? '' : str)
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;');
}

function uiSvg(name, size) {
  const s = size || 14;
  const common = `width="${s}" height="${s}" viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"`;
  if (name === 'nook_leaf') {
    return `<svg width="${s}" height="${s}" viewBox="0 0 20 20" fill="none" aria-hidden="true">
      <path d="M4.2 15.6C4.7 8.4 9.2 4.2 16.4 3.6c-.5 7.2-4.8 11.6-12.2 12Z" fill="#77ae61" stroke="#422a2d" stroke-width="1.65" stroke-linejoin="round"/>
      <path d="M3.4 16.6L11.2 8.8" stroke="#422a2d" stroke-width="1.55" stroke-linecap="round"/>
      <circle cx="12.6" cy="7.4" r="1.15" fill="#fbf5e8"/>
    </svg>`;
  }
  if (name === 'gear') {
    return `<svg ${common}><circle cx="8" cy="8" r="2.5"/><path d="M8 1.9v1.6M8 12.5v1.6M1.9 8h1.6M12.5 8h1.6M3.7 3.7l1.1 1.1M11.2 11.2l1.1 1.1M12.3 3.7l-1.1 1.1M4.8 11.2l-1.1 1.1"/></svg>`;
  }
  if (name === 'terminal') {
    return `<svg ${common}><rect x="2" y="2.6" width="12" height="10.8" rx="2"/><path d="M5 6.5l2.1 1.7L5 10M8.6 10h2.6"/></svg>`;
  }
  if (name === 'hand') {
    return `<svg ${common}><path d="M5 9.2V4.6a1 1 0 0 1 2 0v3.1M7 7.6V3.7a1 1 0 0 1 2 0v4M9 7.8V4.7a1 1 0 0 1 2 0v4.5c0 2.6-1.4 4.3-3.5 4.3H6.8C4.8 13.5 3.6 12 3.3 10l-.5-2.1a1 1 0 0 1 1.9-.5L5 9.2"/></svg>`;
  }
  if (name === 'heart') {
    return `<svg width="${s}" height="${s}" viewBox="0 0 16 16" fill="currentColor" stroke="none" aria-hidden="true"><path d="M8 13.6C4 10.7 2 8.6 2 6.1A3.1 3.1 0 0 1 8 4.6a3.1 3.1 0 0 1 6 1.5c0 2.5-2 4.6-6 7.5Z"/></svg>`;
  }
  if (name === 'star') {
    return `<svg width="${s}" height="${s}" viewBox="0 0 16 16" fill="currentColor" stroke="none" aria-hidden="true"><path d="M8 1.7l1.8 3.9 4.2.5-3.1 2.9.8 4.2L8 11.1 4.3 13.2l.8-4.2L2 6.1l4.2-.5Z"/></svg>`;
  }
  if (name === 'close') {
    return `<svg ${common}><path d="M4.2 4.2l7.6 7.6M11.8 4.2l-7.6 7.6"/></svg>`;
  }
  if (name === 'back') {
    return `<svg ${common}><path d="M10.2 3.6L5.6 8l4.6 4.4"/></svg>`;
  }
  if (name === 'send') {
    return `<svg ${common}><path d="M2.6 8h10.4M9.4 4.4L13 8l-3.6 3.6"/></svg>`;
  }
  if (name === 'book') {
    return `<svg ${common}><path d="M2.6 3.6h4A2.2 2.2 0 0 1 8.8 5.8v7.1a1.7 1.7 0 0 0-1.7-1.4H2.6V3.6Z"/><path d="M13.4 3.6h-4A2.2 2.2 0 0 0 7.2 5.8v7.1a1.7 1.7 0 0 1 1.7-1.4h4.5V3.6Z"/></svg>`;
  }
  if (name === 'home') {
    return `<svg ${common}><path d="M2.6 7.6L8 3l5.4 4.6M4.2 6.8v6h7.6v-6"/><path d="M6.8 12.8V9.5h2.4v3.3"/></svg>`;
  }
  if (name === 'sparkle') {
    return `<svg ${common}><path d="M8 2.2l1.2 4.6L13.8 8l-4.6 1.2L8 13.8 6.8 9.2 2.2 8l4.6-1.2Z"/></svg>`;
  }
  if (name === 'mail') {
    return `<svg ${common}><rect x="2" y="3.5" width="12" height="9" rx="1.6"/><path d="M2.6 4.4L8 8.6l5.4-4.2"/></svg>`;
  }
  if (name === 'camera') {
    return `<svg ${common}><rect x="2" y="4.5" width="12" height="8.5" rx="1.8"/><path d="M5.5 4.5l1-1.6h3l1 1.6"/><circle cx="8" cy="8.8" r="2.2"/></svg>`;
  }
  if (name === 'leaf') {
    return `<svg ${common}><path d="M3.2 12.8C3.6 6.8 7.4 3.4 13 3c-.4 5.6-3.8 9.4-9.8 9.8Z"/><path d="M3.5 12.5l5.4-5.4"/></svg>`;
  }
  return `<svg ${common}><circle cx="8" cy="8" r="3.8"/></svg>`;
}

function uiFurnImg(itemId, scale, stateOpts, cls) {
  const url = furnitureToDataUrl(itemId, scale || 2, stateOpts);
  const alt = uiEsc((FURNITURE_CATALOG[itemId] && FURNITURE_CATALOG[itemId].name) || itemId);
  if (!url) return `<span class="mv-px-fallback">${uiSvg('home', 16)}</span>`;
  return `<img class="mv-px-img ${cls || ''}" src="${url}" alt="${alt}" draggable="false" />`;
}

function uiItemImg(itemId, scale, cls) {
  const url = itemToDataUrl(itemId, scale || 2);
  const alt = uiEsc((ITEMS_CATALOG[itemId] && ITEMS_CATALOG[itemId].name) || itemId);
  if (!url) return `<span class="mv-px-fallback">${uiSvg('sparkle', 14)}</span>`;
  return `<img class="mv-px-img ${cls || ''}" src="${url}" alt="${alt}" draggable="false" />`;
}

function uiThemeSwatchImg(themeId, w, h) {
  const url = wallFloorToDataUrl(themeId, w || 54, h || 38);
  const name = uiEsc((WALL_FLOOR_THEMES[themeId] && WALL_FLOOR_THEMES[themeId].name) || themeId);
  if (!url) return `<span class="mv-theme-fallback"></span>`;
  return `<img class="mv-px-img mv-theme-img" src="${url}" alt="${name}" draggable="false" />`;
}

function uiGetPortraitUrl(res) {
  if (!res || typeof res !== 'object') return '';
  return res.portraitUrl || res.avatarUrl || res.avatarDataUrl || res.iconDataUrl || res.previewDataUrl || '';
}

function uiResidentPortraitHtml(res) {
  const portraitSrc = uiGetPortraitUrl(res);
  if (portraitSrc) {
    return `<img class="mv-px-img mv-portrait-img" src="${uiEsc(portraitSrc)}" alt="${uiEsc((res && res.name) || '')}" draggable="false" />`;
  }
  const paletteMap = {
    marina: ['#aa8cc6', '#f8d56b'],
    asya:   ['#d86e68', '#f3e8d8'],
    clover: ['#6ea258', '#f09886'],
    whale:  ['#7ba4d6', '#d9f0ff']
  };
  const cols = paletteMap[res && res.id] || ['#c99862', '#faf4e6'];
  const ch = uiEsc(((res && (res.shortLabel || res.name)) || '?').slice(0, 1));
  return `<span class="mv-portrait-monogram" style="background:${cols[0]};color:${cols[1]};">${ch}</span>`;
}

function uiConnBadgeClass(state) {
  if (state === 'ready') return 'is-ready';
  if (state === 'connecting' || state === 'reconnecting') return 'is-warn';
  if (state === 'login_required' || state === 'rejected') return 'is-err';
  return 'is-rule';
}

function uiWeatherDotStyle(weather, periodLabel) {
  if (weather === 'rain' || weather === 'light_rain') {
    return 'background:#7ab7de;box-shadow:0 0 8px rgba(122, 183, 222, 0.75);';
  }
  if (weather === 'rainbow') {
    return 'background:linear-gradient(135deg,#f39a8c,#f6d268,#8ec47a,#7eb8e0);box-shadow:0 0 8px rgba(246, 210, 104, 0.8);';
  }
  if (weather === 'meteor_shower' || periodLabel === '夜晚') {
    return 'background:#c7b4f0;box-shadow:0 0 8px rgba(199, 180, 240, 0.78);';
  }
  return 'background:#f7cf6a;box-shadow:0 0 8px rgba(247, 207, 106, 0.75);';
}

function uiBuildDefaultSnapshot() {
  const presets = Object.values(RESIDENT_PRESETS).slice(0, 2);
  return {
    clock: { formattedTime: '09:30', periodLabel: '上午', dateKey: '2026-05-12', timeSpeed: 1 },
    weather: 'sunny',
    lightingPreset: -1,
    sceneMode: 'outdoor',
    activeRoom: {
      spaceId: 'main_house',
      houseType: 'main_house',
      level: 1,
      ownerId: null,
      wallpaper: 'wall_cream_floral',
      floor: 'floor_honey_oak',
      furniture: []
    },
    controlMode: 'takeover',
    activeResidentId: presets[0].id,
    residents: presets.map((p, idx) => ({
      id: p.id,
      name: p.name,
      shortLabel: p.shortLabel,
      traits: p.traits.slice(),
      mood: 86 - idx * 4,
      energy: 82,
      affinity: 38 + idx * 10,
      stars: 4 + idx,
      houseType: p.defaultHouseType,
      houseLotId: 'resident_lot_' + (idx + 1),
      currentActivity: idx === 0 ? '在书桌旁安静翻书' : '在篝火边闻着果茶香',
      sleeping: false,
      inventory: { flower_lavender: 1, crop_strawberry: 2, fruit_berry: 1, tea_chamomile: 1, gift_feather_bookmark: 1 },
      bag: ['tea_chamomile', 'flower_lavender'],
      diary: [
        { dateKey: '2026-05-11', mood: '晴朗', text: '阳光洒在木地板上暖洋洋的，和大家一起喝了花茶。' }
      ],
      chatLog: [
        { from: p.shortLabel, text: p.catchphrases[0], time: '09:20' }
      ],
      giftsReceived: []
    })),
    relationships: {},
    starJar: { stars: 7, earnedToday: 3, dailyCap: 8 },
    focusSession: {
      active: false,
      residentId: presets[0].id,
      plannedMinutes: 25,
      elapsedMinutes: 0,
      progress: 0,
      timerFurnitureKind: 'hourglass_wood',
      onBreak: false,
      ambiencePreset: 'breeze'
    },
    shop: {
      dateKey: '2026-05-12',
      suggestedItemId: null,
      items: [
        { slot: 0, kind: 'furniture', itemId: 'lamp_banker', name: '绿罩台灯', starCost: 4, favTraits: ['爱读书'], sold: false },
        { slot: 1, kind: 'furniture', itemId: 'music_box', name: '星光八音盒', starCost: 5, favTraits: ['浪漫'], sold: false },
        { slot: 2, kind: 'furniture', itemId: 'kettle_copper', name: '铜茶壶', starCost: 5, favTraits: ['怕冷'], sold: false },
        { slot: 3, kind: 'seed', itemId: 'crop_strawberry', cropId: 'strawberry', name: '草莓种子', starCost: 2, favTraits: ['贪吃'], sold: false },
        { slot: 4, kind: 'gift', itemId: 'gift_blue_teacup', name: '蓝色茶杯', starCost: 4, favTraits: ['整洁'], sold: false },
        { slot: 5, kind: 'wallpaper', itemId: 'wall_sage_wainscot', name: '鼠尾草墙', starCost: 4, favTraits: ['爱读书'], sold: false }
      ]
    },
    mailbox: { unread: false, letters: [] },
    gardenPlots: [
      { id: 'plot_0', cropId: 'strawberry', stage: 3, watered: true },
      { id: 'plot_1', cropId: 'mint', stage: 2, watered: true },
      { id: 'plot_2', cropId: null, stage: 0, watered: false },
      { id: 'plot_3', cropId: 'chamomile', stage: 1, watered: false },
      { id: 'plot_4', cropId: null, stage: 0, watered: false },
      { id: 'plot_5', cropId: null, stage: 0, watered: false }
    ],
    islandInventory: {
      crop_mint: 2, flower_clover: 2, crop_strawberry: 2, fruit_berry: 2,
      gift_blue_teacup: 1, tea_berry: 1, snack_strawberry_cake: 1
    },
    photoWall: [],
    mainHouse: { level: 1, colorScheme: 'main_house_classic', upgradeCost: 18 },
    onboarding: { active: false, completed: true, step: 0 },
    settings: { hd2dQuality: 2, pixelScale: 2, audioEnabled: true, windMix: 0.48, rainMix: 0, fireMix: 0.48, timeSpeed: 1 },
    brainConfigs: {},
    connectionStatuses: {},
    telemetry: { lastSnapshot: null, pendingEvents: {}, lastRawReply: null, lastValidation: null, budgets: {}, connections: {} },
    placementMode: { active: false, itemId: null },
    overheadBubbles: []
  };
}

// =========================================================================
// 2. 动森克制极简样式注入 (ensureValleyUiStyles)
// =========================================================================
export function ensureValleyUiStyles() {
  if (typeof document === 'undefined') return;
  const prev = document.getElementById(uiStyleTagId);
  if (prev) prev.remove();
  const style = document.createElement('style');
  style.id = uiStyleTagId;
  style.textContent = `
    .mv-hud-root {
      position: fixed;
      inset: 0;
      pointer-events: none;
      z-index: 40;
      font-family: "PingFang SC", "Hiragino Sans GB", "Microsoft YaHei", system-ui, -apple-system, sans-serif;
      color: #422a2d;
      user-select: none;
      -webkit-font-smoothing: antialiased;
    }
    .mv-hud-root *, .mv-hud-root *::before, .mv-hud-root *::after {
      box-sizing: border-box;
    }
    .mv-px-img {
      image-rendering: pixelated;
      image-rendering: crisp-edges;
      display: block;
      flex-shrink: 0;
    }
    .mv-px-fallback {
      display: inline-flex;
      align-items: center;
      justify-content: center;
      color: #6b4b3e;
    }
    .mv-portrait-img {
      width: 100%;
      height: 100%;
      object-fit: contain;
    }
    .mv-portrait-monogram {
      width: 100%;
      height: 100%;
      border-radius: inherit;
      display: flex;
      align-items: center;
      justify-content: center;
      font-size: 15px;
      font-weight: 800;
    }

    /* ==============================================================
       DEFAULT VIEWPORT: 99% Pure Island (Only Bottom-Left Clock + Bottom-Right 40x40 Pocket)
       ============================================================== */
    .mv-clock-corner {
      position: absolute;
      left: 20px;
      bottom: 18px;
      display: inline-flex;
      align-items: center;
      gap: 7px;
      pointer-events: none;
      z-index: 36;
      transition: opacity 0.25s ease;
    }
    .mv-clock-dot {
      width: 8px;
      height: 8px;
      border-radius: 50%;
      border: 1px solid rgba(66, 42, 45, 0.35);
      flex-shrink: 0;
    }
    .mv-clock-time {
      font-size: 19px;
      font-weight: 700;
      letter-spacing: 0.04em;
      font-variant-numeric: tabular-nums;
      color: rgba(255, 250, 238, 0.94);
      text-shadow: 0 1px 4px rgba(66, 42, 45, 0.62), 0 0 1px rgba(66, 42, 45, 0.78);
      line-height: 1;
    }

    /* Subtle Indoor-Only Exit Pill */
    .mv-indoor-exit {
      position: absolute;
      left: 20px;
      bottom: 50px;
      z-index: 38;
      pointer-events: auto;
    }

    /* Single Bottom-Right 40x40 NookPhone Pocket Icon Button (Zero Text Label) */
    .mv-pocket-anchor {
      position: absolute;
      right: 20px;
      bottom: 18px;
      z-index: 48;
      pointer-events: auto;
      transition: opacity 0.22s ease, transform 0.22s ease;
    }
    .mv-hud-root.is-focus-quiet .mv-pocket-anchor,
    .mv-hud-root.is-deco-open .mv-pocket-anchor,
    .mv-hud-root.is-deco-open .mv-clock-corner,
    .mv-hud-root.is-deco-open .mv-indoor-exit {
      opacity: 0;
      pointer-events: none;
      transform: translateY(6px);
    }
    .mv-pocket-fab {
      position: relative;
      width: 40px;
      height: 40px;
      padding: 0;
      border-radius: 13px;
      border: 1.8px solid rgba(66, 42, 45, 0.84);
      background: rgba(252, 247, 236, 0.94);
      color: #422a2d;
      box-shadow: 0 2px 0 rgba(66, 42, 45, 0.28), 0 6px 16px rgba(66, 42, 45, 0.18);
      display: flex;
      align-items: center;
      justify-content: center;
      cursor: pointer;
      transition: transform 0.14s cubic-bezier(0.22, 1.25, 0.36, 1), background 0.14s ease, box-shadow 0.14s ease;
    }
    .mv-pocket-fab:hover {
      background: #fffcf5;
      transform: translateY(-1.5px);
      box-shadow: 0 3px 0 rgba(66, 42, 45, 0.32), 0 8px 18px rgba(66, 42, 45, 0.22);
    }
    .mv-pocket-fab:active {
      transform: translateY(1px);
      box-shadow: 0 1px 0 rgba(66, 42, 45, 0.28);
    }
    .mv-pocket-fab.is-open {
      background: #422a2d;
      color: #faf4e6;
    }
    .mv-unread-pip {
      position: absolute;
      top: -2px;
      right: -2px;
      width: 9px;
      height: 9px;
      border-radius: 50%;
      background: #dc746c;
      border: 1.5px solid #fcf7ec;
    }

    /* Transparent Click-Outside Catcher When Pocket Popup Is Open */
    .mv-pocket-scrim {
      position: absolute;
      inset: 0;
      display: none;
      pointer-events: auto;
      z-index: 46;
      background: transparent;
    }
    .mv-pocket-scrim.is-open {
      display: block;
    }

    /* Compact 3x2 Animal Crossing Pocket Grid */
    .mv-pocket-menu {
      position: absolute;
      right: 20px;
      bottom: 68px;
      width: 214px;
      padding: 11px;
      border-radius: 20px;
      background: rgba(252, 247, 236, 0.97);
      border: 2px solid #422a2d;
      box-shadow: 0 4px 0 rgba(66, 42, 45, 0.22), 0 12px 28px rgba(66, 42, 45, 0.2);
      display: none;
      flex-direction: column;
      gap: 8px;
      pointer-events: auto;
      z-index: 49;
      transform-origin: bottom right;
      animation: mv-pop-in 0.16s cubic-bezier(0.22, 1.22, 0.36, 1) both;
    }
    .mv-pocket-menu.is-open {
      display: flex;
    }
    .mv-pocket-grid {
      display: grid;
      grid-template-columns: repeat(3, 1fr);
      gap: 7px;
    }
    .mv-pocket-tile {
      position: relative;
      display: flex;
      flex-direction: column;
      align-items: center;
      justify-content: center;
      gap: 4px;
      height: 60px;
      padding: 6px 4px;
      border-radius: 14px;
      border: 1.5px solid #dcc9ad;
      background: #fffcf5;
      color: #422a2d;
      cursor: pointer;
      transition: transform 0.12s ease, border-color 0.12s ease, background 0.12s ease;
    }
    .mv-pocket-tile:hover {
      border-color: #422a2d;
      background: #fff5de;
      transform: translateY(-1px);
    }
    .mv-pocket-tile:active {
      transform: translateY(0.5px);
    }
    .mv-pocket-tile-icon {
      width: 26px;
      height: 26px;
      display: flex;
      align-items: center;
      justify-content: center;
      border-radius: 8px;
      overflow: hidden;
    }
    .mv-pocket-tile-icon .mv-px-img {
      max-width: 24px;
      max-height: 24px;
      object-fit: contain;
    }
    .mv-pocket-tile-label {
      font-size: 11px;
      font-weight: 700;
      line-height: 1;
      letter-spacing: 0.02em;
      color: #422a2d;
    }
    .mv-pocket-mail-bar {
      display: flex;
      align-items: center;
      justify-content: center;
      gap: 6px;
      padding: 5px 10px;
      border-radius: 11px;
      border: 1.5px solid #e2b8ac;
      background: #fff4f0;
      color: #8c3f39;
      font-size: 11px;
      font-weight: 700;
      cursor: pointer;
    }
    .mv-pocket-mail-bar:hover {
      border-color: #dc746c;
    }

    /* Whisper-Quiet Focus Corner Pill (Hover-Revealed During Focus Mode) */
    .mv-focus-quiet-pill {
      position: absolute;
      right: 20px;
      bottom: 18px;
      display: none;
      align-items: center;
      gap: 7px;
      padding: 5px 8px 5px 10px;
      border-radius: 999px;
      background: rgba(252, 247, 236, 0.88);
      border: 1.6px solid rgba(66, 42, 45, 0.72);
      box-shadow: 0 3px 12px rgba(66, 42, 45, 0.16);
      pointer-events: auto;
      z-index: 48;
      opacity: 0.26;
      transition: opacity 0.24s ease;
    }
    .mv-hud-root.is-focus-quiet .mv-focus-quiet-pill {
      display: inline-flex;
    }
    .mv-focus-quiet-pill:hover,
    .mv-focus-quiet-pill:focus-within {
      opacity: 0.98;
    }
    .mv-focus-quiet-pill .mv-px-img {
      width: 18px;
      height: 18px;
      object-fit: contain;
    }

    /* Placement Mode Minimal Top Pill */
    .mv-place-banner {
      position: absolute;
      top: 16px;
      left: 50%;
      transform: translateX(-50%);
      display: none;
      align-items: center;
      gap: 8px;
      padding: 5px 8px 5px 12px;
      border-radius: 999px;
      background: rgba(252, 247, 236, 0.96);
      border: 1.8px solid #422a2d;
      box-shadow: 0 3px 0 rgba(66, 42, 45, 0.2), 0 8px 20px rgba(66, 42, 45, 0.16);
      font-size: 12px;
      font-weight: 700;
      pointer-events: auto;
      z-index: 56;
    }
    .mv-place-banner.is-open { display: inline-flex; }
    .mv-place-banner .mv-px-img { width: 20px; height: 20px; object-fit: contain; }

    /* Shared Minimal Tactile Pills & Close Button */
    .mv-pill {
      display: inline-flex;
      align-items: center;
      justify-content: center;
      gap: 5px;
      padding: 6px 12px;
      border-radius: 999px;
      border: 1.6px solid #c9b394;
      background: #fffcf5;
      color: #422a2d;
      font-size: 12px;
      font-weight: 700;
      line-height: 1;
      cursor: pointer;
      white-space: nowrap;
      transition: transform 0.12s ease, background 0.12s ease, border-color 0.12s ease;
    }
    .mv-pill:hover {
      border-color: #422a2d;
      background: #fff6e1;
      transform: translateY(-0.5px);
    }
    .mv-pill:active { transform: translateY(0.5px); }
    .mv-pill:disabled { opacity: 0.45; cursor: not-allowed; transform: none; }
    .mv-pill .mv-px-img { width: 15px; height: 15px; object-fit: contain; }
    .mv-pill.is-sage {
      background: #6fa45d;
      border-color: #422a2d;
      color: #fffdf7;
    }
    .mv-pill.is-sage:hover { background: #5e924c; }
    .mv-pill.is-gold {
      background: #efc25a;
      border-color: #422a2d;
      color: #422a2d;
    }
    .mv-pill.is-gold:hover { background: #e8b443; }
    .mv-pill.is-coral {
      background: #dc746c;
      border-color: #422a2d;
      color: #fffdf7;
    }
    .mv-pill.is-coral:hover { background: #ce6158; }
    .mv-pill.is-glass {
      background: rgba(252, 247, 236, 0.88);
      border-color: rgba(66, 42, 45, 0.72);
      box-shadow: 0 2px 8px rgba(66, 42, 45, 0.16);
    }

    .mv-close-x {
      width: 26px;
      height: 26px;
      border-radius: 50%;
      border: 1.5px solid #ccb699;
      background: #fffaf0;
      color: #5c3f34;
      display: inline-flex;
      align-items: center;
      justify-content: center;
      cursor: pointer;
      padding: 0;
      flex-shrink: 0;
      transition: background 0.12s ease, border-color 0.12s ease;
    }
    .mv-close-x:hover {
      background: #dc746c;
      border-color: #422a2d;
      color: #fffdf7;
    }
    .mv-icon-mini {
      width: 26px;
      height: 26px;
      border-radius: 50%;
      border: 1.5px solid #ccb699;
      background: #fffaf0;
      color: #6b4b3d;
      display: inline-flex;
      align-items: center;
      justify-content: center;
      cursor: pointer;
      padding: 0;
      flex-shrink: 0;
    }
    .mv-icon-mini:hover {
      border-color: #422a2d;
      background: #fff3d6;
      color: #422a2d;
    }

    /* ==============================================================
       MINIMAL TITLE SCREEN (Live Town Behind Soft Title + Single Tap Prompt)
       ============================================================== */
    .mv-title-overlay {
      position: absolute;
      inset: 0;
      display: none;
      flex-direction: column;
      align-items: center;
      justify-content: space-between;
      padding: 15vh 24px 13vh;
      background: linear-gradient(180deg, rgba(66, 42, 45, 0.12) 0%, rgba(66, 42, 45, 0.02) 48%, rgba(66, 42, 45, 0.24) 100%);
      pointer-events: auto;
      cursor: pointer;
      z-index: 80;
    }
    .mv-title-overlay.is-open { display: flex; }
    .mv-title-emblem {
      display: flex;
      flex-direction: column;
      align-items: center;
      gap: 8px;
      pointer-events: none;
    }
    .mv-title-wordmark {
      margin: 0;
      font-size: clamp(36px, 5.4vw, 52px);
      font-weight: 900;
      letter-spacing: 0.16em;
      padding-left: 0.16em;
      color: #fffaf0;
      text-shadow:
        -1.5px -1.5px 0 #422a2d,
         1.5px -1.5px 0 #422a2d,
        -1.5px  1.5px 0 #422a2d,
         1.5px  1.5px 0 #422a2d,
         0 4px 0 #422a2d,
         0 10px 26px rgba(66, 42, 45, 0.48);
    }
    .mv-title-tap {
      padding: 9px 24px;
      border-radius: 999px;
      background: rgba(252, 247, 236, 0.88);
      border: 1.8px solid rgba(66, 42, 45, 0.78);
      box-shadow: 0 3px 0 rgba(66, 42, 45, 0.24), 0 8px 22px rgba(66, 42, 45, 0.2);
      color: #422a2d;
      font-size: 13.5px;
      font-weight: 800;
      letter-spacing: 0.12em;
      padding-left: calc(24px + 0.12em);
      pointer-events: none;
      animation: mv-gentle-pulse 2.4s ease-in-out infinite;
    }
    .mv-title-corner {
      position: absolute;
      right: 18px;
      bottom: 16px;
      display: flex;
      flex-direction: column;
      align-items: flex-end;
      gap: 6px;
      cursor: default;
    }
    .mv-title-corner-toggle {
      border: none;
      background: transparent;
      color: rgba(255, 250, 238, 0.72);
      text-shadow: 0 1px 3px rgba(66, 42, 45, 0.65);
      font-size: 11px;
      font-weight: 600;
      cursor: pointer;
      padding: 4px 6px;
    }
    .mv-title-corner-toggle:hover {
      color: #fffaf0;
    }
    .mv-title-presets {
      display: flex;
      align-items: center;
      gap: 5px;
      padding: 5px 8px;
      border-radius: 999px;
      background: rgba(252, 247, 236, 0.94);
      border: 1.5px solid rgba(66, 42, 45, 0.76);
      box-shadow: 0 4px 14px rgba(66, 42, 45, 0.22);
    }
    .mv-title-preset-btn {
      border: none;
      background: transparent;
      color: #422a2d;
      font-size: 11px;
      font-weight: 700;
      padding: 3px 7px;
      border-radius: 999px;
      cursor: pointer;
    }
    .mv-title-preset-btn:hover {
      background: #efe3cb;
    }
    @keyframes mv-gentle-pulse {
      0%, 100% { opacity: 0.96; transform: translateY(0); }
      50% { opacity: 0.62; transform: translateY(-2px); }
    }

    /* ==============================================================
       MODAL BACKDROP & COMPACT STORYBOOK CARDS
       ============================================================== */
    .mv-modal-backdrop {
      position: absolute;
      inset: 0;
      background: rgba(66, 42, 45, 0.16);
      display: none;
      align-items: center;
      justify-content: center;
      padding: 18px;
      pointer-events: auto;
      z-index: 70;
    }
    .mv-modal-backdrop.is-open { display: flex; }
    .mv-modal-backdrop.is-anchored {
      display: block;
      background: rgba(66, 42, 45, 0.08);
      padding: 0;
    }

    .mv-card {
      width: min(92vw, 376px);
      max-height: min(84vh, 560px);
      background: rgba(252, 247, 236, 0.98);
      border: 2px solid #422a2d;
      border-radius: 22px;
      box-shadow: 0 4px 0 rgba(66, 42, 45, 0.22), 0 14px 34px rgba(66, 42, 45, 0.22);
      display: flex;
      flex-direction: column;
      overflow: hidden;
    }
    .mv-card.is-entering {
      animation: mv-pop-in 0.16s cubic-bezier(0.22, 1.2, 0.36, 1) both;
    }
    .mv-card.is-wide { width: min(92vw, 440px); }
    .mv-card.is-tiny { width: min(90vw, 304px); }
    .mv-card-anchored {
      position: absolute;
      width: min(92vw, 352px);
    }

    .mv-card-head {
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 8px;
      padding: 12px 14px 10px;
      border-bottom: 1.5px solid #e7d8be;
    }
    .mv-card-head.is-awning {
      background: repeating-linear-gradient(90deg, #fae8d6 0 14px, #f6d5c8 14px 28px);
      border-bottom-color: #d7b298;
    }
    .mv-card-title {
      display: flex;
      align-items: center;
      gap: 7px;
      font-size: 14px;
      font-weight: 800;
      color: #422a2d;
    }
    .mv-card-title .mv-px-img { width: 20px; height: 20px; object-fit: contain; }
    .mv-card-body {
      padding: 13px 15px 15px;
      overflow-y: auto;
      display: flex;
      flex-direction: column;
      gap: 11px;
    }

    /* ==============================================================
       TACTILE IN-WORLD RESIDENT POPOVER (No Stat Bars, No 12-Card Wall)
       ============================================================== */
    .mv-res-pop {
      width: min(92vw, 352px);
      padding: 14px 15px 15px;
      gap: 11px;
    }
    .mv-res-head {
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 8px;
    }
    .mv-res-id {
      display: flex;
      align-items: center;
      gap: 10px;
      min-width: 0;
    }
    .mv-res-avatar {
      width: 44px;
      height: 44px;
      border-radius: 14px;
      background: #fffdf8;
      border: 1.8px solid #422a2d;
      display: flex;
      align-items: center;
      justify-content: center;
      overflow: hidden;
      flex-shrink: 0;
    }
    .mv-res-name-block {
      display: flex;
      flex-direction: column;
      gap: 4px;
      min-width: 0;
    }
    .mv-res-name {
      font-size: 15px;
      font-weight: 900;
      color: #422a2d;
      line-height: 1.1;
    }
    .mv-res-traits {
      display: flex;
      align-items: center;
      gap: 4px;
      flex-wrap: wrap;
    }
    .mv-trait-pill {
      padding: 1px 7px;
      border-radius: 999px;
      font-size: 10.5px;
      font-weight: 700;
      color: #fffdf8;
      line-height: 1.4;
    }
    .mv-res-head-right {
      display: flex;
      align-items: center;
      gap: 5px;
      flex-shrink: 0;
    }
    .mv-mini-switchers {
      display: flex;
      align-items: center;
      gap: 3px;
      margin-right: 2px;
    }
    .mv-mini-avatar-btn {
      width: 24px;
      height: 24px;
      padding: 1px;
      border-radius: 50%;
      border: 1.5px solid #cbb495;
      background: #fffdf7;
      cursor: pointer;
      overflow: hidden;
      opacity: 0.72;
      transition: transform 0.12s ease, opacity 0.12s ease, border-color 0.12s ease;
    }
    .mv-mini-avatar-btn:hover {
      opacity: 1;
      border-color: #422a2d;
      transform: scale(1.06);
    }

    /* Warm One-Line Thought / Latest Speech Bubble */
    .mv-res-speech {
      position: relative;
      padding: 9px 12px;
      border-radius: 14px;
      background: #fffdf8;
      border: 1.5px solid #e2d2b7;
      font-size: 12.5px;
      font-weight: 600;
      line-height: 1.48;
      color: #4c3330;
      display: -webkit-box;
      -webkit-line-clamp: 2;
      -webkit-box-orient: vertical;
      overflow: hidden;
    }

    /* Single-Line Chat Input Pill */
    .mv-chat-pill {
      display: flex;
      align-items: center;
      gap: 4px;
      padding: 3px 4px 3px 12px;
      border-radius: 999px;
      background: #fffdf8;
      border: 1.6px solid #c9b190;
      transition: border-color 0.14s ease;
    }
    .mv-chat-pill:focus-within {
      border-color: #6fa45d;
    }
    .mv-chat-pill input {
      flex: 1;
      min-width: 0;
      border: none;
      background: transparent;
      color: #422a2d;
      font-size: 12.5px;
      font-weight: 600;
      outline: none;
      padding: 4px 0;
    }
    .mv-chat-pill input::placeholder {
      color: #9e816b;
      font-weight: 500;
    }
    .mv-chat-send {
      width: 26px;
      height: 26px;
      border-radius: 50%;
      border: none;
      background: #6fa45d;
      color: #fffdf7;
      display: inline-flex;
      align-items: center;
      justify-content: center;
      cursor: pointer;
      flex-shrink: 0;
    }
    .mv-chat-send:hover { background: #5a8e49; }

    /* 5 Ultra-Clean Icon Pills (Zero Subtext) */
    .mv-res-pills {
      display: flex;
      flex-wrap: wrap;
      gap: 6px;
    }
    .mv-res-pills .mv-pill {
      flex: 1 1 auto;
      padding: 7px 10px;
      font-size: 11.5px;
    }

    /* Tiny 6-Slot Gift / Treat Pocket Grid */
    .mv-gift-grid {
      display: grid;
      grid-template-columns: repeat(6, 1fr);
      gap: 6px;
      padding: 8px;
      border-radius: 14px;
      background: #f4ebd8;
      border: 1.5px solid #dfd0b5;
    }
    .mv-gift-slot {
      position: relative;
      height: 44px;
      border-radius: 10px;
      border: 1.5px solid #cfb999;
      background: #fffcf5;
      display: flex;
      align-items: center;
      justify-content: center;
      cursor: pointer;
      padding: 0;
    }
    .mv-gift-slot:hover {
      border-color: #422a2d;
      background: #fff4d8;
    }
    .mv-gift-slot .mv-px-img { width: 24px; height: 24px; object-fit: contain; }
    .mv-gift-qty {
      position: absolute;
      right: 3px;
      bottom: 2px;
      font-size: 9.5px;
      font-weight: 800;
      color: #7c5c48;
      line-height: 1;
    }

    /* Handwritten Diary & Polaroids Flip View */
    .mv-diary-list {
      display: flex;
      flex-direction: column;
      gap: 8px;
      max-height: 210px;
      overflow-y: auto;
    }
    .mv-diary-card {
      padding: 9px 11px;
      border-radius: 12px;
      background: #fffdf7;
      border: 1.5px solid #e1d0b5;
      border-left: 3.5px solid #cf9458;
      font-size: 12px;
      line-height: 1.5;
      color: #4c3330;
    }
    .mv-diary-date {
      font-size: 10.5px;
      font-weight: 700;
      color: #8f6d56;
      margin-bottom: 3px;
    }
    .mv-polaroid-strip {
      display: flex;
      gap: 8px;
      overflow-x: auto;
      padding-bottom: 2px;
    }
    .mv-polaroid-mini {
      flex: 0 0 96px;
      background: #fffdf8;
      border: 1.6px solid #422a2d;
      border-radius: 7px;
      padding: 5px 5px 7px;
      display: flex;
      flex-direction: column;
      gap: 4px;
    }
    .mv-polaroid-pic {
      height: 54px;
      border-radius: 3px;
      border: 1px solid #c9b190;
      overflow: hidden;
      position: relative;
    }
    .mv-polaroid-pic img { width: 100%; height: 100%; object-fit: cover; display: block; }
    .mv-polaroid-cap {
      font-size: 10px;
      font-weight: 700;
      color: #422a2d;
      white-space: nowrap;
      overflow: hidden;
      text-overflow: ellipsis;
    }

    /* ==============================================================
       MINIMAL ISLAND SHOP WOODEN TRAY (6 Sprites + Stars + Heart Tag)
       ============================================================== */
    .mv-shop-grid {
      display: grid;
      grid-template-columns: repeat(3, minmax(0, 1fr));
      gap: 8px;
    }
    .mv-shop-tile {
      position: relative;
      display: flex;
      flex-direction: column;
      align-items: center;
      justify-content: center;
      gap: 4px;
      padding: 10px 6px 8px;
      border-radius: 14px;
      border: 1.6px solid #c8ab87;
      background: #fffcf5;
      color: #422a2d;
      cursor: pointer;
      transition: transform 0.12s ease, border-color 0.12s ease, background 0.12s ease;
    }
    .mv-shop-tile:hover:not(:disabled) {
      border-color: #422a2d;
      background: #fff6e0;
      transform: translateY(-1px);
    }
    .mv-shop-tile.is-wish {
      border-color: #dc746c;
      background: #fff4f1;
    }
    .mv-shop-tile.is-sold {
      opacity: 0.5;
      cursor: default;
    }
    .mv-shop-art {
      height: 40px;
      display: flex;
      align-items: center;
      justify-content: center;
    }
    .mv-shop-art .mv-px-img { max-width: 44px; max-height: 38px; object-fit: contain; }
    .mv-shop-name {
      font-size: 11px;
      font-weight: 700;
      color: #4c3330;
      white-space: nowrap;
      overflow: hidden;
      text-overflow: ellipsis;
      max-width: 100%;
    }
    .mv-star-row {
      display: inline-flex;
      align-items: center;
      gap: 2px;
      color: #cf8a2e;
      font-size: 11px;
      font-weight: 800;
    }
    .mv-wish-tag {
      position: absolute;
      top: 5px;
      right: 5px;
      display: inline-flex;
      align-items: center;
      gap: 2px;
      padding: 1px 5px;
      border-radius: 999px;
      background: #dc746c;
      color: #fffdf8;
      font-size: 9.5px;
      font-weight: 800;
    }
    .mv-sold-tag {
      position: absolute;
      top: 5px;
      right: 5px;
      padding: 1px 5px;
      border-radius: 999px;
      background: #6fa45d;
      color: #fffdf8;
      font-size: 9.5px;
      font-weight: 800;
    }

    /* ==============================================================
       MINIMAL FOCUS SETUP CARD (15分 · 25分 · 45分 + 开始陪伴)
       ============================================================== */
    .mv-focus-durs {
      display: grid;
      grid-template-columns: repeat(3, 1fr);
      gap: 8px;
    }
    .mv-focus-dur-btn {
      padding: 10px 0;
      border-radius: 14px;
      border: 1.6px solid #cfb898;
      background: #fffcf5;
      color: #422a2d;
      font-size: 13px;
      font-weight: 800;
      cursor: pointer;
    }
    .mv-focus-dur-btn:hover { border-color: #422a2d; }
    .mv-focus-dur-btn.is-active {
      background: #6fa45d;
      border-color: #422a2d;
      color: #fffdf7;
    }

    /* ==============================================================
       SLEEK HORIZONTAL BOTTOM DECORATION STRIP
       ============================================================== */
    .mv-deco-strip {
      position: absolute;
      left: 16px;
      right: 16px;
      bottom: 16px;
      padding: 9px 12px 10px;
      border-radius: 20px;
      background: rgba(252, 247, 236, 0.96);
      border: 2px solid #422a2d;
      box-shadow: 0 4px 0 rgba(66, 42, 45, 0.2), 0 12px 26px rgba(66, 42, 45, 0.2);
      display: none;
      flex-direction: column;
      gap: 8px;
      pointer-events: auto;
      z-index: 55;
      animation: mv-pop-in 0.14s ease both;
    }
    .mv-deco-strip.is-open { display: flex; }
    .mv-deco-top {
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 8px;
    }
    .mv-deco-cats {
      display: flex;
      align-items: center;
      gap: 5px;
      overflow-x: auto;
      scrollbar-width: none;
      padding-bottom: 1px;
    }
    .mv-deco-cats::-webkit-scrollbar { display: none; }
    .mv-cat-chip {
      padding: 4px 9px;
      border-radius: 999px;
      border: 1.4px solid #d5c1a4;
      background: #fffcf5;
      color: #6b4b3e;
      font-size: 11px;
      font-weight: 700;
      cursor: pointer;
      white-space: nowrap;
      flex-shrink: 0;
    }
    .mv-cat-chip.is-active {
      background: #422a2d;
      border-color: #422a2d;
      color: #faf4e6;
    }
    .mv-deco-row {
      display: flex;
      align-items: stretch;
      gap: 7px;
      overflow-x: auto;
      padding-bottom: 2px;
      scrollbar-width: thin;
    }
    .mv-deco-item {
      flex: 0 0 68px;
      height: 66px;
      display: flex;
      flex-direction: column;
      align-items: center;
      justify-content: center;
      gap: 3px;
      padding: 5px 4px;
      border-radius: 13px;
      border: 1.5px solid #d7c3a5;
      background: #fffcf5;
      color: #422a2d;
      cursor: pointer;
    }
    .mv-deco-item:hover { border-color: #422a2d; background: #fff4d8; }
    .mv-deco-item.is-selected { border-color: #422a2d; background: #efc25a; }
    .mv-deco-item .mv-px-img { max-width: 40px; max-height: 34px; object-fit: contain; }
    .mv-deco-item-name {
      font-size: 10px;
      font-weight: 700;
      color: #5c3e32;
      max-width: 60px;
      white-space: nowrap;
      overflow: hidden;
      text-overflow: ellipsis;
    }
    .mv-theme-img {
      width: 46px;
      height: 30px;
      border: 1.2px solid #422a2d;
      border-radius: 5px;
    }

    /* ==============================================================
       COMPACT GARDEN POPOVER, SETTINGS & DISCREET DEBUG DRAWER
       ============================================================== */
    .mv-garden-pop {
      position: absolute;
      display: none;
      flex-direction: column;
      gap: 8px;
      min-width: 196px;
      max-width: 248px;
      padding: 10px 12px;
      background: rgba(252, 247, 236, 0.98);
      border: 2px solid #422a2d;
      border-radius: 16px;
      box-shadow: 0 4px 0 rgba(66, 42, 45, 0.2), 0 10px 24px rgba(66, 42, 45, 0.22);
      pointer-events: auto;
      z-index: 65;
    }
    .mv-garden-pop.is-open { display: flex; }

    .mv-tabs-mini {
      display: flex;
      gap: 6px;
      padding: 0 15px 10px;
      border-bottom: 1.5px solid #e7d8be;
    }
    .mv-row-wrap { display: flex; flex-wrap: wrap; gap: 6px; align-items: center; }
    .mv-sec-label {
      font-size: 11.5px;
      font-weight: 800;
      color: #7c5b48;
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 8px;
    }
    .mv-slider-row {
      display: flex;
      align-items: center;
      gap: 10px;
      font-size: 12px;
      font-weight: 700;
      color: #5c3e32;
    }
    .mv-slider-row input[type="range"] { flex: 1; accent-color: #6fa45d; }
    .mv-input {
      width: 100%;
      padding: 6px 10px;
      border-radius: 10px;
      border: 1.5px solid #c9b190;
      background: #fffdf8;
      color: #422a2d;
      font-size: 12px;
      outline: none;
    }
    .mv-input:focus { border-color: #6fa45d; }
    .mv-agent-card {
      padding: 10px;
      border-radius: 14px;
      background: #fffdf7;
      border: 1.5px solid #d9c5a8;
      display: flex;
      flex-direction: column;
      gap: 7px;
    }
    .mv-form-grid {
      display: grid;
      grid-template-columns: repeat(2, minmax(0, 1fr));
      gap: 7px;
    }
    .mv-field {
      display: flex;
      flex-direction: column;
      gap: 3px;
      font-size: 11px;
      font-weight: 700;
      color: #6e4e3e;
    }
    .mv-conn-badge {
      padding: 2px 7px;
      border-radius: 999px;
      font-size: 10.5px;
      font-weight: 800;
    }
    .mv-conn-badge.is-ready { background: #6fa45d; color: #fffdf8; }
    .mv-conn-badge.is-warn  { background: #efc25a; color: #422a2d; }
    .mv-conn-badge.is-err   { background: #dc746c; color: #fffdf8; }
    .mv-conn-badge.is-rule  { background: #ece1ca; color: #5c3e32; }
    .mv-link-subtle {
      border: none;
      background: transparent;
      color: #8c6a54;
      font-size: 11px;
      font-weight: 700;
      cursor: pointer;
      padding: 2px 4px;
      text-decoration: underline;
      text-underline-offset: 2px;
    }
    .mv-link-subtle:hover { color: #422a2d; }

    /* Discreet Developer Debug Drawer (Backtick Key or Settings Link Only) */
    .mv-debug-drawer {
      position: absolute;
      top: 16px;
      right: 16px;
      bottom: 72px;
      width: min(92vw, 370px);
      background: rgba(252, 247, 236, 0.97);
      border: 2px solid #422a2d;
      border-radius: 18px;
      box-shadow: 0 4px 0 rgba(66, 42, 45, 0.22), 0 12px 28px rgba(66, 42, 45, 0.24);
      display: none;
      flex-direction: column;
      pointer-events: auto;
      z-index: 62;
      overflow: hidden;
    }
    .mv-debug-drawer.is-open { display: flex; }
    .mv-debug-body {
      padding: 10px 12px;
      overflow-y: auto;
      display: flex;
      flex-direction: column;
      gap: 9px;
      font-size: 11.5px;
    }
    .mv-debug-pre {
      margin: 0;
      padding: 8px;
      border-radius: 9px;
      background: #352931;
      color: #f6ebd4;
      font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
      font-size: 10.5px;
      line-height: 1.4;
      max-height: 120px;
      overflow: auto;
      white-space: pre-wrap;
      word-break: break-word;
    }

    /* ==============================================================
       CRISP FLOATING DOM OVERHEAD SPEECH BUBBLES (Animal Crossing Cream)
       ============================================================== */
    .mv-overhead-layer {
      position: absolute;
      inset: 0;
      overflow: hidden;
      pointer-events: none;
      z-index: 32;
    }
    .mv-overhead-bubble {
      position: absolute;
      left: 0;
      top: 0;
      pointer-events: none;
      will-change: transform, opacity;
      transition: opacity 0.22s ease;
    }
    .mv-overhead-bubble.is-fading { opacity: 0; }
    .mv-overhead-card {
      position: relative;
      transform: translate(-50%, calc(-100% - 10px));
      min-width: 44px;
      max-width: min(220px, 44vw);
      padding: 5px 11px 6px;
      background: rgba(252, 247, 236, 0.97);
      border: 1.8px solid #422a2d;
      border-radius: 14px;
      box-shadow: 0 2px 0 rgba(66, 42, 45, 0.26), 0 5px 14px rgba(66, 42, 45, 0.16);
      color: #422a2d;
      animation: mv-bubble-pop 0.18s cubic-bezier(0.22, 1.25, 0.36, 1) both;
    }
    .mv-overhead-bubble.is-thinking .mv-overhead-card {
      background: rgba(250, 243, 229, 0.96);
    }
    .mv-overhead-speaker {
      display: inline-block;
      margin-right: 4px;
      font-size: 10.5px;
      font-weight: 800;
      color: #8a5b3e;
    }
    .mv-overhead-text {
      font-size: 12px;
      font-weight: 700;
      line-height: 1.42;
      color: #422a2d;
      display: -webkit-box;
      -webkit-line-clamp: 2;
      -webkit-box-orient: vertical;
      overflow: hidden;
      word-break: break-word;
      text-wrap: pretty;
    }
    .mv-think-row { display: flex; align-items: center; gap: 6px; }
    .mv-think-dots { display: inline-flex; align-items: center; gap: 3px; height: 14px; flex-shrink: 0; }
    .mv-think-dot {
      width: 5px;
      height: 5px;
      border-radius: 50%;
      background: #8a5b3e;
      animation: mv-think-bounce 1.05s infinite ease-in-out;
    }
    .mv-think-dot:nth-child(2) { animation-delay: 0.16s; background: #aa8cc6; }
    .mv-think-dot:nth-child(3) { animation-delay: 0.32s; background: #e0ac46; }
    .mv-think-caption {
      font-size: 11.5px;
      font-weight: 700;
      line-height: 1.38;
      color: #6b4a3d;
      display: -webkit-box;
      -webkit-line-clamp: 2;
      -webkit-box-orient: vertical;
      overflow: hidden;
      word-break: break-word;
    }
    .mv-overhead-tail {
      position: absolute;
      left: calc(50% + var(--mv-tail-shift, 0px));
      bottom: -7px;
      transform: translateX(-50%);
      width: 0;
      height: 0;
      border-left: 5px solid transparent;
      border-right: 5px solid transparent;
      border-top: 6px solid #422a2d;
    }
    .mv-overhead-tail::after {
      content: "";
      position: absolute;
      left: -3.5px;
      top: -7px;
      width: 0;
      height: 0;
      border-left: 3.5px solid transparent;
      border-right: 3.5px solid transparent;
      border-top: 5px solid #fcf7ec;
    }

    /* Warm Non-Blocking Toast */
    .mv-toast {
      position: absolute;
      left: 50%;
      bottom: 22px;
      transform: translateX(-50%) translateY(8px);
      padding: 6px 15px;
      background: rgba(66, 42, 45, 0.9);
      color: #faf4e6;
      border: 1.5px solid rgba(239, 194, 90, 0.72);
      border-radius: 999px;
      font-size: 12px;
      font-weight: 700;
      opacity: 0;
      pointer-events: none;
      transition: opacity 0.2s ease, transform 0.2s ease;
      z-index: 95;
      max-width: min(86vw, 400px);
      text-align: center;
    }
    .mv-toast.is-show {
      opacity: 1;
      transform: translateX(-50%) translateY(0);
    }

    /* Pocket Footer Mini Pills (Welcome / Mailbox) */
    .mv-pocket-foot-row {
      display: flex;
      gap: 6px;
      margin-top: 6px;
    }
    .mv-pocket-foot-row .mv-pocket-mail-bar {
      margin-top: 0;
      flex: 1;
    }

    /* =====================================================================
       Cozy Tarkov x Klotski ("华容道") Multi-Size Spatial Grid Backpack UI
       ===================================================================== */
    .mv-card.is-backpack {
      width: fit-content;
      max-width: min(95vw, 720px);
      max-height: min(89vh, 610px);
      display: flex;
      flex-direction: column;
      background: linear-gradient(180deg, #fcf8ee 0%, #f5ebd4 100%);
      --mv-cell: 36px;
    }
    .mv-bp-switcher {
      display: inline-flex;
      align-items: center;
      gap: 5px;
    }
    .mv-bp-sw-dot {
      width: 28px;
      height: 28px;
      padding: 0;
      border-radius: 50%;
      border: 1.5px solid #bfa684;
      background: #f6ebd5;
      overflow: hidden;
      cursor: pointer;
      display: inline-flex;
      align-items: center;
      justify-content: center;
      transition: transform 0.12s ease, border-color 0.12s ease, box-shadow 0.12s ease;
      flex-shrink: 0;
    }
    .mv-bp-sw-dot:hover {
      transform: translateY(-1px);
      border-color: #7c5c43;
    }
    .mv-bp-sw-dot.is-active {
      border-color: #422a2d;
      box-shadow: 0 0 0 2px #f2c249;
    }
    .mv-bp-sw-dot img {
      width: 26px;
      height: 26px;
      object-fit: cover;
      object-position: center top;
      image-rendering: pixelated;
    }
    .mv-bp-head {
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 10px;
      padding: 11px 14px 9px;
      border-bottom: 1.5px solid #e2d1b5;
      background: linear-gradient(180deg, #fffdf7 0%, #f6ebd5 100%);
      flex-shrink: 0;
    }
    .mv-bp-head-left {
      display: flex;
      align-items: center;
      gap: 9px;
      min-width: 0;
    }
    .mv-bp-head-right {
      display: flex;
      align-items: center;
      gap: 8px;
      flex-shrink: 0;
    }
    .mv-bp-tabs {
      display: inline-flex;
      padding: 2px;
      gap: 2px;
      background: #eadbc1;
      border: 1.5px solid #bda583;
      border-radius: 999px;
    }
    .mv-bp-tab {
      border: none;
      background: transparent;
      color: #6b4e3f;
      font-size: 11.5px;
      font-weight: 800;
      padding: 3px 11px;
      border-radius: 999px;
      cursor: pointer;
      transition: background 0.14s ease, color 0.14s ease;
    }
    .mv-bp-tab.is-active {
      background: #422a2d;
      color: #faf4e6;
    }
    .mv-bp-hint-chip {
      font-size: 10px;
      font-weight: 700;
      color: #846853;
      background: #f2e5cb;
      border: 1px solid #d7c29f;
      border-radius: 999px;
      padding: 2px 8px;
      white-space: nowrap;
    }
    .mv-bp-body {
      display: grid;
      grid-template-columns: auto 1fr;
      gap: 14px;
      padding: 12px 14px 10px;
      overflow-y: auto;
      align-items: start;
    }
    .mv-bp-col-left {
      display: flex;
      flex-direction: column;
      gap: 10px;
    }
    .mv-bp-col-right {
      display: flex;
      flex-direction: column;
      min-width: 0;
    }
    .mv-bp-box {
      border-radius: 14px;
      border: 1.5px solid #c9b08b;
      padding: 8px 9px 9px;
      box-shadow: inset 0 1px 0 rgba(255, 252, 245, 0.72), 0 2px 6px rgba(66, 42, 45, 0.08);
    }
    .mv-bp-box.is-linen {
      background: linear-gradient(180deg, #faf4e4 0%, #f1e5cb 100%);
    }
    .mv-bp-box.is-satchel {
      background: linear-gradient(180deg, #faf0e1 0%, #efe0c6 100%);
      border-color: #c8a67d;
    }
    .mv-bp-box.is-cedar {
      background: linear-gradient(180deg, #ecd8b8 0%, #e1c59c 100%);
      border-color: #a98156;
    }
    .mv-bp-box-head {
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 8px;
      margin-bottom: 6px;
    }
    .mv-bp-box-title {
      display: inline-flex;
      align-items: center;
      gap: 6px;
      font-size: 12px;
      font-weight: 800;
      color: #422a2d;
    }
    .mv-bp-box-cap {
      font-size: 10.5px;
      font-weight: 700;
      color: #7c604d;
      background: rgba(255, 251, 242, 0.65);
      border: 1px solid rgba(173, 145, 108, 0.45);
      border-radius: 999px;
      padding: 1px 6px;
    }
    .mv-bp-sort-btn {
      border: 1.5px solid #422a2d;
      background: #fdf9f0;
      color: #422a2d;
      font-size: 10.5px;
      font-weight: 800;
      border-radius: 999px;
      padding: 2px 8px;
      cursor: pointer;
      box-shadow: 0 1px 0 rgba(66, 42, 45, 0.16);
      transition: transform 0.12s ease, background 0.12s ease;
    }
    .mv-bp-sort-btn:hover {
      background: #f6e7c4;
      transform: translateY(-1px);
    }

    /* Grid Wells */
    .mv-bp-grid-well {
      position: relative;
      display: inline-block;
      border-radius: 9px;
      border: 1.5px solid #b89c76;
      padding: 2px;
      background: #e6d5b7;
      box-shadow: inset 0 2px 5px rgba(66, 42, 45, 0.14);
      user-select: none;
      touch-action: none;
    }
    .mv-bp-box.is-cedar .mv-bp-grid-well {
      border-color: #8f6841;
      background: #cfb084;
      box-shadow: inset 0 2px 6px rgba(66, 42, 45, 0.2);
    }
    .mv-bp-grid {
      position: relative;
      border-radius: 6px;
      overflow: hidden;
      background-size: var(--mv-cell) var(--mv-cell);
    }
    .mv-bp-grid.is-linen {
      background-color: #f6eedc;
      background-image:
        linear-gradient(to right, rgba(182, 154, 114, 0.36) 1px, transparent 1px),
        linear-gradient(to bottom, rgba(182, 154, 114, 0.36) 1px, transparent 1px);
    }
    .mv-bp-grid.is-satchel {
      background-color: #f5e9d5;
      background-image:
        linear-gradient(to right, rgba(186, 149, 108, 0.38) 1px, transparent 1px),
        linear-gradient(to bottom, rgba(186, 149, 108, 0.38) 1px, transparent 1px);
    }
    .mv-bp-grid.is-cedar {
      background-color: #e4cca5;
      background-image:
        linear-gradient(to right, rgba(133, 94, 58, 0.34) 1px, transparent 1px),
        linear-gradient(to bottom, rgba(133, 94, 58, 0.34) 1px, transparent 1px);
    }
    .mv-bp-grid-cell-hit {
      position: absolute;
      inset: 0;
      z-index: 1;
      cursor: pointer;
    }

    /* Live Multi-Cell Klotski Hover Preview */
    .mv-bp-preview {
      position: absolute;
      pointer-events: none;
      z-index: 8;
      border-radius: 7px;
      opacity: 0;
      transition: left 0.05s linear, top 0.05s linear, width 0.07s ease, height 0.07s ease, opacity 0.08s ease;
    }
    .mv-bp-preview.is-valid {
      opacity: 1;
      background: rgba(118, 171, 94, 0.36);
      border: 2px solid #598f43;
      box-shadow: inset 0 0 0 1px rgba(255, 252, 244, 0.55);
    }
    .mv-bp-preview.is-swap {
      opacity: 1;
      background: rgba(242, 194, 73, 0.4);
      border: 2px dashed #b97d1d;
      box-shadow: inset 0 0 0 1px rgba(255, 250, 232, 0.65);
    }
    .mv-bp-preview.is-invalid {
      opacity: 1;
      background: rgba(226, 114, 96, 0.36);
      border: 2px solid #b74a3a;
    }

    /* Placed Multi-Cell Item Tile */
    .mv-bp-item {
      position: absolute;
      z-index: 3;
      border-radius: 7px;
      border: 1.5px solid #422a2d;
      box-shadow: inset 0 1px 0 rgba(255, 252, 245, 0.78), 0 1.5px 0 rgba(66, 42, 45, 0.22);
      display: flex;
      align-items: center;
      justify-content: center;
      cursor: grab;
      overflow: hidden;
      transition: transform 0.1s ease, box-shadow 0.12s ease, opacity 0.12s ease;
      box-sizing: border-box;
    }
    .mv-bp-item:hover {
      z-index: 5;
      box-shadow: inset 0 1px 0 rgba(255, 252, 245, 0.9), 0 0 0 1.5px #c58f38, 0 3px 7px rgba(66, 42, 45, 0.18);
    }
    .mv-bp-item.is-selected {
      z-index: 6;
      box-shadow: inset 0 1px 0 rgba(255, 252, 245, 0.92), 0 0 0 2px #f2c249, 0 3px 9px rgba(66, 42, 45, 0.24);
    }
    .mv-bp-item.is-dragging {
      opacity: 0.32;
      cursor: grabbing;
    }
    .mv-bp-item.is-cat-botanical {
      background: linear-gradient(180deg, #edf5e3 0%, #dce9cb 100%);
    }
    .mv-bp-item.is-cat-food {
      background: linear-gradient(180deg, #fdf1df 0%, #f5dcb6 100%);
    }
    .mv-bp-item.is-cat-gift {
      background: linear-gradient(180deg, #edf2fc 0%, #dae3f6 100%);
    }
    .mv-bp-item.is-cat-furniture {
      background: linear-gradient(180deg, #f5e9d3 0%, #e6d0ac 100%);
    }
    .mv-bp-item-art {
      display: flex;
      align-items: center;
      justify-content: center;
      pointer-events: none;
    }
    .mv-bp-item-art .mv-px-img {
      display: block;
      object-fit: contain;
      image-rendering: pixelated;
    }
    .mv-bp-item-art.is-rotated {
      transform: rotate(90deg);
    }
    .mv-bp-size-tag {
      position: absolute;
      top: 2px;
      left: 3px;
      font-size: 8.5px;
      line-height: 1;
      font-weight: 800;
      color: #6b4e3f;
      background: rgba(255, 251, 242, 0.78);
      border-radius: 4px;
      padding: 1.5px 3px;
      pointer-events: none;
    }
    .mv-bp-qty-tag {
      position: absolute;
      right: 2px;
      bottom: 2px;
      font-size: 9.5px;
      line-height: 1;
      font-weight: 800;
      color: #faf4e6;
      background: #422a2d;
      border-radius: 5px;
      padding: 2px 4px;
      pointer-events: none;
    }

    /* Floating Cursor Drag Ghost */
    .mv-bp-drag-ghost {
      position: fixed;
      left: -9999px;
      top: -9999px;
      z-index: 98;
      pointer-events: none;
      display: none;
      border-radius: 8px;
      border: 2px solid #422a2d;
      box-shadow: 0 8px 20px rgba(66, 42, 45, 0.34), inset 0 1px 0 rgba(255, 252, 244, 0.85);
      align-items: center;
      justify-content: center;
      overflow: hidden;
      opacity: 0.94;
    }
    .mv-bp-drag-ghost.is-active {
      display: flex;
    }

    /* Compact Tea & Snack Craft Panel (Right Tab = 'craft') */
    .mv-bp-craft-grid {
      display: grid;
      grid-template-columns: repeat(2, minmax(0, 1fr));
      gap: 7px;
      width: 368px;
      max-height: 266px;
      overflow-y: auto;
      padding-right: 2px;
    }
    .mv-bp-recipe-card {
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 7px;
      padding: 6px 8px;
      border-radius: 10px;
      border: 1.5px solid #cbb493;
      background: #fcf7eb;
    }
    .mv-bp-recipe-left {
      display: flex;
      align-items: center;
      gap: 6px;
      min-width: 0;
      flex: 1;
    }
    .mv-bp-recipe-info {
      display: flex;
      flex-direction: column;
      gap: 2px;
      min-width: 0;
    }
    .mv-bp-recipe-name {
      font-size: 11px;
      font-weight: 800;
      color: #422a2d;
      white-space: nowrap;
      overflow: hidden;
      text-overflow: ellipsis;
    }
    .mv-bp-recipe-ings {
      display: flex;
      align-items: center;
      gap: 4px;
      font-size: 9.5px;
      font-weight: 700;
      color: #7b604d;
    }
    .mv-bp-recipe-ing {
      display: inline-flex;
      align-items: center;
      gap: 2px;
    }
    .mv-bp-recipe-ing.is-ok {
      color: #4e803b;
    }
    .mv-bp-recipe-ing.is-lack {
      color: #b45a4a;
    }

    /* Minimal 1-Line Selected Item Action Footer */
    .mv-bp-footer {
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 10px;
      padding: 8px 14px 10px;
      border-top: 1.5px solid #e2d1b5;
      background: #f9f1de;
      min-height: 44px;
      flex-shrink: 0;
    }
    .mv-bp-sel-meta {
      display: flex;
      align-items: center;
      gap: 8px;
      min-width: 0;
    }
    .mv-bp-sel-thumb {
      width: 28px;
      height: 28px;
      border-radius: 7px;
      border: 1.5px solid #cbb493;
      background: #fdf9f0;
      display: inline-flex;
      align-items: center;
      justify-content: center;
      overflow: hidden;
      flex-shrink: 0;
    }
    .mv-bp-sel-thumb img {
      max-width: 22px;
      max-height: 22px;
      width: auto;
      height: auto;
      object-fit: contain;
      image-rendering: pixelated;
    }
    .mv-bp-sel-name {
      font-size: 12.5px;
      font-weight: 800;
      color: #422a2d;
      white-space: nowrap;
    }
    .mv-bp-sel-dim {
      font-size: 10.5px;
      font-weight: 700;
      color: #7c604d;
      background: #eee1c6;
      border-radius: 999px;
      padding: 1px 7px;
      white-space: nowrap;
    }
    .mv-bp-actions {
      display: flex;
      align-items: center;
      gap: 6px;
      flex-wrap: wrap;
      justify-content: flex-end;
    }
    .mv-bp-act-btn {
      border: 1.5px solid #422a2d;
      background: #fdf9f0;
      color: #422a2d;
      font-size: 11.5px;
      font-weight: 800;
      padding: 4px 10px;
      border-radius: 999px;
      cursor: pointer;
      white-space: nowrap;
      flex-shrink: 0;
      box-shadow: 0 1px 0 rgba(66, 42, 45, 0.16);
      transition: transform 0.1s ease, background 0.12s ease;
    }
    .mv-bp-act-btn:hover {
      background: #f4e6c7;
      transform: translateY(-1px);
    }
    .mv-bp-act-btn.is-sage {
      background: #76ab5e;
      color: #fbf7ec;
    }
    .mv-bp-act-btn.is-sage:hover {
      background: #679b50;
    }
    .mv-bp-act-btn.is-gold {
      background: #f4d16c;
      color: #422a2d;
    }
    .mv-bp-act-btn.is-gold:hover {
      background: #edc556;
    }
    .mv-bp-footer-idle {
      font-size: 11.5px;
      font-weight: 700;
      color: #846853;
    }
    @media (max-width: 720px) {
      .mv-card.is-backpack { --mv-cell: 30px; }
      .mv-bp-body { grid-template-columns: 1fr; }
      .mv-bp-craft-grid { width: 100%; }
    }

    @keyframes mv-pop-in {
      from { opacity: 0; transform: scale(0.94) translateY(4px); }
      to { opacity: 1; transform: scale(1) translateY(0); }
    }
    @keyframes mv-bubble-pop {
      from { opacity: 0; transform: translate(-50%, calc(-100% - 4px)) scale(0.9); }
      to { opacity: 1; transform: translate(-50%, calc(-100% - 10px)) scale(1); }
    }
    @keyframes mv-think-bounce {
      0%, 80%, 100% { transform: translateY(0); opacity: 0.55; }
      40% { transform: translateY(-3px); opacity: 1; }
    }
    @media (prefers-reduced-motion: reduce) {
      .mv-overhead-card, .mv-think-dot, .mv-title-tap, .mv-card, .mv-pocket-menu, .mv-deco-strip { animation: none; }
    }
  `;
  document.head.appendChild(style);
}

// =========================================================================
// 3. 主 HUD 控制器工厂 (createValleyHud)
// =========================================================================
export function createValleyHud(apiHooks) {
  ensureValleyUiStyles();
  const hooks = apiHooks || {};
  const mountTo = hooks.mountTo || (typeof document !== 'undefined' ? document.body : null);
  if (!mountTo) {
    return {
      render() {}, showTitleScreen() {}, setOnboardingStep() {},
      openJournal() {}, openResidentBubbleMenu() {}, closeJournal() {},
      openBackpackModal() {}, toggleBackpackModal() {}, closeBackpackModal() {},
      openFocusSetup() {}, setFocusModeUI() {},
      openDecorateDrawer() {}, closeDecorateDrawer() {}, openShopModal() {},
      openMailboxModal() {}, openGardenPopover() {}, openOfflineCatchUpModal() {},
      openSettingsModal() {}, toggleDebugDrawer() {}, updateOverheadBubbles() {}, showToast() {}, destroy() {}
    };
  }

  let snap = typeof hooks.getSnapshot === 'function' ? hooks.getSnapshot() : uiBuildDefaultSnapshot();
  const uiState = {
    titleOpen: Boolean(hooks.showTitleOnStart),
    titlePresetsOpen: false,
    hasSave: Boolean(hooks.hasSave),
    pocketOpen: false,
    journalOpen: false,
    journalResidentId: null,
    journalView: 'main', // 'main' | 'diary'
    journalPos: null,    // null (centered) | { x, y }
    giftTrayOpen: false,
    backpackOpen: false,
    backpackResidentId: null,
    backpackRightTab: 'storage', // 'storage' | 'craft'
    bpSelected: null,            // { container, uid } | null
    focusModalOpen: false,
    focusDraft: { plannedMinutes: 25, timerFurnitureKind: 'hourglass_wood', ambiencePreset: 'breeze' },
    decoOpen: false,
    decoTab: 'seating',
    shopOpen: false,
    mailboxOpen: false,
    gardenPopOpen: false,
    gardenPlotId: null,
    gardenPos: { x: 180, y: 200 },
    offlineOpen: false,
    offlineReport: null,
    settingsOpen: false,
    settingsTab: 'general', // 'general' | 'agents' | 'save'
    debugOpen: false,
    maibotBotsCache: {},
    toastTimer: null
  };

  let uiBpDrag = null;
  let uiBpJustDraggedAt = 0;
  let uiModalWasOpen = false;
  let uiModalPointerDown = false;

  const root = document.createElement('div');
  root.className = 'mv-hud-root';
  root.innerHTML = `
    <div class="mv-overhead-layer" data-slot="overhead-layer" aria-live="polite"></div>
    <div class="mv-clock-corner" data-slot="clock-corner"></div>
    <div class="mv-indoor-exit" data-slot="indoor-exit"></div>
    <div class="mv-pocket-scrim" data-slot="pocket-scrim"></div>
    <div class="mv-pocket-menu" data-slot="pocket-menu"></div>
    <div class="mv-pocket-anchor" data-slot="pocket-anchor"></div>
    <div class="mv-focus-quiet-pill" data-slot="focus-pill"></div>
    <div class="mv-place-banner" data-slot="place-banner"></div>
    <div class="mv-deco-strip" data-slot="deco-strip"></div>
    <div class="mv-debug-drawer" data-slot="debug-drawer"></div>
    <div class="mv-garden-pop" data-slot="garden-pop"></div>
    <div class="mv-modal-backdrop" data-slot="modal-backdrop"></div>
    <div class="mv-bp-drag-ghost" data-slot="bp-drag-ghost"></div>
    <div class="mv-title-overlay" data-slot="title-overlay"></div>
    <div class="mv-toast" data-slot="toast" role="status" aria-live="polite"></div>
  `;
  mountTo.appendChild(root);

  const elOverhead = root.querySelector('[data-slot="overhead-layer"]');
  const elClockCorner = root.querySelector('[data-slot="clock-corner"]');
  const elIndoorExit = root.querySelector('[data-slot="indoor-exit"]');
  const elPocketScrim = root.querySelector('[data-slot="pocket-scrim"]');
  const elPocketMenu = root.querySelector('[data-slot="pocket-menu"]');
  const elPocketAnchor = root.querySelector('[data-slot="pocket-anchor"]');
  const elFocusPill = root.querySelector('[data-slot="focus-pill"]');
  const elPlaceBanner = root.querySelector('[data-slot="place-banner"]');
  const elDeco = root.querySelector('[data-slot="deco-strip"]');
  const elDebug = root.querySelector('[data-slot="debug-drawer"]');
  const elGardenPop = root.querySelector('[data-slot="garden-pop"]');
  const elModalBackdrop = root.querySelector('[data-slot="modal-backdrop"]');
  const elBpGhost = root.querySelector('[data-slot="bp-drag-ghost"]');
  const elTitle = root.querySelector('[data-slot="title-overlay"]');
  const elToast = root.querySelector('[data-slot="toast"]');

  function uiToast(text, durationMs) {
    elToast.textContent = String(text || '');
    elToast.classList.add('is-show');
    if (uiState.toastTimer) clearTimeout(uiState.toastTimer);
    uiState.toastTimer = setTimeout(() => {
      elToast.classList.remove('is-show');
    }, durationMs || 2300);
  }

  function uiCallHook(name, ...args) {
    if (typeof hooks[name] === 'function') {
      return hooks[name](...args);
    }
    return undefined;
  }

  function uiRefreshFromHost() {
    if (typeof hooks.getSnapshot === 'function') {
      const next = hooks.getSnapshot();
      if (next) snap = next;
    }
  }

  function uiGetResident(id) {
    const list = (snap && Array.isArray(snap.residents)) ? snap.residents : [];
    return list.find((r) => r.id === id) || list[0] || null;
  }

  function uiBpClearDrag() {
    uiBpDrag = null;
    if (elBpGhost) {
      elBpGhost.classList.remove('is-active');
      elBpGhost.innerHTML = '';
    }
    if (elModalBackdrop) {
      elModalBackdrop.querySelectorAll('.mv-bp-item.is-dragging').forEach((n) => n.classList.remove('is-dragging'));
      elModalBackdrop.querySelectorAll('.mv-bp-preview').forEach((n) => {
        n.className = 'mv-bp-preview';
      });
    }
  }

  function uiCloseAllModals() {
    uiBpClearDrag();
    uiState.pocketOpen = false;
    uiState.journalOpen = false;
    uiState.journalPos = null;
    uiState.giftTrayOpen = false;
    uiState.backpackOpen = false;
    uiState.bpSelected = null;
    uiState.focusModalOpen = false;
    uiState.shopOpen = false;
    uiState.mailboxOpen = false;
    uiState.offlineOpen = false;
    uiState.settingsOpen = false;
  }

  const uiBubbleNodes = new Map();
  const uiLastHtml = new WeakMap();

  function uiSetHtmlIfChanged(el, html) {
    if (!el) return false;
    const next = String(html === undefined || html === null ? '' : html);
    if (uiLastHtml.get(el) === next) return false;
    uiLastHtml.set(el, next);
    el.innerHTML = next;
    return true;
  }

  function uiHasFocusedModalInput() {
    if (typeof document === 'undefined' || !elModalBackdrop) return false;
    const active = document.activeElement;
    if (!active || !elModalBackdrop.contains(active)) return false;
    const tag = active.tagName;
    return tag === 'INPUT' || tag === 'TEXTAREA' || tag === 'SELECT';
  }

  // ----- Render: Crisp Floating DOM Overhead Speech Bubbles (60fps) -----
  function uiRenderOverheadBubbles(bubblesArg) {
    if (!elOverhead) return;
    if (uiState.titleOpen) {
      elOverhead.style.display = 'none';
      return;
    }
    elOverhead.style.display = '';

    const list = Array.isArray(bubblesArg)
      ? bubblesArg
      : (snap && Array.isArray(snap.overheadBubbles) ? snap.overheadBubbles : []);

    const activeKeys = new Set();
    const viewW = (typeof window !== 'undefined' && window.innerWidth) ? window.innerWidth : 1280;
    const viewH = (typeof window !== 'undefined' && window.innerHeight) ? window.innerHeight : 800;

    for (let i = 0; i < list.length; i++) {
      const b = list[i];
      if (!b || typeof b !== 'object') continue;
      const isThinking = Boolean(b.thinking || b.kind === 'thinking');
      const rawText = String(b.text !== undefined && b.text !== null ? b.text : '').trim();
      const rawCaption = String(b.caption !== undefined && b.caption !== null ? b.caption : '').trim();
      if (!isThinking && !rawText) continue;

      const rawX = Number.isFinite(b.screenX) ? b.screenX : (Number.isFinite(b.x) ? b.x : NaN);
      const rawY = Number.isFinite(b.screenY) ? b.screenY : (Number.isFinite(b.y) ? b.y : NaN);
      if (!Number.isFinite(rawX) || !Number.isFinite(rawY)) continue;

      const key = String(b.id || b.residentId || ('bub_' + i));
      activeKeys.add(key);

      const speaker = b.speaker ? String(b.speaker).trim() : '';
      const contentSig = (isThinking ? 'T|' : 'S|') + speaker + '|' + rawText + '|' + rawCaption;
      let entry = uiBubbleNodes.get(key);

      if (!entry) {
        const el = document.createElement('div');
        el.className = 'mv-overhead-bubble' + (isThinking ? ' is-thinking' : '');
        el.setAttribute('data-bubble-key', key);
        elOverhead.appendChild(el);
        entry = { el, contentSig: '', isThinking };
        uiBubbleNodes.set(key, entry);
      }

      if (entry.contentSig !== contentSig) {
        entry.contentSig = contentSig;
        entry.isThinking = isThinking;
        entry.el.className = 'mv-overhead-bubble' + (isThinking ? ' is-thinking' : '');
        if (isThinking) {
          const capText = rawCaption || rawText || '…';
          entry.el.innerHTML = `
            <div class="mv-overhead-card">
              <div class="mv-think-row">
                <span class="mv-think-dots" aria-hidden="true"><span class="mv-think-dot"></span><span class="mv-think-dot"></span><span class="mv-think-dot"></span></span>
                <span class="mv-think-caption">${speaker ? `<span class="mv-overhead-speaker">${uiEsc(speaker)}</span>` : ''}${uiEsc(capText)}</span>
              </div>
              <span class="mv-overhead-tail" aria-hidden="true"></span>
            </div>
          `;
        } else {
          entry.el.innerHTML = `
            <div class="mv-overhead-card">
              <div class="mv-overhead-text">${speaker ? `<span class="mv-overhead-speaker">${uiEsc(speaker)}</span>` : ''}${uiEsc(rawText)}</div>
              <span class="mv-overhead-tail" aria-hidden="true"></span>
            </div>
          `;
        }
      }

      const fading = Boolean(b.fadeOut || b.fading);
      entry.el.classList.toggle('is-fading', fading);
      const rawAlpha = Number.isFinite(b.opacity) ? b.opacity : (Number.isFinite(b.alpha) ? b.alpha : 1);
      const clampedAlpha = Math.max(0, Math.min(1, rawAlpha));
      entry.el.style.opacity = fading ? '0' : String(clampedAlpha);

      const cardEl = entry.el.firstElementChild;
      const halfW = Math.max(36, Math.min(120, ((cardEl && cardEl.offsetWidth) || 132) * 0.5 + 10));
      const clampedX = Math.max(halfW, Math.min(viewW - halfW, rawX));
      const clampedY = Math.max(52, Math.min(viewH - 18, rawY));
      const tailShift = Math.max(-halfW + 20, Math.min(halfW - 20, rawX - clampedX));

      entry.el.style.transform = `translate3d(${Math.round(clampedX)}px, ${Math.round(clampedY)}px, 0)`;
      if (cardEl) {
        cardEl.style.setProperty('--mv-tail-shift', `${Math.round(tailShift)}px`);
      }
    }

    for (const [k, entry] of uiBubbleNodes.entries()) {
      if (!activeKeys.has(k)) {
        if (entry.el && entry.el.parentNode) entry.el.parentNode.removeChild(entry.el);
        uiBubbleNodes.delete(k);
      }
    }
  }

  // ----- Render: Bottom-Left Minimal Watermark Clock + Optional Indoor Exit -----
  function uiRenderClockAndIndoor() {
    if (uiState.titleOpen) {
      uiSetHtmlIfChanged(elClockCorner, '');
      uiSetHtmlIfChanged(elIndoorExit, '');
      return;
    }
    const clock = (snap && snap.clock) || { formattedTime: '09:30', periodLabel: '上午' };
    const dotStyle = uiWeatherDotStyle(snap && snap.weather, clock.periodLabel);
    uiSetHtmlIfChanged(elClockCorner, `
      <span class="mv-clock-dot" style="${dotStyle}" aria-hidden="true"></span>
      <span class="mv-clock-time">${uiEsc(clock.formattedTime || '09:30')}</span>
    `);

    const isIndoor = Boolean(snap && snap.sceneMode === 'indoor');
    const isFocus = Boolean(snap && snap.focusSession && snap.focusSession.active);
    if (isIndoor && !isFocus) {
      uiSetHtmlIfChanged(elIndoorExit, `
        <button type="button" class="mv-pill is-glass" data-act="exit-house">${uiSvg('home', 13)}<span>走出小屋</span></button>
      `);
    } else {
      uiSetHtmlIfChanged(elIndoorExit, '');
    }
  }

  // ----- Render: Bottom-Right 40x40 NookPhone Pocket Button & Compact 3x2 Grid -----
  function uiRenderPocket() {
    const isFocus = Boolean(snap && snap.focusSession && snap.focusSession.active);
    if (uiState.titleOpen || isFocus) {
      uiState.pocketOpen = false;
      elPocketScrim.classList.remove('is-open');
      elPocketMenu.classList.remove('is-open');
      uiSetHtmlIfChanged(elPocketAnchor, '');
      uiSetHtmlIfChanged(elPocketMenu, '');
      return;
    }

    const unread = Boolean(snap && snap.mailbox && snap.mailbox.unread);
    uiSetHtmlIfChanged(elPocketAnchor, `
      <button type="button" class="mv-pocket-fab ${uiState.pocketOpen ? 'is-open' : ''}" data-act="toggle-pocket" aria-label="口袋菜单" aria-expanded="${uiState.pocketOpen ? 'true' : 'false'}">
        ${uiState.pocketOpen ? uiSvg('close', 17) : uiSvg('nook_leaf', 21)}
        ${unread && !uiState.pocketOpen ? '<span class="mv-unread-pip" aria-hidden="true"></span>' : ''}
      </button>
    `);

    elPocketScrim.classList.toggle('is-open', uiState.pocketOpen);
    elPocketMenu.classList.toggle('is-open', uiState.pocketOpen);
    if (!uiState.pocketOpen) {
      uiSetHtmlIfChanged(elPocketMenu, '');
      return;
    }

    const residents = (snap && Array.isArray(snap.residents)) ? snap.residents : [];
    const activeRes = uiGetResident(snap && snap.activeResidentId);
    const jarStars = (snap && snap.starJar && snap.starJar.stars) || 4;
    const canWelcome = residents.length < 4;

    const footBtns = [];
    if (canWelcome) {
      footBtns.push(`<button type="button" class="mv-pocket-mail-bar" data-act="open-creator">${uiItemImg('gift_star_brooch', 1)}<span>欢迎</span></button>`);
    }
    if (unread) {
      footBtns.push(`<button type="button" class="mv-pocket-mail-bar" data-act="open-mailbox">${uiSvg('mail', 13)}<span>新来信</span></button>`);
    }
    const footerStrip = footBtns.length > 0
      ? `<div class="mv-pocket-foot-row">${footBtns.join('')}</div>`
      : '';

    uiSetHtmlIfChanged(elPocketMenu, `
      <div class="mv-pocket-grid">
        <button type="button" class="mv-pocket-tile" data-act="open-backpack">
          <span class="mv-pocket-tile-icon">${uiFurnImg('chest_treasure', 2)}</span>
          <span class="mv-pocket-tile-label">背包</span>
        </button>
        <button type="button" class="mv-pocket-tile" data-act="open-focus">
          <span class="mv-pocket-tile-icon">${uiFurnImg('hourglass_wood', 2, { progress: 0.35 })}</span>
          <span class="mv-pocket-tile-label">专注</span>
        </button>
        <button type="button" class="mv-pocket-tile" data-act="toggle-deco">
          <span class="mv-pocket-tile-icon">${uiFurnImg('chair_wood', 2)}</span>
          <span class="mv-pocket-tile-label">布置</span>
        </button>
        <button type="button" class="mv-pocket-tile" data-act="open-journal-active">
          <span class="mv-pocket-tile-icon">${activeRes ? uiResidentPortraitHtml(activeRes) : uiSvg('book', 18)}</span>
          <span class="mv-pocket-tile-label">手账</span>
        </button>
        <button type="button" class="mv-pocket-tile" data-act="open-shop">
          <span class="mv-pocket-tile-icon">${uiFurnImg('star_jar', 2, { stars: Math.max(2, jarStars) })}</span>
          <span class="mv-pocket-tile-label">小摊</span>
        </button>
        <button type="button" class="mv-pocket-tile" data-act="open-settings">
          <span class="mv-pocket-tile-icon">${uiSvg('gear', 18)}</span>
          <span class="mv-pocket-tile-label">设置</span>
        </button>
      </div>
      ${footerStrip}
    `);
  }

  // ----- Render: Active Focus Whisper-Quiet Corner Pill -----
  function uiRenderFocusQuietPill() {
    const fs = (snap && snap.focusSession) || {};
    const active = Boolean(fs.active && !uiState.titleOpen);
    root.classList.toggle('is-focus-quiet', active);
    if (!active) {
      uiSetHtmlIfChanged(elFocusPill, '');
      return;
    }
    const timerKind = fs.timerFurnitureKind || 'hourglass_wood';
    uiSetHtmlIfChanged(elFocusPill, `
      ${uiFurnImg(timerKind, 1, { progress: fs.progress || 0.35, lit: true })}
      <button type="button" class="mv-pill" style="padding:4px 10px;font-size:11.5px;" data-act="focus-end">结束</button>
    `);
  }

  // ----- Render: Placement Mode Mini Pill -----
  function uiRenderPlaceBanner() {
    const pm = (snap && snap.placementMode) || {};
    const open = Boolean(pm.active && pm.itemId && !uiState.titleOpen);
    elPlaceBanner.classList.toggle('is-open', open);
    if (!open) {
      uiSetHtmlIfChanged(elPlaceBanner, '');
      return;
    }
    const def = FURNITURE_CATALOG[pm.itemId];
    uiSetHtmlIfChanged(elPlaceBanner, `
      ${uiFurnImg(pm.itemId, 1)}
      <span>${uiEsc(def ? def.name : pm.itemId)}</span>
      <button type="button" class="mv-pill is-coral" style="padding:3px 9px;font-size:11px;" data-act="cancel-place">取消</button>
    `);
  }

  // ----- Render: Minimal Title Screen (Live Town + Soft Title + Gentle Tap Prompt) -----
  function uiRenderTitleScreen() {
    elTitle.classList.toggle('is-open', uiState.titleOpen);
    if (!uiState.titleOpen) {
      uiSetHtmlIfChanged(elTitle, '');
      return;
    }
    uiSetHtmlIfChanged(elTitle, `
      <div class="mv-title-emblem">
        <h1 class="mv-title-wordmark">原野小筑</h1>
      </div>
      <div class="mv-title-tap">轻触进入小岛</div>
      <div class="mv-title-corner" data-stop-title="1">
        ${uiState.titlePresetsOpen ? `
          <div class="mv-title-presets">
            <button type="button" class="mv-title-preset-btn" data-act="title-new">新岛</button>
            <button type="button" class="mv-title-preset-btn" data-act="title-slice">双人</button>
            <button type="button" class="mv-title-preset-btn" data-act="title-full4">四姐妹</button>
            <button type="button" class="mv-title-preset-btn" data-act="title-import">导入</button>
          </div>
        ` : ''}
        <button type="button" class="mv-title-corner-toggle" data-act="title-toggle-presets">切换预设 / 重置</button>
      </div>
    `);
  }

  // ----- Render: Sleek Low-Profile Bottom Decoration Strip -----
  function uiRenderDecoStrip() {
    const open = Boolean(uiState.decoOpen && !uiState.titleOpen);
    root.classList.toggle('is-deco-open', open);
    elDeco.classList.toggle('is-open', open);
    if (!open) {
      uiSetHtmlIfChanged(elDeco, '');
      return;
    }
    const pmItem = snap.placementMode && snap.placementMode.active ? snap.placementMode.itemId : null;
    const catBtns = FURNITURE_CATEGORIES.map((cat) => `
      <button type="button" class="mv-cat-chip ${uiState.decoTab === cat.id ? 'is-active' : ''}" data-act="deco-tab" data-tab="${cat.id}">
        ${uiEsc(uiDecoShortLabels[cat.id] || cat.name.slice(0, 2))}
      </button>
    `).join('');

    let rowHtml = '';
    if (uiState.decoTab === 'themes') {
      const walls = WALLPAPER_THEMES.map((t) => `
        <button type="button" class="mv-deco-item" data-act="apply-theme" data-kind="wallpaper" data-tid="${t.id}" title="${uiEsc(t.name)}">
          ${uiThemeSwatchImg(t.id, 46, 30)}
          <span class="mv-deco-item-name">${uiEsc(t.name)}</span>
        </button>
      `).join('');
      const floors = FLOOR_THEMES.map((t) => `
        <button type="button" class="mv-deco-item" data-act="apply-theme" data-kind="floor" data-tid="${t.id}" title="${uiEsc(t.name)}">
          ${uiThemeSwatchImg(t.id, 46, 30)}
          <span class="mv-deco-item-name">${uiEsc(t.name)}</span>
        </button>
      `).join('');
      rowHtml = walls + floors;
    } else if (uiState.decoTab === 'houses') {
      const mhLv = (snap.mainHouse && snap.mainHouse.level) || 1;
      const upg = `
        <button type="button" class="mv-deco-item" data-act="upgrade-main-house" title="升级主屋">
          ${uiFurnImg('trophy_little', 2)}
          <span class="mv-deco-item-name">${mhLv < 3 ? `升Lv.${mhLv + 1}` : '主屋满级'}</span>
        </button>
      `;
      const houses = Object.values(HOUSE_TYPES).map((ht) => `
        <button type="button" class="mv-deco-item" data-act="visit-house" data-htype="${ht.id}" title="${uiEsc(ht.name)}">
          ${uiFurnImg(ht.isMainHouse ? 'fireplace_brick' : (ht.id === 'stone_library' ? 'bookshelf_tall' : (ht.id === 'mushroom_house' ? 'lantern_paper' : (ht.id === 'tree_house' ? 'plant_potted' : (ht.id === 'windmill_tower' ? 'globe_vintage' : 'kettle_copper')))), 2)}
          <span class="mv-deco-item-name">${uiEsc(ht.name)}</span>
        </button>
      `).join('');
      rowHtml = upg + houses;
    } else {
      const list = FURNITURE_LIST.filter((f) => f.category === uiState.decoTab);
      rowHtml = list.map((f) => `
        <button type="button" class="mv-deco-item ${pmItem === f.id ? 'is-selected' : ''}" data-act="pick-furn" data-fid="${f.id}" title="${uiEsc(f.name)}">
          ${uiFurnImg(f.id, 2, { lit: true, progress: 0.4, stars: 8, kettleState: 'steaming', flagUp: true })}
          <span class="mv-deco-item-name">${uiEsc(f.name)}</span>
        </button>
      `).join('');
    }

    uiSetHtmlIfChanged(elDeco, `
      <div class="mv-deco-top">
        <div class="mv-deco-cats">
          ${catBtns}
          <button type="button" class="mv-cat-chip ${uiState.decoTab === 'themes' ? 'is-active' : ''}" data-act="deco-tab" data-tab="themes">墙地</button>
          <button type="button" class="mv-cat-chip ${uiState.decoTab === 'houses' ? 'is-active' : ''}" data-act="deco-tab" data-tab="houses">小屋</button>
        </div>
        <button type="button" class="mv-pill is-sage" style="padding:4px 11px;font-size:11px;" data-act="close-deco">完成</button>
      </div>
      <div class="mv-deco-row">${rowHtml}</div>
    `);
  }

  // ----- Render: Compact Garden Popover -----
  function uiRenderGardenPopover() {
    elGardenPop.classList.toggle('is-open', uiState.gardenPopOpen);
    if (!uiState.gardenPopOpen) {
      uiSetHtmlIfChanged(elGardenPop, '');
      return;
    }
    const plots = (snap && snap.gardenPlots) || [];
    const plot = plots.find((p) => p.id === uiState.gardenPlotId) || plots[0] || { id: 'plot_0', cropId: null, stage: 0 };
    const vw = typeof window !== 'undefined' ? window.innerWidth : 1280;
    const vh = typeof window !== 'undefined' ? window.innerHeight : 800;
    elGardenPop.style.left = Math.max(12, Math.min(vw - 256, uiState.gardenPos.x)) + 'px';
    elGardenPop.style.top = Math.max(20, Math.min(vh - 180, uiState.gardenPos.y)) + 'px';

    if (!plot.cropId) {
      const seedBtns = CROP_LIST.map((c) => `
        <button type="button" class="mv-pill" style="justify-content:flex-start;" data-act="garden-plant" data-plot="${uiEsc(plot.id)}" data-crop="${c.id}">
          ${uiItemImg(c.itemId, 1)}<span>${uiEsc(c.name)}</span>
        </button>
      `).join('');
      uiSetHtmlIfChanged(elGardenPop, `
        <div class="mv-sec-label">
          <span>播种</span>
          <button type="button" class="mv-close-x" style="width:22px;height:22px;" data-act="close-garden" aria-label="关闭">${uiSvg('close', 11)}</button>
        </div>
        <div style="display:grid;grid-template-columns:1fr 1fr;gap:6px;">${seedBtns}</div>
      `);
    } else {
      const crop = CROP_LIST.find((c) => c.id === plot.cropId) || CROP_LIST[0];
      const ripe = (plot.stage || 0) >= 3;
      uiSetHtmlIfChanged(elGardenPop, `
        <div class="mv-sec-label">
          <span style="display:inline-flex;align-items:center;gap:6px;">${uiItemImg(crop.itemId, 2)}<span>${uiEsc(crop.name)}</span></span>
          <button type="button" class="mv-close-x" style="width:22px;height:22px;" data-act="close-garden" aria-label="关闭">${uiSvg('close', 11)}</button>
        </div>
        ${ripe
          ? `<button type="button" class="mv-pill is-sage" data-act="garden-harvest" data-plot="${uiEsc(plot.id)}">收获</button>`
          : `<button type="button" class="mv-pill is-gold" data-act="garden-water" data-plot="${uiEsc(plot.id)}">${plot.watered ? '再浇点水' : '浇水'}</button>`}
      `);
    }
  }

  // ----- Render: Compact Tactile Resident Popover (Zero Stat Bars, Zero 12-Card Wall) -----
  function uiBuildResidentPopoverHtml() {
    const res = uiGetResident(uiState.journalResidentId || (snap && snap.activeResidentId));
    if (!res) return '';

    const residents = (snap && Array.isArray(snap.residents)) ? snap.residents : [];
    const others = residents.filter((r) => r.id !== res.id);
    const switcherHtml = others.length > 0
      ? `<div class="mv-mini-switchers">${others.map((o) => `
          <button type="button" class="mv-mini-avatar-btn" data-act="switch-journal-res" data-rid="${uiEsc(o.id)}" title="${uiEsc(o.name)}">
            ${uiResidentPortraitHtml(o)}
          </button>
        `).join('')}</div>`
      : '';

    const traitTags = (res.traits || []).slice(0, 2).map((t) => {
      const td = TRAITS_DEFS[t];
      return `<span class="mv-trait-pill" style="background:${(td && td.badgeColor) || '#8a6349'};">${uiEsc(t)}</span>`;
    }).join('');

    let posStyle = '';
    let anchorCls = '';
    if (uiState.journalPos && typeof window !== 'undefined') {
      const vw = window.innerWidth || 1280;
      const vh = window.innerHeight || 800;
      const left = Math.max(14, Math.min(vw - 366, Math.round(uiState.journalPos.x - 176)));
      const top = Math.max(16, Math.min(vh - 300, Math.round(uiState.journalPos.y - 24)));
      posStyle = `style="left:${left}px;top:${top}px;"`;
      anchorCls = 'mv-card-anchored';
    }

    if (uiState.journalView === 'diary') {
      const diaries = Array.isArray(res.diary) ? res.diary.slice(-4).reverse() : [];
      const photos = Array.isArray(snap && snap.photoWall) ? snap.photoWall.slice(-6).reverse() : [];
      return `
        <div class="mv-card mv-res-pop ${anchorCls}" ${posStyle} role="dialog" aria-modal="true" aria-label="${uiEsc(res.name)} 的日记">
          <div class="mv-res-head">
            <div style="display:flex;align-items:center;gap:8px;">
              <button type="button" class="mv-pill" style="padding:4px 10px;font-size:11.5px;" data-act="journal-view-main">${uiSvg('back', 12)}<span>返回</span></button>
              <span class="mv-res-name">${uiEsc(res.shortLabel || res.name)}的日记</span>
            </div>
            <div class="mv-res-head-right">
              <button type="button" class="mv-icon-mini" data-act="res-photo" data-rid="${uiEsc(res.id)}" title="拍一张">${uiSvg('camera', 13)}</button>
              <button type="button" class="mv-close-x" data-act="close-modal" aria-label="关闭">${uiSvg('close', 13)}</button>
            </div>
          </div>
          <div class="mv-diary-list">
            ${diaries.length > 0 ? diaries.map((d) => `
              <div class="mv-diary-card">
                <div class="mv-diary-date">${uiEsc(d.dateKey || '今日')}${d.mood ? ` · ${uiEsc(d.mood)}` : ''}</div>
                <div>${uiEsc(d.text)}</div>
              </div>
            `).join('') : '<div class="mv-diary-card">今晚灯亮时，她会写下第一页。</div>'}
          </div>
          ${photos.length > 0 ? `
            <div class="mv-polaroid-strip">
              ${photos.map((p) => `
                <div class="mv-polaroid-mini">
                  <div class="mv-polaroid-pic" style="background:linear-gradient(180deg,${uiEsc(p.sky || '#a7ccf0')} 0 58%,${uiEsc(p.hill || '#6ea258')} 58% 100%);">
                    ${p.dataUrl ? `<img src="${uiEsc(p.dataUrl)}" alt="${uiEsc(p.title || '')}" />` : ''}
                  </div>
                  <div class="mv-polaroid-cap">${uiEsc(p.title || p.dateKey || '合影')}</div>
                </div>
              `).join('')}
            </div>
          ` : ''}
        </div>
      `;
    }

    // Main View: Portrait + Name + 2 Traits + Warm Thought + Chat Pill + 5 Short Icon Pills
    const chatLog = Array.isArray(res.chatLog) ? res.chatLog : [];
    let latestLine = '';
    for (let i = chatLog.length - 1; i >= 0; i--) {
      if (chatLog[i] && !chatLog[i].isUser && chatLog[i].text) {
        latestLine = chatLog[i].text;
        break;
      }
    }
    const thoughtText = latestLine || res.currentActivity || '在微风里慢慢散步';
    const isTakingHer = Boolean(snap && snap.controlMode === 'takeover' && snap.activeResidentId === res.id);

    let giftTrayHtml = '';
    if (uiState.giftTrayOpen) {
      const inv = Object.assign({}, (snap && snap.islandInventory) || {}, res.inventory || {});
      const picks = Object.entries(inv)
        .filter(([id, qty]) => qty > 0 && ITEMS_CATALOG[id] && ['food', 'crop', 'gift', 'foraged'].includes(ITEMS_CATALOG[id].category))
        .slice(0, 6);
      const slots = [];
      for (let i = 0; i < 6; i++) {
        const entry = picks[i];
        if (entry) {
          const [itemId, qty] = entry;
          const it = ITEMS_CATALOG[itemId];
          const actionKind = (it.category === 'food' || it.category === 'crop') ? 'feed' : 'gift';
          slots.push(`
            <button type="button" class="mv-gift-slot" data-act="send-gift-item" data-kind="${actionKind}" data-itemid="${uiEsc(itemId)}" data-rid="${uiEsc(res.id)}" title="${uiEsc(it.name)}">
              ${uiItemImg(itemId, 2)}
              <span class="mv-gift-qty">${qty}</span>
            </button>
          `);
        } else {
          slots.push('<div class="mv-gift-slot" style="opacity:0.35;cursor:default;"></div>');
        }
      }
      giftTrayHtml = `
        <div class="mv-gift-grid">${slots.join('')}</div>
        <button type="button" class="mv-pill" style="width:100%;padding:5px 0;font-size:11px;margin-top:6px;" data-act="open-backpack-res" data-rid="${uiEsc(res.id)}">${uiFurnImg('chest_treasure', 1)}<span>打开口袋</span></button>
      `;
    }

    return `
      <div class="mv-card mv-res-pop ${anchorCls}" ${posStyle} role="dialog" aria-modal="true" aria-label="${uiEsc(res.name)}">
        <div class="mv-res-head">
          <div class="mv-res-id">
            <div class="mv-res-avatar">${uiResidentPortraitHtml(res)}</div>
            <div class="mv-res-name-block">
              <div class="mv-res-name">${uiEsc(res.name)}</div>
              <div class="mv-res-traits">${traitTags}</div>
            </div>
          </div>
          <div class="mv-res-head-right">
            ${switcherHtml}
            <button type="button" class="mv-icon-mini" data-act="open-backpack-res" data-rid="${uiEsc(res.id)}" title="随身小包">${uiFurnImg('chest_treasure', 1)}</button>
            <button type="button" class="mv-icon-mini" data-act="res-profile" data-rid="${uiEsc(res.id)}" title="伙伴档案">${uiSvg('sparkle', 13)}</button>
            <button type="button" class="mv-close-x" data-act="close-modal" aria-label="关闭">${uiSvg('close', 13)}</button>
          </div>
        </div>

        <div class="mv-res-speech">「${uiEsc(thoughtText)}」</div>

        <form class="mv-chat-pill" data-form="journal-chat" data-rid="${uiEsc(res.id)}">
          <input type="text" name="chatText" placeholder="跟她聊一句…" maxlength="120" autocomplete="off" />
          <button type="submit" class="mv-chat-send" aria-label="发送">${uiSvg('send', 13)}</button>
        </form>

        <div class="mv-res-pills">
          <button type="button" class="mv-pill" data-act="res-poke" data-rid="${uiEsc(res.id)}">${uiSvg('heart', 12)}<span>摸摸头</span></button>
          <button type="button" class="mv-pill ${uiState.giftTrayOpen ? 'is-gold' : ''}" data-act="res-toggle-gift">${uiItemImg('snack_strawberry_cake', 1)}<span>送心意</span></button>
          <button type="button" class="mv-pill" data-act="res-focus" data-rid="${uiEsc(res.id)}">${uiFurnImg('hourglass_wood', 1, { progress: 0.35 })}<span>陪我专注</span></button>
          <button type="button" class="mv-pill ${isTakingHer ? 'is-sage' : ''}" data-act="res-takeover" data-rid="${uiEsc(res.id)}">${uiSvg('hand', 12)}<span>${isTakingHer ? '放手' : '接管她'}</span></button>
          <button type="button" class="mv-pill" data-act="journal-view-diary">${uiSvg('book', 12)}<span>日记</span></button>
        </div>

        ${giftTrayHtml}
      </div>
    `;
  }

  // ----- Render: Minimal Focus Setup Card (15分 · 25分 · 45分 + 开始陪伴) -----
  function uiBuildFocusModalHtml() {
    const mins = [15, 25, 45];
    return `
      <div class="mv-card is-tiny" role="dialog" aria-modal="true" aria-label="专注陪伴">
        <div class="mv-card-head">
          <div class="mv-card-title">
            ${uiFurnImg('hourglass_wood', 2, { progress: 0.3 })}
            <span>专注陪伴</span>
          </div>
          <button type="button" class="mv-close-x" data-act="close-modal" aria-label="关闭">${uiSvg('close', 13)}</button>
        </div>
        <div class="mv-card-body">
          <div class="mv-focus-durs">
            ${mins.map((m) => `
              <button type="button" class="mv-focus-dur-btn ${uiState.focusDraft.plannedMinutes === m ? 'is-active' : ''}" data-act="focus-dur" data-min="${m}">${m}分</button>
            `).join('')}
          </div>
          <button type="button" class="mv-pill is-sage" style="width:100%;padding:10px 0;font-size:13px;" data-act="focus-start">开始陪伴</button>
        </div>
      </div>
    `;
  }

  // ----- Render: Minimal Island Shop Wooden Tray (6 Sprites + Stars + Heart Tag) -----
  function uiBuildShopModalHtml() {
    const shop = (snap && snap.shop) || { items: [] };
    const res = uiGetResident(snap && snap.activeResidentId);
    const items = Array.isArray(shop.items) ? shop.items.slice(0, 6) : [];

    const slotsHtml = items.map((it) => {
      const isWish = shop.suggestedItemId === it.itemId;
      let artHtml = '';
      if (it.kind === 'furniture') artHtml = uiFurnImg(it.itemId, 2, { lit: true, progress: 0.4, stars: 6 });
      else if (it.kind === 'wallpaper' || it.kind === 'floor') artHtml = uiThemeSwatchImg(it.itemId, 48, 32);
      else artHtml = uiItemImg(it.itemId, 2);

      return `
        <button type="button" class="mv-shop-tile ${isWish ? 'is-wish' : ''} ${it.sold ? 'is-sold' : ''}" ${it.sold ? 'disabled' : ''} data-act="shop-suggest" data-itemid="${uiEsc(it.itemId)}" title="${uiEsc(it.name)}">
          ${isWish && !it.sold ? `<span class="mv-wish-tag">${uiSvg('heart', 9)}心愿</span>` : ''}
          ${it.sold ? '<span class="mv-sold-tag">已带走</span>' : ''}
          <div class="mv-shop-art">${artHtml}</div>
          <div class="mv-shop-name">${uiEsc(it.name)}</div>
          <div class="mv-star-row">${uiSvg('star', 11)}<span>${it.starCost || 1}</span></div>
        </button>
      `;
    }).join('');

    return `
      <div class="mv-card" role="dialog" aria-modal="true" aria-label="岛上小摊">
        <div class="mv-card-head is-awning">
          <div class="mv-card-title">
            ${uiFurnImg('star_jar', 2, { stars: Math.max(2, (snap && snap.starJar && snap.starJar.stars) || 4) })}
            <span>岛上小摊</span>
          </div>
          <button type="button" class="mv-close-x" data-act="close-modal" aria-label="关闭">${uiSvg('close', 13)}</button>
        </div>
        <div class="mv-card-body">
          <div class="mv-shop-grid">${slotsHtml}</div>
          <button type="button" class="mv-pill is-gold" style="width:100%;padding:9px 0;font-size:13px;" data-act="shop-browse" data-rid="${uiEsc(res ? res.id : '')}">请她来看看</button>
        </div>
      </div>
    `;
  }

  // ----- Render: Compact Mailbox Modal -----
  function uiBuildMailboxModalHtml() {
    const mb = (snap && snap.mailbox) || { letters: [] };
    const letters = Array.isArray(mb.letters) ? mb.letters : [];
    return `
      <div class="mv-card" role="dialog" aria-modal="true" aria-label="邮筒">
        <div class="mv-card-head">
          <div class="mv-card-title">
            ${uiItemImg('letter_arrival', 2)}
            <span>邮筒</span>
          </div>
          <button type="button" class="mv-close-x" data-act="close-modal" aria-label="关闭">${uiSvg('close', 13)}</button>
        </div>
        <div class="mv-card-body">
          ${letters.length > 0 ? letters.map((l) => `
            <div class="mv-diary-card">
              <div class="mv-diary-date">${uiEsc(l.title || '来信')} · ${uiEsc(l.from || '')}</div>
              <div>${uiEsc(l.body || '')}</div>
              ${!l.read ? `<div style="margin-top:8px;"><button type="button" class="mv-pill is-sage" style="padding:4px 10px;font-size:11px;" data-act="read-letter" data-lid="${uiEsc(l.id)}">收好</button></div>` : ''}
            </div>
          `).join('') : '<div class="mv-diary-card">邮筒空空的，静悄悄的。</div>'}
        </div>
      </div>
    `;
  }

  // ----- Render: Compact Offline Postcard Modal -----
  function uiBuildOfflineModalHtml() {
    const rep = uiState.offlineReport || { summaryText: '欢迎回到小岛', events: [], foundItems: [] };
    const evs = Array.isArray(rep.events) ? rep.events.slice(0, 5) : [];
    const found = Array.isArray(rep.foundItems) ? rep.foundItems.slice(0, 4) : [];
    return `
      <div class="mv-card" role="dialog" aria-modal="true" aria-label="岛屿明信片">
        <div class="mv-card-head">
          <div class="mv-card-title">
            ${uiItemImg('keepsake_polaroid', 2)}
            <span>离开时的日常</span>
          </div>
          <button type="button" class="mv-close-x" data-act="close-modal" aria-label="关闭">${uiSvg('close', 13)}</button>
        </div>
        <div class="mv-card-body">
          <div style="font-size:12.5px;font-weight:700;color:#5c3e32;">${uiEsc(rep.summaryText || '大家都很想你')}</div>
          ${evs.map((e) => `<div class="mv-diary-card">${uiEsc(e.text)}</div>`).join('')}
          ${found.length > 0 ? `
            <div class="mv-row-wrap">
              ${found.map((f) => `<span class="mv-pill" style="cursor:default;padding:4px 9px;font-size:11px;">${uiItemImg(f.itemId, 1)}<span>${uiEsc(f.itemName)}</span></span>`).join('')}
            </div>
          ` : ''}
          <button type="button" class="mv-pill is-sage" style="width:100%;padding:9px 0;" data-act="close-modal">回到小岛</button>
        </div>
      </div>
    `;
  }

  // ----- Render: Compact Settings Modal (With Discreet Debug Toggle) -----
  function uiBuildSettingsModalHtml() {
    const st = (snap && snap.settings) || { hd2dQuality: 2, pixelScale: 2, audioEnabled: true, windMix: 0.48, rainMix: 0, fireMix: 0.48 };
    const residents = (snap && snap.residents) || [];
    const brainCfgs = (snap && snap.brainConfigs) || {};
    const connStats = (snap && snap.connectionStatuses) || {};

    let bodyHtml = '';
    if (uiState.settingsTab === 'general') {
      bodyHtml = `
        <div class="mv-sec-label"><span>画面光影</span></div>
        <div class="mv-row-wrap">
          ${[{ q: 2, t: '高' }, { q: 1, t: '中' }, { q: 0, t: '纯像素' }].map((o) => `
            <button type="button" class="mv-pill ${st.hd2dQuality === o.q ? 'is-sage' : ''}" data-act="set-hd2d" data-q="${o.q}">${o.t}</button>
          `).join('')}
        </div>

        <div class="mv-sec-label"><span>像素缩放</span></div>
        <div class="mv-row-wrap">
          ${[1, 2, 3, 4].map((sc) => `
            <button type="button" class="mv-pill ${st.pixelScale === sc ? 'is-sage' : ''}" data-act="set-scale" data-sc="${sc}">${sc}x</button>
          `).join('')}
        </div>

        <div class="mv-sec-label">
          <span>环境音</span>
          <button type="button" class="mv-pill ${st.audioEnabled ? 'is-sage' : ''}" style="padding:3px 10px;font-size:11px;" data-act="toggle-audio">${st.audioEnabled ? '开启' : '静音'}</button>
        </div>
        <label class="mv-slider-row"><span>微风</span><input type="range" min="0" max="1" step="0.05" value="${st.windMix ?? 0.48}" data-range="windMix" /></label>
        <label class="mv-slider-row"><span>细雨</span><input type="range" min="0" max="1" step="0.05" value="${st.rainMix ?? 0}" data-range="rainMix" /></label>
        <label class="mv-slider-row"><span>篝火</span><input type="range" min="0" max="1" step="0.05" value="${st.fireMix ?? 0.48}" data-range="fireMix" /></label>

        <div style="display:flex;align-items:center;justify-content:space-between;padding-top:4px;border-top:1px dashed #e1d0b5;">
          <button type="button" class="mv-link-subtle" data-act="open-mailbox">查看邮筒</button>
          <button type="button" class="mv-link-subtle" data-act="toggle-debug-from-settings">${uiState.debugOpen ? '关闭调试面板' : '开发者调试 (`)'}</button>
        </div>
      `;
    } else if (uiState.settingsTab === 'agents') {
      bodyHtml = residents.map((r) => {
        const cfg = brainCfgs[r.id] || { backend: 'rule', maibot: {}, hermes: {} };
        const mb = cfg.maibot || {};
        const hm = cfg.hermes || {};
        const cstat = connStats[r.id] || { state: 'rule', label: CONNECTION_STATE_LABELS.rule };
        const bots = uiState.maibotBotsCache[r.id] || [];
        return `
          <form class="mv-agent-card" data-form="agent-cfg" data-rid="${uiEsc(r.id)}">
            <div style="display:flex;align-items:center;justify-content:space-between;gap:8px;">
              <strong style="font-size:12.5px;">${uiEsc(r.name)}</strong>
              <span class="mv-conn-badge ${uiConnBadgeClass(cstat.state)}">${uiEsc(cstat.label || CONNECTION_STATE_LABELS[cstat.state] || '本地规则')}</span>
            </div>
            <select class="mv-input" name="backend" data-agent-backend-select="${uiEsc(r.id)}">
              <option value="rule" ${cfg.backend === 'rule' ? 'selected' : ''}>本地规则 (RuleBrain)</option>
              <option value="maibot" ${cfg.backend === 'maibot' ? 'selected' : ''}>MaiBot 接入</option>
              <option value="hermes" ${cfg.backend === 'hermes' ? 'selected' : ''}>Hermes 网关</option>
            </select>
            ${cfg.backend === 'maibot' ? `
              <div class="mv-form-grid">
                <label class="mv-field"><span>Host</span><input class="mv-input" name="mbHost" value="${uiEsc(mb.hostUrl || 'http://127.0.0.1:8001')}" /></label>
                <label class="mv-field"><span>密码</span><input class="mv-input" type="password" name="mbPass" value="${uiEsc(mb.password || '')}" /></label>
                <label class="mv-field">
                  <span>Bot</span>
                  ${bots.length > 0
                    ? `<select class="mv-input" name="mbBotId">${bots.map((b) => `<option value="${uiEsc(b.id || b)}" ${mb.botId === (b.id || b) ? 'selected' : ''}>${uiEsc(b.name || b.id || b)}</option>`).join('')}</select>`
                    : `<input class="mv-input" name="mbBotId" value="${uiEsc(mb.botId || '')}" placeholder="bot_id" />`}
                </label>
                <label class="mv-field">
                  <span>模式</span>
                  <select class="mv-input" name="mbMode">
                    <option value="valley_ext" ${mb.mode !== 'chat_bridge' ? 'selected' : ''}>valley_ext</option>
                    <option value="chat_bridge" ${mb.mode === 'chat_bridge' ? 'selected' : ''}>chat_bridge</option>
                  </select>
                </label>
              </div>
              <div class="mv-row-wrap">
                <button type="button" class="mv-pill" data-act="maibot-fetch-bots" data-rid="${uiEsc(r.id)}">拉取 Bot</button>
                <button type="submit" class="mv-pill is-sage">连接</button>
              </div>
            ` : (cfg.backend === 'hermes' ? `
              <div class="mv-form-grid">
                <label class="mv-field"><span>Gateway</span><input class="mv-input" name="hmUrl" value="${uiEsc(hm.baseUrl || 'http://127.0.0.1:8642/v1')}" /></label>
                <label class="mv-field"><span>API Key</span><input class="mv-input" type="password" name="hmKey" value="${uiEsc(hm.apiKey || '')}" /></label>
                <label class="mv-field"><span>Session</span><input class="mv-input" name="hmSess" value="${uiEsc(hm.sessionId || ('mai-' + r.id))}" /></label>
                <label class="mv-field"><span>Model</span><input class="mv-input" name="hmModel" value="${uiEsc(hm.model || 'hermes-agent')}" /></label>
              </div>
              <div><button type="submit" class="mv-pill is-sage">启用</button></div>
            ` : `
              <div><button type="submit" class="mv-pill">保存</button></div>
            `)}
          </form>
        `;
      }).join('');
    } else {
      bodyHtml = `
        <div class="mv-row-wrap">
          <button type="button" class="mv-pill is-sage" data-act="save-export">导出</button>
          <button type="button" class="mv-pill is-gold" data-act="save-import-apply">导入</button>
          <button type="button" class="mv-pill is-coral" data-act="save-reset">重置小岛</button>
        </div>
        <textarea class="mv-input" data-slot="save-json-box" rows="5" placeholder="粘贴或导出 JSON 存档…"></textarea>
      `;
    }

    return `
      <div class="mv-card is-wide" role="dialog" aria-modal="true" aria-label="设置">
        <div class="mv-card-head" style="border-bottom:none;padding-bottom:8px;">
          <div class="mv-card-title">${uiSvg('gear', 15)}<span>设置</span></div>
          <button type="button" class="mv-close-x" data-act="close-modal" aria-label="关闭">${uiSvg('close', 13)}</button>
        </div>
        <div class="mv-tabs-mini">
          <button type="button" class="mv-cat-chip ${uiState.settingsTab === 'general' ? 'is-active' : ''}" data-act="settings-tab" data-tab="general">画面</button>
          <button type="button" class="mv-cat-chip ${uiState.settingsTab === 'agents' ? 'is-active' : ''}" data-act="settings-tab" data-tab="agents">灵魂</button>
          <button type="button" class="mv-cat-chip ${uiState.settingsTab === 'save' ? 'is-active' : ''}" data-act="settings-tab" data-tab="save">存档</button>
        </div>
        <div class="mv-card-body">${bodyHtml}</div>
      </div>
    `;
  }

  // ----- Render: Cozy Tarkov x Klotski ("华容道") Multi-Size Spatial Grid Backpack Modal -----
  function uiBpGetResident() {
    return uiGetResident(uiState.backpackResidentId || (snap && snap.activeResidentId));
  }

  function uiBpGetGridByKey(key, resOverride) {
    const res = resOverride || uiBpGetResident();
    if (key === 'storage' || key === 'storage:island') {
      return (snap && snap.storageGrid) || { id: 'storage:island', cols: 10, rows: 7, items: [] };
    }
    if (key === 'satchel' || (key && String(key).startsWith('satchel:'))) {
      return (res && res.satchelGrid) || { id: 'satchel:' + (res ? res.id : 'marina'), cols: 4, rows: 3, items: [] };
    }
    return (res && res.pocketGrid) || { id: 'pocket:' + (res ? res.id : 'marina'), cols: 6, rows: 4, items: [] };
  }

  function uiBpUsedCells(grid) {
    if (!grid || !Array.isArray(grid.items)) return 0;
    let total = 0;
    for (let i = 0; i < grid.items.length; i++) {
      const fp = getGridFootprint(grid.items[i].itemId, Boolean(grid.items[i].rotated));
      total += fp.w * fp.h;
    }
    return total;
  }

  function uiBpCategoryClass(itemId, kind) {
    if (kind === 'furniture') return 'is-cat-furniture';
    const meta = getGridItemMeta(itemId, kind);
    if (meta.category === 'food') return 'is-cat-food';
    if (meta.category === 'gift' || meta.category === 'keepsake') return 'is-cat-gift';
    return 'is-cat-botanical';
  }

  function uiBpItemArtHtml(itemId, kind, effW, effH, rotated) {
    const area = effW * effH;
    const scale = area >= 4 ? 3 : 2;
    const rawImg = kind === 'furniture'
      ? uiFurnImg(itemId, scale, { lit: true, progress: 0.35, stars: 4 })
      : uiItemImg(itemId, scale);
    const maxWCells = rotated ? effH : effW;
    const maxHCells = rotated ? effW : effH;
    const boxStyle = `width:calc(var(--mv-cell) * ${maxWCells} - 8px);height:calc(var(--mv-cell) * ${maxHCells} - 8px);`;
    const innerStyle = `max-width:100%;max-height:100%;width:auto;height:auto;`;
    const styledImg = rawImg.replace('<img ', `<img style="${innerStyle}" `);
    return `<span class="mv-bp-item-art ${rotated ? 'is-rotated' : ''}" style="${boxStyle}">${styledImg}</span>`;
  }

  function uiBpRenderGridBox(containerKey, title, themeCls, grid) {
    const cols = (grid && grid.cols) || (GRID_CONTAINER_SPECS[containerKey] && GRID_CONTAINER_SPECS[containerKey].cols) || 6;
    const rows = (grid && grid.rows) || (GRID_CONTAINER_SPECS[containerKey] && GRID_CONTAINER_SPECS[containerKey].rows) || 4;
    const items = (grid && Array.isArray(grid.items)) ? grid.items : [];
    const used = uiBpUsedCells(grid);
    const cap = cols * rows;

    const itemsHtml = items.map((entry) => {
      const fp = getGridFootprint(entry.itemId, Boolean(entry.rotated));
      const meta = getGridItemMeta(entry.itemId, entry.kind);
      const catCls = uiBpCategoryClass(entry.itemId, entry.kind);
      const isSel = Boolean(uiState.bpSelected && uiState.bpSelected.container === containerKey && uiState.bpSelected.uid === entry.uid);
      const isDrag = Boolean(uiBpDrag && uiBpDrag.dragging && uiBpDrag.fromContainer === containerKey && uiBpDrag.uid === entry.uid);
      const style = `left:calc(var(--mv-cell) * ${entry.gx} + 1px);top:calc(var(--mv-cell) * ${entry.gy} + 1px);width:calc(var(--mv-cell) * ${fp.w} - 2px);height:calc(var(--mv-cell) * ${fp.h} - 2px);`;
      const showSize = fp.w * fp.h > 1;
      const showQty = (Number(entry.qty) || 1) > 1;
      return `
        <div
          class="mv-bp-item ${catCls} ${isSel ? 'is-selected' : ''} ${isDrag ? 'is-dragging' : ''}"
          style="${style}"
          data-bp-item="1"
          data-act="bp-select-item"
          data-container="${uiEsc(containerKey)}"
          data-uid="${uiEsc(entry.uid)}"
          data-itemid="${uiEsc(entry.itemId)}"
          data-kind="${uiEsc(entry.kind)}"
          title="${uiEsc(meta.name)} (${fp.w}×${fp.h}${entry.rotated ? ' 已旋转' : ''})"
        >
          ${uiBpItemArtHtml(entry.itemId, entry.kind, fp.w, fp.h, Boolean(entry.rotated))}
          ${showSize ? `<span class="mv-bp-size-tag">${fp.w}×${fp.h}</span>` : ''}
          ${showQty ? `<span class="mv-bp-qty-tag">×${entry.qty}</span>` : ''}
        </div>
      `;
    }).join('');

    return `
      <div class="mv-bp-box ${themeCls}">
        <div class="mv-bp-box-head">
          <div class="mv-bp-box-title">
            <span>${uiEsc(title)}</span>
            <span class="mv-bp-box-cap">${used}/${cap}</span>
          </div>
          <button type="button" class="mv-bp-sort-btn" data-act="bp-sort" data-container="${uiEsc(containerKey)}">整理</button>
        </div>
        <div class="mv-bp-grid-well">
          <div
            class="mv-bp-grid ${themeCls}"
            style="width:calc(var(--mv-cell) * ${cols});height:calc(var(--mv-cell) * ${rows});"
            data-bp-grid="${uiEsc(containerKey)}"
            data-cols="${cols}"
            data-rows="${rows}"
          >
            <div class="mv-bp-grid-cell-hit" data-act="bp-cell-click" data-container="${uiEsc(containerKey)}"></div>
            ${itemsHtml}
            <div class="mv-bp-preview" data-bp-preview="${uiEsc(containerKey)}"></div>
          </div>
        </div>
      </div>
    `;
  }

  function uiBpRenderCraftPanel(res) {
    const combined = {};
    const addMap = (m) => {
      if (!m || typeof m !== 'object') return;
      for (const [k, v] of Object.entries(m)) {
        combined[k] = (combined[k] || 0) + (Number(v) || 0);
      }
    };
    addMap(snap && snap.islandInventory);
    if (res) addMap(res.inventory);

    const cardsHtml = RECIPES_CATALOG.map((rec) => {
      const ok = canCraftRecipe(rec.id, combined);
      const ingsHtml = (rec.ingredients || []).map((ing) => {
        const have = combined[ing.itemId] || 0;
        const enough = have >= ing.qty;
        return `<span class="mv-bp-recipe-ing ${enough ? 'is-ok' : 'is-lack'}" title="${uiEsc((ITEMS_CATALOG[ing.itemId] && ITEMS_CATALOG[ing.itemId].name) || ing.itemId)}">${uiItemImg(ing.itemId, 1)}<span>${have}/${ing.qty}</span></span>`;
      }).join('');
      return `
        <div class="mv-bp-recipe-card">
          <div class="mv-bp-recipe-left">
            ${uiItemImg(rec.outputId, 2)}
            <div class="mv-bp-recipe-info">
              <div class="mv-bp-recipe-name">${uiEsc(rec.name)}</div>
              <div class="mv-bp-recipe-ings">${ingsHtml}</div>
            </div>
          </div>
          <button
            type="button"
            class="mv-bp-act-btn ${ok ? 'is-sage' : ''}"
            style="${ok ? '' : 'opacity:0.48;cursor:not-allowed;'}"
            ${ok ? '' : 'disabled'}
            data-act="bp-craft"
            data-recipe="${uiEsc(rec.id)}"
            data-rid="${uiEsc(res ? res.id : '')}"
          >制作</button>
        </div>
      `;
    }).join('');

    return `
      <div class="mv-bp-box is-linen">
        <div class="mv-bp-box-head">
          <div class="mv-bp-box-title">
            ${uiFurnImg('kettle_copper', 1, { kettleState: 'steaming' })}
            <span>茶点手作</span>
          </div>
          <span class="mv-bp-box-cap">${RECIPES_CATALOG.length} 道</span>
        </div>
        <div class="mv-bp-craft-grid">${cardsHtml}</div>
      </div>
    `;
  }

  function uiBuildBackpackModalHtml() {
    const residents = (snap && Array.isArray(snap.residents)) ? snap.residents : [];
    const res = uiBpGetResident();
    if (res && uiState.backpackResidentId !== res.id) {
      uiState.backpackResidentId = res.id;
    }

    const pocketGrid = uiBpGetGridByKey('pocket', res);
    const satchelGrid = uiBpGetGridByKey('satchel', res);
    const storageGrid = uiBpGetGridByKey('storage', res);

    // Resolve selected item if still present
    let selEntry = null;
    let selContainer = null;
    if (uiState.bpSelected) {
      const g = uiBpGetGridByKey(uiState.bpSelected.container, res);
      const found = (g && Array.isArray(g.items)) ? g.items.find((it) => it.uid === uiState.bpSelected.uid) : null;
      if (found) {
        selEntry = found;
        selContainer = uiState.bpSelected.container;
      } else {
        uiState.bpSelected = null;
      }
    }

    const switcherHtml = residents.length > 1
      ? `<div class="mv-bp-switcher">${residents.map((r) => `
          <button type="button" class="mv-bp-sw-dot ${res && r.id === res.id ? 'is-active' : ''}" data-act="bp-switch-res" data-rid="${uiEsc(r.id)}" title="${uiEsc(r.shortLabel || r.name)}">
            ${uiResidentPortraitHtml(r)}
          </button>
        `).join('')}</div>`
      : '';

    const rightPaneHtml = uiState.backpackRightTab === 'craft'
      ? uiBpRenderCraftPanel(res)
      : uiBpRenderGridBox('storage', '木箱', 'is-cedar', storageGrid);

    let footerHtml = `<div class="mv-bp-footer-idle">点选整理 · 拖拽华容道摆格 · R / 右键旋转 · Shift 快移</div>`;
    if (selEntry && selContainer) {
      const meta = getGridItemMeta(selEntry.itemId, selEntry.kind);
      const fp = getGridFootprint(selEntry.itemId, Boolean(selEntry.rotated));
      const acts = [];
      if (meta.baseW !== meta.baseH) {
        acts.push(`<button type="button" class="mv-bp-act-btn" data-act="bp-rotate">旋转</button>`);
      }
      if (selEntry.kind === 'furniture') {
        acts.push(`<button type="button" class="mv-bp-act-btn is-sage" data-act="bp-use" data-use="place_furniture">摆放</button>`);
      } else {
        if (meta.category === 'food' || meta.category === 'crop' || meta.category === 'foraged') {
          acts.push(`<button type="button" class="mv-bp-act-btn is-sage" data-act="bp-use" data-use="feed">品尝</button>`);
        }
        acts.push(`<button type="button" class="mv-bp-act-btn" data-act="bp-use" data-use="gift">送她</button>`);
        if (selContainer === 'satchel') {
          acts.push(`<button type="button" class="mv-bp-act-btn" data-act="bp-quick" data-to="pocket">取出</button>`);
        } else {
          acts.push(`<button type="button" class="mv-bp-act-btn" data-act="bp-use" data-use="pack_satchel">装包</button>`);
        }
        if (meta.category === 'food') {
          acts.push(`<button type="button" class="mv-bp-act-btn is-gold" data-act="bp-use" data-use="exchange_star">换星</button>`);
        }
      }
      if (selContainer === 'pocket') {
        acts.push(`<button type="button" class="mv-bp-act-btn" data-act="bp-quick" data-to="storage">存箱</button>`);
      } else if (selContainer === 'storage') {
        acts.push(`<button type="button" class="mv-bp-act-btn" data-act="bp-quick" data-to="pocket">取回</button>`);
      }

      const thumb = selEntry.kind === 'furniture'
        ? uiFurnImg(selEntry.itemId, 1, { lit: true, progress: 0.35 })
        : uiItemImg(selEntry.itemId, 1);

      footerHtml = `
        <div class="mv-bp-sel-meta">
          <span class="mv-bp-sel-thumb">${thumb}</span>
          <span class="mv-bp-sel-name">${uiEsc(meta.name)}</span>
          <span class="mv-bp-sel-dim">${fp.w}×${fp.h}${selEntry.qty > 1 ? ` · ×${selEntry.qty}` : ''}</span>
        </div>
        <div class="mv-bp-actions">${acts.join('')}</div>
      `;
    }

    return `
      <div class="mv-card is-backpack" role="dialog" aria-modal="true" aria-label="背包与木箱">
        <div class="mv-bp-head">
          <div class="mv-bp-head-left">
            <div class="mv-card-title">
              ${uiFurnImg('chest_treasure', 2)}
              <span>${res ? uiEsc(res.shortLabel || res.name) + '的背包' : '随身背包'}</span>
            </div>
            ${switcherHtml}
          </div>
          <div class="mv-bp-head-right">
            <span class="mv-bp-hint-chip">R 旋转 · Shift 快移</span>
            <div class="mv-bp-tabs">
              <button type="button" class="mv-bp-tab ${uiState.backpackRightTab === 'storage' ? 'is-active' : ''}" data-act="bp-right-tab" data-tab="storage">木箱</button>
              <button type="button" class="mv-bp-tab ${uiState.backpackRightTab === 'craft' ? 'is-active' : ''}" data-act="bp-right-tab" data-tab="craft">手作</button>
            </div>
            <button type="button" class="mv-close-x" data-act="close-modal" aria-label="关闭">${uiSvg('close', 13)}</button>
          </div>
        </div>

        <div class="mv-bp-body">
          <div class="mv-bp-col-left">
            ${uiBpRenderGridBox('pocket', '口袋', 'is-linen', pocketGrid)}
            ${uiBpRenderGridBox('satchel', '小包', 'is-satchel', satchelGrid)}
          </div>
          <div class="mv-bp-col-right">
            ${rightPaneHtml}
          </div>
        </div>

        <div class="mv-bp-footer">${footerHtml}</div>
      </div>
    `;
  }

  // ----- Render: Modal Backdrop Router -----
  function uiRenderModals(force) {
    let html = '';
    if (uiState.journalOpen) html = uiBuildResidentPopoverHtml();
    else if (uiState.backpackOpen) html = uiBuildBackpackModalHtml();
    else if (uiState.focusModalOpen) html = uiBuildFocusModalHtml();
    else if (uiState.shopOpen) html = uiBuildShopModalHtml();
    else if (uiState.mailboxOpen) html = uiBuildMailboxModalHtml();
    else if (uiState.offlineOpen) html = uiBuildOfflineModalHtml();
    else if (uiState.settingsOpen) html = uiBuildSettingsModalHtml();

    const isOpen = Boolean(html);
    const justOpened = isOpen && !uiModalWasOpen;
    elModalBackdrop.classList.toggle('is-open', isOpen);
    elModalBackdrop.classList.toggle('is-anchored', Boolean(uiState.journalOpen && uiState.journalPos));
    uiModalWasOpen = isOpen;

    // Avoid blowing away user's in-progress typing, button press, or live Klotski drag during periodic simulation ticks
    if (!force && isOpen && (uiHasFocusedModalInput() || uiModalPointerDown || (uiBpDrag && uiBpDrag.dragging))) return;
    const changed = uiSetHtmlIfChanged(elModalBackdrop, html);
    if (changed && justOpened) {
      const cardEl = elModalBackdrop.querySelector('.mv-card');
      if (cardEl) cardEl.classList.add('is-entering');
    }
  }

  // ----- Render: Discreet Developer WorldInterface Debug Drawer -----
  function uiRenderDebugDrawer() {
    root.classList.toggle('is-debug-open', uiState.debugOpen);
    elDebug.classList.toggle('is-open', uiState.debugOpen);
    if (!uiState.debugOpen) {
      uiSetHtmlIfChanged(elDebug, '');
      return;
    }
    const tel = (snap && snap.telemetry) || {};
    const budgets = tel.budgets || {};
    const budgetText = Object.entries(budgets)
      .map(([rid, b]) => `${rid}: ${b.used || 0}/${b.limit || 18}`)
      .join(' · ') || '—';
    const snapJson = tel.lastSnapshot
      ? JSON.stringify(tel.lastSnapshot, null, 2)
      : JSON.stringify({ time: snap && snap.clock, scene: snap && snap.sceneMode, active: snap && snap.activeResidentId }, null, 2);
    const evJson = JSON.stringify(tel.pendingEvents || {}, null, 2);
    const valJson = JSON.stringify({ rawReply: tel.lastRawReply || null, validation: tel.lastValidation || null }, null, 2);

    uiSetHtmlIfChanged(elDebug, `
      <div class="mv-card-head">
        <div class="mv-card-title">${uiSvg('terminal', 14)}<span>WorldInterface 调试</span></div>
        <button type="button" class="mv-close-x" data-act="toggle-debug" aria-label="关闭调试">${uiSvg('close', 13)}</button>
      </div>
      <div class="mv-debug-body">
        <div class="mv-row-wrap">
          <button type="button" class="mv-pill" style="padding:4px 9px;font-size:11px;" data-act="dbg" data-dact="lighting_day">晴昼</button>
          <button type="button" class="mv-pill" style="padding:4px 9px;font-size:11px;" data-act="dbg" data-dact="lighting_dusk">黄昏</button>
          <button type="button" class="mv-pill" style="padding:4px 9px;font-size:11px;" data-act="dbg" data-dact="lighting_night">月夜</button>
          <button type="button" class="mv-pill" style="padding:4px 9px;font-size:11px;" data-act="dbg" data-dact="weather_rain">细雨</button>
          <button type="button" class="mv-pill" style="padding:4px 9px;font-size:11px;" data-act="dbg" data-dact="event_rainbow">彩虹</button>
          <button type="button" class="mv-pill" style="padding:4px 9px;font-size:11px;" data-act="dbg" data-dact="event_meteor">流星</button>
        </div>
        <div class="mv-row-wrap">
          <button type="button" class="mv-pill" style="padding:4px 9px;font-size:11px;" data-act="dbg" data-dact="trigger_morning_plan">早安</button>
          <button type="button" class="mv-pill" style="padding:4px 9px;font-size:11px;" data-act="dbg" data-dact="trigger_night_diary">日记</button>
          <button type="button" class="mv-pill" style="padding:4px 9px;font-size:11px;" data-act="dbg" data-dact="time_speed" data-dval="1">1x</button>
          <button type="button" class="mv-pill" style="padding:4px 9px;font-size:11px;" data-act="dbg" data-dact="time_speed" data-dval="60">60x</button>
          <button type="button" class="mv-pill" style="padding:4px 9px;font-size:11px;" data-act="dbg" data-dact="time_speed" data-dval="360">360x</button>
          <button type="button" class="mv-pill" style="padding:4px 9px;font-size:11px;" data-act="dbg" data-dact="time_next_day">跨日</button>
        </div>
        <div class="mv-sec-label"><span>预算</span><span>${uiEsc(budgetText)}</span></div>
        <pre class="mv-debug-pre">${uiEsc(snapJson)}</pre>
        <pre class="mv-debug-pre">${uiEsc(evJson)}</pre>
        <pre class="mv-debug-pre">${uiEsc(valJson)}</pre>
      </div>
    `);
  }

  function uiRenderAll(nextSnap, forceModal) {
    if (nextSnap) snap = nextSnap;
    else uiRefreshFromHost();
    uiRenderClockAndIndoor();
    uiRenderPocket();
    uiRenderFocusQuietPill();
    uiRenderPlaceBanner();
    uiRenderDecoStrip();
    uiRenderGardenPopover();
    uiRenderModals(Boolean(forceModal));
    uiRenderDebugDrawer();
    uiRenderTitleScreen();
    uiRenderOverheadBubbles();
  }

  // =========================================================================
  // 4. 统一事件委托
  // =========================================================================
  function uiHandleClick(ev) {
    // Clicking anywhere on Title Overlay enters seamlessly (unless clicking corner preset controls)
    if (uiState.titleOpen && elTitle.contains(ev.target)) {
      const stopNode = ev.target && ev.target.closest ? ev.target.closest('[data-stop-title]') : null;
      if (!stopNode) {
        uiState.titleOpen = false;
        uiState.titlePresetsOpen = false;
        if (uiState.hasSave) uiCallHook('onContinueSave');
        else uiCallHook('onStartSliceMode');
        uiRenderAll(null, true);
        return;
      }
    }

    // Dismiss Pocket popup on outside scrim click
    if (ev.target === elPocketScrim) {
      uiState.pocketOpen = false;
      uiRenderPocket();
      return;
    }

    const btn = ev.target && ev.target.closest ? ev.target.closest('[data-act]') : null;
    if (!btn) {
      if (ev.target === elModalBackdrop) {
        uiCloseAllModals();
        uiRenderModals(true);
      }
      return;
    }
    const act = btn.getAttribute('data-act');

    if (act === 'toggle-pocket') {
      uiState.pocketOpen = !uiState.pocketOpen;
      if (uiState.pocketOpen) {
        uiState.decoOpen = false;
        uiRenderDecoStrip();
      }
      uiRenderPocket();
      return;
    }
    if (act === 'close-modal') {
      uiCloseAllModals();
      uiRenderModals(true);
      return;
    }
    if (act === 'open-backpack') {
      uiOpenBackpack(null, 'pocket');
      return;
    }
    if (act === 'open-backpack-res') {
      const rid = btn.getAttribute('data-rid');
      uiOpenBackpack(rid, 'pocket');
      return;
    }
    if (act === 'bp-switch-res') {
      const rid = btn.getAttribute('data-rid');
      uiBpClearDrag();
      uiState.backpackResidentId = rid;
      uiState.bpSelected = null;
      if (rid) uiCallHook('onSelectResident', rid);
      uiRefreshFromHost();
      uiRenderModals(true);
      return;
    }
    if (act === 'bp-right-tab') {
      const tab = btn.getAttribute('data-tab');
      uiState.backpackRightTab = tab === 'craft' ? 'craft' : 'storage';
      uiRenderModals(true);
      return;
    }
    if (act === 'bp-sort') {
      const container = btn.getAttribute('data-container');
      uiCallHook('onAutoSortGrid', { container, residentId: uiState.backpackResidentId });
      uiRefreshFromHost();
      uiRenderModals(true);
      return;
    }
    if (act === 'bp-select-item') {
      if (Date.now() - uiBpJustDraggedAt < 180) return;
      const container = btn.getAttribute('data-container');
      const uid = btn.getAttribute('data-uid');
      uiState.bpSelected = { container, uid };
      uiRenderModals(true);
      return;
    }
    if (act === 'bp-cell-click') {
      if (Date.now() - uiBpJustDraggedAt < 180) return;
      const container = btn.getAttribute('data-container');
      if (!uiState.bpSelected) return;
      const gridEl = btn.closest('[data-bp-grid]');
      if (!gridEl) return;
      const cols = Math.max(1, Number(gridEl.getAttribute('data-cols')) || 6);
      const rows = Math.max(1, Number(gridEl.getAttribute('data-rows')) || 4);
      const rect = gridEl.getBoundingClientRect();
      const srcGrid = uiBpGetGridByKey(uiState.bpSelected.container);
      const entry = srcGrid && Array.isArray(srcGrid.items) ? srcGrid.items.find((it) => it.uid === uiState.bpSelected.uid) : null;
      if (!entry) return;
      const fp = getGridFootprint(entry.itemId, Boolean(entry.rotated));
      const cellW = Math.max(12, rect.width / cols);
      const cellH = Math.max(12, rect.height / rows);
      let gx = Math.floor((ev.clientX - rect.left) / cellW);
      let gy = Math.floor((ev.clientY - rect.top) / cellH);
      if (cols >= fp.w) gx = Math.max(0, Math.min(cols - fp.w, gx));
      if (rows >= fp.h) gy = Math.max(0, Math.min(rows - fp.h, gy));
      const res = uiCallHook('onMoveGridItem', {
        fromContainer: uiState.bpSelected.container,
        toContainer: container,
        uid: entry.uid,
        gx,
        gy,
        rotated: Boolean(entry.rotated),
        residentId: uiState.backpackResidentId
      });
      if (res && res.ok) {
        uiState.bpSelected = { container, uid: (res.moved && res.moved.uid) || entry.uid };
      }
      uiRefreshFromHost();
      uiRenderModals(true);
      return;
    }
    if (act === 'bp-rotate') {
      if (!uiState.bpSelected) return;
      uiCallHook('onRotateGridItem', {
        container: uiState.bpSelected.container,
        uid: uiState.bpSelected.uid,
        residentId: uiState.backpackResidentId
      });
      uiRefreshFromHost();
      uiRenderModals(true);
      return;
    }
    if (act === 'bp-quick') {
      if (!uiState.bpSelected) return;
      const toContainer = btn.getAttribute('data-to') || undefined;
      const res = uiCallHook('onQuickTransferGridItem', {
        fromContainer: uiState.bpSelected.container,
        toContainer,
        uid: uiState.bpSelected.uid,
        residentId: uiState.backpackResidentId
      });
      if (res && res.ok) {
        const nextC = toContainer || (uiState.bpSelected.container === 'pocket' ? 'storage' : 'pocket');
        uiState.bpSelected = { container: nextC, uid: (res.moved && res.moved.uid) || uiState.bpSelected.uid };
      }
      uiRefreshFromHost();
      uiRenderModals(true);
      return;
    }
    if (act === 'bp-use') {
      if (!uiState.bpSelected) return;
      const useAct = btn.getAttribute('data-use');
      const srcGrid = uiBpGetGridByKey(uiState.bpSelected.container);
      const entry = srcGrid && Array.isArray(srcGrid.items) ? srcGrid.items.find((it) => it.uid === uiState.bpSelected.uid) : null;
      if (!entry) return;
      const payload = {
        container: uiState.bpSelected.container,
        uid: entry.uid,
        itemId: entry.itemId,
        action: useAct,
        residentId: uiState.backpackResidentId
      };
      Promise.resolve(uiCallHook('onUseGridItem', payload)).then((res) => {
        if (useAct === 'place_furniture' && res && res.ok) {
          uiCloseAllModals();
          uiRenderAll(null, true);
          return;
        }
        uiRefreshFromHost();
        uiRenderModals(true);
      });
      return;
    }
    if (act === 'bp-craft') {
      const recipeId = btn.getAttribute('data-recipe');
      const rid = btn.getAttribute('data-rid') || uiState.backpackResidentId;
      uiCallHook('onCraftRecipe', recipeId, rid);
      uiRefreshFromHost();
      uiRenderModals(true);
      return;
    }
    if (act === 'open-journal-active') {
      uiCloseAllModals();
      uiState.journalOpen = true;
      uiState.journalResidentId = (snap && snap.activeResidentId) || (snap && snap.residents && snap.residents[0] && snap.residents[0].id) || null;
      uiState.journalView = 'main';
      uiState.journalPos = null;
      uiRenderPocket();
      uiRenderModals(true);
      return;
    }
    if (act === 'switch-journal-res') {
      const rid = btn.getAttribute('data-rid');
      uiState.journalResidentId = rid;
      uiState.giftTrayOpen = false;
      uiCallHook('onSelectResident', rid);
      uiRenderAll(null, true);
      return;
    }
    if (act === 'journal-view-diary') {
      uiState.journalView = 'diary';
      uiState.giftTrayOpen = false;
      uiRenderModals(true);
      return;
    }
    if (act === 'journal-view-main') {
      uiState.journalView = 'main';
      uiRenderModals(true);
      return;
    }
    if (act === 'res-poke') {
      const rid = btn.getAttribute('data-rid');
      uiCallHook('onInteract', rid, 'poke');
      uiToast('摸了摸她的头');
      uiRenderAll(null, true);
      return;
    }
    if (act === 'res-toggle-gift') {
      uiState.giftTrayOpen = !uiState.giftTrayOpen;
      uiRenderModals(true);
      return;
    }
    if (act === 'send-gift-item') {
      const kind = btn.getAttribute('data-kind') || 'gift';
      const itemId = btn.getAttribute('data-itemid');
      const rid = btn.getAttribute('data-rid');
      uiState.giftTrayOpen = false;
      uiCallHook('onInteract', rid, kind, { itemId });
      uiRenderAll(null, true);
      return;
    }
    if (act === 'res-focus') {
      const rid = btn.getAttribute('data-rid');
      if (rid) uiCallHook('onSelectResident', rid);
      uiCloseAllModals();
      uiState.focusModalOpen = true;
      uiRenderModals(true);
      return;
    }
    if (act === 'res-takeover') {
      const rid = btn.getAttribute('data-rid');
      const isAlready = Boolean(snap && snap.controlMode === 'takeover' && snap.activeResidentId === rid);
      if (rid) uiCallHook('onSelectResident', rid);
      const nextMode = isAlready ? 'hands_off' : 'takeover';
      if (snap) snap.controlMode = nextMode;
      uiCallHook('onToggleControlMode', nextMode);
      uiToast(nextMode === 'takeover' ? '已接管她' : '已放手陪伴');
      uiRenderAll(null, true);
      return;
    }
    if (act === 'res-profile') {
      const rid = btn.getAttribute('data-rid');
      uiCloseAllModals();
      uiRenderModals(true);
      uiCallHook('onOpenCharacterCreator', { mode: 'wardrobe', residentId: rid });
      return;
    }
    if (act === 'res-photo') {
      const rid = btn.getAttribute('data-rid');
      uiCallHook('onInteract', rid, 'photo');
      uiRenderAll(null, true);
      return;
    }
    if (act === 'exit-house') {
      uiCallHook('onExitHouse');
      uiRenderAll();
      return;
    }
    if (act === 'open-creator') {
      uiState.pocketOpen = false;
      uiRenderPocket();
      uiCallHook('onOpenCharacterCreator', { mode: 'create' });
      return;
    }
    if (act === 'open-focus') {
      uiCloseAllModals();
      uiState.focusModalOpen = true;
      uiRenderPocket();
      uiRenderModals(true);
      return;
    }
    if (act === 'focus-dur') {
      uiState.focusDraft.plannedMinutes = Number(btn.getAttribute('data-min')) || 25;
      uiRenderModals(true);
      return;
    }
    if (act === 'focus-start') {
      uiCloseAllModals();
      const payload = {
        residentId: snap && snap.activeResidentId,
        plannedMinutes: uiState.focusDraft.plannedMinutes,
        timerFurnitureKind: uiState.focusDraft.timerFurnitureKind,
        ambiencePreset: uiState.focusDraft.ambiencePreset
      };
      if (!snap.focusSession) snap.focusSession = {};
      snap.focusSession.active = true;
      snap.focusSession.plannedMinutes = payload.plannedMinutes;
      uiCallHook('onStartFocus', payload);
      uiRenderAll(null, true);
      return;
    }
    if (act === 'focus-end') {
      if (snap && snap.focusSession) snap.focusSession.active = false;
      uiCallHook('onFinishFocus', { early: true, instantDemo: false });
      uiRenderAll(null, true);
      return;
    }
    if (act === 'toggle-deco') {
      uiState.pocketOpen = false;
      uiState.decoOpen = !uiState.decoOpen;
      uiRenderPocket();
      uiRenderDecoStrip();
      return;
    }
    if (act === 'close-deco') {
      uiState.decoOpen = false;
      uiRenderDecoStrip();
      return;
    }
    if (act === 'deco-tab') {
      uiState.decoTab = btn.getAttribute('data-tab') || 'seating';
      uiRenderDecoStrip();
      return;
    }
    if (act === 'pick-furn') {
      const fid = btn.getAttribute('data-fid');
      if (snap) snap.placementMode = { active: true, itemId: fid };
      uiCallHook('onStartPlaceFurniture', fid);
      uiRenderPlaceBanner();
      uiRenderDecoStrip();
      return;
    }
    if (act === 'cancel-place') {
      if (snap) snap.placementMode = { active: false, itemId: null };
      uiCallHook('onCancelPlaceFurniture');
      uiRenderPlaceBanner();
      uiRenderDecoStrip();
      return;
    }
    if (act === 'apply-theme') {
      const kind = btn.getAttribute('data-kind');
      const tid = btn.getAttribute('data-tid');
      const spaceId = (snap && snap.activeRoom && snap.activeRoom.spaceId) || 'main_house';
      uiCallHook('onSetRoomTheme', {
        spaceId,
        wallpaperId: kind === 'wallpaper' ? tid : undefined,
        floorId: kind === 'floor' ? tid : undefined
      });
      uiToast('已换好');
      uiRenderAll();
      return;
    }
    if (act === 'upgrade-main-house') {
      uiCallHook('onUpgradeMainHouse');
      uiRenderAll();
      return;
    }
    if (act === 'visit-house') {
      const ht = btn.getAttribute('data-htype');
      uiState.decoOpen = false;
      uiCallHook('onEnterHouse', ht);
      uiRenderAll();
      return;
    }
    if (act === 'open-shop') {
      uiCloseAllModals();
      uiState.shopOpen = true;
      uiRenderPocket();
      uiRenderModals(true);
      return;
    }
    if (act === 'shop-suggest') {
      const iid = btn.getAttribute('data-itemid');
      const res = uiGetResident(snap && snap.activeResidentId);
      const already = Boolean(snap && snap.shop && snap.shop.suggestedItemId === iid);
      const nextId = already ? null : iid;
      if (snap && snap.shop) snap.shop.suggestedItemId = nextId;
      uiCallHook('onSuggestShopItem', res ? res.id : null, nextId);
      uiRenderModals(true);
      return;
    }
    if (act === 'shop-browse') {
      const rid = btn.getAttribute('data-rid') || (snap && snap.activeResidentId);
      uiCloseAllModals();
      uiCallHook('onSendResidentToShop', rid);
      uiRenderAll(null, true);
      return;
    }
    if (act === 'open-mailbox') {
      uiCloseAllModals();
      uiState.mailboxOpen = true;
      uiRenderPocket();
      uiRenderModals(true);
      return;
    }
    if (act === 'read-letter') {
      const lid = btn.getAttribute('data-lid');
      uiCallHook('onReadLetter', lid);
      if (snap && snap.mailbox && Array.isArray(snap.mailbox.letters)) {
        const l = snap.mailbox.letters.find((x) => x.id === lid);
        if (l) l.read = true;
        snap.mailbox.unread = snap.mailbox.letters.some((x) => !x.read);
      }
      uiRenderAll(null, true);
      return;
    }
    if (act === 'open-settings') {
      uiCloseAllModals();
      uiState.settingsOpen = true;
      uiRenderPocket();
      uiRenderModals(true);
      return;
    }
    if (act === 'settings-tab') {
      uiState.settingsTab = btn.getAttribute('data-tab') || 'general';
      uiRenderModals(true);
      return;
    }
    if (act === 'set-hd2d') {
      const q = Number(btn.getAttribute('data-q'));
      if (snap && snap.settings) snap.settings.hd2dQuality = q;
      uiCallHook('onUpdateSettings', { hd2dQuality: q });
      uiRenderModals(true);
      return;
    }
    if (act === 'set-scale') {
      const sc = Number(btn.getAttribute('data-sc'));
      if (snap && snap.settings) snap.settings.pixelScale = sc;
      uiCallHook('onUpdateSettings', { pixelScale: sc });
      uiRenderModals(true);
      return;
    }
    if (act === 'toggle-audio') {
      const next = !(snap && snap.settings && snap.settings.audioEnabled);
      if (snap && snap.settings) snap.settings.audioEnabled = next;
      uiCallHook('onUpdateSettings', { audioEnabled: next });
      uiRenderModals(true);
      return;
    }
    if (act === 'toggle-debug-from-settings') {
      uiState.settingsOpen = false;
      uiState.debugOpen = !uiState.debugOpen;
      if (uiState.debugOpen) uiCallHook('onDebugAction', 'refresh_telemetry');
      uiRenderModals(true);
      uiRenderDebugDrawer();
      return;
    }
    if (act === 'toggle-debug') {
      uiState.debugOpen = !uiState.debugOpen;
      if (uiState.debugOpen) uiCallHook('onDebugAction', 'refresh_telemetry');
      uiRenderDebugDrawer();
      return;
    }
    if (act === 'dbg') {
      const dact = btn.getAttribute('data-dact');
      const dval = btn.getAttribute('data-dval');
      uiCallHook('onDebugAction', dact, dval !== null ? Number(dval) : undefined);
      uiRenderAll();
      return;
    }
    if (act === 'save-export') {
      const exported = uiCallHook('onExportSaveJson');
      const box = root.querySelector('[data-slot="save-json-box"]');
      if (box && typeof exported === 'string') {
        box.value = exported;
        box.select();
        uiToast('已导出存档');
      }
      return;
    }
    if (act === 'save-import-apply') {
      const box = root.querySelector('[data-slot="save-json-box"]');
      const str = box ? box.value.trim() : '';
      if (!str) {
        uiToast('请先粘贴 JSON');
        return;
      }
      const res = uiCallHook('onImportSaveJson', str);
      if (res && res.ok === false) {
        uiToast(res.error || '导入失败');
      } else {
        uiCloseAllModals();
        uiToast('已导入存档');
        uiRenderAll(null, true);
      }
      return;
    }
    if (act === 'save-reset') {
      uiCallHook('onResetSave');
      uiCloseAllModals();
      uiToast('已重置小岛');
      uiRenderAll(null, true);
      return;
    }
    if (act === 'maibot-fetch-bots') {
      const rid = btn.getAttribute('data-rid');
      const form = btn.closest('form');
      const host = form && form.elements.mbHost ? form.elements.mbHost.value.trim() : '';
      const pass = form && form.elements.mbPass ? form.elements.mbPass.value : '';
      Promise.resolve(uiCallHook('onMaiBotLoginAndListBots', host, pass, rid)).then((bots) => {
        if (Array.isArray(bots) && bots.length > 0) {
          uiState.maibotBotsCache[rid] = bots;
          uiToast(`找到 ${bots.length} 个 Bot`);
          uiRenderModals(true);
        } else {
          uiToast('未获取到 Bot 列表');
        }
      });
      return;
    }
    if (act === 'close-garden') {
      uiState.gardenPopOpen = false;
      uiRenderGardenPopover();
      return;
    }
    if (act === 'garden-plant') {
      const plotId = btn.getAttribute('data-plot');
      const cropId = btn.getAttribute('data-crop');
      uiState.gardenPopOpen = false;
      uiCallHook('onPlantCrop', plotId, cropId);
      uiRenderAll();
      return;
    }
    if (act === 'garden-water') {
      const plotId = btn.getAttribute('data-plot');
      uiState.gardenPopOpen = false;
      uiCallHook('onWaterPlot', plotId);
      uiRenderAll();
      return;
    }
    if (act === 'garden-harvest') {
      const plotId = btn.getAttribute('data-plot');
      uiState.gardenPopOpen = false;
      uiCallHook('onHarvestPlot', plotId);
      uiRenderAll();
      return;
    }
    if (act === 'title-toggle-presets') {
      uiState.titlePresetsOpen = !uiState.titlePresetsOpen;
      uiRenderTitleScreen();
      return;
    }
    if (act === 'title-new') {
      uiState.titleOpen = false;
      uiState.titlePresetsOpen = false;
      uiCallHook('onStartNewIsland');
      uiRenderAll(null, true);
      return;
    }
    if (act === 'title-slice') {
      uiState.titleOpen = false;
      uiState.titlePresetsOpen = false;
      uiCallHook('onStartSliceMode');
      uiRenderAll(null, true);
      return;
    }
    if (act === 'title-full4') {
      uiState.titleOpen = false;
      uiState.titlePresetsOpen = false;
      uiCallHook('onStartFullFourMode');
      uiRenderAll(null, true);
      return;
    }
    if (act === 'title-import') {
      uiState.titleOpen = false;
      uiState.titlePresetsOpen = false;
      uiCloseAllModals();
      uiState.settingsOpen = true;
      uiState.settingsTab = 'save';
      uiRenderAll(null, true);
      return;
    }
  }

  function uiHandleSubmit(ev) {
    const form = ev.target;
    if (!form || !form.getAttribute) return;
    const ftype = form.getAttribute('data-form');
    if (!ftype) return;
    ev.preventDefault();

    if (ftype === 'journal-chat') {
      const rid = form.getAttribute('data-rid');
      const input = form.elements.chatText;
      const text = input ? input.value.trim() : '';
      if (!text) return;
      input.value = '';
      const res = uiGetResident(rid);
      if (res) {
        if (!Array.isArray(res.chatLog)) res.chatLog = [];
        res.chatLog.push({ from: '你', text, isUser: true });
      }
      uiCallHook('onInteract', rid, 'chat', { text });
      uiRenderModals(true);
      return;
    }

    if (ftype === 'agent-cfg') {
      const rid = form.getAttribute('data-rid');
      const backend = form.elements.backend ? form.elements.backend.value : 'rule';
      const cfg = {
        backend,
        maibot: {
          hostUrl: form.elements.mbHost ? form.elements.mbHost.value.trim() : 'http://127.0.0.1:8001',
          password: form.elements.mbPass ? form.elements.mbPass.value : '',
          botId: form.elements.mbBotId ? form.elements.mbBotId.value.trim() : '',
          mode: form.elements.mbMode ? form.elements.mbMode.value : 'valley_ext'
        },
        hermes: {
          baseUrl: form.elements.hmUrl ? form.elements.hmUrl.value.trim() : 'http://127.0.0.1:8642/v1',
          apiKey: form.elements.hmKey ? form.elements.hmKey.value.trim() : '',
          sessionId: form.elements.hmSess ? form.elements.hmSess.value.trim() : ('mai-' + rid),
          model: form.elements.hmModel ? form.elements.hmModel.value.trim() : 'hermes-agent'
        }
      };
      if (!snap.brainConfigs) snap.brainConfigs = {};
      snap.brainConfigs[rid] = cfg;
      uiCallHook('onConfigureBrain', rid, cfg);
      uiToast('已保存配置');
      uiRenderAll(null, true);
    }
  }

  function uiHandleChange(ev) {
    const el = ev.target;
    if (!el) return;
    if (el.hasAttribute && el.hasAttribute('data-agent-backend-select')) {
      const rid = el.getAttribute('data-agent-backend-select');
      if (!snap.brainConfigs) snap.brainConfigs = {};
      snap.brainConfigs[rid] = Object.assign({ maibot: {}, hermes: {} }, snap.brainConfigs[rid] || {}, { backend: el.value });
      uiRenderModals(true);
      return;
    }
    if (el.hasAttribute && el.hasAttribute('data-range')) {
      const key = el.getAttribute('data-range');
      const val = Number(el.value);
      if (snap && snap.settings) snap.settings[key] = val;
      uiCallHook('onSetAmbienceMix', { [key]: val });
      uiCallHook('onUpdateSettings', { [key]: val });
    }
  }

  function uiOpenBackpack(residentId, modeOrTab) {
    uiCloseAllModals();
    uiRefreshFromHost();
    uiState.backpackOpen = true;
    uiState.backpackResidentId = residentId || (snap && snap.activeResidentId) || (snap && snap.residents && snap.residents[0] && snap.residents[0].id) || null;
    uiState.backpackRightTab = modeOrTab === 'craft' ? 'craft' : 'storage';
    uiState.bpSelected = null;
    uiRenderPocket();
    uiRenderModals(true);
  }

  function uiBpMeasureCellPx() {
    const firstGrid = elModalBackdrop ? elModalBackdrop.querySelector('[data-bp-grid]') : null;
    if (!firstGrid) return 36;
    const cols = Math.max(1, Number(firstGrid.getAttribute('data-cols')) || 6);
    const w = firstGrid.getBoundingClientRect().width;
    return w > 24 ? (w / cols) : 36;
  }

  function uiBpRebuildGhost() {
    if (!uiBpDrag || !elBpGhost) return;
    const cellPx = uiBpMeasureCellPx();
    const effW = uiBpDrag.rotated ? uiBpDrag.baseH : uiBpDrag.baseW;
    const effH = uiBpDrag.rotated ? uiBpDrag.baseW : uiBpDrag.baseH;
    const catCls = uiBpCategoryClass(uiBpDrag.itemId, uiBpDrag.kind);
    elBpGhost.className = `mv-bp-drag-ghost is-active ${catCls}`;
    elBpGhost.style.width = `${Math.round(effW * cellPx - 2)}px`;
    elBpGhost.style.height = `${Math.round(effH * cellPx - 2)}px`;
    elBpGhost.innerHTML = uiBpItemArtHtml(uiBpDrag.itemId, uiBpDrag.kind, effW, effH, uiBpDrag.rotated);
  }

  function uiBpPositionGhost(clientX, clientY) {
    if (!uiBpDrag || !elBpGhost) return;
    const w = elBpGhost.offsetWidth || 36;
    const h = elBpGhost.offsetHeight || 36;
    elBpGhost.style.left = `${Math.round(clientX - w / 2)}px`;
    elBpGhost.style.top = `${Math.round(clientY - h / 2)}px`;
  }

  function uiBpUpdatePreview(clientX, clientY) {
    if (!uiBpDrag || !elModalBackdrop) return;
    const grids = elModalBackdrop.querySelectorAll('[data-bp-grid]');
    const effW = uiBpDrag.rotated ? uiBpDrag.baseH : uiBpDrag.baseW;
    const effH = uiBpDrag.rotated ? uiBpDrag.baseW : uiBpDrag.baseH;

    let hitKey = null;
    let hitGx = 0;
    let hitGy = 0;

    grids.forEach((gridEl) => {
      const key = gridEl.getAttribute('data-bp-grid');
      const prevEl = gridEl.querySelector('[data-bp-preview]');
      const rect = gridEl.getBoundingClientRect();
      const inside = clientX >= rect.left - 6 && clientX <= rect.right + 6 && clientY >= rect.top - 6 && clientY <= rect.bottom + 6;
      if (!inside) {
        if (prevEl) prevEl.className = 'mv-bp-preview';
        return;
      }
      const cols = Math.max(1, Number(gridEl.getAttribute('data-cols')) || 6);
      const rows = Math.max(1, Number(gridEl.getAttribute('data-rows')) || 4);
      const cellW = Math.max(12, rect.width / cols);
      const cellH = Math.max(12, rect.height / rows);
      let gx = Math.round((clientX - rect.left) / cellW - effW / 2);
      let gy = Math.round((clientY - rect.top) / cellH - effH / 2);
      if (cols >= effW) gx = Math.max(0, Math.min(cols - effW, gx));
      else gx = 0;
      if (rows >= effH) gy = Math.max(0, Math.min(rows - effH, gy));
      else gy = 0;

      hitKey = key;
      hitGx = gx;
      hitGy = gy;

      if (prevEl) {
        const targetGrid = uiBpGetGridByKey(key);
        const accept = canContainerAcceptItem(targetGrid, uiBpDrag.itemId, uiBpDrag.kind);
        const chk = canPlaceInGrid(targetGrid, effW, effH, gx, gy, key === uiBpDrag.fromContainer ? [uiBpDrag.uid] : []);
        let stateCls = 'is-invalid';
        if (accept.ok && !chk.outOfBounds) {
          if (chk.ok) stateCls = 'is-valid';
          else if (chk.overlaps.length === 1) stateCls = 'is-swap';
        }
        prevEl.className = `mv-bp-preview ${stateCls}`;
        prevEl.style.left = `${Math.round(gx * cellW + 1)}px`;
        prevEl.style.top = `${Math.round(gy * cellH + 1)}px`;
        prevEl.style.width = `${Math.round(Math.min(cols, effW) * cellW - 2)}px`;
        prevEl.style.height = `${Math.round(Math.min(rows, effH) * cellH - 2)}px`;
      }
    });

    uiBpDrag.hoverContainer = hitKey;
    uiBpDrag.hoverGx = hitGx;
    uiBpDrag.hoverGy = hitGy;
  }

  function uiBpHandlePointerDown(ev) {
    if (elModalBackdrop && elModalBackdrop.contains(ev.target)) {
      uiModalPointerDown = true;
    }
    if (!uiState.backpackOpen || ev.button !== 0) return;
    const itemEl = ev.target && ev.target.closest ? ev.target.closest('[data-bp-item]') : null;
    if (!itemEl) return;
    const container = itemEl.getAttribute('data-container');
    const uid = itemEl.getAttribute('data-uid');
    if (ev.shiftKey) {
      ev.preventDefault();
      uiBpJustDraggedAt = Date.now();
      const res = uiCallHook('onQuickTransferGridItem', {
        fromContainer: container,
        uid,
        residentId: uiState.backpackResidentId
      });
      if (res && res.ok) {
        const nextC = container === 'pocket' ? 'storage' : 'pocket';
        uiState.bpSelected = { container: nextC, uid: (res.moved && res.moved.uid) || uid };
      }
      uiRefreshFromHost();
      uiRenderModals(true);
      return;
    }

    const srcGrid = uiBpGetGridByKey(container);
    const entry = srcGrid && Array.isArray(srcGrid.items) ? srcGrid.items.find((it) => it.uid === uid) : null;
    if (!entry) return;

    uiBpDrag = {
      fromContainer: container,
      uid: entry.uid,
      itemId: entry.itemId,
      kind: entry.kind,
      baseW: entry.baseW,
      baseH: entry.baseH,
      rotated: Boolean(entry.rotated),
      qty: entry.qty || 1,
      startX: ev.clientX,
      startY: ev.clientY,
      curX: ev.clientX,
      curY: ev.clientY,
      dragging: false,
      hoverContainer: null,
      hoverGx: entry.gx,
      hoverGy: entry.gy,
      itemEl
    };
  }

  function uiBpHandlePointerMove(ev) {
    if (!uiBpDrag) return;
    uiBpDrag.curX = ev.clientX;
    uiBpDrag.curY = ev.clientY;
    if (!uiBpDrag.dragging && Math.hypot(ev.clientX - uiBpDrag.startX, ev.clientY - uiBpDrag.startY) > 5) {
      uiBpDrag.dragging = true;
      if (uiBpDrag.itemEl) uiBpDrag.itemEl.classList.add('is-dragging');
      uiState.bpSelected = { container: uiBpDrag.fromContainer, uid: uiBpDrag.uid };
      uiBpRebuildGhost();
    }
    if (uiBpDrag.dragging) {
      uiBpPositionGhost(ev.clientX, ev.clientY);
      uiBpUpdatePreview(ev.clientX, ev.clientY);
    }
  }

  function uiBpHandlePointerUp(ev) {
    uiModalPointerDown = false;
    if (!uiBpDrag) return;
    const drag = uiBpDrag;
    uiBpClearDrag();
    if (!drag.dragging) return;

    uiBpJustDraggedAt = Date.now();
    if (drag.hoverContainer) {
      const res = uiCallHook('onMoveGridItem', {
        fromContainer: drag.fromContainer,
        toContainer: drag.hoverContainer,
        uid: drag.uid,
        gx: drag.hoverGx,
        gy: drag.hoverGy,
        rotated: drag.rotated,
        residentId: uiState.backpackResidentId
      });
      if (res && res.ok) {
        uiState.bpSelected = {
          container: drag.hoverContainer,
          uid: (res.moved && res.moved.uid) || drag.uid
        };
      }
      uiRefreshFromHost();
      uiRenderModals(true);
    }
  }

  function uiBpHandleContextMenu(ev) {
    if (!uiState.backpackOpen) return;
    if (uiBpDrag && uiBpDrag.dragging) {
      ev.preventDefault();
      if (uiBpDrag.baseW !== uiBpDrag.baseH) {
        uiBpDrag.rotated = !uiBpDrag.rotated;
        uiBpRebuildGhost();
        uiBpPositionGhost(uiBpDrag.curX, uiBpDrag.curY);
        uiBpUpdatePreview(uiBpDrag.curX, uiBpDrag.curY);
      }
      return;
    }
    const itemEl = ev.target && ev.target.closest ? ev.target.closest('[data-bp-item]') : null;
    if (!itemEl) return;
    ev.preventDefault();
    const container = itemEl.getAttribute('data-container');
    const uid = itemEl.getAttribute('data-uid');
    uiState.bpSelected = { container, uid };
    uiCallHook('onRotateGridItem', { container, uid, residentId: uiState.backpackResidentId });
    uiRefreshFromHost();
    uiRenderModals(true);
  }

  function uiBpHandleDblClick(ev) {
    if (!uiState.backpackOpen) return;
    const itemEl = ev.target && ev.target.closest ? ev.target.closest('[data-bp-item]') : null;
    if (!itemEl) return;
    ev.preventDefault();
    const container = itemEl.getAttribute('data-container');
    const uid = itemEl.getAttribute('data-uid');
    const res = uiCallHook('onQuickTransferGridItem', {
      fromContainer: container,
      uid,
      residentId: uiState.backpackResidentId
    });
    if (res && res.ok) {
      const nextC = container === 'pocket' ? 'storage' : 'pocket';
      uiState.bpSelected = { container: nextC, uid: (res.moved && res.moved.uid) || uid };
    }
    uiRefreshFromHost();
    uiRenderModals(true);
  }

  function uiHandleKeyDown(ev) {
    const activeTag = typeof document !== 'undefined' && document.activeElement ? document.activeElement.tagName : '';
    const typing = activeTag === 'INPUT' || activeTag === 'TEXTAREA' || activeTag === 'SELECT';

    if ((ev.key === 'r' || ev.key === 'R') && uiState.backpackOpen && !typing && !uiState.titleOpen) {
      ev.preventDefault();
      if (uiBpDrag && uiBpDrag.dragging) {
        if (uiBpDrag.baseW !== uiBpDrag.baseH) {
          uiBpDrag.rotated = !uiBpDrag.rotated;
          uiBpRebuildGhost();
          uiBpPositionGhost(uiBpDrag.curX, uiBpDrag.curY);
          uiBpUpdatePreview(uiBpDrag.curX, uiBpDrag.curY);
        }
        return;
      }
      if (uiState.bpSelected) {
        uiCallHook('onRotateGridItem', {
          container: uiState.bpSelected.container,
          uid: uiState.bpSelected.uid,
          residentId: uiState.backpackResidentId
        });
        uiRefreshFromHost();
        uiRenderModals(true);
      }
      return;
    }

    if (ev.key === '`' && !typing && !uiState.titleOpen) {
      ev.preventDefault();
      uiState.debugOpen = !uiState.debugOpen;
      if (uiState.debugOpen) uiCallHook('onDebugAction', 'refresh_telemetry');
      uiRenderDebugDrawer();
      return;
    }
    if (ev.key === 'Escape') {
      if (uiBpDrag && uiBpDrag.dragging) {
        uiBpClearDrag();
        return;
      }
      if (uiState.gardenPopOpen) {
        uiState.gardenPopOpen = false;
        uiRenderGardenPopover();
      } else if (uiState.journalOpen || uiState.backpackOpen || uiState.focusModalOpen || uiState.shopOpen || uiState.mailboxOpen || uiState.offlineOpen || uiState.settingsOpen) {
        uiCloseAllModals();
        uiRenderModals(true);
      } else if (uiState.pocketOpen) {
        uiState.pocketOpen = false;
        uiRenderPocket();
      } else if (snap && snap.placementMode && snap.placementMode.active) {
        snap.placementMode = { active: false, itemId: null };
        uiCallHook('onCancelPlaceFurniture');
        uiRenderPlaceBanner();
        uiRenderDecoStrip();
      } else if (uiState.decoOpen) {
        uiState.decoOpen = false;
        uiRenderDecoStrip();
      } else if (uiState.debugOpen) {
        uiState.debugOpen = false;
        uiRenderDebugDrawer();
      }
    }
  }

  root.addEventListener('click', uiHandleClick);
  root.addEventListener('submit', uiHandleSubmit);
  root.addEventListener('change', uiHandleChange);
  root.addEventListener('input', uiHandleChange);
  root.addEventListener('pointerdown', uiBpHandlePointerDown);
  root.addEventListener('contextmenu', uiBpHandleContextMenu);
  root.addEventListener('dblclick', uiBpHandleDblClick);
  if (typeof window !== 'undefined') {
    window.addEventListener('keydown', uiHandleKeyDown);
    window.addEventListener('pointermove', uiBpHandlePointerMove);
    window.addEventListener('pointerup', uiBpHandlePointerUp);
  }

  uiRenderAll(null, true);

  return {
    root,
    render(nextSnap) {
      uiRenderAll(nextSnap, false);
    },
    showTitleScreen(visible, hasSave) {
      uiState.titleOpen = Boolean(visible);
      if (hasSave !== undefined) uiState.hasSave = Boolean(hasSave);
      uiState.titlePresetsOpen = false;
      uiRenderAll(null, true);
    },
    setOnboardingStep(stepIndex, active) {
      if (!snap.onboarding) snap.onboarding = { active: false, completed: true, step: 0 };
      snap.onboarding.step = Math.max(0, Math.min(ONBOARDING_STEPS.length - 1, Math.floor(stepIndex || 0)));
      if (active !== undefined) snap.onboarding.active = Boolean(active);
      // 动森克制模式不弹出顶部任务引导横幅
    },
    openJournal(residentId, tab) {
      uiCloseAllModals();
      uiState.journalOpen = true;
      uiState.journalResidentId = residentId || (snap && snap.activeResidentId);
      uiState.journalView = tab === 'diary' ? 'diary' : 'main';
      uiState.journalPos = null;
      uiRenderPocket();
      uiRenderModals(true);
    },
    openResidentBubbleMenu(residentId, x, y) {
      uiCloseAllModals();
      uiState.journalOpen = true;
      uiState.journalResidentId = residentId || (snap && snap.activeResidentId);
      uiState.journalView = 'main';
      uiState.journalPos = (Number.isFinite(x) && Number.isFinite(y)) ? { x, y } : null;
      uiRenderPocket();
      uiRenderModals(true);
    },
    closeJournal() {
      uiState.journalOpen = false;
      uiState.journalPos = null;
      uiState.giftTrayOpen = false;
      uiRenderModals(true);
    },
    openBackpackModal(residentId, modeOrTab) {
      uiOpenBackpack(residentId, modeOrTab);
    },
    toggleBackpackModal(residentId, modeOrTab) {
      if (uiState.backpackOpen && (!modeOrTab || modeOrTab === 'pocket' || uiState.backpackRightTab === modeOrTab)) {
        uiCloseAllModals();
        uiRenderModals(true);
      } else {
        uiOpenBackpack(residentId, modeOrTab);
      }
    },
    closeBackpackModal() {
      if (!uiState.backpackOpen) return;
      uiBpClearDrag();
      uiState.backpackOpen = false;
      uiState.bpSelected = null;
      uiRenderModals(true);
    },
    openFocusSetup() {
      uiCloseAllModals();
      uiState.focusModalOpen = true;
      uiRenderPocket();
      uiRenderModals(true);
    },
    setFocusModeUI(active) {
      if (!snap.focusSession) snap.focusSession = {};
      snap.focusSession.active = Boolean(active);
      uiRenderClockAndIndoor();
      uiRenderPocket();
      uiRenderFocusQuietPill();
    },
    openDecorateDrawer(category) {
      uiState.pocketOpen = false;
      uiState.decoOpen = true;
      if (category) uiState.decoTab = category;
      uiRenderPocket();
      uiRenderDecoStrip();
    },
    closeDecorateDrawer() {
      uiState.decoOpen = false;
      uiRenderDecoStrip();
    },
    openShopModal() {
      uiCloseAllModals();
      uiState.shopOpen = true;
      uiRenderPocket();
      uiRenderModals(true);
    },
    openMailboxModal() {
      uiCloseAllModals();
      uiState.mailboxOpen = true;
      uiRenderPocket();
      uiRenderModals(true);
    },
    openGardenPopover(plotId, screenX, screenY) {
      uiCloseAllModals();
      uiRenderPocket();
      uiRenderModals(true);
      uiState.gardenPopOpen = true;
      uiState.gardenPlotId = plotId;
      uiState.gardenPos = { x: Number(screenX) || 180, y: Number(screenY) || 200 };
      uiRenderGardenPopover();
    },
    openOfflineCatchUpModal(catchUpReport) {
      uiCloseAllModals();
      uiState.offlineReport = catchUpReport || null;
      uiState.offlineOpen = true;
      uiRenderPocket();
      uiRenderModals(true);
    },
    openSettingsModal(tab) {
      uiCloseAllModals();
      uiState.settingsOpen = true;
      if (tab) uiState.settingsTab = tab;
      uiRenderPocket();
      uiRenderModals(true);
    },
    toggleDebugDrawer(forceOpen) {
      uiState.debugOpen = forceOpen !== undefined ? Boolean(forceOpen) : !uiState.debugOpen;
      if (uiState.debugOpen) uiCallHook('onDebugAction', 'refresh_telemetry');
      uiRenderDebugDrawer();
    },
    updateOverheadBubbles(bubbles) {
      if (snap) snap.overheadBubbles = Array.isArray(bubbles) ? bubbles : [];
      uiRenderOverheadBubbles(bubbles);
    },
    showToast: uiToast,
    destroy() {
      uiBpClearDrag();
      root.removeEventListener('click', uiHandleClick);
      root.removeEventListener('submit', uiHandleSubmit);
      root.removeEventListener('change', uiHandleChange);
      root.removeEventListener('input', uiHandleChange);
      root.removeEventListener('pointerdown', uiBpHandlePointerDown);
      root.removeEventListener('contextmenu', uiBpHandleContextMenu);
      root.removeEventListener('dblclick', uiBpHandleDblClick);
      if (typeof window !== 'undefined') {
        window.removeEventListener('keydown', uiHandleKeyDown);
        window.removeEventListener('pointermove', uiBpHandlePointerMove);
        window.removeEventListener('pointerup', uiBpHandlePointerUp);
      }
      if (root.parentNode) root.parentNode.removeChild(root);
    }
  };
}

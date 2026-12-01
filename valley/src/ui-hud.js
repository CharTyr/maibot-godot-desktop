// Mai Valley · 温馨绘本手账与场景化 UI 交互层 (ui-hud.js)
// 设计原则：90% 安静陪伴（默认界面克制通透）、无数字货币栏、零系统 Emoji（全部采用像素精灵与精致线性图标）、
// 暖羊皮纸与橡木边框（#422A2D 暖褐描边，禁用纯黑与廉价霓虹）。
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
  itemToDataUrl
} from './sprites-items.js';

import {
  TRAITS_DEFS,
  HOUSE_TYPES,
  RESIDENT_PRESETS
} from './world-data.js';

import { CONNECTION_STATE_LABELS } from './agent-brain.js';

export const ONBOARDING_STEPS = [
  {
    step: 0,
    title: '欢迎来到晴日麦谷',
    desc: '选择开启一座新的小岛，或直接体验已布置好的温馨聚落。',
    ctaLabel: '进入小岛',
    iconKind: 'furniture',
    iconId: 'mailbox_home'
  },
  {
    step: 1,
    title: '迎接第一位小居民',
    desc: '在绘本工坊里为她挑选发型穿搭、2 个性格标签与喜欢的名字，也可以直接选预设伙伴。',
    ctaLabel: '打开居民工坊',
    iconKind: 'item',
    iconId: 'gift_star_brooch'
  },
  {
    step: 2,
    title: '从晴空码头登岛',
    desc: '她正提着行李箱踏上码头木栈道！岛上有一间温暖木屋、石砌篝火与一只空星星罐。',
    ctaLabel: '迎接她上岛',
    iconKind: 'item',
    iconId: 'letter_arrival'
  },
  {
    step: 3,
    title: '接管散步 或 放手陪伴',
    desc: '点草地或用 WASD 带她走向木屋，再试试点左上角「放手陪伴」，看她自己去烤火落座。',
    ctaLabel: '切换放手观察',
    iconKind: 'furniture',
    iconId: 'campfire_stone'
  },
  {
    step: 4,
    title: '摆下第一把木椅',
    desc: '她从行李箱里掏出一把原木小椅！打开「布置装修」把椅子摆好，她会立刻坐上去试试。',
    ctaLabel: '去摆第一把椅子',
    iconKind: 'furniture',
    iconId: 'chair_wood'
  },
  {
    step: 5,
    title: '第一次安静专注陪伴',
    desc: '开启 3 分钟体验专注，她会坐到小书桌陪你，沙漏静静流沙；结束后第一颗星星会落进星星罐。',
    ctaLabel: '开启 3 分钟体验',
    iconKind: 'furniture',
    iconId: 'hourglass_wood'
  },
  {
    step: 6,
    title: '岛上小摊开张啦',
    desc: '星星是她的零花钱！在小摊上给心仪的物件贴一张「心愿签」，看看她会不会自己买下它。',
    ctaLabel: '去逛岛上小摊',
    iconKind: 'furniture',
    iconId: 'lamp_banker'
  },
  {
    step: 7,
    title: '第一晚的灯下日记',
    desc: '翻开她的第一篇夜晚日记吧！明天清晨，邮筒还会亮起红旗带来第二位伙伴的入住预告信。',
    ctaLabel: '阅读第一晚日记',
    iconKind: 'item',
    iconId: 'keepsake_polaroid'
  }
];

const uiStyleTagId = 'mv-valley-hud-styles';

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
  if (name === 'gear') {
    return `<svg ${common}><circle cx="8" cy="8" r="2.6"/><path d="M8 1.8v1.7M8 12.5v1.7M1.8 8h1.7M12.5 8h1.7M3.6 3.6l1.2 1.2M11.2 11.2l1.2 1.2M12.4 3.6l-1.2 1.2M4.8 11.2l-1.2 1.2"/></svg>`;
  }
  if (name === 'terminal') {
    return `<svg ${common}><rect x="2" y="2.5" width="12" height="11" rx="2"/><path d="M5 6.5l2.2 1.8L5 10.1M8.5 10.2h2.8"/></svg>`;
  }
  if (name === 'hand') {
    return `<svg ${common}><path d="M5 9.2V4.5a1 1 0 0 1 2 0v3.2M7 7.5V3.6a1 1 0 0 1 2 0v4M9 7.8V4.6a1 1 0 0 1 2 0v4.6c0 2.6-1.4 4.3-3.6 4.3H6.8C4.8 13.5 3.6 12 3.3 10l-.5-2.2a1 1 0 0 1 1.9-.5L5 9.2"/></svg>`;
  }
  if (name === 'heart') {
    return `<svg ${common} fill="currentColor"><path d="M8 13.4C4.2 10.7 2.2 8.7 2.2 6.2A3 3 0 0 1 8 4.8a3 3 0 0 1 5.8 1.4c0 2.5-2 4.5-5.8 7.2Z"/></svg>`;
  }
  if (name === 'star') {
    return `<svg ${common} fill="currentColor"><path d="M8 2l1.7 3.7 4 .5-3 2.8.8 4L8 11l-3.5 2 .8-4-3-2.8 4-.5Z"/></svg>`;
  }
  if (name === 'plus') {
    return `<svg ${common}><path d="M8 3.2v9.6M3.2 8h9.6"/></svg>`;
  }
  if (name === 'close') {
    return `<svg ${common}><path d="M4 4l8 8M12 4l-8 8"/></svg>`;
  }
  if (name === 'check') {
    return `<svg ${common}><path d="M3.2 8.4l3.1 3.2 6.5-7"/></svg>`;
  }
  if (name === 'book') {
    return `<svg ${common}><path d="M2.5 3.5h4.2A2.3 2.3 0 0 1 9 5.8v7.4a1.8 1.8 0 0 0-1.8-1.5H2.5V3.5Z"/><path d="M13.5 3.5H9.3A2.3 2.3 0 0 0 7 5.8v7.4a1.8 1.8 0 0 1 1.8-1.5h4.7V3.5Z"/></svg>`;
  }
  if (name === 'sun') {
    return `<svg ${common}><circle cx="8" cy="8" r="2.8"/><path d="M8 1.8v1.5M8 12.7v1.5M1.8 8h1.5M12.7 8h1.5M3.6 3.6l1.1 1.1M11.3 11.3l1.1 1.1M12.4 3.6l-1.1 1.1M4.7 11.3l-1.1 1.1"/></svg>`;
  }
  if (name === 'moon') {
    return `<svg ${common}><path d="M12.8 9.8A5.2 5.2 0 0 1 6.2 3.2a5.4 5.4 0 1 0 6.6 6.6Z"/></svg>`;
  }
  if (name === 'home') {
    return `<svg ${common}><path d="M2.5 7.6L8 3l5.5 4.6M4.2 6.8v6.2h7.6V6.8"/><path d="M6.8 13V9.6h2.4V13"/></svg>`;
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
  if (name === 'bag') {
    return `<svg ${common}><path d="M5.2 5.4V4.4a2.8 2.8 0 0 1 5.6 0v1"/><rect x="3" y="5.4" width="10" height="8.1" rx="1.8"/></svg>`;
  }
  if (name === 'chat') {
    return `<svg ${common}><path d="M3 4.2A1.7 1.7 0 0 1 4.7 2.5h6.6A1.7 1.7 0 0 1 13 4.2v5a1.7 1.7 0 0 1-1.7 1.7H7.2L4.2 13v-2.1H4.7A1.7 1.7 0 0 1 3 9.2Z"/></svg>`;
  }
  if (name === 'leaf') {
    return `<svg ${common}><path d="M3.2 12.8C3.6 6.8 7.4 3.4 13 3c-.4 5.6-3.8 9.4-9.8 9.8Z"/><path d="M3.5 12.5l5.4-5.4"/></svg>`;
  }
  return `<svg ${common}><circle cx="8" cy="8" r="4"/></svg>`;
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

function uiMoodColor(mood) {
  const m = Number.isFinite(mood) ? mood : 75;
  if (m >= 75) return '#6ea258';
  if (m >= 45) return '#e0ac46';
  return '#d86e68';
}

function uiBuildDefaultSnapshot() {
  const presets = Object.values(RESIDENT_PRESETS).slice(0, 2);
  return {
    clock: { formattedTime: '10:20', periodLabel: '上午', dateKey: '2026-05-12', timeSpeed: 1 },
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
        { dateKey: '2026-05-11', mood: '晴朗', text: '今天阳光洒在木地板上暖洋洋的，和大家一起喝了花茶，还收到了一张写满心愿的小纸条。' }
      ],
      chatLog: [
        { from: p.shortLabel, text: p.catchphrases[0], time: '10:15' }
      ],
      giftsReceived: [
        { itemId: 'gift_blue_teacup', fromName: '看护者', note: '第一份见面小礼物', dateKey: '2026-05-11' }
      ]
    })),
    relationships: {
      'asya::marina': { score: 58, level: '好朋友', memories: ['一起坐在花园长椅喝莓果红茶', '互相交换了手工小书签'] }
    },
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
        { slot: 0, kind: 'furniture', itemId: 'lamp_banker', name: '绿罩台灯', starCost: 4, favTraits: ['爱读书', '整洁'], sold: false },
        { slot: 1, kind: 'furniture', itemId: 'music_box', name: '星光八音盒', starCost: 5, favTraits: ['浪漫', '迷糊'], sold: false },
        { slot: 2, kind: 'furniture', itemId: 'kettle_copper', name: '手冲铜茶壶', starCost: 5, favTraits: ['怕冷', '贪吃'], sold: false },
        { slot: 3, kind: 'seed', itemId: 'crop_strawberry', cropId: 'strawberry', name: '草莓种子', starCost: 2, favTraits: ['贪吃', '浪漫'], sold: false },
        { slot: 4, kind: 'gift', itemId: 'gift_blue_teacup', name: '蓝色茶杯', starCost: 4, favTraits: ['整洁', '热心'], sold: false },
        { slot: 5, kind: 'wallpaper', itemId: 'wall_sage_wainscot', name: '鼠尾草护墙板', starCost: 4, favTraits: ['爱读书', '整洁'], sold: false }
      ]
    },
    mailbox: {
      unread: true,
      letters: [
        {
          id: 'letter_welcome',
          from: '四叶草伙伴',
          title: '入住预告信 · 明天从码头见！',
          body: RESIDENT_PRESETS.clover.arrivalLetter,
          dateKey: '2026-05-12',
          read: false
        }
      ]
    },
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
      crop_chamomile: 2, flower_daisy: 2, fruit_apple: 2, flower_sunflower: 1,
      gift_blue_teacup: 1, gift_star_brooch: 1, tea_berry: 1, snack_strawberry_cake: 1
    },
    photoWall: [
      { id: 'ph_1', title: '晴日篝火合影', dateKey: '2026-05-11', caption: 'Marina 与 Asya 的第一个晴朗傍晚', sky: '#a7ccf0', hill: '#6ea258' },
      { id: 'ph_2', title: '书桌午后阳光', dateKey: '2026-05-12', caption: '安静专注了 25 分钟，第一颗星星落进罐子', sky: '#f8d56b', hill: '#58977d' }
    ],
    mainHouse: { level: 1, colorScheme: 'main_house_classic', upgradeCost: 18 },
    onboarding: { active: false, completed: true, step: 0 },
    settings: { hd2dQuality: 2, pixelScale: 2, audioEnabled: true, windMix: 0.48, rainMix: 0, fireMix: 0.48, timeSpeed: 1 },
    brainConfigs: {
      marina: { backend: 'rule', maibot: { hostUrl: 'http://127.0.0.1:8001', botId: '', mode: 'valley_ext' }, hermes: { baseUrl: 'http://127.0.0.1:8642/v1', apiKey: '', sessionId: 'mai-marina' } },
      asya:   { backend: 'rule', maibot: { hostUrl: 'http://127.0.0.1:8001', botId: '', mode: 'valley_ext' }, hermes: { baseUrl: 'http://127.0.0.1:8642/v1', apiKey: '', sessionId: 'mai-asya' } }
    },
    connectionStatuses: {
      marina: { backend: 'rule', state: 'rule', label: '本地规则', detail: '本地 RuleBrain 运行中' },
      asya:   { backend: 'rule', state: 'rule', label: '本地规则', detail: '本地 RuleBrain 运行中' }
    },
    telemetry: {
      lastSnapshot: null,
      pendingEvents: {},
      lastRawReply: null,
      lastValidation: null,
      budgets: { marina: { used: 0, limit: 18 }, asya: { used: 0, limit: 18 } },
      connections: {}
    },
    placementMode: { active: false, itemId: null },
    overheadBubbles: []
  };
}

// =========================================================================
// 2. 统一暖羊皮纸绘本手账 CSS 注入 (ensureValleyUiStyles)
// =========================================================================
export function ensureValleyUiStyles() {
  if (typeof document === 'undefined') return;
  if (document.getElementById(uiStyleTagId)) return;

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
      line-height: 1.5;
      letter-spacing: 0;
      user-select: none;
      -webkit-font-smoothing: antialiased;
    }
    .mv-hud-root * { box-sizing: border-box; }
    .mv-hud-root button,
    .mv-hud-root input,
    .mv-hud-root select,
    .mv-hud-root textarea {
      font-family: inherit;
      letter-spacing: 0;
      line-height: 1.45;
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
      width: 24px;
      height: 24px;
      color: #7d513b;
    }

    /* 90% Quiet Companion — Focus Auto-Hide */
    .mv-hud-root.is-focus-quiet .mv-top-left,
    .mv-hud-root.is-focus-quiet .mv-top-right,
    .mv-hud-root.is-focus-quiet .mv-onboard-ribbon {
      opacity: 0;
      transform: translateY(-10px);
      pointer-events: none;
    }
    .mv-top-left, .mv-top-right, .mv-onboard-ribbon {
      transition: opacity 0.28s ease, transform 0.28s ease;
    }

    /* Top-Left Resident Chips */
    .mv-top-left {
      position: absolute;
      top: 14px;
      left: 14px;
      display: flex;
      flex-direction: column;
      gap: 8px;
      max-width: min(44vw, 440px);
      pointer-events: none;
    }
    .mv-chip-row {
      display: flex;
      flex-wrap: wrap;
      align-items: center;
      gap: 7px;
      pointer-events: auto;
    }
    .mv-res-chip {
      display: flex;
      align-items: center;
      gap: 8px;
      padding: 5px 10px 5px 6px;
      background: rgba(250, 244, 230, 0.94);
      border: 2px solid #422a2d;
      border-radius: 12px;
      box-shadow: 0 2px 0 #422a2d, inset 0 1px 0 #fffdf8;
      cursor: pointer;
      transition: transform 0.12s ease, background 0.15s ease;
    }
    .mv-res-chip:hover {
      background: #fffaf0;
      transform: translateY(-1px);
    }
    .mv-res-chip.is-active {
      background: #fff8e4;
      border-color: #422a2d;
      box-shadow: 0 2px 0 #422a2d, 0 0 0 2px rgba(232, 179, 77, 0.55);
    }
    .mv-portrait-wrap {
      position: relative;
      width: 30px;
      height: 30px;
      border-radius: 8px;
      background: #f0e3c8;
      border: 1.5px solid #8a6349;
      display: flex;
      align-items: center;
      justify-content: center;
      overflow: hidden;
    }
    .mv-portrait-img { width: 28px; height: 28px; object-fit: contain; }
    .mv-hero-avatar .mv-portrait-img { width: 42px; height: 42px; object-fit: contain; }
    .mv-portrait-monogram {
      width: 100%; height: 100%;
      display: flex; align-items: center; justify-content: center;
      font-size: 13px; font-weight: 800;
    }
    .mv-mood-dot {
      position: absolute;
      right: 1px;
      bottom: 1px;
      width: 7px;
      height: 7px;
      border-radius: 50%;
      border: 1px solid #422a2d;
    }
    .mv-res-meta {
      display: flex;
      flex-direction: column;
      min-width: 0;
    }
    .mv-res-name {
      font-size: 12.5px;
      font-weight: 800;
      color: #422a2d;
      display: flex;
      align-items: center;
      gap: 4px;
    }
    .mv-res-act {
      font-size: 10.5px;
      color: #7a5847;
      max-width: 124px;
      overflow: hidden;
      text-overflow: ellipsis;
      white-space: nowrap;
    }

    .mv-pill-btn {
      display: inline-flex;
      align-items: center;
      gap: 5px;
      padding: 5px 10px;
      background: rgba(250, 244, 230, 0.94);
      border: 2px solid #422a2d;
      border-radius: 10px;
      box-shadow: 0 2px 0 #422a2d, inset 0 1px 0 #fffdf8;
      color: #422a2d;
      font-size: 12px;
      font-weight: 700;
      cursor: pointer;
      pointer-events: auto;
      transition: transform 0.1s ease, background 0.15s ease;
    }
    .mv-pill-btn:hover { background: #fffaf0; transform: translateY(-1px); }
    .mv-pill-btn:active { transform: translateY(1px); box-shadow: 0 1px 0 #422a2d; }
    .mv-pill-btn.is-sage { background: #6ea258; color: #fffdf7; }
    .mv-pill-btn.is-sage:hover { background: #7db265; }
    .mv-pill-btn.is-gold { background: #f2c45e; color: #422a2d; }
    .mv-pill-btn.is-gold:hover { background: #f8d278; }
    .mv-pill-btn.is-coral { background: #d86e68; color: #fffdf7; }
    .mv-pill-btn.is-wood { background: #8a5b3e; color: #faf4e6; }
    .mv-pill-btn.is-wood:hover { background: #9c6a4a; }
    .mv-pill-btn.is-soft {
      background: #f3e9d2;
      border: 1.5px solid #9c7456;
      box-shadow: 0 1px 0 #8a6349;
      font-size: 11.5px;
      padding: 4px 9px;
    }

    /* Top-Right Diegetic Controls */
    .mv-top-right {
      position: absolute;
      top: 14px;
      right: 14px;
      display: flex;
      align-items: center;
      gap: 7px;
      pointer-events: auto;
    }
    .mv-clock-tag {
      display: inline-flex;
      align-items: center;
      gap: 5px;
      padding: 5px 10px;
      background: rgba(250, 244, 230, 0.92);
      border: 2px solid #422a2d;
      border-radius: 10px;
      box-shadow: 0 2px 0 #422a2d;
      font-size: 11.5px;
      font-weight: 700;
      color: #5c3c2e;
    }
    .mv-star-jar-btn {
      position: relative;
      display: inline-flex;
      align-items: center;
      gap: 5px;
      padding: 3px 9px 3px 6px;
      background: rgba(250, 244, 230, 0.95);
      border: 2px solid #422a2d;
      border-radius: 12px;
      box-shadow: 0 2px 0 #422a2d;
      cursor: pointer;
    }
    .mv-star-jar-btn:hover { background: #fff9e8; }
    .mv-star-jar-img { width: 26px; height: 30px; object-fit: contain; }
    .mv-star-dots {
      display: grid;
      grid-template-columns: repeat(4, 5px);
      gap: 2px;
      padding: 2px 0;
    }
    .mv-star-dot {
      width: 5px; height: 5px; border-radius: 1px;
      background: #dfd0b8; border: 1px solid #9c7a5c;
    }
    .mv-star-dot.is-lit {
      background: #f8d56b; border-color: #8a5624;
      box-shadow: 0 0 3px rgba(248, 213, 107, 0.8);
    }
    .mv-star-tooltip {
      position: absolute;
      top: calc(100% + 8px);
      right: 0;
      min-width: 196px;
      padding: 8px 10px;
      background: #faf4e6;
      border: 2px solid #422a2d;
      border-radius: 10px;
      box-shadow: 0 4px 12px rgba(66, 42, 45, 0.22);
      font-size: 11.5px;
      color: #5c3c2e;
      text-align: left;
      opacity: 0;
      pointer-events: none;
      transform: translateY(-4px);
      transition: opacity 0.15s ease, transform 0.15s ease;
      z-index: 60;
    }
    .mv-star-jar-btn:hover .mv-star-tooltip,
    .mv-star-jar-btn:focus-visible .mv-star-tooltip {
      opacity: 1;
      transform: translateY(0);
    }
    .mv-icon-tile-btn {
      position: relative;
      display: inline-flex;
      align-items: center;
      gap: 5px;
      padding: 4px 9px;
      background: rgba(250, 244, 230, 0.94);
      border: 2px solid #422a2d;
      border-radius: 10px;
      box-shadow: 0 2px 0 #422a2d, inset 0 1px 0 #fffdf8;
      color: #422a2d;
      font-size: 12px;
      font-weight: 700;
      cursor: pointer;
    }
    .mv-icon-tile-btn:hover { background: #fffaf0; transform: translateY(-1px); }
    .mv-icon-tile-btn .mv-px-img { width: 20px; height: 22px; object-fit: contain; }
    .mv-unread-pip {
      position: absolute;
      top: -4px;
      right: -4px;
      width: 10px;
      height: 10px;
      border-radius: 50%;
      background: #cf4b54;
      border: 1.5px solid #422a2d;
    }

    /* Active Focus Mode Unobtrusive Corner Pill (Zero Numeric Countdown!) */
    .mv-focus-quiet-pill {
      position: absolute;
      right: 16px;
      bottom: 16px;
      display: none;
      align-items: center;
      gap: 8px;
      padding: 6px 12px;
      background: rgba(250, 244, 230, 0.88);
      border: 2px solid #422a2d;
      border-radius: 14px;
      box-shadow: 0 2px 0 #422a2d;
      pointer-events: auto;
    }
    .mv-hud-root.is-focus-quiet .mv-focus-quiet-pill { display: inline-flex; }
    .mv-focus-quiet-label {
      font-size: 12px;
      font-weight: 700;
      color: #5c3c2e;
      display: inline-flex;
      align-items: center;
      gap: 6px;
    }

    /* Gentle 8-Step Onboarding Ribbon */
    .mv-onboard-ribbon {
      position: absolute;
      top: 66px;
      left: 50%;
      transform: translateX(-50%);
      width: min(92vw, 560px);
      background: rgba(250, 244, 230, 0.96);
      border: 2px solid #422a2d;
      border-radius: 14px;
      box-shadow: 0 3px 0 #422a2d, 0 8px 20px rgba(66, 42, 45, 0.18);
      padding: 10px 14px;
      display: none;
      align-items: center;
      gap: 12px;
      pointer-events: auto;
      z-index: 45;
    }
    .mv-onboard-ribbon.is-open { display: flex; }
    .mv-hud-root.is-debug-open .mv-onboard-ribbon {
      top: 104px;
      left: max(295px, calc(50% - 205px));
    }
    .mv-onboard-icon {
      width: 40px; height: 40px;
      border-radius: 10px;
      background: #f0e2c6;
      border: 1.5px solid #8a6349;
      display: flex; align-items: center; justify-content: center;
      flex-shrink: 0;
    }
    .mv-onboard-icon .mv-px-img { max-width: 34px; max-height: 34px; object-fit: contain; }
    .mv-onboard-body { flex: 1; min-width: 0; }
    .mv-onboard-head {
      display: flex; align-items: center; gap: 8px;
      font-size: 13px; font-weight: 800; color: #422a2d;
    }
    .mv-step-tag {
      padding: 1px 7px; border-radius: 8px;
      background: #e8b34d; border: 1.5px solid #422a2d;
      font-size: 10.5px; font-weight: 800;
    }
    .mv-onboard-desc { font-size: 12px; color: #6a4c3d; margin-top: 2px; }
    .mv-onboard-actions {
      display: flex; flex-direction: column; gap: 4px; flex-shrink: 0; align-items: flex-end;
    }
    .mv-onboard-skips { display: flex; gap: 6px; }
    .mv-link-btn {
      border: none; background: transparent; color: #8a6349;
      font-size: 11px; font-weight: 700; cursor: pointer; padding: 2px 4px;
      text-decoration: underline;
    }
    .mv-link-btn:hover { color: #422a2d; }

    /* Placement Banner (when placing furniture) */
    .mv-place-banner {
      position: absolute;
      bottom: 18px;
      left: 50%;
      transform: translateX(-50%);
      display: none;
      align-items: center;
      gap: 10px;
      padding: 8px 14px;
      background: rgba(250, 244, 230, 0.96);
      border: 2px solid #422a2d;
      border-radius: 12px;
      box-shadow: 0 3px 0 #422a2d;
      pointer-events: auto;
      z-index: 46;
      font-size: 12.5px;
      font-weight: 700;
    }
    .mv-place-banner.is-open { display: inline-flex; }

    /* Title Screen Overlay */
    .mv-title-overlay {
      position: absolute;
      inset: 0;
      display: none;
      align-items: center;
      justify-content: center;
      background: radial-gradient(circle at 50% 42%, rgba(250, 244, 230, 0.28), rgba(66, 42, 45, 0.44));
      backdrop-filter: blur(2px);
      pointer-events: auto;
      z-index: 80;
      padding: 16px;
    }
    .mv-title-overlay.is-open { display: flex; }
    .mv-title-card {
      width: min(92vw, 470px);
      background: rgba(250, 244, 230, 0.96);
      border: 2.5px solid #422a2d;
      border-radius: 18px;
      box-shadow: 0 6px 0 #422a2d, 0 18px 40px rgba(66, 42, 45, 0.32);
      overflow: hidden;
    }
    .mv-title-banner {
      background: linear-gradient(180deg, #8b5a3c 0%, #6f442d 100%);
      border-bottom: 2px solid #422a2d;
      padding: 20px 22px 16px;
      text-align: center;
      color: #faf4e6;
    }
    .mv-title-emblems {
      display: inline-flex;
      align-items: flex-end;
      gap: 10px;
      margin-bottom: 8px;
    }
    .mv-title-h1 {
      margin: 0;
      font-size: 26px;
      font-weight: 900;
      color: #fff8e6;
      text-shadow: 0 2px 0 #422a2d;
    }
    .mv-title-sub {
      margin: 4px 0 0;
      font-size: 12.5px;
      color: #f3dfb8;
      font-weight: 600;
    }
    .mv-title-body {
      padding: 16px 20px 18px;
      display: flex;
      flex-direction: column;
      gap: 8px;
    }
    .mv-title-btn {
      width: 100%;
      display: flex;
      align-items: center;
      justify-content: space-between;
      padding: 10px 14px;
      background: #f5ebd5;
      border: 2px solid #422a2d;
      border-radius: 12px;
      box-shadow: 0 2px 0 #422a2d;
      color: #422a2d;
      font-size: 13.5px;
      font-weight: 800;
      cursor: pointer;
      transition: transform 0.1s ease, background 0.15s ease;
    }
    .mv-title-btn:hover { background: #fffaf0; transform: translateY(-1px); }
    .mv-title-btn.is-primary { background: #6ea258; color: #fffdf7; }
    .mv-title-btn.is-primary:hover { background: #7ab163; }
    .mv-title-btn.is-warm { background: #f2c45e; color: #422a2d; }
    .mv-title-btn-sub { font-size: 11px; font-weight: 600; opacity: 0.85; }
    .mv-title-row-2 {
      display: grid;
      grid-template-columns: 1fr 1fr;
      gap: 8px;
    }

    /* Storybook Modal / Drawer Base */
    .mv-modal-backdrop {
      position: absolute;
      inset: 0;
      display: none;
      align-items: center;
      justify-content: center;
      background: rgba(54, 34, 36, 0.42);
      pointer-events: auto;
      z-index: 70;
      padding: 16px;
    }
    .mv-modal-backdrop.is-open { display: flex; }
    .mv-book-modal {
      width: min(94vw, 760px);
      max-height: min(90vh, 710px);
      background: #faf4e6;
      border: 2.5px solid #422a2d;
      border-radius: 16px;
      box-shadow: 0 6px 0 #422a2d, 0 18px 36px rgba(66, 42, 45, 0.28);
      display: flex;
      flex-direction: column;
      overflow: hidden;
    }
    .mv-book-modal.is-compact { width: min(92vw, 520px); }
    .mv-book-head {
      background: linear-gradient(180deg, #8b5a3c 0%, #734830 100%);
      border-bottom: 2px solid #422a2d;
      padding: 11px 16px;
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 10px;
      color: #faf4e6;
    }
    .mv-book-head.is-awning {
      background: repeating-linear-gradient(90deg, #d86e68 0 22px, #faf4e6 22px 44px);
      padding-top: 16px;
      position: relative;
    }
    .mv-book-head.is-awning::after {
      content: "";
      position: absolute;
      inset: 12px 0 0 0;
      background: linear-gradient(180deg, rgba(139, 90, 60, 0.96), rgba(115, 72, 48, 0.98));
      z-index: 0;
    }
    .mv-book-head.is-awning > * { position: relative; z-index: 1; }
    .mv-book-title {
      display: flex;
      align-items: center;
      gap: 8px;
      font-size: 15px;
      font-weight: 800;
      color: #fffaf0;
    }
    .mv-head-badge {
      padding: 2px 8px;
      border-radius: 8px;
      background: rgba(250, 244, 230, 0.18);
      border: 1px solid rgba(250, 244, 230, 0.45);
      font-size: 11px;
      font-weight: 700;
      color: #fff5dc;
    }
    .mv-close-x {
      width: 28px; height: 28px;
      border-radius: 8px;
      border: 1.5px solid #422a2d;
      background: #faf4e6;
      color: #422a2d;
      display: inline-flex;
      align-items: center;
      justify-content: center;
      cursor: pointer;
      flex-shrink: 0;
    }
    .mv-close-x:hover { background: #f2c45e; }
    .mv-tabs-strip {
      display: flex;
      gap: 6px;
      padding: 9px 14px;
      background: #f0e4cc;
      border-bottom: 1.5px solid #c9ab88;
      overflow-x: auto;
    }
    .mv-tab {
      padding: 5px 12px;
      border-radius: 9px;
      border: 1.5px solid #9c7456;
      background: #faf4e6;
      color: #5c3c2e;
      font-size: 12px;
      font-weight: 700;
      cursor: pointer;
      white-space: nowrap;
      display: inline-flex;
      align-items: center;
      gap: 5px;
    }
    .mv-tab.is-active {
      background: #422a2d;
      color: #faf4e6;
      border-color: #422a2d;
    }
    .mv-book-content {
      padding: 14px 16px 16px;
      overflow-y: auto;
      flex: 1;
      display: flex;
      flex-direction: column;
      gap: 12px;
    }

    /* Resident Hand-Journal Summary Strip */
    .mv-journal-hero {
      display: flex;
      align-items: center;
      gap: 12px;
      padding: 10px 12px;
      background: #f4ead4;
      border: 1.5px solid #c9ab88;
      border-radius: 12px;
    }
    .mv-hero-avatar {
      width: 50px; height: 50px;
      border-radius: 12px;
      background: #fffaf0;
      border: 2px solid #422a2d;
      display: flex; align-items: center; justify-content: center;
      flex-shrink: 0;
    }
    .mv-hero-info { flex: 1; min-width: 0; }
    .mv-hero-top {
      display: flex; flex-wrap: wrap; align-items: center; gap: 6px;
    }
    .mv-hero-name { font-size: 15px; font-weight: 900; }
    .mv-trait-tag {
      padding: 1px 7px; border-radius: 8px;
      font-size: 11px; font-weight: 700; color: #fffdf7;
      border: 1px solid #422a2d;
    }
    .mv-meters-row {
      display: grid;
      grid-template-columns: repeat(3, 1fr);
      gap: 8px;
      margin-top: 6px;
    }
    .mv-meter {
      display: flex; flex-direction: column; gap: 2px;
      font-size: 11px; font-weight: 700; color: #6b4c3d;
    }
    .mv-meter-bar {
      height: 7px; border-radius: 4px;
      background: #e3d3b8; border: 1px solid #8a6349; overflow: hidden;
    }
    .mv-meter-fill { height: 100%; border-radius: 3px; }

    /* 12 Interactions Grid */
    .mv-action-grid {
      display: grid;
      grid-template-columns: repeat(4, minmax(0, 1fr));
      gap: 7px;
    }
    @media (max-width: 620px) {
      .mv-action-grid { grid-template-columns: repeat(2, minmax(0, 1fr)); }
    }
    .mv-action-card {
      display: flex;
      flex-direction: column;
      align-items: center;
      gap: 3px;
      padding: 6px 6px;
      background: #fffaf0;
      border: 1.5px solid #9c7456;
      border-radius: 10px;
      box-shadow: 0 2px 0 #c9ab88;
      color: #422a2d;
      font-size: 12px;
      font-weight: 700;
      cursor: pointer;
      text-align: center;
    }
    .mv-action-card:hover {
      background: #fff3d6;
      border-color: #422a2d;
      box-shadow: 0 2px 0 #422a2d;
    }
    .mv-action-card .mv-px-img { width: 24px; height: 24px; object-fit: contain; }
    .mv-action-sub { font-size: 10.5px; font-weight: 500; color: #7e5c4a; }

    /* Chat Box inside Journal */
    .mv-chat-panel {
      background: #f5ecda;
      border: 1.5px solid #c9ab88;
      border-radius: 12px;
      padding: 9px 10px;
      display: flex;
      flex-direction: column;
      gap: 6px;
    }
    .mv-chat-log {
      max-height: 94px;
      overflow-y: auto;
      display: flex;
      flex-direction: column;
      gap: 5px;
      font-size: 12px;
    }
    .mv-chat-bubble {
      padding: 5px 9px;
      border-radius: 9px;
      background: #fffdf8;
      border: 1px solid #d4b998;
      color: #422a2d;
    }
    .mv-chat-bubble.is-user {
      background: #e6f0dc;
      border-color: #88ab74;
      align-self: flex-end;
    }
    .mv-chat-form { display: flex; gap: 6px; }
    .mv-input {
      flex: 1;
      padding: 6px 10px;
      border-radius: 9px;
      border: 1.5px solid #9c7456;
      background: #fffdf8;
      color: #422a2d;
      font-size: 12.5px;
      outline: none;
    }
    .mv-input:focus { border-color: #6ea258; }

    /* Bag & Tea Bench */
    .mv-section-title {
      font-size: 12.5px;
      font-weight: 800;
      color: #6b4735;
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 8px;
      flex-wrap: wrap;
      border-bottom: 1px dashed #cfa982;
      padding-bottom: 4px;
    }
    .mv-section-title > span:first-child {
      white-space: nowrap;
      flex-shrink: 0;
    }
    .mv-item-grid {
      display: grid;
      grid-template-columns: repeat(auto-fill, minmax(112px, 1fr));
      gap: 7px;
    }
    .mv-item-card {
      display: flex;
      flex-direction: column;
      align-items: center;
      gap: 4px;
      padding: 7px 6px;
      background: #fffaf0;
      border: 1.5px solid #c9ab88;
      border-radius: 10px;
      font-size: 11.5px;
      text-align: center;
    }
    .mv-item-card .mv-px-img { width: 28px; height: 28px; object-fit: contain; }
    .mv-recipe-list {
      display: grid;
      grid-template-columns: repeat(auto-fill, minmax(210px, 1fr));
      gap: 8px;
    }
    .mv-recipe-card {
      padding: 8px 10px;
      background: #fffaf0;
      border: 1.5px solid #c9ab88;
      border-radius: 10px;
      display: flex;
      flex-direction: column;
      gap: 6px;
    }
    .mv-recipe-head {
      display: flex; align-items: center; gap: 8px;
      font-size: 12.5px; font-weight: 800;
    }
    .mv-ing-row { display: flex; flex-wrap: wrap; gap: 5px; font-size: 11px; color: #6e4e3e; }
    .mv-ing-pill {
      display: inline-flex; align-items: center; gap: 3px;
      padding: 2px 6px; border-radius: 7px;
      background: #f3e8d2; border: 1px solid #cfb290;
    }
    .mv-ing-pill .mv-px-img { width: 16px; height: 16px; }
    .mv-ing-pill.is-miss { opacity: 0.6; border-style: dashed; }

    /* Relations & Diary & Polaroids */
    .mv-rel-card {
      padding: 10px 12px;
      background: #fffaf0;
      border: 1.5px solid #c9ab88;
      border-radius: 12px;
      display: flex;
      flex-direction: column;
      gap: 6px;
    }
    .mv-rel-tiers {
      display: flex; gap: 6px; align-items: center;
    }
    .mv-tier-pill {
      padding: 2px 8px; border-radius: 8px;
      font-size: 11px; font-weight: 700;
      background: #efe3ca; color: #8c6c56; border: 1px solid #cfb290;
    }
    .mv-tier-pill.is-reached {
      background: #6ea258; color: #fffdf7; border-color: #422a2d;
    }
    .mv-diary-page {
      padding: 12px 14px;
      background: #fffdf6;
      border: 1.5px solid #cfb290;
      border-left: 4px solid #c9884d;
      border-radius: 10px;
      font-size: 12.5px;
      color: #4c3330;
    }
    .mv-polaroid-grid {
      display: grid;
      grid-template-columns: repeat(auto-fill, minmax(136px, 1fr));
      gap: 10px;
    }
    .mv-polaroid {
      background: #fffdf8;
      border: 2px solid #422a2d;
      border-radius: 6px;
      padding: 7px 7px 10px;
      box-shadow: 0 2px 0 #c9ab88;
      display: flex;
      flex-direction: column;
      gap: 5px;
    }
    .mv-polaroid-art {
      height: 68px;
      border: 1.5px solid #422a2d;
      border-radius: 3px;
      position: relative;
      overflow: hidden;
    }
    .mv-polaroid-cap { font-size: 11px; font-weight: 700; color: #422a2d; }

    /* Decoration Bottom Drawer */
    .mv-deco-drawer {
      position: absolute;
      left: 14px;
      right: 14px;
      bottom: 14px;
      max-height: 44vh;
      background: rgba(250, 244, 230, 0.97);
      border: 2.5px solid #422a2d;
      border-radius: 16px;
      box-shadow: 0 5px 0 #422a2d, 0 12px 28px rgba(66, 42, 45, 0.28);
      display: none;
      flex-direction: column;
      pointer-events: auto;
      z-index: 55;
      overflow: hidden;
    }
    .mv-deco-drawer.is-open { display: flex; }
    .mv-deco-grid {
      display: grid;
      grid-template-columns: repeat(auto-fill, minmax(108px, 1fr));
      gap: 8px;
      padding: 10px 14px 12px;
      overflow-y: auto;
    }
    .mv-furn-card {
      display: flex;
      flex-direction: column;
      align-items: center;
      gap: 4px;
      padding: 7px 6px;
      background: #fffaf0;
      border: 1.5px solid #9c7456;
      border-radius: 10px;
      cursor: pointer;
      text-align: center;
    }
    .mv-furn-card:hover { background: #fff3d6; border-color: #422a2d; }
    .mv-furn-card.is-selected { background: #f2c45e; border-color: #422a2d; box-shadow: 0 2px 0 #422a2d; }
    .mv-furn-card .mv-px-img { max-width: 52px; max-height: 42px; object-fit: contain; }
    .mv-furn-name { font-size: 11.5px; font-weight: 800; color: #422a2d; }
    .mv-furn-meta { font-size: 10px; color: #7a5847; }
    .mv-theme-img { width: 64px; height: 42px; border: 1.5px solid #422a2d; border-radius: 5px; }

    /* Shop 6-Slot Wooden Board */
    .mv-shop-grid {
      display: grid;
      grid-template-columns: repeat(3, minmax(0, 1fr));
      gap: 10px;
    }
    @media (max-width: 620px) {
      .mv-shop-grid { grid-template-columns: repeat(2, minmax(0, 1fr)); }
    }
    .mv-shop-slot {
      padding: 10px;
      background: #fffaf0;
      border: 2px solid #8a6349;
      border-radius: 12px;
      display: flex;
      flex-direction: column;
      align-items: center;
      gap: 6px;
      text-align: center;
      position: relative;
    }
    .mv-shop-slot.is-suggested {
      border-color: #d86e68;
      background: #fff4ef;
      box-shadow: 0 2px 0 #d86e68;
    }
    .mv-shop-slot.is-sold { opacity: 0.62; }
    .mv-shop-ribbon {
      position: absolute;
      top: 6px;
      right: 6px;
      padding: 1px 6px;
      border-radius: 7px;
      background: #d86e68;
      color: #fffdf7;
      font-size: 10px;
      font-weight: 800;
    }
    .mv-star-price {
      display: inline-flex; align-items: center; gap: 3px;
      font-size: 11.5px; font-weight: 800; color: #9c6222;
    }

    /* Garden Radial Popover */
    .mv-garden-pop {
      position: absolute;
      display: none;
      flex-direction: column;
      gap: 7px;
      min-width: 230px;
      max-width: 290px;
      padding: 10px 12px;
      background: #faf4e6;
      border: 2px solid #422a2d;
      border-radius: 14px;
      box-shadow: 0 4px 0 #422a2d, 0 10px 24px rgba(66, 42, 45, 0.25);
      pointer-events: auto;
      z-index: 65;
    }
    .mv-garden-pop.is-open { display: flex; }

    /* Offline Postcard Modal */
    .mv-postcard-events {
      display: flex; flex-direction: column; gap: 7px;
    }
    .mv-postcard-row {
      display: flex; align-items: flex-start; gap: 8px;
      padding: 8px 10px;
      background: #fffdf7;
      border: 1.5px solid #d5ba98;
      border-radius: 10px;
      font-size: 12.5px;
    }

    /* Agent Settings & Connection Badges */
    .mv-agent-card {
      padding: 11px 12px;
      background: #fffaf0;
      border: 1.5px solid #b58d6b;
      border-radius: 12px;
      display: flex;
      flex-direction: column;
      gap: 8px;
    }
    .mv-conn-badge {
      padding: 2px 8px;
      border-radius: 8px;
      font-size: 11px;
      font-weight: 800;
      border: 1px solid #422a2d;
    }
    .mv-conn-badge.is-ready { background: #6ea258; color: #fffdf7; }
    .mv-conn-badge.is-warn  { background: #f2c45e; color: #422a2d; }
    .mv-conn-badge.is-err   { background: #d86e68; color: #fffdf7; }
    .mv-conn-badge.is-rule  { background: #e8dcc4; color: #5c3c2e; }
    .mv-form-grid {
      display: grid;
      grid-template-columns: repeat(2, minmax(0, 1fr));
      gap: 8px;
    }
    .mv-field {
      display: flex; flex-direction: column; gap: 3px;
      font-size: 11.5px; font-weight: 700; color: #6b4735;
    }
    .mv-slider-row {
      display: flex; align-items: center; gap: 10px;
      font-size: 12px; font-weight: 700; color: #5c3c2e;
    }
    .mv-slider-row input[type="range"] { flex: 1; accent-color: #6ea258; }

    /* Collapsible Developer WorldInterface Debug Drawer */
    .mv-debug-drawer {
      position: absolute;
      top: 58px;
      right: 14px;
      bottom: 14px;
      width: min(92vw, 390px);
      background: rgba(250, 244, 230, 0.97);
      border: 2px solid #422a2d;
      border-radius: 14px;
      box-shadow: 0 4px 0 #422a2d, 0 12px 28px rgba(66, 42, 45, 0.28);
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
      gap: 10px;
      font-size: 11.5px;
    }
    .mv-debug-pre {
      margin: 0;
      padding: 8px;
      border-radius: 8px;
      background: #352931;
      color: #f6ebd4;
      font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
      font-size: 10.5px;
      line-height: 1.4;
      max-height: 140px;
      overflow: auto;
      white-space: pre-wrap;
      word-break: break-word;
    }
    .mv-debug-btn-row {
      display: flex; flex-wrap: wrap; gap: 5px;
    }

    /* Crisp Floating DOM Overhead Speech & MaiBot Thinking Bubbles */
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
    .mv-overhead-bubble.is-fading {
      opacity: 0;
    }
    .mv-overhead-card {
      position: relative;
      transform: translate(-50%, calc(-100% - 10px));
      min-width: 44px;
      max-width: min(236px, 46vw);
      padding: 5px 10px 6px;
      background: rgba(250, 244, 230, 0.97);
      border: 2px solid #422a2d;
      border-radius: 10px;
      box-shadow: 0 2px 0 #422a2d, 0 5px 14px rgba(66, 42, 45, 0.22), inset 0 1px 0 #fffdf8;
      color: #422a2d;
      animation: mv-bubble-pop 0.18s cubic-bezier(0.22, 1.25, 0.36, 1) both;
    }
    .mv-overhead-bubble.is-thinking .mv-overhead-card {
      background: rgba(248, 240, 224, 0.96);
      border-style: solid;
      box-shadow: 0 2px 0 #422a2d, 0 4px 12px rgba(66, 42, 45, 0.18), inset 0 0 0 1px rgba(170, 140, 198, 0.45);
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
      line-height: 1.45;
      letter-spacing: 0;
      color: #422a2d;
      display: -webkit-box;
      -webkit-line-clamp: 2;
      -webkit-box-orient: vertical;
      overflow: hidden;
      word-break: break-word;
      text-wrap: pretty;
    }
    .mv-think-row {
      display: flex;
      align-items: center;
      gap: 6px;
    }
    .mv-think-dots {
      display: inline-flex;
      align-items: center;
      gap: 3px;
      height: 14px;
      flex-shrink: 0;
    }
    .mv-think-dot {
      width: 5px;
      height: 5px;
      border-radius: 1px;
      background: #8a5b3e;
      border: 1px solid #422a2d;
      animation: mv-think-bounce 1.05s infinite ease-in-out;
    }
    .mv-think-dot:nth-child(2) { animation-delay: 0.16s; background: #aa8cc6; }
    .mv-think-dot:nth-child(3) { animation-delay: 0.32s; background: #e0ac46; }
    .mv-think-caption {
      font-size: 11.5px;
      font-weight: 700;
      line-height: 1.4;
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
      bottom: -8px;
      transform: translateX(-50%);
      width: 0;
      height: 0;
      border-left: 6px solid transparent;
      border-right: 6px solid transparent;
      border-top: 7px solid #422a2d;
    }
    .mv-overhead-tail::after {
      content: "";
      position: absolute;
      left: -4px;
      top: -8px;
      width: 0;
      height: 0;
      border-left: 4px solid transparent;
      border-right: 4px solid transparent;
      border-top: 6px solid #faf4e6;
    }
    .mv-overhead-bubble.is-thinking .mv-overhead-tail::after {
      border-top-color: #f8f0e0;
    }
    @keyframes mv-bubble-pop {
      from {
        opacity: 0;
        transform: translate(-50%, calc(-100% - 4px)) scale(0.88);
      }
      to {
        opacity: 1;
        transform: translate(-50%, calc(-100% - 10px)) scale(1);
      }
    }
    @keyframes mv-think-bounce {
      0%, 80%, 100% { transform: translateY(0); opacity: 0.55; }
      40% { transform: translateY(-3px); opacity: 1; }
    }
    @media (prefers-reduced-motion: reduce) {
      .mv-overhead-card, .mv-think-dot { animation: none; }
    }

    /* Warm Non-Blocking Toast */
    .mv-toast {
      position: absolute;
      left: 50%;
      bottom: 22px;
      transform: translateX(-50%) translateY(10px);
      padding: 7px 14px;
      background: rgba(66, 42, 45, 0.92);
      color: #faf4e6;
      border: 2px solid #e8b34d;
      border-radius: 12px;
      font-size: 12.5px;
      font-weight: 700;
      opacity: 0;
      pointer-events: none;
      transition: opacity 0.2s ease, transform 0.2s ease;
      z-index: 95;
      max-width: min(88vw, 460px);
      text-align: center;
    }
    .mv-toast.is-show {
      opacity: 1;
      transform: translateX(-50%) translateY(0);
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
      openJournal() {}, closeJournal() {}, openFocusSetup() {}, setFocusModeUI() {},
      openDecorateDrawer() {}, closeDecorateDrawer() {}, openShopModal() {},
      openMailboxModal() {}, openGardenPopover() {}, openOfflineCatchUpModal() {},
      openSettingsModal() {}, toggleDebugDrawer() {}, updateOverheadBubbles() {}, showToast() {}, destroy() {}
    };
  }

  let snap = typeof hooks.getSnapshot === 'function' ? hooks.getSnapshot() : uiBuildDefaultSnapshot();
  const uiState = {
    titleOpen: Boolean(hooks.showTitleOnStart),
    hasSave: Boolean(hooks.hasSave),
    journalOpen: false,
    journalResidentId: null,
    journalTab: 'interactions', // interactions | bag | relations | diary
    subPicker: null, // null | 'feed' | 'gift' | 'suggest' | 'bag_pack'
    focusModalOpen: false,
    focusDraft: { plannedMinutes: 25, timerFurnitureKind: 'hourglass_wood', ambiencePreset: 'breeze' },
    decoOpen: false,
    decoTab: 'seating', // category id | 'themes' | 'houses'
    shopOpen: false,
    mailboxOpen: false,
    gardenPopOpen: false,
    gardenPlotId: null,
    gardenPos: { x: 160, y: 180 },
    offlineOpen: false,
    offlineReport: null,
    settingsOpen: false,
    settingsTab: 'general', // general | agents | save
    debugOpen: false,
    maibotBotsCache: {},
    toastTimer: null
  };

  const root = document.createElement('div');
  root.className = 'mv-hud-root';
  root.innerHTML = `
    <div class="mv-overhead-layer" data-slot="overhead-layer" aria-live="polite"></div>
    <div class="mv-top-left" data-slot="top-left"></div>
    <div class="mv-top-right" data-slot="top-right"></div>
    <div class="mv-onboard-ribbon" data-slot="onboard"></div>
    <div class="mv-place-banner" data-slot="place-banner"></div>
    <div class="mv-focus-quiet-pill" data-slot="focus-pill"></div>
    <div class="mv-deco-drawer" data-slot="deco-drawer"></div>
    <div class="mv-debug-drawer" data-slot="debug-drawer"></div>
    <div class="mv-garden-pop" data-slot="garden-pop"></div>
    <div class="mv-modal-backdrop" data-slot="modal-backdrop"></div>
    <div class="mv-title-overlay" data-slot="title-overlay"></div>
    <div class="mv-toast" data-slot="toast" role="status" aria-live="polite"></div>
  `;
  mountTo.appendChild(root);

  const elOverhead = root.querySelector('[data-slot="overhead-layer"]');
  const elTopLeft = root.querySelector('[data-slot="top-left"]');
  const elTopRight = root.querySelector('[data-slot="top-right"]');
  const elOnboard = root.querySelector('[data-slot="onboard"]');
  const elPlaceBanner = root.querySelector('[data-slot="place-banner"]');
  const elFocusPill = root.querySelector('[data-slot="focus-pill"]');
  const elDeco = root.querySelector('[data-slot="deco-drawer"]');
  const elDebug = root.querySelector('[data-slot="debug-drawer"]');
  const elGardenPop = root.querySelector('[data-slot="garden-pop"]');
  const elModalBackdrop = root.querySelector('[data-slot="modal-backdrop"]');
  const elTitle = root.querySelector('[data-slot="title-overlay"]');
  const elToast = root.querySelector('[data-slot="toast"]');

  function uiToast(text, durationMs) {
    elToast.textContent = String(text || '');
    elToast.classList.add('is-show');
    if (uiState.toastTimer) clearTimeout(uiState.toastTimer);
    uiState.toastTimer = setTimeout(() => {
      elToast.classList.remove('is-show');
    }, durationMs || 2600);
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

  function uiCloseAllModals() {
    uiState.journalOpen = false;
    uiState.focusModalOpen = false;
    uiState.shopOpen = false;
    uiState.mailboxOpen = false;
    uiState.offlineOpen = false;
    uiState.settingsOpen = false;
    uiState.subPicker = null;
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

  // ----- Render: Crisp Floating DOM Overhead Speech & MaiBot Thinking Bubbles -----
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
          const capText = rawCaption || rawText || '思考中';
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
      const halfW = Math.max(36, Math.min(126, ((cardEl && cardEl.offsetWidth) || 140) * 0.5 + 10));
      const clampedX = Math.max(halfW, Math.min(viewW - halfW, rawX));
      const clampedY = Math.max(54, Math.min(viewH - 18, rawY));
      const tailShift = Math.max(-halfW + 22, Math.min(halfW - 22, rawX - clampedX));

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

  // ----- Render: Top-Left Minimalist Resident Chips -----
  function uiRenderTopLeft() {
    const residents = (snap && Array.isArray(snap.residents)) ? snap.residents : [];
    const activeId = snap.activeResidentId || (residents[0] && residents[0].id);
    const isTakeover = snap.controlMode !== 'hands_off';

    const chipsHtml = residents.map((r) => {
      const isAct = r.id === activeId;
      const moodCol = uiMoodColor(r.mood);
      return `
        <button type="button" class="mv-res-chip ${isAct ? 'is-active' : ''}" data-act="open-journal" data-rid="${uiEsc(r.id)}" title="打开 ${uiEsc(r.name)} 的手账">
          <span class="mv-portrait-wrap">
            ${uiResidentPortraitHtml(r)}
            <span class="mv-mood-dot" style="background:${moodCol};"></span>
          </span>
          <span class="mv-res-meta">
            <span class="mv-res-name">${uiEsc(r.shortLabel || r.name)}</span>
            <span class="mv-res-act">${uiEsc(r.currentActivity || '悠闲散步中')}</span>
          </span>
        </button>
      `;
    }).join('');

    const canAdd = residents.length < 4;
    const addBtn = canAdd
      ? `<button type="button" class="mv-pill-btn is-soft" data-act="open-creator" title="迎接新居民入住">${uiSvg('plus', 13)} 迎接新居民</button>`
      : '';

    const modeBtn = `
      <button type="button" class="mv-pill-btn ${isTakeover ? 'is-sage' : 'is-gold'}" data-act="toggle-control">
        ${uiSvg('hand', 13)} ${isTakeover ? '接管操控中 · 点击放手' : '放手陪伴中 · 点击接管'}
      </button>
    `;

    const exitIndoorBtn = snap.sceneMode === 'indoor'
      ? `<button type="button" class="mv-pill-btn is-wood" data-act="exit-house">${uiSvg('home', 13)} 走出小屋</button>`
      : '';

    uiSetHtmlIfChanged(elTopLeft, `
      <div class="mv-chip-row">${chipsHtml}${addBtn}</div>
      <div class="mv-chip-row">${modeBtn}${exitIndoorBtn}</div>
    `);
  }

  // ----- Render: Top-Right Diegetic Controls (Star Jar + Focus + Decorate + Shop/Mail + Settings + Debug) -----
  function uiRenderTopRight() {
    const jar = snap.starJar || { stars: 0, earnedToday: 0, dailyCap: 8 };
    const activeRes = uiGetResident(snap.activeResidentId);
    const jarDots = [];
    const cap = Math.max(4, Math.min(8, jar.dailyCap || 8));
    for (let i = 0; i < cap; i++) {
      jarDots.push(`<span class="mv-star-dot ${i < (jar.earnedToday || 0) ? 'is-lit' : ''}"></span>`);
    }
    const starJarImg = uiFurnImg('star_jar', 2, { stars: Math.max(0, jar.stars || 0) }, 'mv-star-jar-img');
    const clock = snap.clock || { formattedTime: '10:00', periodLabel: '上午' };
    const unread = Boolean(snap.mailbox && snap.mailbox.unread);

    uiSetHtmlIfChanged(elTopRight, `
      <span class="mv-clock-tag" title="岛屿现实时钟">${clock.periodLabel === '夜晚' ? uiSvg('moon', 13) : uiSvg('sun', 13)} ${uiEsc(clock.periodLabel)} ${uiEsc(clock.formattedTime)}</span>
      <button type="button" class="mv-star-jar-btn" data-act="open-shop" aria-label="零花星星罐">
        ${starJarImg}
        <span class="mv-star-dots" aria-hidden="true">${jarDots.join('')}</span>
        <span class="mv-star-tooltip">
          <strong>零花星星罐</strong><br/>
          罐里闪着光的小星星是她们的零花钱（今日陪伴已积 ${jar.earnedToday || 0}/${cap} 颗）。<br/>
          ${activeRes ? `${uiEsc(activeRes.shortLabel || activeRes.name)} 兜里揣着 ${activeRes.stars || 0} 颗星星 · 点此去小摊看看` : '点此打开岛上小摊'}
        </span>
      </button>
      <button type="button" class="mv-icon-tile-btn" data-act="open-focus" title="专注陪伴模式">
        ${uiFurnImg('hourglass_wood', 2, { progress: 0.35 })}
        <span>专注陪伴</span>
      </button>
      <button type="button" class="mv-icon-tile-btn" data-act="toggle-deco" title="布置家具与装修小屋">
        ${uiFurnImg('chair_wood', 2)}
        <span>布置装修</span>
      </button>
      <button type="button" class="mv-icon-tile-btn" data-act="open-mailbox" title="邮筒与布告栏">
        ${uiFurnImg('mailbox_home', 2, { flagUp: unread })}
        ${unread ? '<span class="mv-unread-pip"></span>' : ''}
      </button>
      <button type="button" class="mv-icon-tile-btn" data-act="open-settings" title="岛屿与 Agent 设置">
        ${uiSvg('gear', 15)}
      </button>
      <button type="button" class="mv-icon-tile-btn ${uiState.debugOpen ? 'is-gold' : ''}" data-act="toggle-debug" title="世界接口与调试面板">
        ${uiSvg('terminal', 15)}
      </button>
    `);
  }

  // ----- Render: Active Focus Quiet Corner Pill -----
  function uiRenderFocusQuietPill() {
    const fs = snap.focusSession || {};
    const active = Boolean(fs.active);
    root.classList.toggle('is-focus-quiet', active);
    if (!active) {
      uiSetHtmlIfChanged(elFocusPill, '');
      return;
    }
    const res = uiGetResident(fs.residentId || snap.activeResidentId);
    const timerKind = fs.timerFurnitureKind || 'hourglass_wood';
    const isTrial = Boolean(snap.onboarding && snap.onboarding.active && snap.onboarding.step === 5);

    uiSetHtmlIfChanged(elFocusPill, `
      <span class="mv-focus-quiet-label">
        ${uiFurnImg(timerKind, 2, { progress: fs.progress || 0.3, lit: true })}
        <span>${fs.onBreak ? '铜壶冒汽啦 · 休息伸个懒腰吧' : `${uiEsc((res && res.shortLabel) || '她')}正在书桌旁安静陪你`}</span>
      </span>
      <button type="button" class="mv-pill-btn is-soft" data-act="focus-poke">轻轻戳她</button>
      ${isTrial ? '<button type="button" class="mv-pill-btn is-gold" data-act="focus-instant-finish">快速体验结算</button>' : ''}
      <button type="button" class="mv-pill-btn is-soft" data-act="focus-end">结束专注</button>
    `);
  }

  // ----- Render: 8-Step Onboarding Ribbon -----
  function uiRenderOnboarding() {
    const ob = snap.onboarding || {};
    const open = Boolean(ob.active && !ob.completed && !uiState.titleOpen);
    elOnboard.classList.toggle('is-open', open);
    if (!open) {
      uiSetHtmlIfChanged(elOnboard, '');
      return;
    }
    const idx = Math.max(0, Math.min(ONBOARDING_STEPS.length - 1, Math.floor(ob.step || 0)));
    const info = ONBOARDING_STEPS[idx];
    const iconHtml = info.iconKind === 'item'
      ? uiItemImg(info.iconId, 2)
      : uiFurnImg(info.iconId, 2, { progress: 0.35, lit: true, flagUp: true });

    uiSetHtmlIfChanged(elOnboard, `
      <div class="mv-onboard-icon">${iconHtml}</div>
      <div class="mv-onboard-body">
        <div class="mv-onboard-head">
          <span class="mv-step-tag">初遇 ${idx + 1} / ${ONBOARDING_STEPS.length}</span>
          <span>${uiEsc(info.title)}</span>
        </div>
        <div class="mv-onboard-desc">${uiEsc(info.desc)}</div>
      </div>
      <div class="mv-onboard-actions">
        <button type="button" class="mv-pill-btn is-sage" data-act="onboard-cta" data-step="${idx}">${uiEsc(info.ctaLabel)}</button>
        <div class="mv-onboard-skips">
          <button type="button" class="mv-link-btn" data-act="onboard-skip-step" data-step="${idx}">跳过本步</button>
          <button type="button" class="mv-link-btn" data-act="onboard-skip-all">跳过引导</button>
        </div>
      </div>
    `);
  }

  // ----- Render: Placement Mode Banner -----
  function uiRenderPlaceBanner() {
    const pm = snap.placementMode || {};
    const open = Boolean(pm.active && pm.itemId);
    elPlaceBanner.classList.toggle('is-open', open);
    if (!open) {
      uiSetHtmlIfChanged(elPlaceBanner, '');
      return;
    }
    const def = FURNITURE_CATALOG[pm.itemId];
    uiSetHtmlIfChanged(elPlaceBanner, `
      ${uiFurnImg(pm.itemId, 2)}
      <span>点击房间或草坪空位放置「${uiEsc(def ? def.name : pm.itemId)}」</span>
      <button type="button" class="mv-pill-btn is-coral" data-act="cancel-place">取消摆放</button>
    `);
  }

  // ----- Render: Title Screen Overlay -----
  function uiRenderTitleScreen() {
    elTitle.classList.toggle('is-open', uiState.titleOpen);
    if (!uiState.titleOpen) {
      uiSetHtmlIfChanged(elTitle, '');
      return;
    }
    uiSetHtmlIfChanged(elTitle, `
      <div class="mv-title-card" role="dialog" aria-modal="true" aria-label="晴日麦谷标题画面">
        <div class="mv-title-banner">
          <div class="mv-title-emblems">
            ${uiFurnImg('star_jar', 2, { stars: 10 })}
            ${uiFurnImg('kettle_copper', 2, { kettleState: 'steaming' })}
            ${uiFurnImg('flower_stand', 2)}
          </div>
          <h1 class="mv-title-h1">晴日麦谷 · Mai Valley</h1>
          <p class="mv-title-sub">动森慢节奏 · 星露谷触感 · AI 居民养女儿与专注陪伴小岛</p>
        </div>
        <div class="mv-title-body">
          ${uiState.hasSave ? `
            <button type="button" class="mv-title-btn is-primary" data-act="title-continue">
              <span>继续陪伴（读取存档）</span>
              <span class="mv-title-btn-sub">回到你的晴日小岛</span>
            </button>
          ` : ''}
          <button type="button" class="mv-title-btn ${uiState.hasSave ? 'is-warm' : 'is-primary'}" data-act="title-new">
            <span>新的小岛（完整初遇引导）</span>
            <span class="mv-title-btn-sub">从码头登岛开始 8 步轻引导</span>
          </button>
          <div class="mv-title-row-2">
            <button type="button" class="mv-title-btn" data-act="title-slice">
              <span>双人可玩切片</span>
              <span class="mv-title-btn-sub">P5.5 体验</span>
            </button>
            <button type="button" class="mv-title-btn" data-act="title-full4">
              <span>满员四姐妹岛</span>
              <span class="mv-title-btn-sub">4 房型全开</span>
            </button>
          </div>
          <button type="button" class="mv-title-btn" data-act="title-import">
            <span>导入岛屿存档（JSON 快照）</span>
            <span class="mv-title-btn-sub">恢复或迁移你的小岛</span>
          </button>
        </div>
      </div>
    `);
  }

  // ----- Render: Decoration Bottom Drawer -----
  function uiRenderDecoDrawer() {
    elDeco.classList.toggle('is-open', uiState.decoOpen);
    if (!uiState.decoOpen) {
      uiSetHtmlIfChanged(elDeco, '');
      return;
    }
    const pmItem = snap.placementMode && snap.placementMode.active ? snap.placementMode.itemId : null;
    const catTabs = FURNITURE_CATEGORIES.map((cat) => `
      <button type="button" class="mv-tab ${uiState.decoTab === cat.id ? 'is-active' : ''}" data-act="deco-tab" data-tab="${cat.id}">${uiEsc(cat.name)}</button>
    `).join('');

    let gridHtml = '';
    if (uiState.decoTab === 'themes') {
      const wallCards = WALLPAPER_THEMES.map((t) => `
        <button type="button" class="mv-furn-card" data-act="apply-theme" data-kind="wallpaper" data-tid="${t.id}">
          ${uiThemeSwatchImg(t.id, 60, 40)}
          <span class="mv-furn-name">${uiEsc(t.name)}</span>
          <span class="mv-furn-meta">墙纸</span>
        </button>
      `).join('');
      const floorCards = FLOOR_THEMES.map((t) => `
        <button type="button" class="mv-furn-card" data-act="apply-theme" data-kind="floor" data-tid="${t.id}">
          ${uiThemeSwatchImg(t.id, 60, 40)}
          <span class="mv-furn-name">${uiEsc(t.name)}</span>
          <span class="mv-furn-meta">地板</span>
        </button>
      `).join('');
      gridHtml = wallCards + floorCards;
    } else if (uiState.decoTab === 'houses') {
      const mhLv = (snap.mainHouse && snap.mainHouse.level) || 1;
      const upgradeCard = `
        <button type="button" class="mv-furn-card" data-act="upgrade-main-house">
          ${uiFurnImg('trophy_little', 2)}
          <span class="mv-furn-name">主屋公共客厅 Lv.${mhLv}</span>
          <span class="mv-furn-meta">${mhLv < 3 ? `点击升级至 Lv.${mhLv + 1}` : '已升至满级公馆'}</span>
        </button>
      `;
      const houseCards = Object.values(HOUSE_TYPES).map((ht) => `
        <button type="button" class="mv-furn-card" data-act="visit-house" data-htype="${ht.id}">
          ${uiFurnImg(ht.isMainHouse ? 'fireplace_brick' : (ht.id === 'stone_library' ? 'bookshelf_tall' : (ht.id === 'mushroom_house' ? 'lantern_paper' : (ht.id === 'tree_house' ? 'plant_potted' : (ht.id === 'windmill_tower' ? 'globe_vintage' : 'kettle_copper')))), 2)}
          <span class="mv-furn-name">${uiEsc(ht.name)}</span>
          <span class="mv-furn-meta">进入参观 / 装修</span>
        </button>
      `).join('');
      gridHtml = upgradeCard + houseCards;
    } else {
      const list = FURNITURE_LIST.filter((f) => f.category === uiState.decoTab);
      gridHtml = list.map((f) => `
        <button type="button" class="mv-furn-card ${pmItem === f.id ? 'is-selected' : ''}" data-act="pick-furn" data-fid="${f.id}" title="${uiEsc(f.description)}">
          ${uiFurnImg(f.id, 2, { lit: true, progress: 0.4, stars: 8, kettleState: 'steaming', flagUp: true })}
          <span class="mv-furn-name">${uiEsc(f.name)}</span>
          <span class="mv-furn-meta">${f.seats > 0 ? `${f.seats}座 · ` : ''}${uiEsc(f.favTraits.slice(0, 2).join('/'))}</span>
        </button>
      `).join('');
    }

    uiSetHtmlIfChanged(elDeco, `
      <div class="mv-book-head">
        <div class="mv-book-title">
          ${uiFurnImg('chair_wood', 2)}
          <span>小屋与庭院布置目录（44 件家具 · 12 种墙地）</span>
        </div>
        <button type="button" class="mv-close-x" data-act="close-deco" aria-label="关闭装修栏">${uiSvg('close', 14)}</button>
      </div>
      <div class="mv-tabs-strip">
        ${catTabs}
        <button type="button" class="mv-tab ${uiState.decoTab === 'themes' ? 'is-active' : ''}" data-act="deco-tab" data-tab="themes">墙纸与地板 (12)</button>
        <button type="button" class="mv-tab ${uiState.decoTab === 'houses' ? 'is-active' : ''}" data-act="deco-tab" data-tab="houses">主屋升级与房型切换</button>
      </div>
      <div class="mv-deco-grid">${gridHtml}</div>
    `);
  }

  // ----- Render: Garden Radial Popover -----
  function uiRenderGardenPopover() {
    elGardenPop.classList.toggle('is-open', uiState.gardenPopOpen);
    if (!uiState.gardenPopOpen) {
      uiSetHtmlIfChanged(elGardenPop, '');
      return;
    }
    const plots = snap.gardenPlots || [];
    const plot = plots.find((p) => p.id === uiState.gardenPlotId) || plots[0] || { id: 'plot_0', cropId: null, stage: 0 };
    elGardenPop.style.left = Math.max(12, Math.min((typeof window !== 'undefined' ? window.innerWidth - 280 : 500), uiState.gardenPos.x)) + 'px';
    elGardenPop.style.top = Math.max(60, Math.min((typeof window !== 'undefined' ? window.innerHeight - 240 : 400), uiState.gardenPos.y)) + 'px';

    if (!plot.cropId) {
      const seedBtns = CROP_LIST.map((c) => `
        <button type="button" class="mv-pill-btn is-soft" data-act="garden-plant" data-plot="${uiEsc(plot.id)}" data-crop="${c.id}">
          ${uiItemImg(c.itemId, 2)} <span>种${uiEsc(c.name)}</span>
        </button>
      `).join('');
      uiSetHtmlIfChanged(elGardenPop, `
        <div class="mv-section-title">
          <span>阳光菜地 · 播种</span>
          <button type="button" class="mv-close-x" data-act="close-garden" style="width:22px;height:22px;">${uiSvg('close', 12)}</button>
        </div>
        <div style="display:grid;grid-template-columns:1fr 1fr;gap:6px;">${seedBtns}</div>
      `);
    } else {
      const crop = CROP_LIST.find((c) => c.id === plot.cropId) || CROP_LIST[0];
      const stageNames = ['播种翻土', '嫩芽破土', '抽叶含苞', '饱满成熟'];
      const ripe = (plot.stage || 0) >= 3;
      uiSetHtmlIfChanged(elGardenPop, `
        <div class="mv-section-title">
          <span>${uiEsc(crop.name)} · ${stageNames[Math.min(3, plot.stage || 0)]}</span>
          <button type="button" class="mv-close-x" data-act="close-garden" style="width:22px;height:22px;">${uiSvg('close', 12)}</button>
        </div>
        <div style="display:flex;align-items:center;gap:10px;">
          ${uiItemImg(crop.itemId, 3)}
          <div style="font-size:12px;color:#6a4c3d;">${ripe ? '已经熟透啦，快来收获吧！' : (plot.watered ? '泥土湿润润的，正努力生长中。' : '浇点清水可以让它长得更快。')}</div>
        </div>
        <div style="display:flex;gap:6px;">
          ${ripe
            ? `<button type="button" class="mv-pill-btn is-sage" style="flex:1;justify-content:center;" data-act="garden-harvest" data-plot="${uiEsc(plot.id)}">收获 ${uiEsc(crop.name)}</button>`
            : `<button type="button" class="mv-pill-btn is-gold" style="flex:1;justify-content:center;" data-act="garden-water" data-plot="${uiEsc(plot.id)}">细心浇水</button>`}
        </div>
      `);
    }
  }

  // ----- Render: Daughter Hand-Journal Modal (4 Tabs, 12 Caretaker Actions, 10 Recipes) -----
  function uiBuildJournalHtml() {
    const res = uiGetResident(uiState.journalResidentId || snap.activeResidentId);
    if (!res) return '';
    const traitTags = (res.traits || []).map((t) => {
      const td = TRAITS_DEFS[t];
      return `<span class="mv-trait-tag" style="background:${(td && td.badgeColor) || '#8a6349'};">${uiEsc(t)}</span>`;
    }).join('');
    const hDef = HOUSE_TYPES[res.houseType] || HOUSE_TYPES.wood_cottage;

    let bodyHtml = '';

    if (uiState.journalTab === 'interactions') {
      const actions = [
        { id: 'poke',       label: '摸摸头',     sub: '开心轻跳',       icon: uiItemImg('flower_clover', 2) },
        { id: 'feed',       label: '投喂茶点',   sub: '恢复精力心情',   icon: uiItemImg('snack_strawberry_cake', 2) },
        { id: 'gift',       label: '送小礼物',   sub: '摆上礼物架',     icon: uiItemImg('gift_blue_teacup', 2) },
        { id: 'focus',      label: '一起专注',   sub: '坐书桌陪伴',     icon: uiFurnImg('hourglass_wood', 2, { progress: 0.3 }) },
        { id: 'suggest',    label: '建议做什么', sub: '温和提个建议',   icon: uiItemImg('flower_sunflower', 2) },
        { id: 'pack_bag',   label: '收拾小包',   sub: '出门带点心',     icon: uiItemImg('snack_apple_cookie', 2) },
        { id: 'sleep_wake', label: res.sleeping ? '轻声叫醒' : '哄她小憩', sub: '调整作息', icon: uiFurnImg('bed_patchwork', 1) },
        { id: 'outfit',     label: '换装造型',   sub: '打开绘本衣橱',   icon: uiFurnImg('wardrobe_oak', 1) },
        { id: 'photo',      label: '拍纪念照',   sub: '钉上照片墙',     icon: uiItemImg('keepsake_polaroid', 2) },
        { id: 'diary',      label: '读夜晚日记', sub: '听今天的故事',   icon: uiItemImg('letter_arrival', 2) },
        { id: 'decorate',   label: '装修她小屋', sub: uiEsc(hDef.name),   icon: uiFurnImg('chair_wood', 2) },
        { id: 'takeover',   label: snap.controlMode === 'takeover' && snap.activeResidentId === res.id ? '放手陪伴' : '接管散步', sub: '切换操控权', icon: uiFurnImg('bench_garden', 1) }
      ];

      let subPickerHtml = '';
      if (uiState.subPicker === 'feed' || uiState.subPicker === 'gift' || uiState.subPicker === 'pack_bag') {
        const inv = Object.assign({}, snap.islandInventory || {}, res.inventory || {});
        const allowedCats = uiState.subPicker === 'feed'
          ? ['food', 'crop', 'foraged']
          : (uiState.subPicker === 'gift' ? ['gift', 'foraged'] : ['food', 'gift', 'foraged']);
        const pickItems = Object.entries(inv)
          .filter(([id, qty]) => qty > 0 && ITEMS_CATALOG[id] && allowedCats.includes(ITEMS_CATALOG[id].category))
          .slice(0, 12);
        const titleMap = { feed: '选择要投喂的茶点或鲜果', gift: '选择要赠送的小礼物', pack_bag: '选择放进她出门小包的物品' };
        subPickerHtml = `
          <div class="mv-chat-panel">
            <div class="mv-section-title">
              <span>${titleMap[uiState.subPicker]}</span>
              <button type="button" class="mv-link-btn" data-act="close-subpicker">收起</button>
            </div>
            <div class="mv-item-grid">
              ${pickItems.length > 0 ? pickItems.map(([id, qty]) => `
                <button type="button" class="mv-item-card" style="cursor:pointer;" data-act="confirm-subpicker" data-kind="${uiState.subPicker}" data-itemid="${id}" data-rid="${uiEsc(res.id)}">
                  ${uiItemImg(id, 2)}
                  <strong>${uiEsc(ITEMS_CATALOG[id].name)}</strong>
                  <span class="mv-action-sub">库存 ${qty}</span>
                </button>
              `).join('') : '<div style="font-size:12px;color:#7e5c4a;">背包里暂时还没有合适物品，可以先去草坪采集或在「背包与茶点台」冲泡茶点哦。</div>'}
            </div>
          </div>
        `;
      } else if (uiState.subPicker === 'suggest') {
        const suggestions = [
          { key: 'read', label: '在窗边读会儿书' },
          { key: 'brew_tea', label: '烧壶热茶歇息' },
          { key: 'garden', label: '去小菜园看看花果' },
          { key: 'shop', label: '去岛上小摊逛一逛' },
          { key: 'socialize', label: '找伙伴聊聊天' },
          { key: 'stargaze', label: '晚上去观星台吹风' }
        ];
        subPickerHtml = `
          <div class="mv-chat-panel">
            <div class="mv-section-title">
              <span>给她提个今天的小建议（她会按自己心情决定哦）</span>
              <button type="button" class="mv-link-btn" data-act="close-subpicker">收起</button>
            </div>
            <div class="mv-debug-btn-row">
              ${suggestions.map((sg) => `<button type="button" class="mv-pill-btn is-soft" data-act="confirm-suggest" data-rid="${uiEsc(res.id)}" data-skey="${sg.key}" data-slabel="${uiEsc(sg.label)}">${uiEsc(sg.label)}</button>`).join('')}
            </div>
          </div>
        `;
      }

      const chatLog = Array.isArray(res.chatLog) ? res.chatLog.slice(-6) : [];
      bodyHtml = `
        <div class="mv-action-grid">
          ${actions.map((a) => `
            <button type="button" class="mv-action-card" data-act="res-interact" data-iact="${a.id}" data-rid="${uiEsc(res.id)}">
              ${a.icon}
              <span>${a.label}</span>
              <span class="mv-action-sub">${a.sub}</span>
            </button>
          `).join('')}
        </div>
        ${subPickerHtml}
        <div class="mv-chat-panel">
          <div class="mv-section-title">
            <span>${uiSvg('chat', 13)} 和 ${uiEsc(res.shortLabel || res.name)} 聊聊天</span>
            <span class="mv-action-sub">支持本地规则 / MaiBot / Hermes</span>
          </div>
          <div class="mv-chat-log">
            ${chatLog.length > 0 ? chatLog.map((m) => `
              <div class="mv-chat-bubble ${m.isUser ? 'is-user' : ''}">
                <strong>${uiEsc(m.from)}：</strong>${uiEsc(m.text)}
              </div>
            `).join('') : '<div class="mv-action-sub">还没有聊天记录，和她打个招呼吧。</div>'}
          </div>
          <form class="mv-chat-form" data-form="journal-chat" data-rid="${uiEsc(res.id)}">
            <input type="text" class="mv-input" name="chatText" placeholder="写一句想对她说的话…" maxlength="120" />
            <button type="submit" class="mv-pill-btn is-sage">发送</button>
          </form>
        </div>
      `;
    } else if (uiState.journalTab === 'bag') {
      const inv = Object.assign({}, snap.islandInventory || {}, res.inventory || {});
      const invEntries = Object.entries(inv).filter(([id, qty]) => qty > 0 && ITEMS_CATALOG[id]);
      const invHtml = invEntries.length > 0 ? invEntries.map(([id, qty]) => {
        const it = ITEMS_CATALOG[id];
        const canExchange = it.category === 'food' && (it.starValue || 0) > 0;
        return `
          <div class="mv-item-card">
            ${uiItemImg(id, 2)}
            <strong>${uiEsc(it.name)} ×${qty}</strong>
            <span class="mv-action-sub">${uiEsc(it.favTraits.slice(0, 2).join(' · '))}</span>
            ${canExchange ? `<button type="button" class="mv-pill-btn is-gold" style="padding:2px 7px;font-size:10.5px;" data-act="exchange-star" data-itemid="${id}" data-rid="${uiEsc(res.id)}">换 1 颗星星</button>` : ''}
          </div>
        `;
      }).join('') : '<div class="mv-action-sub">小包暂时空空的，去草坪摘花、摇果树或收获菜园吧！</div>';

      const recipesHtml = RECIPES_CATALOG.map((rec) => {
        let canMake = true;
        const ings = rec.ingredients.map((ing) => {
          const have = Number(inv[ing.itemId] || 0);
          if (have < ing.qty) canMake = false;
          const it = ITEMS_CATALOG[ing.itemId];
          return `<span class="mv-ing-pill ${have < ing.qty ? 'is-miss' : ''}">${uiItemImg(ing.itemId, 1)} ${uiEsc(it ? it.name : ing.itemId)} ${have}/${ing.qty}</span>`;
        }).join('');
        return `
          <div class="mv-recipe-card">
            <div class="mv-recipe-head">
              ${uiItemImg(rec.outputId, 2)}
              <div>
                <div>${uiEsc(rec.name)}</div>
                <div class="mv-action-sub">心情+${rec.moodBoost} · 精力+${rec.energyBoost}</div>
              </div>
            </div>
            <div class="mv-ing-row">${ings}</div>
            <button type="button" class="mv-pill-btn ${canMake ? 'is-sage' : 'is-soft'}" ${canMake ? '' : 'disabled'} data-act="craft-recipe" data-recid="${rec.id}" data-rid="${uiEsc(res.id)}">
              ${rec.kind === 'tea' ? '冲泡花果茶' : '烘焙小点心'}
            </button>
          </div>
        `;
      }).join('');

      bodyHtml = `
        <div class="mv-section-title"><span>${uiSvg('bag', 13)} 随身小包与岛屿储备</span><span class="mv-action-sub">手作茶点可投喂、送礼或换星星</span></div>
        <div class="mv-item-grid">${invHtml}</div>
        <div class="mv-section-title"><span>茶点手作台（10 道暖心配方）</span></div>
        <div class="mv-recipe-list">${recipesHtml}</div>
      `;
    } else if (uiState.journalTab === 'relations') {
      const others = (snap.residents || []).filter((o) => o.id !== res.id);
      const tiers = ['认识', '熟悉', '好朋友', '挚友'];
      const rels = snap.relationships || {};
      if (others.length === 0) {
        bodyHtml = `<div class="mv-diary-page">岛上目前只有 ${uiEsc(res.shortLabel || res.name)} 一位居民。明天查看邮筒或点击左上角「迎接新居民」，就能结识新的岛屿伙伴啦！</div>`;
      } else {
        bodyHtml = others.map((o) => {
          const key = [res.id, o.id].sort().join('::');
          const rel = rels[key] || { score: 15, level: '认识', memories: ['在草坪上互相打过招呼'] };
          const curTierIdx = Math.max(0, tiers.indexOf(rel.level));
          return `
            <div class="mv-rel-card">
              <div style="display:flex;align-items:center;justify-content:space-between;gap:8px;">
                <div style="display:flex;align-items:center;gap:8px;">
                  <span class="mv-portrait-wrap">${uiResidentPortraitHtml(o)}</span>
                  <div>
                    <strong>${uiEsc(o.name)}</strong>
                    <div class="mv-action-sub">${uiEsc((o.traits || []).join(' · '))}</div>
                  </div>
                </div>
                <div class="mv-rel-tiers">
                  ${tiers.map((t, i) => `<span class="mv-tier-pill ${i <= curTierIdx ? 'is-reached' : ''}">${t}</span>`).join('')}
                </div>
              </div>
              <div class="mv-meter-bar"><div class="mv-meter-fill" style="width:${Math.min(100, rel.score || 0)}%;background:#d86e68;"></div></div>
              <div class="mv-action-sub">共同回忆：${uiEsc((rel.memories || []).join(' / ') || '期待一起喝茶散步')}</div>
            </div>
          `;
        }).join('');
      }
    } else {
      // Diary + Polaroid Wall + Signed Gift Shelf
      const diaries = Array.isArray(res.diary) ? res.diary : [];
      const photos = Array.isArray(snap.photoWall) ? snap.photoWall : [];
      const gifts = Array.isArray(res.giftsReceived) ? res.giftsReceived : [];
      bodyHtml = `
        <div class="mv-section-title"><span>${uiSvg('book', 13)} 夜晚灯下日记</span><span class="mv-action-sub">每晚睡前写下今天的故事</span></div>
        ${diaries.length > 0 ? diaries.slice().reverse().map((d) => `
          <div class="mv-diary-page">
            <div style="font-size:11px;font-weight:800;color:#8a6349;margin-bottom:3px;">${uiEsc(d.dateKey || '今日')} · 心情：${uiEsc(d.mood || '晴朗')}</div>
            <div>${uiEsc(d.text)}</div>
          </div>
        `).join('') : '<div class="mv-diary-page">今晚灯光亮起时，她会写下第一篇山谷日记。</div>'}

        <div class="mv-section-title"><span>${uiSvg('camera', 13)} 拍立得照片墙</span></div>
        <div class="mv-polaroid-grid">
          ${photos.length > 0 ? photos.map((p) => `
            <div class="mv-polaroid">
              <div class="mv-polaroid-art" style="background:linear-gradient(180deg, ${uiEsc(p.sky || '#a7ccf0')} 0 58%, ${uiEsc(p.hill || '#6ea258')} 58% 100%);">
                <div style="position:absolute;top:8px;left:12px;width:12px;height:12px;border-radius:50%;background:#fff5bd;"></div>
              </div>
              <div class="mv-polaroid-cap">${uiEsc(p.title || '麦谷晴日')}</div>
              <div class="mv-action-sub">${uiEsc(p.caption || p.dateKey || '')}</div>
            </div>
          `).join('') : '<div class="mv-action-sub">点击「拍纪念照」就能把珍贵瞬间钉上照片墙。</div>'}
        </div>

        <div class="mv-section-title"><span>心意礼物架（每件礼物都记着来历）</span></div>
        <div class="mv-item-grid">
          ${gifts.length > 0 ? gifts.map((g) => `
            <div class="mv-item-card">
              ${uiItemImg(g.itemId, 2)}
              <strong>${uiEsc((ITEMS_CATALOG[g.itemId] && ITEMS_CATALOG[g.itemId].name) || g.itemId)}</strong>
              <span class="mv-action-sub">来自 ${uiEsc(g.fromName || '朋友')}</span>
            </div>
          `).join('') : '<div class="mv-action-sub">送给她或伙伴互送的小礼物都会珍藏在这里。</div>'}
        </div>
      `;
    }

    return `
      <div class="mv-book-modal" role="dialog" aria-modal="true" aria-label="居民手账">
        <div class="mv-book-head">
          <div class="mv-book-title">
            ${uiSvg('book', 16)}
            <span>居民手账 · ${uiEsc(res.name)}</span>
            <span class="mv-head-badge">${uiEsc(hDef.name)}</span>
          </div>
          <button type="button" class="mv-close-x" data-act="close-modal" aria-label="关闭">${uiSvg('close', 14)}</button>
        </div>
        <div class="mv-tabs-strip">
          <button type="button" class="mv-tab ${uiState.journalTab === 'interactions' ? 'is-active' : ''}" data-act="journal-tab" data-tab="interactions">贴心互动 (12)</button>
          <button type="button" class="mv-tab ${uiState.journalTab === 'bag' ? 'is-active' : ''}" data-act="journal-tab" data-tab="bag">背包与茶点台</button>
          <button type="button" class="mv-tab ${uiState.journalTab === 'relations' ? 'is-active' : ''}" data-act="journal-tab" data-tab="relations">伙伴关系</button>
          <button type="button" class="mv-tab ${uiState.journalTab === 'diary' ? 'is-active' : ''}" data-act="journal-tab" data-tab="diary">夜晚日记与照片墙</button>
        </div>
        <div class="mv-book-content">
          <div class="mv-journal-hero">
            <div class="mv-hero-avatar">${uiResidentPortraitHtml(res)}</div>
            <div class="mv-hero-info">
              <div class="mv-hero-top">
                <span class="mv-hero-name">${uiEsc(res.name)}</span>
                ${traitTags}
                <span class="mv-action-sub">· 零花钱 ${res.stars || 0} 颗星</span>
              </div>
              <div class="mv-meters-row">
                <div class="mv-meter">
                  <span>心情</span>
                  <div class="mv-meter-bar"><div class="mv-meter-fill" style="width:${Math.min(100, res.mood || 75)}%;background:#6ea258;"></div></div>
                </div>
                <div class="mv-meter">
                  <span>精力</span>
                  <div class="mv-meter-bar"><div class="mv-meter-fill" style="width:${Math.min(100, res.energy || 80)}%;background:#e0ac46;"></div></div>
                </div>
                <div class="mv-meter">
                  <span>亲密度</span>
                  <div class="mv-meter-bar"><div class="mv-meter-fill" style="width:${Math.min(100, res.affinity || 30)}%;background:#d86e68;"></div></div>
                </div>
              </div>
            </div>
          </div>
          ${bodyHtml}
        </div>
      </div>
    `;
  }

  // ----- Render: Focus Companion Setup Modal -----
  function uiBuildFocusModalHtml() {
    const res = uiGetResident(snap.activeResidentId);
    const st = snap.settings || { windMix: 0.48, rainMix: 0, fireMix: 0.48 };
    const durs = [
      { m: 3,  label: '3 分钟体验' },
      { m: 15, label: '15 分钟轻专注' },
      { m: 25, label: '25 分钟标准' },
      { m: 45, label: '45 分钟沉浸' }
    ];
    const timers = [
      { id: 'hourglass_wood', label: '专注木沙漏' },
      { id: 'candle_timer',   label: '计时蜡烛钟' },
      { id: 'clock_tomato',   label: '番茄小闹钟' }
    ];

    return `
      <div class="mv-book-modal is-compact" role="dialog" aria-modal="true" aria-label="开启专注陪伴">
        <div class="mv-book-head">
          <div class="mv-book-title">
            ${uiFurnImg('hourglass_wood', 2, { progress: 0.25 })}
            <span>一起安静专注吧</span>
          </div>
          <button type="button" class="mv-close-x" data-act="close-modal" aria-label="关闭">${uiSvg('close', 14)}</button>
        </div>
        <div class="mv-book-content">
          <div style="font-size:12.5px;color:#5c3c2e;">
            开启后界面会自动收起，镜头轻推到小书桌旁，${uiEsc((res && res.shortLabel) || '她')}会安静陪你。
            全程不显示焦虑的数字倒计时，仅用沙漏/蜡烛流动，中途铜茶壶冒汽提醒休息。
          </div>

          <div class="mv-section-title"><span>陪伴时长</span></div>
          <div class="mv-debug-btn-row">
            ${durs.map((d) => `<button type="button" class="mv-pill-btn ${uiState.focusDraft.plannedMinutes === d.m ? 'is-sage' : 'is-soft'}" data-act="focus-dur" data-min="${d.m}">${d.label}</button>`).join('')}
          </div>

          <div class="mv-section-title"><span>桌面计时物件（场景化表达）</span></div>
          <div style="display:grid;grid-template-columns:repeat(3,1fr);gap:8px;">
            ${timers.map((tm) => `
              <button type="button" class="mv-furn-card ${uiState.focusDraft.timerFurnitureKind === tm.id ? 'is-selected' : ''}" data-act="focus-timer" data-tid="${tm.id}">
                ${uiFurnImg(tm.id, 2, { progress: 0.35, lit: true })}
                <span class="mv-furn-name">${tm.label}</span>
              </button>
            `).join('')}
          </div>

          <div class="mv-section-title"><span>白噪音环境音</span></div>
          <label class="mv-slider-row"><span>微风轻拂</span><input type="range" min="0" max="1" step="0.05" value="${st.windMix ?? 0.48}" data-range="windMix" /></label>
          <label class="mv-slider-row"><span>窗外细雨</span><input type="range" min="0" max="1" step="0.05" value="${st.rainMix ?? 0}" data-range="rainMix" /></label>
          <label class="mv-slider-row"><span>壁炉篝火</span><input type="range" min="0" max="1" step="0.05" value="${st.fireMix ?? 0.48}" data-range="fireMix" /></label>

          <button type="button" class="mv-title-btn is-primary" data-act="focus-start">
            <span>开始安静陪伴（${uiState.focusDraft.plannedMinutes} 分钟）</span>
            <span class="mv-title-btn-sub">完成后星星落进罐子</span>
          </button>
        </div>
      </div>
    `;
  }

  // ----- Render: Island Shop Wooden Stall Modal (SHE spends her own stars!) -----
  function uiBuildShopModalHtml() {
    const shop = snap.shop || { items: [], dateKey: '' };
    const res = uiGetResident(snap.activeResidentId);
    const items = Array.isArray(shop.items) ? shop.items : [];

    const slotsHtml = items.map((it) => {
      const isSug = shop.suggestedItemId === it.itemId;
      let artHtml = '';
      if (it.kind === 'furniture') artHtml = uiFurnImg(it.itemId, 2, { lit: true, progress: 0.4, stars: 6 });
      else if (it.kind === 'wallpaper' || it.kind === 'floor') artHtml = uiThemeSwatchImg(it.itemId, 58, 38);
      else artHtml = uiItemImg(it.itemId, 2);

      return `
        <div class="mv-shop-slot ${isSug ? 'is-suggested' : ''} ${it.sold ? 'is-sold' : ''}">
          ${isSug ? '<span class="mv-shop-ribbon">心愿签</span>' : ''}
          ${it.sold ? '<span class="mv-shop-ribbon" style="background:#6ea258;">已抱回家</span>' : ''}
          <div style="height:46px;display:flex;align-items:center;justify-content:center;">${artHtml}</div>
          <div class="mv-furn-name">${uiEsc(it.name)}</div>
          <div class="mv-star-price">${uiSvg('star', 12)} 需 ${it.starCost || 1} 颗零花星</div>
          <div class="mv-action-sub">偏爱：${uiEsc((it.favTraits || []).join(' / ') || '大家')}</div>
          ${it.sold
            ? `<span class="mv-action-sub">由 ${uiEsc(it.boughtBy || '她')} 亲自挑走</span>`
            : `<button type="button" class="mv-pill-btn ${isSug ? 'is-coral' : 'is-soft'}" data-act="shop-suggest" data-itemid="${uiEsc(it.itemId)}">${isSug ? '已贴心愿签' : '贴心愿签 · 建议看看'}</button>`}
        </div>
      `;
    }).join('');

    return `
      <div class="mv-book-modal" role="dialog" aria-modal="true" aria-label="岛上小摊">
        <div class="mv-book-head is-awning">
          <div class="mv-book-title">
            <span>岛上小摊 · 今日精选 6 件</span>
            <span class="mv-head-badge">${uiEsc(shop.dateKey || '每日刷新')}</span>
          </div>
          <button type="button" class="mv-close-x" data-act="close-modal" aria-label="关闭">${uiSvg('close', 14)}</button>
        </div>
        <div class="mv-book-content">
          <div class="mv-diary-page" style="display:flex;align-items:center;justify-content:space-between;gap:10px;">
            <div>
              <strong>零花钱由她自己做主</strong>：你可以给喜欢的货贴一张「心愿签」，她逛小摊时会参考你的建议，也会按自己的性格带来小惊喜。
            </div>
            <button type="button" class="mv-pill-btn is-gold" style="flex-shrink:0;" data-act="shop-browse" data-rid="${uiEsc(res ? res.id : '')}">
              请 ${uiEsc((res && res.shortLabel) || '她')} 去逛逛小摊
            </button>
          </div>
          <div class="mv-shop-grid">${slotsHtml}</div>
        </div>
      </div>
    `;
  }

  // ----- Render: Mailbox & Community Board Modal -----
  function uiBuildMailboxModalHtml() {
    const mb = snap.mailbox || { letters: [] };
    const letters = Array.isArray(mb.letters) ? mb.letters : [];
    return `
      <div class="mv-book-modal is-compact" role="dialog" aria-modal="true" aria-label="邮筒与布告栏">
        <div class="mv-book-head">
          <div class="mv-book-title">
            ${uiItemImg('letter_arrival', 2)}
            <span>邮筒与社区布告栏</span>
          </div>
          <button type="button" class="mv-close-x" data-act="close-modal" aria-label="关闭">${uiSvg('close', 14)}</button>
        </div>
        <div class="mv-book-content">
          ${letters.length > 0 ? letters.map((l) => `
            <div class="mv-diary-page">
              <div style="display:flex;justify-content:space-between;align-items:center;margin-bottom:4px;">
                <strong>${uiEsc(l.title || '岛屿来信')}</strong>
                <span class="mv-action-sub">${uiEsc(l.from || '麦谷邮差')} · ${uiEsc(l.dateKey || '')}</span>
              </div>
              <div>${uiEsc(l.body || '')}</div>
              ${!l.read ? `<div style="margin-top:8px;"><button type="button" class="mv-pill-btn is-sage" data-act="read-letter" data-lid="${uiEsc(l.id)}">收好来信</button></div>` : ''}
            </div>
          `).join('') : '<div class="mv-diary-page">邮筒里今天安安静静的，小旗正乖巧垂着。</div>'}
        </div>
      </div>
    `;
  }

  // ----- Render: Warm Offline Catch-Up Postcard Modal -----
  function uiBuildOfflineModalHtml() {
    const rep = uiState.offlineReport || { summaryText: '欢迎回到晴日麦谷！', events: [], foundItems: [] };
    const evs = Array.isArray(rep.events) ? rep.events : [];
    const found = Array.isArray(rep.foundItems) ? rep.foundItems : [];
    return `
      <div class="mv-book-modal is-compact" role="dialog" aria-modal="true" aria-label="你不在岛上的时候">
        <div class="mv-book-head">
          <div class="mv-book-title">
            ${uiItemImg('keepsake_polaroid', 2)}
            <span>你不在岛上的时候…</span>
          </div>
          <button type="button" class="mv-close-x" data-act="close-modal" aria-label="关闭">${uiSvg('close', 14)}</button>
        </div>
        <div class="mv-book-content">
          <div style="font-size:13px;font-weight:800;color:#5c3c2e;">${uiEsc(rep.summaryText || '大家都很想你！')}</div>
          <div class="mv-postcard-events">
            ${evs.map((e) => `
              <div class="mv-postcard-row">
                <span>${e.kind === 'garden' ? uiItemImg('crop_strawberry', 1) : (e.kind === 'shop' ? uiFurnImg('lamp_banker', 1) : uiItemImg('flower_clover', 1))}</span>
                <span>${uiEsc(e.text)}</span>
              </div>
            `).join('')}
          </div>
          ${found.length > 0 ? `
            <div class="mv-section-title"><span>为你留下的小礼物</span></div>
            <div class="mv-debug-btn-row">
              ${found.map((f) => `<span class="mv-ing-pill">${uiItemImg(f.itemId, 1)} ${uiEsc(f.residentName)} 拾到 ${uiEsc(f.itemName)}</span>`).join('')}
            </div>
          ` : ''}
          <button type="button" class="mv-title-btn is-primary" data-act="close-modal">
            <span>收下明信片，回到小岛</span>
            <span class="mv-title-btn-sub">大家正等着你呢</span>
          </button>
        </div>
      </div>
    `;
  }

  // ----- Render: Island Settings + Per-Resident Agent Config (Rule / MaiBot / Hermes) -----
  function uiBuildSettingsModalHtml() {
    const st = snap.settings || { hd2dQuality: 2, pixelScale: 2, audioEnabled: true, windMix: 0.48, rainMix: 0, fireMix: 0.48 };
    const residents = snap.residents || [];
    const brainCfgs = snap.brainConfigs || {};
    const connStats = snap.connectionStatuses || {};

    let bodyHtml = '';
    if (uiState.settingsTab === 'general') {
      bodyHtml = `
        <div class="mv-section-title"><span>HD-2D 氛围后期</span></div>
        <div class="mv-debug-btn-row">
          ${[{ q: 2, t: '高（完整移轴景深 + 泛光 + 光尘）' }, { q: 1, t: '低（轻量光晕）' }, { q: 0, t: '关（纯锐利像素）' }].map((o) => `
            <button type="button" class="mv-pill-btn ${st.hd2dQuality === o.q ? 'is-sage' : 'is-soft'}" data-act="set-hd2d" data-q="${o.q}">${o.t}</button>
          `).join('')}
        </div>

        <div class="mv-section-title"><span>整数像素缩放倍率</span></div>
        <div class="mv-debug-btn-row">
          ${[1, 2, 3, 4].map((sc) => `
            <button type="button" class="mv-pill-btn ${st.pixelScale === sc ? 'is-sage' : 'is-soft'}" data-act="set-scale" data-sc="${sc}">${sc}x 整数缩放</button>
          `).join('')}
        </div>

        <div class="mv-section-title"><span>WebAudio 环境声场</span></div>
        <div class="mv-debug-btn-row">
          <button type="button" class="mv-pill-btn ${st.audioEnabled ? 'is-sage' : 'is-soft'}" data-act="toggle-audio">${st.audioEnabled ? '环境音频：已开启' : '环境音频：已静音'}</button>
        </div>
        <label class="mv-slider-row"><span>微风</span><input type="range" min="0" max="1" step="0.05" value="${st.windMix ?? 0.48}" data-range="windMix" /></label>
        <label class="mv-slider-row"><span>细雨</span><input type="range" min="0" max="1" step="0.05" value="${st.rainMix ?? 0}" data-range="rainMix" /></label>
        <label class="mv-slider-row"><span>篝火</span><input type="range" min="0" max="1" step="0.05" value="${st.fireMix ?? 0.48}" data-range="fireMix" /></label>
      `;
    } else if (uiState.settingsTab === 'agents') {
      bodyHtml = `
        <div style="font-size:12px;color:#6a4c3d;">
          可为每位居民单独选择灵魂驱动后端。API Key 仅保存在本地浏览器，绝不上传至第三方；若断线或超时将自动回退至 <strong>RuleBrain</strong> 保持丝滑陪伴。
        </div>
        ${residents.map((r) => {
          const cfg = brainCfgs[r.id] || { backend: 'rule', maibot: {}, hermes: {} };
          const mb = cfg.maibot || {};
          const hm = cfg.hermes || {};
          const cstat = connStats[r.id] || { state: 'rule', label: CONNECTION_STATE_LABELS.rule };
          const bots = uiState.maibotBotsCache[r.id] || [];
          return `
            <form class="mv-agent-card" data-form="agent-cfg" data-rid="${uiEsc(r.id)}">
              <div style="display:flex;align-items:center;justify-content:space-between;gap:8px;">
                <div style="display:flex;align-items:center;gap:8px;">
                  <span class="mv-portrait-wrap">${uiResidentPortraitHtml(r)}</span>
                  <strong>${uiEsc(r.name)}</strong>
                </div>
                <span class="mv-conn-badge ${uiConnBadgeClass(cstat.state)}">${uiEsc(cstat.label || CONNECTION_STATE_LABELS[cstat.state] || '本地规则')}</span>
              </div>
              <div class="mv-field">
                <span>驱动后端</span>
                <select class="mv-input" name="backend" data-agent-backend-select="${uiEsc(r.id)}">
                  <option value="rule" ${cfg.backend === 'rule' ? 'selected' : ''}>RuleBrain（本地规则 · 零消耗离线可用）</option>
                  <option value="maibot" ${cfg.backend === 'maibot' ? 'selected' : ''}>MaiBot（远端桌宠 WebSocket + WebUI 协议）</option>
                  <option value="hermes" ${cfg.backend === 'hermes' ? 'selected' : ''}>Hermes Agent（OpenAI 兼容本地网关）</option>
                </select>
              </div>
              ${cfg.backend === 'maibot' ? `
                <div class="mv-form-grid">
                  <label class="mv-field"><span>MaiBot Host URL</span><input class="mv-input" name="mbHost" value="${uiEsc(mb.hostUrl || 'http://127.0.0.1:8001')}" placeholder="http://127.0.0.1:8001" /></label>
                  <label class="mv-field"><span>WebUI 登录密码</span><input class="mv-input" type="password" name="mbPass" value="${uiEsc(mb.password || '')}" placeholder="输入后拉取 Bot 列表" /></label>
                  <label class="mv-field">
                    <span>选择 Bot</span>
                    ${bots.length > 0
                      ? `<select class="mv-input" name="mbBotId">${bots.map((b) => `<option value="${uiEsc(b.id || b)}" ${mb.botId === (b.id || b) ? 'selected' : ''}>${uiEsc(b.name || b.id || b)}</option>`).join('')}</select>`
                      : `<input class="mv-input" name="mbBotId" value="${uiEsc(mb.botId || '')}" placeholder="bot_id（或先点击拉取列表）" />`}
                  </label>
                  <label class="mv-field">
                    <span>通道模式</span>
                    <select class="mv-input" name="mbMode">
                      <option value="valley_ext" ${mb.mode !== 'chat_bridge' ? 'selected' : ''}>valley_ext（结构化扩展协议）</option>
                      <option value="chat_bridge" ${mb.mode === 'chat_bridge' ? 'selected' : ''}>chat_bridge（聊天指令临时桥接）</option>
                    </select>
                  </label>
                </div>
                <div class="mv-debug-btn-row">
                  <button type="button" class="mv-pill-btn is-soft" data-act="maibot-fetch-bots" data-rid="${uiEsc(r.id)}">登录并拉取 Bot 列表</button>
                  <button type="submit" class="mv-pill-btn is-sage">保存并连接 MaiBot</button>
                </div>
              ` : (cfg.backend === 'hermes' ? `
                <div class="mv-form-grid">
                  <label class="mv-field"><span>Hermes Gateway URL</span><input class="mv-input" name="hmUrl" value="${uiEsc(hm.baseUrl || 'http://127.0.0.1:8642/v1')}" /></label>
                  <label class="mv-field"><span>API Key（仅存本地）</span><input class="mv-input" type="password" name="hmKey" value="${uiEsc(hm.apiKey || '')}" placeholder="Bearer Token" /></label>
                  <label class="mv-field"><span>Profile Session ID</span><input class="mv-input" name="hmSess" value="${uiEsc(hm.sessionId || ('mai-' + r.id))}" /></label>
                  <label class="mv-field"><span>模型名（可选）</span><input class="mv-input" name="hmModel" value="${uiEsc(hm.model || 'hermes-agent')}" /></label>
                </div>
                <div class="mv-debug-btn-row">
                  <button type="submit" class="mv-pill-btn is-sage">保存并启用 Hermes</button>
                </div>
              ` : `
                <div class="mv-debug-btn-row">
                  <button type="submit" class="mv-pill-btn is-soft">确认使用本地 RuleBrain</button>
                </div>
              `)}
            </form>
          `;
        }).join('')}
      `;
    } else {
      bodyHtml = `
        <div class="mv-section-title"><span>本地存档与 JSON 岛屿快照</span></div>
        <div style="font-size:12px;color:#6a4c3d;">存档自动保存在浏览器 <code>localStorage (mai_valley_save_v1)</code>，也可随时导出 JSON 备份或跨设备导入。</div>
        <div class="mv-debug-btn-row">
          <button type="button" class="mv-pill-btn is-sage" data-act="save-export">导出 JSON 快照</button>
          <button type="button" class="mv-pill-btn is-gold" data-act="save-import-open">粘贴导入 JSON</button>
          <button type="button" class="mv-pill-btn is-coral" data-act="save-reset">重置小岛存档</button>
        </div>
        <textarea class="mv-input" data-slot="save-json-box" rows="6" placeholder="点击「导出 JSON 快照」查看，或在此粘贴存档 JSON 后点击下方导入按钮…"></textarea>
        <div class="mv-debug-btn-row">
          <button type="button" class="mv-pill-btn is-wood" data-act="save-import-apply">确认导入上方 JSON</button>
        </div>
      `;
    }

    return `
      <div class="mv-book-modal" role="dialog" aria-modal="true" aria-label="岛屿设置">
        <div class="mv-book-head">
          <div class="mv-book-title">
            ${uiSvg('gear', 16)}
            <span>岛屿设置与居民灵魂配置</span>
          </div>
          <button type="button" class="mv-close-x" data-act="close-modal" aria-label="关闭">${uiSvg('close', 14)}</button>
        </div>
        <div class="mv-tabs-strip">
          <button type="button" class="mv-tab ${uiState.settingsTab === 'general' ? 'is-active' : ''}" data-act="settings-tab" data-tab="general">画面与环境音</button>
          <button type="button" class="mv-tab ${uiState.settingsTab === 'agents' ? 'is-active' : ''}" data-act="settings-tab" data-tab="agents">居民 Agent 接入</button>
          <button type="button" class="mv-tab ${uiState.settingsTab === 'save' ? 'is-active' : ''}" data-act="settings-tab" data-tab="save">存档导入导出</button>
        </div>
        <div class="mv-book-content">${bodyHtml}</div>
      </div>
    `;
  }

  // ----- Render: Modal Backdrop Router -----
  function uiRenderModals() {
    let html = '';
    if (uiState.journalOpen) html = uiBuildJournalHtml();
    else if (uiState.focusModalOpen) html = uiBuildFocusModalHtml();
    else if (uiState.shopOpen) html = uiBuildShopModalHtml();
    else if (uiState.mailboxOpen) html = uiBuildMailboxModalHtml();
    else if (uiState.offlineOpen) html = uiBuildOfflineModalHtml();
    else if (uiState.settingsOpen) html = uiBuildSettingsModalHtml();

    elModalBackdrop.classList.toggle('is-open', Boolean(html));
    uiSetHtmlIfChanged(elModalBackdrop, html);
  }

  // ----- Render: Collapsible Developer WorldInterface Debug Drawer -----
  function uiRenderDebugDrawer() {
    root.classList.toggle('is-debug-open', uiState.debugOpen);
    elDebug.classList.toggle('is-open', uiState.debugOpen);
    if (!uiState.debugOpen) {
      uiSetHtmlIfChanged(elDebug, '');
      return;
    }
    const tel = snap.telemetry || {};
    const budgets = tel.budgets || {};
    const budgetText = Object.entries(budgets)
      .map(([rid, b]) => `${rid}: ${b.used || 0}/${b.limit || 18}`)
      .join(' · ') || '暂无调用';
    const snapJson = tel.lastSnapshot
      ? JSON.stringify(tel.lastSnapshot, null, 2)
      : JSON.stringify({ time: snap.clock, scene: snap.sceneMode, activeResident: snap.activeResidentId, focus: snap.focusSession }, null, 2);
    const evJson = JSON.stringify(tel.pendingEvents || {}, null, 2);
    const valJson = JSON.stringify({ rawReply: tel.lastRawReply || null, validation: tel.lastValidation || null }, null, 2);

    uiSetHtmlIfChanged(elDebug, `
      <div class="mv-book-head">
        <div class="mv-book-title">${uiSvg('terminal', 15)}<span>世界接口与调试 (WorldInterface)</span></div>
        <button type="button" class="mv-close-x" data-act="toggle-debug" aria-label="关闭调试面板">${uiSvg('close', 14)}</button>
      </div>
      <div class="mv-debug-body">
        <div class="mv-section-title"><span>时段 / 天气 / 奇遇快捷调试</span></div>
        <div class="mv-debug-btn-row">
          <button type="button" class="mv-pill-btn is-soft" data-act="dbg" data-dact="lighting_day">晴昼</button>
          <button type="button" class="mv-pill-btn is-soft" data-act="dbg" data-dact="lighting_dusk">黄昏</button>
          <button type="button" class="mv-pill-btn is-soft" data-act="dbg" data-dact="lighting_night">月夜</button>
          <button type="button" class="mv-pill-btn is-soft" data-act="dbg" data-dact="weather_rain">细雨切换</button>
          <button type="button" class="mv-pill-btn is-soft" data-act="dbg" data-dact="event_rainbow">雨后彩虹</button>
          <button type="button" class="mv-pill-btn is-soft" data-act="dbg" data-dact="event_meteor">流星雨</button>
        </div>
        <div class="mv-debug-btn-row">
          <button type="button" class="mv-pill-btn is-soft" data-act="dbg" data-dact="trigger_morning_plan">早安规划</button>
          <button type="button" class="mv-pill-btn is-soft" data-act="dbg" data-dact="trigger_night_diary">夜晚日记</button>
          <button type="button" class="mv-pill-btn is-soft" data-act="dbg" data-dact="time_speed" data-dval="1">1x</button>
          <button type="button" class="mv-pill-btn is-soft" data-act="dbg" data-dact="time_speed" data-dval="60">60x</button>
          <button type="button" class="mv-pill-btn is-soft" data-act="dbg" data-dact="time_speed" data-dval="360">360x</button>
          <button type="button" class="mv-pill-btn is-soft" data-act="dbg" data-dact="time_next_day">跨日刷新</button>
        </div>

        <div class="mv-section-title"><span style="white-space:nowrap;flex-shrink:0;">每日 Agent 预算与连接</span><span class="mv-action-sub" style="text-align:right;min-width:0;">${uiEsc(budgetText)}</span></div>
        <div class="mv-section-title"><span>最近一次 WorldInterface.snapshot()</span></div>
        <pre class="mv-debug-pre">${uiEsc(snapJson)}</pre>
        <div class="mv-section-title"><span>P0 / P1 / P2 待发事件流</span></div>
        <pre class="mv-debug-pre">${uiEsc(evJson)}</pre>
        <div class="mv-section-title"><span>Agent 原始回复与 ActionValidator 校验</span></div>
        <pre class="mv-debug-pre">${uiEsc(valJson)}</pre>
      </div>
    `);
  }

  function uiRenderAll(nextSnap) {
    if (nextSnap) snap = nextSnap;
    else uiRefreshFromHost();
    uiRenderTopLeft();
    uiRenderTopRight();
    uiRenderFocusQuietPill();
    uiRenderOnboarding();
    uiRenderPlaceBanner();
    uiRenderDecoDrawer();
    uiRenderGardenPopover();
    uiRenderModals();
    uiRenderDebugDrawer();
    uiRenderTitleScreen();
    uiRenderOverheadBubbles();
  }

  // =========================================================================
  // 4. 统一事件委托（避免重复绑定 & 保持输入流畅）
  // =========================================================================
  function uiHandleClick(ev) {
    const btn = ev.target && ev.target.closest ? ev.target.closest('[data-act]') : null;
    if (!btn) {
      if (ev.target === elModalBackdrop) {
        uiCloseAllModals();
        uiRenderModals();
      }
      return;
    }
    const act = btn.getAttribute('data-act');

    if (act === 'close-modal') {
      uiCloseAllModals();
      uiRenderModals();
      return;
    }
    if (act === 'open-journal') {
      const rid = btn.getAttribute('data-rid');
      uiCloseAllModals();
      uiState.journalOpen = true;
      uiState.journalResidentId = rid;
      uiState.journalTab = 'interactions';
      uiState.subPicker = null;
      uiCallHook('onSelectResident', rid);
      uiRenderAll();
      return;
    }
    if (act === 'journal-tab') {
      uiState.journalTab = btn.getAttribute('data-tab') || 'interactions';
      uiState.subPicker = null;
      uiRenderModals();
      return;
    }
    if (act === 'toggle-control') {
      const nextMode = snap.controlMode === 'hands_off' ? 'takeover' : 'hands_off';
      snap.controlMode = nextMode;
      uiCallHook('onToggleControlMode', nextMode);
      uiToast(nextMode === 'hands_off' ? '已切换为放手陪伴：她们会按自己的心情生活' : '已接管当前居民：可用 WASD 或点地散步');
      uiRenderAll();
      return;
    }
    if (act === 'exit-house') {
      uiCallHook('onExitHouse');
      uiRenderAll();
      return;
    }
    if (act === 'open-creator') {
      uiCallHook('onOpenCharacterCreator', { mode: 'create' });
      return;
    }
    if (act === 'open-focus') {
      uiCloseAllModals();
      uiState.focusModalOpen = true;
      uiRenderModals();
      return;
    }
    if (act === 'focus-dur') {
      uiState.focusDraft.plannedMinutes = Number(btn.getAttribute('data-min')) || 25;
      uiRenderModals();
      return;
    }
    if (act === 'focus-timer') {
      uiState.focusDraft.timerFurnitureKind = btn.getAttribute('data-tid') || 'hourglass_wood';
      uiRenderModals();
      return;
    }
    if (act === 'focus-start') {
      uiCloseAllModals();
      const payload = {
        residentId: snap.activeResidentId,
        plannedMinutes: uiState.focusDraft.plannedMinutes,
        timerFurnitureKind: uiState.focusDraft.timerFurnitureKind,
        ambiencePreset: uiState.focusDraft.ambiencePreset
      };
      if (!snap.focusSession) snap.focusSession = {};
      snap.focusSession.active = true;
      snap.focusSession.plannedMinutes = payload.plannedMinutes;
      snap.focusSession.timerFurnitureKind = payload.timerFurnitureKind;
      uiCallHook('onStartFocus', payload);
      uiToast('已进入安静专注模式，她坐到小书桌旁陪你啦');
      uiRenderAll();
      return;
    }
    if (act === 'focus-poke') {
      uiCallHook('onPokeDuringFocus', snap.focusSession && snap.focusSession.residentId || snap.activeResidentId);
      uiToast('你轻轻戳了戳她，她朝你弯起眼睛笑了笑');
      return;
    }
    if (act === 'focus-end' || act === 'focus-instant-finish') {
      const instant = act === 'focus-instant-finish';
      if (snap.focusSession) snap.focusSession.active = false;
      uiCallHook('onFinishFocus', { early: !instant, instantDemo: instant });
      uiToast(instant ? '体验专注完成！第一颗亮晶晶的星星落进了星星罐' : '已退出专注模式，辛苦啦');
      uiRenderAll();
      return;
    }
    if (act === 'toggle-deco') {
      uiState.decoOpen = !uiState.decoOpen;
      uiRenderDecoDrawer();
      return;
    }
    if (act === 'close-deco') {
      uiState.decoOpen = false;
      uiRenderDecoDrawer();
      return;
    }
    if (act === 'deco-tab') {
      uiState.decoTab = btn.getAttribute('data-tab') || 'seating';
      uiRenderDecoDrawer();
      return;
    }
    if (act === 'pick-furn') {
      const fid = btn.getAttribute('data-fid');
      snap.placementMode = { active: true, itemId: fid };
      uiCallHook('onStartPlaceFurniture', fid);
      uiRenderPlaceBanner();
      uiRenderDecoDrawer();
      return;
    }
    if (act === 'cancel-place') {
      snap.placementMode = { active: false, itemId: null };
      uiCallHook('onCancelPlaceFurniture');
      uiRenderPlaceBanner();
      uiRenderDecoDrawer();
      return;
    }
    if (act === 'apply-theme') {
      const kind = btn.getAttribute('data-kind');
      const tid = btn.getAttribute('data-tid');
      const spaceId = (snap.activeRoom && snap.activeRoom.spaceId) || 'main_house';
      uiCallHook('onSetRoomTheme', {
        spaceId,
        wallpaperId: kind === 'wallpaper' ? tid : undefined,
        floorId: kind === 'floor' ? tid : undefined
      });
      uiToast('已更换房间装饰主题');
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
      uiRenderModals();
      return;
    }
    if (act === 'shop-suggest') {
      const iid = btn.getAttribute('data-itemid');
      const res = uiGetResident(snap.activeResidentId);
      if (snap.shop) snap.shop.suggestedItemId = iid;
      uiCallHook('onSuggestShopItem', res ? res.id : null, iid);
      uiToast('已贴上心愿签！她逛小摊时会认真参考你的建议');
      uiRenderModals();
      return;
    }
    if (act === 'shop-browse') {
      const rid = btn.getAttribute('data-rid') || snap.activeResidentId;
      uiCallHook('onSendResidentToShop', rid);
      uiRenderAll();
      return;
    }
    if (act === 'open-mailbox') {
      uiCloseAllModals();
      uiState.mailboxOpen = true;
      uiRenderModals();
      return;
    }
    if (act === 'read-letter') {
      const lid = btn.getAttribute('data-lid');
      uiCallHook('onReadLetter', lid);
      if (snap.mailbox && Array.isArray(snap.mailbox.letters)) {
        const l = snap.mailbox.letters.find((x) => x.id === lid);
        if (l) l.read = true;
        snap.mailbox.unread = snap.mailbox.letters.some((x) => !x.read);
      }
      uiRenderAll();
      return;
    }
    if (act === 'open-settings') {
      uiCloseAllModals();
      uiState.settingsOpen = true;
      uiRenderModals();
      return;
    }
    if (act === 'settings-tab') {
      uiState.settingsTab = btn.getAttribute('data-tab') || 'general';
      uiRenderModals();
      return;
    }
    if (act === 'set-hd2d') {
      const q = Number(btn.getAttribute('data-q'));
      if (snap.settings) snap.settings.hd2dQuality = q;
      uiCallHook('onUpdateSettings', { hd2dQuality: q });
      uiRenderModals();
      return;
    }
    if (act === 'set-scale') {
      const sc = Number(btn.getAttribute('data-sc'));
      if (snap.settings) snap.settings.pixelScale = sc;
      uiCallHook('onUpdateSettings', { pixelScale: sc });
      uiRenderModals();
      return;
    }
    if (act === 'toggle-audio') {
      const next = !(snap.settings && snap.settings.audioEnabled);
      if (snap.settings) snap.settings.audioEnabled = next;
      uiCallHook('onUpdateSettings', { audioEnabled: next });
      uiRenderModals();
      return;
    }
    if (act === 'save-export') {
      const exported = uiCallHook('onExportSaveJson');
      const box = root.querySelector('[data-slot="save-json-box"]');
      if (box && typeof exported === 'string') {
        box.value = exported;
        box.select();
        uiToast('已生成 JSON 岛屿存档快照');
      } else {
        uiToast('已请求导出存档');
      }
      return;
    }
    if (act === 'save-import-open') {
      const box = root.querySelector('[data-slot="save-json-box"]');
      if (box) box.focus();
      return;
    }
    if (act === 'save-import-apply') {
      const box = root.querySelector('[data-slot="save-json-box"]');
      const str = box ? box.value.trim() : '';
      if (!str) {
        uiToast('请先粘贴岛屿存档 JSON 内容');
        return;
      }
      const res = uiCallHook('onImportSaveJson', str);
      if (res && res.ok === false) {
        uiToast(res.error || '导入失败，请检查 JSON 格式');
      } else {
        uiCloseAllModals();
        uiToast('已成功导入岛屿存档！');
        uiRenderAll();
      }
      return;
    }
    if (act === 'save-reset') {
      uiCallHook('onResetSave');
      uiCloseAllModals();
      uiToast('已重置为新的晴日小岛');
      uiRenderAll();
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
          uiToast(`成功获取 ${bots.length} 个 MaiBot 实例`);
          uiRenderModals();
        } else {
          uiToast('未能拉取到 Bot 列表，可手动填写 Bot ID 或检查 Host 地址');
        }
      });
      return;
    }
    if (act === 'toggle-debug') {
      uiState.debugOpen = !uiState.debugOpen;
      if (uiState.debugOpen) uiCallHook('onDebugAction', 'refresh_telemetry');
      uiRenderTopRight();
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
    if (act === 'res-interact') {
      const rid = btn.getAttribute('data-rid');
      const iact = btn.getAttribute('data-iact');
      if (iact === 'feed' || iact === 'gift' || iact === 'pack_bag' || iact === 'suggest') {
        uiState.subPicker = uiState.subPicker === iact ? null : iact;
        uiRenderModals();
        return;
      }
      if (iact === 'focus') {
        uiCloseAllModals();
        uiState.focusModalOpen = true;
        uiRenderModals();
        return;
      }
      if (iact === 'diary') {
        uiState.journalTab = 'diary';
        uiRenderModals();
        return;
      }
      if (iact === 'decorate') {
        uiCloseAllModals();
        uiState.decoOpen = true;
        uiRenderAll();
        return;
      }
      if (iact === 'outfit') {
        uiCloseAllModals();
        uiRenderModals();
        uiCallHook('onOpenCharacterCreator', { mode: 'wardrobe', residentId: rid });
        return;
      }
      if (iact === 'takeover') {
        uiCallHook('onSelectResident', rid);
        const nextMode = (snap.controlMode === 'takeover' && snap.activeResidentId === rid) ? 'hands_off' : 'takeover';
        snap.controlMode = nextMode;
        uiCallHook('onToggleControlMode', nextMode);
        uiRenderAll();
        return;
      }
      uiCallHook('onInteract', rid, iact);
      uiRenderAll();
      return;
    }
    if (act === 'close-subpicker') {
      uiState.subPicker = null;
      uiRenderModals();
      return;
    }
    if (act === 'confirm-subpicker') {
      const kind = btn.getAttribute('data-kind');
      const itemId = btn.getAttribute('data-itemid');
      const rid = btn.getAttribute('data-rid');
      uiState.subPicker = null;
      uiCallHook('onInteract', rid, kind, { itemId });
      uiRenderAll();
      return;
    }
    if (act === 'confirm-suggest') {
      const rid = btn.getAttribute('data-rid');
      const skey = btn.getAttribute('data-skey');
      const slabel = btn.getAttribute('data-slabel');
      uiState.subPicker = null;
      uiCallHook('onInteract', rid, 'suggest', { activity: skey, label: slabel });
      uiToast(`已建议她：${slabel}`);
      uiRenderAll();
      return;
    }
    if (act === 'craft-recipe') {
      const recId = btn.getAttribute('data-recid');
      const rid = btn.getAttribute('data-rid');
      uiCallHook('onCraftRecipe', recId, rid);
      uiRenderAll();
      return;
    }
    if (act === 'exchange-star') {
      const itemId = btn.getAttribute('data-itemid');
      const rid = btn.getAttribute('data-rid');
      uiCallHook('onExchangeTreatForStar', itemId, rid);
      uiRenderAll();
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
    if (act === 'title-new') {
      uiState.titleOpen = false;
      uiCallHook('onStartNewIsland');
      uiRenderAll();
      return;
    }
    if (act === 'title-continue') {
      uiState.titleOpen = false;
      uiCallHook('onContinueSave');
      uiRenderAll();
      return;
    }
    if (act === 'title-slice') {
      uiState.titleOpen = false;
      uiCallHook('onStartSliceMode');
      uiRenderAll();
      return;
    }
    if (act === 'title-full4') {
      uiState.titleOpen = false;
      uiCallHook('onStartFullFourMode');
      uiRenderAll();
      return;
    }
    if (act === 'title-import') {
      uiState.titleOpen = false;
      uiCloseAllModals();
      uiState.settingsOpen = true;
      uiState.settingsTab = 'save';
      uiRenderAll();
      return;
    }
    if (act === 'onboard-cta') {
      const step = Number(btn.getAttribute('data-step')) || 0;
      if (step === 1) uiCallHook('onOpenCharacterCreator', { mode: 'create', onboarding: true });
      else if (step === 3) {
        snap.controlMode = 'hands_off';
        uiCallHook('onToggleControlMode', 'hands_off');
      } else if (step === 4) {
        uiState.decoOpen = true;
        uiState.decoTab = 'seating';
      } else if (step === 5) {
        uiState.focusDraft.plannedMinutes = 3;
        uiCloseAllModals();
        uiState.focusModalOpen = true;
      } else if (step === 6) {
        uiCloseAllModals();
        uiState.shopOpen = true;
      } else if (step === 7) {
        uiCloseAllModals();
        uiState.journalOpen = true;
        uiState.journalTab = 'diary';
      }
      uiCallHook('onOnboardingAdvance', step);
      uiRenderAll();
      return;
    }
    if (act === 'onboard-skip-step') {
      const step = Number(btn.getAttribute('data-step')) || 0;
      uiCallHook('onOnboardingSkipStep', step);
      uiRenderAll();
      return;
    }
    if (act === 'onboard-skip-all') {
      if (snap.onboarding) {
        snap.onboarding.active = false;
        snap.onboarding.completed = true;
      }
      uiCallHook('onOnboardingSkipAll');
      uiRenderAll();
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
      uiRenderModals();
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
      uiToast(`已更新 ${rid} 的灵魂配置（${backend}）`);
      uiRenderAll();
    }
  }

  function uiHandleChange(ev) {
    const el = ev.target;
    if (!el) return;
    if (el.hasAttribute && el.hasAttribute('data-agent-backend-select')) {
      const rid = el.getAttribute('data-agent-backend-select');
      if (!snap.brainConfigs) snap.brainConfigs = {};
      snap.brainConfigs[rid] = Object.assign({ maibot: {}, hermes: {} }, snap.brainConfigs[rid] || {}, { backend: el.value });
      uiRenderModals();
      return;
    }
    if (el.hasAttribute && el.hasAttribute('data-range')) {
      const key = el.getAttribute('data-range');
      const val = Number(el.value);
      if (snap.settings) snap.settings[key] = val;
      uiCallHook('onSetAmbienceMix', { [key]: val });
      uiCallHook('onUpdateSettings', { [key]: val });
    }
  }

  function uiHandleKeyDown(ev) {
    if (ev.key === 'Escape') {
      if (uiState.gardenPopOpen) {
        uiState.gardenPopOpen = false;
        uiRenderGardenPopover();
      } else if (uiState.journalOpen || uiState.focusModalOpen || uiState.shopOpen || uiState.mailboxOpen || uiState.offlineOpen || uiState.settingsOpen) {
        uiCloseAllModals();
        uiRenderModals();
      } else if (uiState.decoOpen) {
        uiState.decoOpen = false;
        uiRenderDecoDrawer();
      }
    }
  }

  root.addEventListener('click', uiHandleClick);
  root.addEventListener('submit', uiHandleSubmit);
  root.addEventListener('change', uiHandleChange);
  root.addEventListener('input', uiHandleChange);
  if (typeof window !== 'undefined') window.addEventListener('keydown', uiHandleKeyDown);

  uiRenderAll();

  return {
    root,
    render(nextSnap) {
      uiRenderAll(nextSnap);
    },
    showTitleScreen(visible, hasSave) {
      uiState.titleOpen = Boolean(visible);
      if (hasSave !== undefined) uiState.hasSave = Boolean(hasSave);
      uiRenderTitleScreen();
      uiRenderOnboarding();
      uiRenderOverheadBubbles();
    },
    setOnboardingStep(stepIndex, active) {
      if (!snap.onboarding) snap.onboarding = { active: true, completed: false, step: 0 };
      snap.onboarding.step = Math.max(0, Math.min(ONBOARDING_STEPS.length - 1, Math.floor(stepIndex || 0)));
      if (active !== undefined) snap.onboarding.active = Boolean(active);
      uiRenderOnboarding();
    },
    openJournal(residentId, tab) {
      uiCloseAllModals();
      uiState.journalOpen = true;
      uiState.journalResidentId = residentId || snap.activeResidentId;
      uiState.journalTab = tab || 'interactions';
      uiState.subPicker = null;
      uiRenderModals();
    },
    closeJournal() {
      uiState.journalOpen = false;
      uiRenderModals();
    },
    openFocusSetup() {
      uiCloseAllModals();
      uiState.focusModalOpen = true;
      uiRenderModals();
    },
    setFocusModeUI(active) {
      if (!snap.focusSession) snap.focusSession = {};
      snap.focusSession.active = Boolean(active);
      uiRenderFocusQuietPill();
    },
    openDecorateDrawer(category) {
      uiState.decoOpen = true;
      if (category) uiState.decoTab = category;
      uiRenderDecoDrawer();
    },
    closeDecorateDrawer() {
      uiState.decoOpen = false;
      uiRenderDecoDrawer();
    },
    openShopModal() {
      uiCloseAllModals();
      uiState.shopOpen = true;
      uiRenderModals();
    },
    openMailboxModal() {
      uiCloseAllModals();
      uiState.mailboxOpen = true;
      uiRenderModals();
    },
    openGardenPopover(plotId, screenX, screenY) {
      uiCloseAllModals();
      uiRenderModals();
      uiState.gardenPopOpen = true;
      uiState.gardenPlotId = plotId;
      uiState.gardenPos = { x: Number(screenX) || 180, y: Number(screenY) || 200 };
      uiRenderGardenPopover();
    },
    openOfflineCatchUpModal(catchUpReport) {
      uiCloseAllModals();
      uiState.offlineReport = catchUpReport || null;
      uiState.offlineOpen = true;
      uiRenderModals();
    },
    openSettingsModal(tab) {
      uiCloseAllModals();
      uiState.settingsOpen = true;
      if (tab) uiState.settingsTab = tab;
      uiRenderModals();
    },
    toggleDebugDrawer(forceOpen) {
      uiState.debugOpen = forceOpen !== undefined ? Boolean(forceOpen) : !uiState.debugOpen;
      uiRenderTopRight();
      uiRenderDebugDrawer();
    },
    updateOverheadBubbles(bubbles) {
      if (snap) snap.overheadBubbles = Array.isArray(bubbles) ? bubbles : [];
      uiRenderOverheadBubbles(bubbles);
    },
    showToast: uiToast,
    destroy() {
      root.removeEventListener('click', uiHandleClick);
      root.removeEventListener('submit', uiHandleSubmit);
      root.removeEventListener('change', uiHandleChange);
      root.removeEventListener('input', uiHandleChange);
      if (typeof window !== 'undefined') window.removeEventListener('keydown', uiHandleKeyDown);
      if (root.parentNode) root.parentNode.removeChild(root);
    }
  };
}

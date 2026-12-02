// Mai Valley · 绘本伙伴选择工坊 (openCharacterAtelierModal) & 浏览器端实验性 AI 三姿态原画导入器 (AiSpriteImporter)
//
// 严格遵循 Mai Valley 角色美术不变量：
// - 逻辑高度固定 46px（鞋底最后一行对齐 row 45），1.5 头身绘本原画比例
// - 坚决不做水平镜像翻转，暖深褐描边 #422a2d（严禁纯黑 #000000）
// - 输出 100% 兼容 renderChibiArticulated & CharacterRegistry 的 10 部位关节 RLE 格式

import {
  deriveVfxFromPalette,
  classifyChibiPartId,
  drawCharacterBubbleIcon
} from './character-registry.js';
import {
  CHARACTER_MANIFEST,
  CHARACTER_SPRITE_PACKS
} from './sprites-characters.js';

// ============================================================================
// 1. 常量、部位元数据、性格标签与暖阳绘本调色板
// ============================================================================

export const CHAR_OUTLINE_HEX = '#422a2d';
const OUTLINE_HEX = CHAR_OUTLINE_HEX;
const OUTLINE_SOFT = '#59373b';

export const CHAR_PART_META = [
  { id: 0, key: 'head',   label: '头部面部', short: '头', color: '#f4a261' },
  { id: 1, key: 'hat',    label: '顶部帽饰', short: '帽', color: '#e76f51' },
  { id: 2, key: 'hair_L', label: '左侧耳发', short: '左发', color: '#e9c46a' },
  { id: 3, key: 'hair_R', label: '右侧耳发', short: '右发', color: '#f4d35e' },
  { id: 4, key: 'torso',  label: '躯干裙摆', short: '身', color: '#2a9d8f' },
  { id: 5, key: 'arm_L',  label: '左手臂',   short: '左臂', color: '#5fa8d3' },
  { id: 6, key: 'arm_R',  label: '右手臂',   short: '右臂', color: '#3b82c4' },
  { id: 7, key: 'leg_L',  label: '左脚短靴', short: '左脚', color: '#8d6e63' },
  { id: 8, key: 'leg_R',  label: '右脚短靴', short: '右脚', color: '#a1887f' },
  { id: 9, key: 'tail',   label: '尾巴飘带', short: '尾', color: '#b565c9' }
];
const PART_META = CHAR_PART_META;

export const CHAR_PERSONALITY_TRAITS = [
  { id: '爱读书', label: '爱读书', hint: '偏爱书屋与安静阅读角', tint: '#5f86a8' },
  { id: '贪吃',   label: '贪吃',   hint: '喜欢茶点、果篮与小摊零食', tint: '#d97b4a' },
  { id: '好动',   label: '好动',   hint: '爱散步、摇树与树屋攀爬', tint: '#6ca652' },
  { id: '怕冷',   label: '怕冷',   hint: '偏爱壁炉、篝火与暖绒毯', tint: '#c96b6b' },
  { id: '浪漫',   label: '浪漫',   hint: '爱看星星、风车与鲜花', tint: '#a472b8' },
  { id: '整洁',   label: '整洁',   hint: '喜欢井然有序的温馨小屋', tint: '#4f9a8c' },
  { id: '迷糊',   label: '迷糊',   hint: '常常发呆偶遇意外小惊喜', tint: '#d6a449' },
  { id: '热心',   label: '热心',   hint: '爱串门泡茶、互送小礼物', tint: '#d6788e' }
];

// 与 Mai Valley 角色、草坪、树木和谐统一的暖阳绘本吸附色板（严禁纯黑 #000000）
const SUNNY_SNAP_PALETTE = [
  '#422a2d', '#543538', '#6b4346', '#3b354e', '#4d4868',
  '#ffffff', '#fff8ee', '#f6efe4', '#e8dfd1', '#cfc5b8', '#a89f96',
  '#fff1e3', '#ffe6d4', '#ffd7be', '#f7bfa8', '#e59d84', '#c97c68',
  '#f8d0b5', '#e4aa86', '#c68766', '#9b6249',
  '#ffc4bb', '#f59e96', '#d87670', '#c45b63', '#963b47', '#732631',
  '#ffe59e', '#f4c562', '#e09a43', '#bf7334', '#945229', '#6c3b23',
  '#ffc98b', '#f59f5c', '#de7248', '#b55638', '#8a3f2d',
  '#c88a68', '#a16347', '#7b4834', '#5c3528',
  '#d8e59a', '#a5c465', '#769c4c', '#537639', '#3d582d',
  '#8bd45c', '#5eb042', '#448232',
  '#d2f2ff', '#9be2fa', '#5cb7eb', '#3b82c4', '#2e5794', '#2c3d6b',
  '#c8dff2', '#89aacb', '#5b7ba0', '#41577a',
  '#ffdce5', '#f5a8be', '#db7a99', '#b55778',
  '#e5d4f7', '#c29ce3', '#996ec2', '#704b96', '#543970',
  '#e6ccb0', '#c9a682', '#a8815e', '#846044', '#634632',
  '#d9d4c7', '#b5ae9e', '#8d8576', '#676054'
];

const SUNNY_SNAP_RGB = SUNNY_SNAP_PALETTE.map(ccHexToRgb);

function ccHexToRgb(hex) {
  const s = String(hex || '#422a2d').replace('#', '');
  const full = s.length === 3 ? (s[0] + s[0] + s[1] + s[1] + s[2] + s[2]) : s;
  const n = parseInt(full, 16) || 0;
  return [(n >> 16) & 255, (n >> 8) & 255, n & 255];
}

function ccRgbToHex(r, g, b) {
  const rr = Math.max(0, Math.min(255, Math.round(r)));
  const gg = Math.max(0, Math.min(255, Math.round(g)));
  const bb = Math.max(0, Math.min(255, Math.round(b)));
  return '#' + rr.toString(16).padStart(2, '0') + gg.toString(16).padStart(2, '0') + bb.toString(16).padStart(2, '0');
}

function sanitizeNoPureBlackHex(hex) {
  if (!hex) return OUTLINE_HEX;
  const [r, g, b] = ccHexToRgb(hex);
  if (r < 28 && g < 28 && b < 28) return OUTLINE_HEX;
  return ccRgbToHex(r, g, b);
}

function snapRgbSunny(r, g, b, blend = 0.65) {
  if (r < 28 && g < 28 && b < 28) {
    return [66, 42, 45]; // #422a2d — 绝不使用纯黑
  }
  if (r >= 248 && g >= 248 && b >= 248) {
    return [255, 255, 255]; // 保留纯净眼白与袜子高光
  }
  let best = SUNNY_SNAP_RGB[0];
  let bestDist = Infinity;
  for (let i = 0; i < SUNNY_SNAP_RGB.length; i++) {
    const c = SUNNY_SNAP_RGB[i];
    const dr = r - c[0];
    const dg = g - c[1];
    const db = b - c[2];
    const d = dr * dr * 0.30 + dg * dg * 0.59 + db * db * 0.11;
    if (d < bestDist) {
      bestDist = d;
      best = c;
    }
  }
  const t = Math.max(0, Math.min(1, blend));
  const outR = Math.round(r * (1 - t) + best[0] * t);
  const outG = Math.round(g * (1 - t) + best[1] * t);
  const outB = Math.round(b * (1 - t) + best[2] * t);
  if (outR < 28 && outG < 28 && outB < 28) return [66, 42, 45];
  return [outR, outG, outB];
}

// ============================================================================
// 2. 精灵渲染辅助与向后兼容透传桩（统一使用高精度绘本原画预设）
// ============================================================================

const PD_PRESET_IDS = ['marina', 'asya', 'clover', 'whale'];

export const PAPER_DOLL_OPTIONS = {
  presets: PD_PRESET_IDS.slice(),
  traits: CHAR_PERSONALITY_TRAITS,
  partMeta: PART_META
};

const DEFAULT_RECIPE = {
  presetId: 'clover'
};

export function renderSpriteToDataUrl(sprite, scale = 4, useBlink = false) {
  if (typeof document === 'undefined' || !sprite) return '';
  const sc = Math.max(1, Math.round(scale));
  const cv = document.createElement('canvas');
  cv.width = sprite.w * sc;
  cv.height = sprite.h * sc;
  const ctx = cv.getContext('2d');
  ctx.imageSmoothingEnabled = false;
  const spans = (useBlink && sprite.blink) ? sprite.blink : sprite.open;
  const pal = sprite.pal || [];
  for (let i = 0; i < spans.length; i++) {
    const [r, c, len, ci] = spans[i];
    ctx.fillStyle = pal[ci] || OUTLINE_HEX;
    ctx.fillRect(c * sc, r * sc, len * sc, sc);
  }
  return cv.toDataURL('image/png');
}

export function normalizePaperDollRecipe(raw) {
  const pid = raw && typeof raw.presetId === 'string' && PD_PRESET_IDS.includes(raw.presetId)
    ? raw.presetId
    : DEFAULT_RECIPE.presetId;
  return { presetId: pid };
}

export function randomPaperDollRecipe(seed) {
  let idx = Math.floor(Math.random() * PD_PRESET_IDS.length);
  if (typeof seed === 'number' && Number.isFinite(seed)) {
    idx = Math.abs(Math.floor(seed)) % PD_PRESET_IDS.length;
  } else if (typeof seed === 'string' && seed.length > 0) {
    let h = 0;
    for (let i = 0; i < seed.length; i++) h = (h * 31 + seed.charCodeAt(i)) >>> 0;
    idx = h % PD_PRESET_IDS.length;
  }
  return { presetId: PD_PRESET_IDS[idx] };
}

// 兼容旧存档与 main.js 的透传桩：直接解析对应高精度绘本原画预设包
export function compilePaperDollRecipe(rawRecipe) {
  const recipe = normalizePaperDollRecipe(rawRecipe);
  const pid = recipe.presetId;
  const manifestEntry = (CHARACTER_MANIFEST && CHARACTER_MANIFEST.characters || []).find((c) => c.id === pid) || {};
  const pack = (CHARACTER_SPRITE_PACKS && (CHARACTER_SPRITE_PACKS[pid] || CHARACTER_SPRITE_PACKS.clover)) || null;
  const front = pack && pack.front;
  const back = pack && pack.back;
  const sit = pack && pack.sit;
  const frontBlink = front ? { w: front.w, h: front.h, anchorX: front.anchorX, pal: front.pal, open: front.blink || front.open } : null;
  const sitBlink = sit ? { w: sit.w, h: sit.h, anchorX: sit.anchorX, pal: sit.pal, open: sit.blink || sit.open } : null;
  const vfx = manifestEntry.vfx || (front ? deriveVfxFromPalette(front.pal) : null);
  return {
    w: front ? front.w : 34,
    h: front ? front.h : 46,
    anchorX: front ? front.anchorX : 17,
    recipe,
    presetId: pid,
    sprites: { front, frontBlink, back, sit, sitBlink },
    vfx,
    hasTail: Boolean(manifestEntry.hasTail),
    previewDataUrl: front ? renderSpriteToDataUrl(front, 4, false) : ''
  };
}

export const PaperDollBuilder = {
  OPTIONS: PAPER_DOLL_OPTIONS,
  DEFAULT_RECIPE,
  normalizeRecipe: normalizePaperDollRecipe,
  randomRecipe: randomPaperDollRecipe,
  compile: compilePaperDollRecipe,
  renderSpriteToDataUrl
};

// ============================================================================
// 6. P8 浏览器端实验性 AI 三姿态精灵导入器 (AiSpriteImporter)
// 纯浏览器 JS/Canvas 移植并升级 extract_chibi_sprite.py：
// 自动识别 1024x1024 (~48x48 网格) 或 1:1 像素图 -> 中心块中值采样 ->
// 8 邻域外围泛洪去白底（保留轮廓内纯白）-> 暖阳调色板吸附（禁用纯黑）->
// 46px 鞋底对齐 & 自动眨眼合成 -> 0..9 启发式部位标注 + 交互式放大画笔编辑器
// ============================================================================

const DEFAULT_PROMPT_DESC = 'warm chestnut bob hair, cozy forest beret with a small leaf pin, sky-blue eyes with crisp white pixel highlights, cream collared blouse, russet pleated jumper skirt, white ankle socks, brown leather Mary Jane shoes';

export function buildAiSpritePrompts(charDesc) {
  const desc = (charDesc && charDesc.trim()) ? charDesc.trim() : DEFAULT_PROMPT_DESC;
  return {
    front: [
      'Single full-body 16-bit cozy pixel art chibi RPG character sprite centered on a pure solid flat white (#FFFFFF) background.',
      'Proportion: adorable 1.5-head-tall super-deformed Q-chibi proportion (oversized round head and hat taking ~62% of total height, tiny compact torso, short cute stubby legs and rounded boots), standing facing straight forward in a relaxed symmetrical idle pose with arms resting gently slightly away from sides.',
      `Character design: ${desc}.`,
      'Art style: crisp authentic pixel art aligned to a strict uniform 48x48 logical pixel grid on a 1024x1024 canvas, soft warm dark-brown colored outlines (#422A2D, never harsh pure black #000000), clean cel-shaded 3-tone color clusters, warm sunlit pastel storybook palette inspired by Stardew Valley and cozy indie life-sims.',
      'Constraints: strict uniform square pixels, zero mixels, zero anti-aliasing blur, no ground shadow, no text, no watermark, clean composition.'
    ].join('\n'),
    back: [
      'Using the attached character sprite as exact design and pixel-grid reference, generate the exact same 1.5-head-tall cozy pixel art Q-chibi character seen strictly from straight behind (rear back view, facing away / upward), centered on a pure solid flat white (#FFFFFF) background.',
      'Keep the exact same hat silhouette, hair color and back hair volume, collar/cape back details, skirt/coat hem height, white socks, and brown boots, with the exact same pixel block size (48-pixel tall grid on 1024x1024 canvas) and warm dark-brown pixel outlines.',
      'No face or eyes visible, no ground shadow, crisp uniform square pixels, zero blur, text-free, no watermarks.'
    ].join('\n'),
    sit: [
      'Using the attached character sprite as exact design and pixel-grid reference, generate the exact same 1.5-head-tall cozy pixel art Q-chibi character in a cute front-facing seated pose (as if sitting neatly on an invisible wooden bench), centered on a pure solid flat white (#FFFFFF) background.',
      'Pose details: facing forward with a gentle warm smile, hands resting neatly near lap/knees, skirt hem draped naturally over seated lap, short legs and boots bent forward together cleanly at the bottom, keeping total pixel height ~46 logical pixels on the same 48x48 pixel grid.',
      'Do NOT draw any chair, bench, cushion, or ground shadow — draw ONLY the seated character on pure flat white (#FFFFFF), crisp uniform square pixels, text-free, no watermarks.'
    ].join('\n')
  };
}

export const AI_SPRITE_PROMPTS = buildAiSpritePrompts(DEFAULT_PROMPT_DESC);

function medianChannel(values) {
  if (!values.length) return 0;
  values.sort((a, b) => a - b);
  const mid = values.length >> 1;
  return (values.length & 1) ? values[mid] : Math.round((values[mid - 1] + values[mid]) * 0.5);
}

// 1) 自动检测网格步长并执行中心区域 (32%~68%) 中值采样（杜绝 mixels）
function sampleGridFromImageData(imgData, opts = {}) {
  const { width: wRaw, height: hRaw, data } = imgData;
  const gridSize = opts.gridSize || 48;
  const quantStep = opts.quantStep !== undefined ? opts.quantStep : 3;

  // 若输入已是 1:1 像素图 (宽和高均 <= 96px)，跳过降采样，直接 1:1 读入
  const isPixelNative = (wRaw <= 96 && hRaw <= 96 && !opts.forcePitch);
  const pitch = opts.forcePitch || (isPixelNative ? 1.0 : Math.max(wRaw, hRaw) / gridSize);

  const cols = isPixelNative ? wRaw : Math.max(8, Math.round(wRaw / pitch));
  const rows = isPixelNative ? hRaw : Math.max(8, Math.round(hRaw / pitch));
  const out = new Uint8ClampedArray(rows * cols * 4);

  if (isPixelNative) {
    out.set(data);
    return { w: cols, h: rows, data: out, mode: '1:1', pitch: 1 };
  }

  const rs = [];
  const gs = [];
  const bs = [];
  const as = [];
  for (let r = 0; r < rows; r++) {
    const y0 = Math.max(0, Math.min(hRaw - 1, Math.round((r + 0.32) * pitch)));
    const y1 = Math.min(hRaw, Math.max(y0 + 1, Math.round((r + 0.68) * pitch)));
    for (let c = 0; c < cols; c++) {
      const x0 = Math.max(0, Math.min(wRaw - 1, Math.round((c + 0.32) * pitch)));
      const x1 = Math.min(wRaw, Math.max(x0 + 1, Math.round((c + 0.68) * pitch)));
      rs.length = 0; gs.length = 0; bs.length = 0; as.length = 0;
      for (let y = y0; y < y1; y++) {
        for (let x = x0; x < x1; x++) {
          const o = (y * wRaw + x) * 4;
          rs.push(data[o]);
          gs.push(data[o + 1]);
          bs.push(data[o + 2]);
          as.push(data[o + 3]);
        }
      }
      let mr = medianChannel(rs);
      let mg = medianChannel(gs);
      let mb = medianChannel(bs);
      const ma = medianChannel(as);
      if (quantStep > 1 && ma > 128) {
        mr = Math.min(255, Math.max(0, Math.round(mr / quantStep) * quantStep));
        mg = Math.min(255, Math.max(0, Math.round(mg / quantStep) * quantStep));
        mb = Math.min(255, Math.max(0, Math.round(mb / quantStep) * quantStep));
      }
      const dst = (r * cols + c) * 4;
      out[dst] = mr;
      out[dst + 1] = mg;
      out[dst + 2] = mb;
      out[dst + 3] = ma;
    }
  }
  return { w: cols, h: rows, data: out, mode: 'grid', pitch };
}

// 2) 外围 8 邻域 Flood-Fill 去白底（100% 保留角色轮廓内部的纯白袜子、围裙、眼白高光！）
function stripExteriorBackgroundRGBA(rgba, w, h, tol = 36) {
  const out = new Uint8ClampedArray(rgba);
  const cornerCoords = [[0, 0], [0, w - 1], [h - 1, 0], [h - 1, w - 1]];
  let opaqueCorners = 0;
  const cr = [];
  const cg = [];
  const cb = [];
  for (let i = 0; i < cornerCoords.length; i++) {
    const [r, c] = cornerCoords[i];
    const o = (r * w + c) * 4;
    if (out[o + 3] > 32) {
      opaqueCorners++;
      cr.push(out[o]);
      cg.push(out[o + 1]);
      cb.push(out[o + 2]);
    }
  }
  // 如果四角本来就是透明 PNG，直接返回，保留所有透明信息
  if (opaqueCorners === 0) return out;

  const bgR = medianChannel(cr);
  const bgG = medianChannel(cg);
  const bgB = medianChannel(cb);

  const visited = new Uint8Array(w * h);
  const queue = new Int32Array(w * h);
  let qHead = 0;
  let qTail = 0;

  function isBg(r, c) {
    const o = (r * w + c) * 4;
    if (out[o + 3] < 32) return true;
    const dr = out[o] - bgR;
    const dg = out[o + 1] - bgG;
    const db = out[o + 2] - bgB;
    return Math.sqrt(dr * dr + dg * dg + db * db) <= tol;
  }

  function enqueue(r, c) {
    const idx = r * w + c;
    if (!visited[idx] && isBg(r, c)) {
      visited[idx] = 1;
      queue[qTail++] = idx;
    }
  }

  for (let c = 0; c < w; c++) {
    enqueue(0, c);
    enqueue(h - 1, c);
  }
  for (let r = 0; r < h; r++) {
    enqueue(r, 0);
    enqueue(r, w - 1);
  }

  const dirs = [[-1, 0], [1, 0], [0, -1], [0, 1], [-1, -1], [-1, 1], [1, -1], [1, 1]];
  while (qHead < qTail) {
    const idx = queue[qHead++];
    const r = Math.floor(idx / w);
    const c = idx - r * w;
    const o = idx * 4;
    out[o] = 0; out[o + 1] = 0; out[o + 2] = 0; out[o + 3] = 0;
    for (let k = 0; k < 8; k++) {
      const nr = r + dirs[k][0];
      const nc = c + dirs[k][1];
      if (nr >= 0 && nr < h && nc >= 0 && nc < w) enqueue(nr, nc);
    }
  }
  return out;
}

// 3) 暖阳调色板吸附 & 严禁纯黑 #000000
function applySunnyPaletteSnapRGBA(rgba, w, h, snapBlend = 0.35) {
  const out = new Uint8ClampedArray(rgba);
  for (let i = 0; i < w * h; i++) {
    const o = i * 4;
    if (out[o + 3] <= 128) {
      out[o + 3] = 0;
      continue;
    }
    out[o + 3] = 255;
    if (snapBlend > 0) {
      const [sr, sg, sb] = snapRgbSunny(out[o], out[o + 1], out[o + 2], snapBlend);
      out[o] = sr;
      out[o + 1] = sg;
      out[o + 2] = sb;
    } else if (out[o] < 28 && out[o + 1] < 28 && out[o + 2] < 28) {
      out[o] = 66; out[o + 1] = 42; out[o + 2] = 45;
    }
  }
  return out;
}

// 4) 紧凑裁边并严格将脚底对齐到 row 45 (targetH = 46)
function cropAndAlignHeightRGBA(rgba, w, h, targetH = 46) {
  let minR = h, maxR = -1, minC = w, maxC = -1;
  for (let r = 0; r < h; r++) {
    for (let c = 0; c < w; c++) {
      if (rgba[(r * w + c) * 4 + 3] > 128) {
        if (r < minR) minR = r;
        if (r > maxR) maxR = r;
        if (c < minC) minC = c;
        if (c > maxC) maxC = c;
      }
    }
  }
  if (maxR < minR) {
    throw new Error('未检测到有效角色像素，请尝试调整背景容差或确认图片为纯白底。');
  }
  let ch = maxR - minR + 1;
  const cw = maxC - minC + 1;
  let srcTop = minR;
  if (ch > targetH) {
    srcTop = maxR - targetH + 1;
    ch = targetH;
  }
  const dstTop = targetH - ch;
  const canvas = new Uint8ClampedArray(cw * targetH * 4);
  for (let r = 0; r < ch; r++) {
    for (let c = 0; c < cw; c++) {
      const sOff = ((srcTop + r) * w + (minC + c)) * 4;
      const dOff = ((dstTop + r) * cw + c) * 4;
      canvas[dOff] = rgba[sOff];
      canvas[dOff + 1] = rgba[sOff + 1];
      canvas[dOff + 2] = rgba[sOff + 2];
      canvas[dOff + 3] = rgba[sOff + 3];
    }
  }

  // 清除两腿描边间封闭的细小纯白背景缝（移植 extract_chibi_sprite.py 第 99..110 行）
  const midC = (cw - 1) * 0.5;
  for (let r = Math.max(0, targetH - 8); r < targetH - 1; r++) {
    const toClear = [];
    for (let c = Math.max(1, Math.floor(midC - 2)); c < Math.min(cw - 1, Math.floor(midC + 3)); c++) {
      const o = (r * cw + c) * 4;
      if (canvas[o + 3] > 128 && canvas[o] >= 248 && canvas[o + 1] >= 248 && canvas[o + 2] >= 248) {
        let lDark = false;
        let rDark = false;
        for (let k = Math.max(0, c - 2); k < c; k++) {
          const ko = (r * cw + k) * 4;
          if (canvas[ko + 3] > 128 && canvas[ko] < 95) lDark = true;
        }
        for (let k = c + 1; k < Math.min(cw, c + 3); k++) {
          const ko = (r * cw + k) * 4;
          if (canvas[ko + 3] > 128 && canvas[ko] < 95) rDark = true;
        }
        if (lDark && rDark) toClear.push(c);
      }
    }
    for (let i = 0; i < toClear.length; i++) {
      const o = (r * cw + toClear[i]) * 4;
      canvas[o] = 0; canvas[o + 1] = 0; canvas[o + 2] = 0; canvas[o + 3] = 0;
    }
  }

  return { w: cw, h: targetH, data: canvas };
}

// 5) 自动检测眼部行并合成温和闭眼帧（覆盖完整 5 行睫毛+虹膜，零蓝瞳残留！）
function detectEyeRowsHeuristic(rgba, w, h) {
  const mid = w >> 1;
  let bestScore = -1;
  let bestStart = 20;
  for (let start = 15; start <= 21; start++) {
    let score = 0;
    for (let dr = 0; dr < 5; dr++) {
      const r = start + dr;
      if (r >= h) continue;
      for (let d = 3; d <= 6; d++) {
        for (const c of [mid - d, mid + d]) {
          if (c < 0 || c >= w) continue;
          const o = (r * w + c) * 4;
          if (rgba[o + 3] <= 128) continue;
          const lum = rgba[o] * 0.3 + rgba[o + 1] * 0.59 + rgba[o + 2] * 0.11;
          const sat = Math.max(rgba[o], rgba[o + 1], rgba[o + 2]) - Math.min(rgba[o], rgba[o + 1], rgba[o + 2]);
          if (dr === 0 && lum < 115) score += 2.6;
          if (dr >= 1 && dr <= 3 && rgba[o] > 235 && rgba[o + 1] > 235 && rgba[o + 2] > 235) score += 2.4;
          if (dr >= 1 && dr <= 4 && sat > 55) score += 1.4;
        }
      }
      const mo = (r * w + mid) * 4;
      if (rgba[mo + 3] > 128 && rgba[mo] > 210 && rgba[mo + 1] > 165) score += 1.2;
    }
    if (score > bestScore) {
      bestScore = score;
      bestStart = start;
    }
  }
  return [bestStart, bestStart + 1, bestStart + 2, bestStart + 3, bestStart + 4];
}

function synthesizeBlinkRGBA(rgba, w, h, opts = {}) {
  const blink = new Uint8ClampedArray(rgba);
  const eyeRows = (Array.isArray(opts.eyeRows) && opts.eyeRows.length >= 3)
    ? opts.eyeRows
    : detectEyeRowsHeuristic(rgba, w, h);

  const mid = Math.floor(w / 2);
  const sampleR = Math.min(h - 1, Math.max(0, eyeRows[Math.min(2, eyeRows.length - 1)]));
  const smOff = (sampleR * w + mid) * 4;
  const skinSample = blink[smOff + 3] > 128
    ? [blink[smOff], blink[smOff + 1], blink[smOff + 2]]
    : [255, 228, 207];

  const leftCols = [];
  const rightCols = [];
  const l0 = Math.max(0, mid - (w % 2 === 1 ? 6 : 7));
  const l1 = Math.max(0, mid - (w % 2 === 1 ? 2 : 3));
  const r0 = Math.min(w, mid + (w % 2 === 1 ? 4 : 3));
  const r1 = Math.min(w, mid + (w % 2 === 1 ? 8 : 7));
  for (let c = l0; c < l1; c++) leftCols.push(c);
  for (let c = r0; c < r1; c++) rightCols.push(c);

  const topR = eyeRows[0];
  const lashR = [];
  const lashG = [];
  const lashB = [];
  const allEyeCols = leftCols.concat(rightCols);
  for (let i = 0; i < allEyeCols.length; i++) {
    const c = allEyeCols[i];
    if (topR < h) {
      const o = (topR * w + c) * 4;
      if (blink[o + 3] > 128 && blink[o] < 130) {
        lashR.push(blink[o]);
        lashG.push(blink[o + 1]);
        lashB.push(blink[o + 2]);
      }
    }
  }
  const lashSample = lashR.length
    ? [medianChannel(lashR), medianChannel(lashG), medianChannel(lashB)]
    : [96, 51, 60];

  for (let idx = 0; idx < eyeRows.length; idx++) {
    const r = eyeRows[idx];
    if (r < 0 || r >= h) continue;
    const isBottomLash = (idx === eyeRows.length - 2);
    const isOuterFlick = (eyeRows.length >= 5 && idx === eyeRows.length - 3);
    const sides = [[leftCols, true], [rightCols, false]];
    for (let s = 0; s < sides.length; s++) {
      const [cols, isLeft] = sides[s];
      if (!cols.length) continue;
      const outerC = isLeft ? cols[0] : cols[cols.length - 1];
      for (let j = 0; j < cols.length; j++) {
        const c = cols[j];
        const o = (r * w + c) * 4;
        if (blink[o + 3] <= 128) continue;
        const px = ((isOuterFlick && c === outerC) || isBottomLash) ? lashSample : skinSample;
        blink[o] = px[0];
        blink[o + 1] = px[1];
        blink[o + 2] = px[2];
      }
    }
  }
  return { data: blink, eyeRows };
}

// 6) 生成初始启发式 partId (0..9) 画布并支持人工画笔覆盖后编译 RLE
function createHeuristicPartGrid(rgba, w, h, pose = 'stand', hasTail = false) {
  const partGrid = new Uint8Array(w * h);
  for (let r = 0; r < h; r++) {
    for (let c = 0; c < w; c++) {
      const idx = r * w + c;
      if (rgba[idx * 4 + 3] <= 128) {
        partGrid[idx] = 0;
        continue;
      }
      partGrid[idx] = classifyChibiPartId(r, c, w, h, pose, hasTail);
    }
  }
  return partGrid;
}

function compileRgbaWithPartGrid(rgba, partGrid, w, h, blinkRgba = null) {
  const palMap = new Map();
  const pal = [];

  function getPalIdx(r, g, b) {
    let rr = r, gg = g, bb = b;
    if (rr < 28 && gg < 28 && bb < 28) {
      rr = 66; gg = 42; bb = 45;
    }
    const hx = ccRgbToHex(rr, gg, bb);
    let idx = palMap.get(hx);
    if (idx === undefined) {
      idx = pal.length;
      palMap.set(hx, idx);
      pal.push(hx);
    }
    return idx;
  }

  function encodeBuf(buf) {
    const spans = [];
    for (let r = 0; r < h; r++) {
      let c = 0;
      while (c < w) {
        const idx = r * w + c;
        const off = idx * 4;
        if (buf[off + 3] <= 128) {
          c++;
          continue;
        }
        const cidx = getPalIdx(buf[off], buf[off + 1], buf[off + 2]);
        const part = partGrid[idx];
        let len = 1;
        while (c + len < w) {
          const nIdx = r * w + (c + len);
          const nOff = nIdx * 4;
          if (buf[nOff + 3] <= 128) break;
          if (getPalIdx(buf[nOff], buf[nOff + 1], buf[nOff + 2]) !== cidx) break;
          if (partGrid[nIdx] !== part) break;
          len++;
        }
        spans.push([r, c, len, cidx, part]);
        c += len;
      }
    }
    return spans;
  }

  const openSpans = encodeBuf(rgba);
  let minBodyC = w;
  let maxBodyC = -1;
  for (let i = 0; i < openSpans.length; i++) {
    const sp = openSpans[i];
    if (sp[4] === 9) continue;
    if (sp[1] < minBodyC) minBodyC = sp[1];
    if (sp[1] + sp[2] - 1 > maxBodyC) maxBodyC = sp[1] + sp[2] - 1;
  }
  const anchorX = maxBodyC >= minBodyC
    ? Math.floor((minBodyC + maxBodyC + 1) * 0.5)
    : Math.floor(w * 0.5);

  const sprite = { w, h, anchorX, pal, open: openSpans };
  if (blinkRgba) {
    sprite.blink = encodeBuf(blinkRgba);
  }
  return sprite;
}

function loadSourceToImageData(source) {
  if (source && source.data && Number.isFinite(source.width) && Number.isFinite(source.height)) {
    return Promise.resolve(source);
  }
  return new Promise((resolve, reject) => {
    const drawImg = (img) => {
      const cv = document.createElement('canvas');
      cv.width = img.naturalWidth || img.width;
      cv.height = img.naturalHeight || img.height;
      const cx = cv.getContext('2d', { willReadFrequently: true });
      cx.imageSmoothingEnabled = false;
      cx.drawImage(img, 0, 0);
      resolve(cx.getImageData(0, 0, cv.width, cv.height));
    };

    if (typeof HTMLImageElement !== 'undefined' && source instanceof HTMLImageElement) {
      if (source.complete && source.naturalWidth > 0) {
        drawImg(source);
      } else {
        source.onload = () => drawImg(source);
        source.onerror = () => reject(new Error('图片加载失败'));
      }
      return;
    }

    const img = new Image();
    img.crossOrigin = 'anonymous';
    let revokeUrl = null;
    img.onload = () => {
      try {
        drawImg(img);
      } finally {
        if (revokeUrl) URL.revokeObjectURL(revokeUrl);
      }
    };
    img.onerror = () => {
      if (revokeUrl) URL.revokeObjectURL(revokeUrl);
      reject(new Error('无法读取上传的图片，请确认是 PNG/WebP/JPG 格式'));
    };

    if (typeof Blob !== 'undefined' && source instanceof Blob) {
      revokeUrl = URL.createObjectURL(source);
      img.src = revokeUrl;
    } else if (typeof source === 'string') {
      img.src = source;
    } else {
      reject(new Error('不支持的图片输入类型'));
    }
  });
}

function extractSinglePoseSession(imgData, pose = 'stand', opts = {}) {
  const sampled = sampleGridFromImageData(imgData, opts);
  const tol = Number.isFinite(opts.bgTol) ? opts.bgTol : 36;
  const stripped = stripExteriorBackgroundRGBA(sampled.data, sampled.w, sampled.h, tol);
  const snapBlend = opts.snapPalette === false
    ? 0
    : (Number.isFinite(opts.snapBlend) ? opts.snapBlend : (sampled.mode === '1:1' ? 0.12 : 0.48));
  const snapped = applySunnyPaletteSnapRGBA(stripped, sampled.w, sampled.h, snapBlend);
  const aligned = cropAndAlignHeightRGBA(snapped, sampled.w, sampled.h, opts.targetH || 46);
  const hasTail = Boolean(opts.hasTail);
  const partGrid = createHeuristicPartGrid(aligned.data, aligned.w, aligned.h, pose, hasTail);

  let blinkData = null;
  let eyeRows = null;
  if (pose !== 'back') {
    const res = synthesizeBlinkRGBA(aligned.data, aligned.w, aligned.h, { eyeRows: opts.eyeRows });
    blinkData = res.data;
    eyeRows = res.eyeRows;
  }

  return {
    pose,
    w: aligned.w,
    h: aligned.h,
    rgba: aligned.data,
    blinkRgba: blinkData,
    eyeRows,
    partGrid,
    hasTail,
    sourceMode: sampled.mode,
    sourcePitch: sampled.pitch,
    rawW: imgData.width,
    rawH: imgData.height
  };
}

function compileThreePoseSessions(sessions) {
  const frontSess = sessions.front;
  if (!frontSess) return null;
  const backSess = sessions.back || frontSess;
  const sitSess = sessions.sit || frontSess;

  const front = compileRgbaWithPartGrid(frontSess.rgba, frontSess.partGrid, frontSess.w, frontSess.h, frontSess.blinkRgba);
  const back = compileRgbaWithPartGrid(backSess.rgba, backSess.partGrid, backSess.w, backSess.h, null);
  const sit = compileRgbaWithPartGrid(sitSess.rgba, sitSess.partGrid, sitSess.w, sitSess.h, sitSess.blinkRgba);

  const frontBlink = { w: front.w, h: front.h, anchorX: front.anchorX, pal: front.pal, open: front.blink || front.open };
  const sitBlink = { w: sit.w, h: sit.h, anchorX: sit.anchorX, pal: sit.pal, open: sit.blink || sit.open };

  let hasTail = false;
  for (const s of [frontSess, backSess, sitSess]) {
    for (let i = 0; i < s.partGrid.length; i++) {
      if (s.rgba[i * 4 + 3] > 128 && s.partGrid[i] === 9) {
        hasTail = true;
        break;
      }
    }
  }

  const vfx = deriveVfxFromPalette(front.pal);
  const previewDataUrl = renderSpriteToDataUrl(front, 4, false);

  return {
    w: front.w,
    h: 46,
    anchorX: front.anchorX,
    hasTail,
    vfx,
    sprites: { front, frontBlink, back, sit, sitBlink },
    previewDataUrl,
    sessions
  };
}

async function importThreePoses(inputs, opts = {}) {
  if (!inputs || !inputs.front) {
    throw new Error('至少需要上传正面站立图 (front)');
  }
  const frontImg = await loadSourceToImageData(inputs.front);
  const backImg = inputs.back ? await loadSourceToImageData(inputs.back) : null;
  const sitImg = inputs.sit ? await loadSourceToImageData(inputs.sit) : null;

  const sessions = {
    front: extractSinglePoseSession(frontImg, 'stand', opts),
    back: backImg ? extractSinglePoseSession(backImg, 'back', opts) : null,
    sit: sitImg ? extractSinglePoseSession(sitImg, 'sit', opts) : null
  };
  return compileThreePoseSessions(sessions);
}

// 7) 交互式放大像素部位画笔编辑器 (0..9 彩色半透明叠加层，支持点涂/拖涂/吸管/撤销/重置)
function createPartBrushEditor(container, initialSessions, opts = {}) {
  const onChange = typeof opts.onChange === 'function' ? opts.onChange : () => {};
  const state = {
    sessions: initialSessions || { front: null, back: null, sit: null },
    activePose: 'front',
    activePart: 1,
    brushSize: 1,
    overlayAlpha: 0.56,
    eyedropper: false,
    undoStack: []
  };

  container.innerHTML = '';
  const root = document.createElement('div');
  root.className = 'mv-brush-editor';
  root.innerHTML = `
    <div class="mv-brush-top">
      <div class="mv-brush-pose-tabs">
        <button type="button" data-pose="front" class="mv-chip active">正面 front</button>
        <button type="button" data-pose="back" class="mv-chip">背面 back</button>
        <button type="button" data-pose="sit" class="mv-chip">坐姿 sit</button>
      </div>
      <div class="mv-brush-tools">
        <button type="button" data-size="1" class="mv-chip active" title="1px 细笔">1px</button>
        <button type="button" data-size="3" class="mv-chip" title="3px 粗笔">3px</button>
        <button type="button" data-act="eyedrop" class="mv-chip" title="吸取像素部位">吸管</button>
        <button type="button" data-act="undo" class="mv-chip" title="撤销上一步">撤销</button>
        <button type="button" data-act="reset" class="mv-chip" title="恢复启发式自动切分">重置切分</button>
      </div>
    </div>
    <div class="mv-brush-body">
      <div class="mv-brush-canvas-wrap">
        <canvas class="mv-brush-canvas"></canvas>
        <div class="mv-brush-hint">左键涂抹修正 0~9 部位标签 · 仅作用于不透明角色像素</div>
      </div>
      <div class="mv-brush-legend"></div>
    </div>
  `;
  container.appendChild(root);

  const canvas = root.querySelector('.mv-brush-canvas');
  const ctx = canvas.getContext('2d');
  const legend = root.querySelector('.mv-brush-legend');
  const hintEl = root.querySelector('.mv-brush-hint');
  const ZOOM = 7;

  // 构建 0..9 部位色块按钮
  PART_META.forEach((pm) => {
    const btn = document.createElement('button');
    btn.type = 'button';
    btn.className = 'mv-part-btn' + (pm.id === state.activePart ? ' active' : '');
    btn.dataset.part = String(pm.id);
    btn.innerHTML = `<span class="mv-part-dot" style="background:${pm.color}"></span><span><b>${pm.id}</b> ${pm.label}</span>`;
    btn.addEventListener('click', () => {
      state.activePart = pm.id;
      state.eyedropper = false;
      syncToolbar();
    });
    legend.appendChild(btn);
  });

  function getActiveSession() {
    return state.sessions[state.activePose] || state.sessions.front || null;
  }

  function syncToolbar() {
    root.querySelectorAll('[data-pose]').forEach((b) => {
      const p = b.dataset.pose;
      b.classList.toggle('active', p === state.activePose);
      b.disabled = !state.sessions[p];
    });
    root.querySelectorAll('[data-size]').forEach((b) => {
      b.classList.toggle('active', !state.eyedropper && Number(b.dataset.size) === state.brushSize);
    });
    const eyeBtn = root.querySelector('[data-act="eyedrop"]');
    if (eyeBtn) eyeBtn.classList.toggle('active', state.eyedropper);
    legend.querySelectorAll('.mv-part-btn').forEach((b) => {
      b.classList.toggle('active', Number(b.dataset.part) === state.activePart);
    });
  }

  function redraw() {
    const sess = getActiveSession();
    if (!sess) {
      canvas.width = 36 * ZOOM;
      canvas.height = 46 * ZOOM;
      ctx.clearRect(0, 0, canvas.width, canvas.height);
      ctx.fillStyle = '#f3e9d6';
      ctx.fillRect(0, 0, canvas.width, canvas.height);
      ctx.fillStyle = '#8a6b54';
      ctx.font = '12px sans-serif';
      ctx.textAlign = 'center';
      ctx.fillText('请先上传图片或加载示例', canvas.width / 2, canvas.height / 2);
      return;
    }
    canvas.width = sess.w * ZOOM;
    canvas.height = sess.h * ZOOM;
    ctx.imageSmoothingEnabled = false;

    // 棋盘浅暖背景
    for (let r = 0; r < sess.h; r++) {
      for (let c = 0; c < sess.w; c++) {
        ctx.fillStyle = ((r + c) & 1) ? '#f7efe0' : '#efe3cd';
        ctx.fillRect(c * ZOOM, r * ZOOM, ZOOM, ZOOM);
        const idx = r * sess.w + c;
        const o = idx * 4;
        if (sess.rgba[o + 3] > 128) {
          ctx.fillStyle = `rgb(${sess.rgba[o]},${sess.rgba[o + 1]},${sess.rgba[o + 2]})`;
          ctx.fillRect(c * ZOOM, r * ZOOM, ZOOM, ZOOM);
          const pid = sess.partGrid[idx];
          const pm = PART_META[pid] || PART_META[0];
          ctx.globalAlpha = state.overlayAlpha;
          ctx.fillStyle = pm.color;
          ctx.fillRect(c * ZOOM, r * ZOOM, ZOOM, ZOOM);
          ctx.globalAlpha = 1.0;
        }
      }
    }
    // 细网格线
    ctx.strokeStyle = 'rgba(66, 42, 45, 0.08)';
    ctx.lineWidth = 1;
    ctx.beginPath();
    for (let c = 0; c <= sess.w; c++) {
      ctx.moveTo(c * ZOOM + 0.5, 0);
      ctx.lineTo(c * ZOOM + 0.5, sess.h * ZOOM);
    }
    for (let r = 0; r <= sess.h; r++) {
      ctx.moveTo(0, r * ZOOM + 0.5);
      ctx.lineTo(sess.w * ZOOM, r * ZOOM + 0.5);
    }
    ctx.stroke();

    // 标示鞋底基准线 row 45
    ctx.strokeStyle = 'rgba(217, 107, 94, 0.55)';
    ctx.strokeRect(0.5, 45 * ZOOM + 0.5, sess.w * ZOOM - 1, ZOOM - 1);
  }

  let painting = false;
  let dirtyThisStroke = false;

  function eventToCell(e) {
    const sess = getActiveSession();
    if (!sess) return null;
    const rect = canvas.getBoundingClientRect();
    const scaleX = canvas.width / Math.max(1, rect.width);
    const scaleY = canvas.height / Math.max(1, rect.height);
    const c = Math.floor(((e.clientX - rect.left) * scaleX) / ZOOM);
    const r = Math.floor(((e.clientY - rect.top) * scaleY) / ZOOM);
    if (r < 0 || r >= sess.h || c < 0 || c >= sess.w) return null;
    return { r, c, sess };
  }

  function applyBrushAt(r, c, sess) {
    const idx = r * sess.w + c;
    if (state.eyedropper) {
      if (sess.rgba[idx * 4 + 3] > 128) {
        state.activePart = sess.partGrid[idx];
        state.eyedropper = false;
        syncToolbar();
      }
      return;
    }
    const rad = state.brushSize > 1 ? 1 : 0;
    let changed = false;
    for (let dr = -rad; dr <= rad; dr++) {
      for (let dc = -rad; dc <= rad; dc++) {
        const nr = r + dr;
        const nc = c + dc;
        if (nr < 0 || nr >= sess.h || nc < 0 || nc >= sess.w) continue;
        const nIdx = nr * sess.w + nc;
        if (sess.rgba[nIdx * 4 + 3] <= 128) continue;
        if (sess.partGrid[nIdx] !== state.activePart) {
          sess.partGrid[nIdx] = state.activePart;
          changed = true;
        }
      }
    }
    if (changed) {
      dirtyThisStroke = true;
      redraw();
    }
  }

  canvas.addEventListener('pointerdown', (e) => {
    const hit = eventToCell(e);
    if (!hit) return;
    canvas.setPointerCapture(e.pointerId);
    if (!state.eyedropper) {
      state.undoStack.push({ pose: state.activePose, prev: hit.sess.partGrid.slice() });
      if (state.undoStack.length > 24) state.undoStack.shift();
    }
    painting = true;
    dirtyThisStroke = false;
    applyBrushAt(hit.r, hit.c, hit.sess);
  });

  canvas.addEventListener('pointermove', (e) => {
    const hit = eventToCell(e);
    if (hit) {
      const idx = hit.r * hit.sess.w + hit.c;
      const opaque = hit.sess.rgba[idx * 4 + 3] > 128;
      const pm = PART_META[hit.sess.partGrid[idx]] || PART_META[0];
      hintEl.textContent = opaque
        ? `(${hit.c}, ${hit.r}) · 当前部位 ${pm.id} ${pm.label}`
        : `(${hit.c}, ${hit.r}) · 透明区域`;
      if (painting) applyBrushAt(hit.r, hit.c, hit.sess);
    }
  });

  const finishStroke = () => {
    if (!painting) return;
    painting = false;
    if (dirtyThisStroke) {
      onChange(compileThreePoseSessions(state.sessions));
    }
  };
  canvas.addEventListener('pointerup', finishStroke);
  canvas.addEventListener('pointercancel', finishStroke);

  root.querySelectorAll('[data-pose]').forEach((b) => {
    b.addEventListener('click', () => {
      if (!state.sessions[b.dataset.pose]) return;
      state.activePose = b.dataset.pose;
      syncToolbar();
      redraw();
    });
  });

  root.querySelectorAll('[data-size]').forEach((b) => {
    b.addEventListener('click', () => {
      state.brushSize = Number(b.dataset.size) || 1;
      state.eyedropper = false;
      syncToolbar();
    });
  });

  root.querySelector('[data-act="eyedrop"]').addEventListener('click', () => {
    state.eyedropper = !state.eyedropper;
    syncToolbar();
  });

  root.querySelector('[data-act="undo"]').addEventListener('click', () => {
    const item = state.undoStack.pop();
    if (!item) return;
    const sess = state.sessions[item.pose];
    if (!sess) return;
    sess.partGrid.set(item.prev);
    state.activePose = item.pose;
    syncToolbar();
    redraw();
    onChange(compileThreePoseSessions(state.sessions));
  });

  root.querySelector('[data-act="reset"]').addEventListener('click', () => {
    const sess = getActiveSession();
    if (!sess) return;
    state.undoStack.push({ pose: state.activePose, prev: sess.partGrid.slice() });
    sess.partGrid = createHeuristicPartGrid(sess.rgba, sess.w, sess.h, sess.pose, sess.hasTail);
    redraw();
    onChange(compileThreePoseSessions(state.sessions));
  });

  syncToolbar();
  redraw();

  return {
    setSessions(nextSessions) {
      state.sessions = nextSessions || { front: null, back: null, sit: null };
      state.undoStack.length = 0;
      if (!state.sessions[state.activePose]) state.activePose = 'front';
      syncToolbar();
      redraw();
    },
    setActivePart(partId) {
      state.activePart = Math.max(0, Math.min(9, partId | 0));
      syncToolbar();
    },
    redraw
  };
}

export const AiSpriteImporter = {
  PROMPTS: AI_SPRITE_PROMPTS,
  PART_META,
  buildPrompts: buildAiSpritePrompts,
  sampleGridFromImageData,
  stripExteriorBackgroundRGBA,
  applySunnyPaletteSnapRGBA,
  cropAndAlignHeightRGBA,
  detectEyeRowsHeuristic,
  synthesizeBlinkRGBA,
  createHeuristicPartGrid,
  compileRgbaWithPartGrid,
  extractSinglePoseSession,
  compileThreePoseSessions,
  importThreePoses,
  createPartBrushEditor
};

// ============================================================================
// 7. 60fps 弹簧关节实时动作预览渲染器 (100% 同步 main.js renderChibiArticulated 方程)
// ============================================================================

export function renderArticulatedPreview(ctx, sprite, actor, cxInt, cyInt, scInt, time, blink) {
  if (!sprite || !sprite.open) return;
  const anim = (actor.profile && actor.profile.anim) || {};
  const vfx = (actor.profile && actor.profile.vfx) || {};
  const sitting = actor.pose === 'sit_chair' || actor.pose === 'sit_fire' || actor.pose === 'sit_indoor';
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

  const emoting = (actor.emoteTimer || 0) > 0;
  const velLean = sitting ? 0 : Math.max(-1.6, Math.min(1.6, ((actor.vx || 0) / 80) * 1.3));
  const waddle = sitting ? Math.sin(idleT * 0.7) * 0.35 : (strideSin * 1.05 * gait);

  const torsoDx = Math.round((velLean + waddle) * 0.55);
  const headDx = Math.round(velLean + waddle);

  const idleBreathe = Math.sin(idleT) > 0.35 ? -1 : 0;
  const baseLift = -(strideHop + jumpZ) + sitDrop;
  const torsoDy = baseLift + squash + (gait < 0.15 ? idleBreathe : 0);
  const headDy = torsoDy + (squash > 0 ? 1 : 0);

  const hatLagY = Math.max(0, Math.round(Math.sin(wp * 2.0 - 0.7) * 1.1 * gait) + (squash > 0 ? 1 : 0));
  const earFlopY = Math.round(Math.sin(wp * 2.0 - 1.05) * 1.2 * gait + Math.sin(idleT - 0.8) * 0.6);
  const skirtSwayX = sitting ? 0 : Math.round(-strideSin * 1.0 * gait);

  let armLDy = sitting ? 0 : Math.round(strideSin * 2.0 * gait);
  let armRDy = sitting ? 0 : Math.round(-strideSin * 2.0 * gait);
  if (emoting) {
    armRDy += -3 + Math.round(Math.sin(time * 22.0) * 1.5);
    armLDy += -1 - Math.round(Math.sin(time * 22.0) * 1.1);
  }

  let legLDx = 0, legLDy = 0, legRDx = 0, legRDy = 0;
  if (sitting) {
    const tap = Math.sin(time * 3.4 + (anim.tapPhase || 0));
    legLDy = tap > 0.55 ? -1 : 0;
    legRDy = tap < -0.55 ? -1 : 0;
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

  // 柔边椭圆接触阴影（随跳跃高度动态缩放）
  const airLift = jumpZ + (sitting ? 0 : Math.abs(strideSin) * 3.2 * gait);
  const shScale = Math.max(0.55, 1.0 - airLift * 0.03);
  ctx.fillStyle = 'rgba(66, 42, 45, 0.22)';
  ctx.beginPath();
  ctx.ellipse(cxInt, cyInt - scInt, 11 * scInt * shScale, 3.2 * scInt * shScale, 0, 0, Math.PI * 2);
  ctx.fill();

  for (let i = 0; i < spans.length; i++) {
    const sp = spans[i];
    const r = sp[0];
    const c = sp[1];
    const len = sp[2];
    const hex = pal[sp[3]] || OUTLINE_HEX;
    const part = sp[4];

    let dxLocal = 0;
    let dy = torsoDy;

    if (part === 0) {
      dxLocal = headDx; dy = headDy;
    } else if (part === 1) {
      dxLocal = headDx; dy = headDy + hatLagY;
    } else if (part === 2 || part === 3) {
      dxLocal = headDx; dy = headDy + earFlopY;
    } else if (part === 4) {
      dxLocal = torsoDx + (r >= 37 ? skirtSwayX : 0); dy = torsoDy;
    } else if (part === 5) {
      dxLocal = torsoDx; dy = torsoDy + armLDy;
    } else if (part === 6) {
      dxLocal = torsoDx; dy = torsoDy + armRDy;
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
    ctx.fillStyle = hex;
    ctx.fillRect(cxInt + ox * scInt, cyInt + ly * scInt, len * scInt, scInt);
  }

  // 开心轻跳时的像素心情气泡
  if (emoting) {
    const bx = cxInt + 9 * scInt;
    const by = cyInt - (H + 7 + jumpZ) * scInt + Math.round(Math.sin(time * 10.0) * 1.5 * scInt * 0.5);
    const p = Math.max(1, Math.round(scInt * 0.55));
    ctx.fillStyle = '#fffcf2';
    ctx.fillRect(bx - 5 * p, by - 5 * p, 11 * p, 9 * p);
    ctx.fillRect(bx - 4 * p, by - 6 * p, 9 * p, 11 * p);
    ctx.fillRect(bx - 1 * p, by + 5 * p, 2 * p, 2 * p);
    ctx.save();
    ctx.translate(bx, by);
    ctx.scale(p, p);
    drawCharacterBubbleIcon(ctx, 0, 0, vfx);
    ctx.restore();
  }
}

// ============================================================================
// 8. 绘本手账风伙伴选择工坊弹窗 (openCharacterAtelierModal)
// 精简双标签架构：Tab 1「选择伙伴」(高精度原画预设画廊) · Tab 2「AI 原画导入 (实验)」
// 内置：自定义昵称 + 8 选 2 性格标签 + 60fps 4x 弹簧关节实时舞台预览（5 种动作模式）
// ============================================================================

const BUILTIN_PRESETS_META = [
  { id: 'marina', name: 'Marina',     shortLabel: 'Marina', traits: ['爱读书', '浪漫'], tagline: '温柔优雅的旅人，偏爱黄昏茶点与书架' },
  { id: 'asya',   name: 'Asya',       shortLabel: 'Asya',   traits: ['好动', '热心'],   tagline: '背着小邮差包的元气向导，爱在草坪探险' },
  { id: 'clover', name: '四叶草伙伴', shortLabel: '四叶草', traits: ['怕冷', '贪吃'],   tagline: '戴着贝雷帽的暖阳少女，喜欢烤火与小点心' },
  { id: 'whale',  name: '蓝鲸伙伴',   shortLabel: '小蓝鲸', traits: ['迷糊', '整洁'],   tagline: '摇着海蓝小尾巴的治愈伙伴，爱看浪花与星星' }
];

const RANDOM_NAMES = [
  '小栗子', '柚子糖', '绵绵', '铃兰', '奶芙', '青团', '可可露',
  '朝露', '云雀', '桃桃', '阿梨', '星砂', '麦穗', '琥珀'
];

function ensureAtelierStyles() {
  if (typeof document === 'undefined') return;
  if (document.getElementById('mv-char-atelier-style')) return;
  const style = document.createElement('style');
  style.id = 'mv-char-atelier-style';
  style.textContent = `
    .mv-atelier-backdrop {
      position: fixed; inset: 0; z-index: 9999;
      background: rgba(46, 30, 28, 0.56);
      backdrop-filter: blur(4px);
      display: flex; align-items: center; justify-content: center;
      padding: 16px; box-sizing: border-box;
      font-family: "PingFang SC", "Hiragino Sans GB", "Microsoft YaHei", system-ui, sans-serif;
      color: #422a2d;
    }
    .mv-atelier-book {
      width: min(1020px, 96vw); max-height: 92vh;
      background: #fbf4e4;
      border: 3px solid #5c3a2e;
      border-radius: 18px;
      box-shadow: 0 18px 46px rgba(38, 22, 20, 0.38), inset 0 0 0 3px #efe2c8;
      display: flex; flex-direction: column; overflow: hidden;
    }
    .mv-atelier-head {
      background: linear-gradient(180deg, #f3e4c8 0%, #ead6b3 100%);
      border-bottom: 2px dashed #b99472;
      padding: 12px 18px;
      display: flex; align-items: center; justify-content: space-between; gap: 12px;
    }
    .mv-atelier-title {
      display: flex; align-items: center; gap: 10px;
      font-size: 17px; font-weight: 700; color: #422a2d;
    }
    .mv-atelier-badge {
      font-size: 11px; font-weight: 600;
      padding: 2px 8px; border-radius: 999px;
      background: #77a85c; color: #fffdf7;
      border: 1px solid #4a7038;
    }
    .mv-atelier-tabs {
      display: flex; gap: 8px;
    }
    .mv-tab-btn {
      border: 2px solid #8a6349; background: #f8eed9; color: #5c3c2e;
      border-radius: 10px; padding: 6px 15px; font-size: 13px; font-weight: 700;
      cursor: pointer; transition: transform 0.1s, background 0.12s;
    }
    .mv-tab-btn:hover { background: #fff9eb; }
    .mv-tab-btn.active {
      background: #6fa354; color: #fffdf7; border-color: #422a2d;
      box-shadow: 0 2px 0 #422a2d;
    }
    .mv-close-btn {
      width: 32px; height: 32px; border-radius: 10px;
      border: 2px solid #8a6349; background: #fbf4e4; color: #422a2d;
      font-size: 17px; font-weight: 700; cursor: pointer;
    }
    .mv-close-btn:hover { background: #f2dfd0; }
    .mv-atelier-body {
      flex: 1; min-height: 0;
      display: grid; grid-template-columns: 320px 1fr;
      overflow: hidden;
    }
    @media (max-width: 820px) {
      .mv-atelier-body { grid-template-columns: 1fr; overflow-y: auto; }
    }
    .mv-atelier-left {
      background: #f5ead4;
      border-right: 2px dashed #c8a684;
      padding: 14px; display: flex; flex-direction: column; gap: 10px;
      overflow-y: auto;
    }
    .mv-stage-card {
      position: relative;
      background: linear-gradient(180deg, #cfefff 0%, #e7f6d5 58%, #9cd166 58%, #7cb852 100%);
      border: 2px solid #5c3a2e; border-radius: 14px;
      height: 248px; overflow: hidden;
      display: flex; align-items: center; justify-content: center;
      box-shadow: inset 0 -10px 0 rgba(74, 117, 46, 0.25);
    }
    .mv-stage-canvas {
      width: 280px; height: 244px; image-rendering: pixelated;
    }
    .mv-stage-stats {
      position: absolute; top: 8px; left: 8px;
      background: rgba(251, 244, 228, 0.92);
      border: 1.5px solid #8a6349; border-radius: 8px;
      padding: 2px 8px; font-size: 11px; font-weight: 600; color: #5c3c2e;
    }
    .mv-anim-bar {
      display: grid; grid-template-columns: repeat(5, 1fr); gap: 4px;
    }
    .mv-anim-btn {
      border: 1.5px solid #8a6349; background: #fbf4e4; color: #5c3c2e;
      border-radius: 8px; padding: 5px 2px; font-size: 11px; font-weight: 700;
      cursor: pointer; white-space: nowrap;
    }
    .mv-anim-btn.active {
      background: #e8b34d; color: #422a2d; border-color: #422a2d;
      box-shadow: 0 2px 0 #422a2d;
    }
    .mv-identity-box {
      background: #fbf4e4; border: 1.5px solid #c8a684; border-radius: 12px;
      padding: 10px; display: flex; flex-direction: column; gap: 8px;
    }
    .mv-field-label {
      font-size: 12px; font-weight: 700; color: #6b4735;
      display: flex; justify-content: space-between; align-items: center;
    }
    .mv-name-row {
      display: flex; gap: 6px;
    }
    .mv-input {
      flex: 1; padding: 6px 10px; border-radius: 8px;
      border: 2px solid #b58d6b; background: #fffdf8; color: #422a2d;
      font-size: 13px; font-weight: 600; outline: none;
    }
    .mv-input:focus { border-color: #6fa354; }
    .mv-trait-grid {
      display: grid; grid-template-columns: repeat(4, 1fr); gap: 5px;
    }
    .mv-trait-pill {
      border: 1.5px solid #bfa080; background: #f7eedc; color: #5c3c2e;
      border-radius: 8px; padding: 4px 2px; font-size: 11.5px; font-weight: 700;
      cursor: pointer; text-align: center;
    }
    .mv-trait-pill.active {
      background: #6fa354; color: #fffdf7; border-color: #422a2d;
    }
    .mv-atelier-right {
      padding: 16px 18px; display: flex; flex-direction: column; gap: 12px;
      overflow-y: auto; min-height: 0;
    }
    .mv-chip {
      border: 1.5px solid #9c7456; background: #f7eedc; color: #54372c;
      border-radius: 8px; padding: 5px 10px; font-size: 12px; font-weight: 700;
      cursor: pointer;
    }
    .mv-chip:hover:not(:disabled) { background: #fffaf0; }
    .mv-chip:disabled { opacity: 0.45; cursor: not-allowed; }
    .mv-chip.active {
      background: #422a2d; color: #fbf4e4; border-color: #422a2d;
    }
    .mv-chip-accent {
      background: #f2c45e; color: #422a2d; border-color: #6b4735;
    }
    .mv-opt-section-title {
      font-size: 12.5px; font-weight: 700; color: #7a523b; margin: 2px 0 4px;
    }
    .mv-preset-grid {
      display: grid; grid-template-columns: repeat(2, 1fr); gap: 12px;
    }
    @media (max-width: 640px) {
      .mv-preset-grid { grid-template-columns: 1fr; }
    }
    .mv-preset-card {
      border: 2px solid #c4a380; background: #fffbf2; border-radius: 14px;
      padding: 12px; cursor: pointer; display: flex; gap: 12px; align-items: center;
      text-align: left; transition: transform 0.1s, border-color 0.12s, background 0.12s;
    }
    .mv-preset-card:hover {
      transform: translateY(-1px); border-color: #8a6349; background: #fffdf7;
    }
    .mv-preset-card.active {
      border-color: #422a2d; background: #f3e4c3;
      box-shadow: 0 3px 0 #422a2d, 0 0 0 2px rgba(232, 179, 77, 0.45);
    }
    .mv-preset-thumb {
      width: 82px; height: 96px; object-fit: contain; image-rendering: pixelated;
      background: linear-gradient(180deg, #dff2fb 0%, #e9f4d8 64%, #b9de89 64%, #9dca6c 100%);
      border: 2px solid #8a6349; border-radius: 12px;
      padding: 4px; box-sizing: border-box; flex-shrink: 0;
    }
    .mv-preset-info { display: flex; flex-direction: column; gap: 5px; min-width: 0; }
    .mv-preset-name {
      font-size: 15px; font-weight: 800; color: #422a2d;
      display: flex; align-items: center; gap: 6px; flex-wrap: wrap;
    }
    .mv-preset-tag {
      font-size: 10.5px; font-weight: 700; padding: 1px 6px; border-radius: 6px;
      background: #e9f2dc; color: #4c7838; border: 1px solid #96b87c;
    }
    .mv-preset-desc { font-size: 12px; color: #7a5844; line-height: 1.45; }
    .mv-preset-traits {
      display: flex; flex-wrap: wrap; gap: 5px; margin-top: 2px;
    }
    .mv-preset-trait-chip {
      font-size: 11px; font-weight: 700; padding: 2px 7px; border-radius: 7px;
      background: #f2e4c7; color: #5c3c2e; border: 1px solid #c8a684;
    }
    .mv-preset-tip {
      margin-top: 4px;
      padding: 10px 12px;
      background: #f5ead4;
      border: 1.5px dashed #c8a684;
      border-radius: 12px;
      font-size: 12px;
      color: #6b4735;
      line-height: 1.5;
    }
    .mv-ai-panel { display: flex; flex-direction: column; gap: 10px; }
    .mv-ai-uploads {
      display: grid; grid-template-columns: repeat(3, 1fr); gap: 8px;
    }
    .mv-dropzone {
      border: 2px dashed #a8825e; background: #fffbf2; border-radius: 10px;
      padding: 8px; text-align: center; cursor: pointer;
      display: flex; flex-direction: column; align-items: center; gap: 4px;
      font-size: 12px; font-weight: 700; color: #5c3c2e;
    }
    .mv-dropzone.loaded { border-style: solid; border-color: #5c8f46; background: #f2faea; }
    .mv-dropzone img { width: 48px; height: 56px; object-fit: contain; image-rendering: pixelated; }
    .mv-ai-controls {
      display: flex; flex-wrap: wrap; gap: 8px; align-items: center;
      background: #f5ead4; border: 1.5px solid #c8a684; border-radius: 10px;
      padding: 8px 10px; font-size: 12px;
    }
    .mv-brush-editor {
      background: #f5ead4; border: 1.5px solid #c8a684; border-radius: 12px;
      padding: 9px; display: flex; flex-direction: column; gap: 8px;
    }
    .mv-brush-top {
      display: flex; flex-wrap: wrap; justify-content: space-between; gap: 6px;
    }
    .mv-brush-pose-tabs, .mv-brush-tools { display: flex; gap: 4px; flex-wrap: wrap; }
    .mv-brush-body {
      display: grid; grid-template-columns: auto 1fr; gap: 10px; align-items: start;
    }
    .mv-brush-canvas-wrap { display: flex; flex-direction: column; gap: 4px; align-items: center; }
    .mv-brush-canvas {
      border: 2px solid #5c3a2e; border-radius: 8px; cursor: crosshair;
      image-rendering: pixelated; max-height: 270px; width: auto;
    }
    .mv-brush-hint { font-size: 11px; color: #7a5844; }
    .mv-brush-legend {
      display: grid; grid-template-columns: repeat(2, 1fr); gap: 5px;
    }
    .mv-part-btn {
      border: 1.5px solid #bfa080; background: #fffbf2; border-radius: 8px;
      padding: 5px 7px; font-size: 11.5px; color: #422a2d; cursor: pointer;
      display: flex; align-items: center; gap: 6px; text-align: left;
    }
    .mv-part-btn.active {
      border-color: #422a2d; background: #efe0bd; font-weight: 700;
      box-shadow: 0 2px 0 #422a2d;
    }
    .mv-part-dot {
      width: 12px; height: 12px; border-radius: 4px; border: 1.5px solid #422a2d; flex-shrink: 0;
    }
    .mv-prompt-box {
      background: #fffbf2; border: 1.5px solid #c8a684; border-radius: 10px; padding: 8px 10px;
    }
    .mv-prompt-box summary {
      cursor: pointer; font-size: 12px; font-weight: 700; color: #5c3c2e;
    }
    .mv-prompt-pre {
      background: #f4ebd8; border: 1px solid #d4b998; border-radius: 8px;
      padding: 7px; font-size: 11px; white-space: pre-wrap; margin: 5px 0;
      max-height: 90px; overflow-y: auto; font-family: ui-monospace, monospace;
    }
    .mv-atelier-foot {
      background: #f2e4c7; border-top: 2px dashed #b99472;
      padding: 10px 18px; display: flex; justify-content: space-between; align-items: center; gap: 10px;
    }
    .mv-foot-note { font-size: 12px; color: #7a5844; }
    .mv-foot-actions { display: flex; gap: 8px; }
    .mv-btn-primary {
      border: 2px solid #422a2d; background: #6fa354; color: #fffdf7;
      border-radius: 10px; padding: 8px 18px; font-size: 13.5px; font-weight: 800;
      cursor: pointer; box-shadow: 0 3px 0 #422a2d;
    }
    .mv-btn-primary:hover { background: #629648; }
    .mv-btn-secondary {
      border: 2px solid #8a6349; background: #fbf4e4; color: #5c3c2e;
      border-radius: 10px; padding: 8px 14px; font-size: 13px; font-weight: 700;
      cursor: pointer;
    }
  `;
  document.head.appendChild(style);
}

export function openCharacterAtelierModal(options = {}) {
  ensureAtelierStyles();

  const mode = options.mode === 'wardrobe' || options.mode === 'edit' ? 'edit' : 'create';
  const resident = options.resident || null;
  const mountTo = options.mountTo || document.body;
  const sampleBaseUrl = options.sampleBaseUrl || './assets/characters';

  // 仅保留「选择伙伴 (preset)」与「AI 原画导入 (ai_import)」双标签，默认始终展示绘本原画预设画廊
  let activeTab = options.initialTab === 'ai_import' ? 'ai_import' : 'preset';
  let animMode = 'idle'; // 'idle' | 'walk' | 'back' | 'sit' | 'jump'

  const initialPreset = (resident && resident.presetId && PD_PRESET_IDS.includes(resident.presetId))
    ? resident.presetId
    : ((resident && PD_PRESET_IDS.includes(resident.id)) ? resident.id : 'clover');
  let selectedPresetId = initialPreset;
  let aiResult = null;
  const aiRawFiles = { front: null, back: null, sit: null };
  const aiSettings = { bgTol: 36, snapPalette: true, hasTail: false };

  const initPresetMeta = BUILTIN_PRESETS_META.find((m) => m.id === selectedPresetId) || BUILTIN_PRESETS_META[0];
  let residentName = (resident && resident.name) || options.defaultName || initPresetMeta.name;
  let selectedTraits = Array.isArray(resident && resident.traits) && resident.traits.length
    ? resident.traits.slice(0, 2)
    : initPresetMeta.traits.slice(0, 2);

  // 构造内置 4 位高精度绘本原画预设的 4x 锐利缩略图与完整姿态包
  const presetList = BUILTIN_PRESETS_META.map((meta) => {
    const manifestEntry = (CHARACTER_MANIFEST && CHARACTER_MANIFEST.characters || []).find((c) => c.id === meta.id) || {};
    const pack = (CHARACTER_SPRITE_PACKS && CHARACTER_SPRITE_PACKS[meta.id]) || null;
    const frontSp = pack && pack.front;
    const sitSp = pack && pack.sit;
    const fullPack = pack ? {
      front: pack.front,
      frontBlink: frontSp ? { w: frontSp.w, h: frontSp.h, anchorX: frontSp.anchorX, pal: frontSp.pal, open: frontSp.blink || frontSp.open } : null,
      back: pack.back,
      sit: pack.sit,
      sitBlink: sitSp ? { w: sitSp.w, h: sitSp.h, anchorX: sitSp.anchorX, pal: sitSp.pal, open: sitSp.blink || sitSp.open } : null
    } : null;
    return {
      ...meta,
      hasTail: Boolean(manifestEntry.hasTail),
      vfx: manifestEntry.vfx || (frontSp ? deriveVfxFromPalette(frontSp.pal) : null),
      sprites: fullPack,
      thumbUrl: frontSp ? renderSpriteToDataUrl(frontSp, 4, false) : ''
    };
  });

  // 弹窗 DOM 结构（纯粹双标签：选择伙伴 / AI 原画导入）
  const backdrop = document.createElement('div');
  backdrop.className = 'mv-atelier-backdrop';
  backdrop.innerHTML = `
    <div class="mv-atelier-book" role="dialog" aria-modal="true" aria-label="麦麦谷伙伴选择工坊">
      <div class="mv-atelier-head">
        <div class="mv-atelier-title">
          <span>${mode === 'edit' ? '伙伴档案与形象' : '迎接岛屿伙伴'}</span>
          <span class="mv-atelier-badge">46px 绘本原画 · 10关节</span>
        </div>
        <div class="mv-atelier-tabs">
          <button type="button" class="mv-tab-btn" data-tab="preset">选择伙伴</button>
          <button type="button" class="mv-tab-btn" data-tab="ai_import">AI 原画导入 (实验)</button>
        </div>
        <button type="button" class="mv-close-btn" title="关闭">×</button>
      </div>
      <div class="mv-atelier-body">
        <div class="mv-atelier-left">
          <div class="mv-stage-card">
            <canvas class="mv-stage-canvas" width="280" height="244"></canvas>
            <div class="mv-stage-stats">36×46px · 10 部位已标</div>
          </div>
          <div class="mv-anim-bar">
            <button type="button" class="mv-anim-btn active" data-anim="idle">待机呼吸</button>
            <button type="button" class="mv-anim-btn" data-anim="walk">散步迈腿</button>
            <button type="button" class="mv-anim-btn" data-anim="back">背面行走</button>
            <button type="button" class="mv-anim-btn" data-anim="sit">乖巧坐姿</button>
            <button type="button" class="mv-anim-btn" data-anim="jump">开心轻跳</button>
          </div>
          <div class="mv-identity-box">
            <div class="mv-field-label">
              <span>居民昵称</span>
              <button type="button" class="mv-chip" data-act="rand-name" style="padding:2px 7px;font-size:11px;">随机名字</button>
            </div>
            <div class="mv-name-row">
              <input type="text" class="mv-input" maxlength="12" placeholder="输入居民名字…" />
            </div>
            <div class="mv-field-label" style="margin-top:4px;">
              <span>性格标签（8 选 2）</span>
              <span class="mv-trait-count">2 / 2</span>
            </div>
            <div class="mv-trait-grid"></div>
          </div>
        </div>
        <div class="mv-atelier-right"></div>
      </div>
      <div class="mv-atelier-foot">
        <div class="mv-foot-note">46px 绘本原画立绘 · 暖深褐描边 #422A2D · 原生适配 10 部位弹簧动作系统</div>
        <div class="mv-foot-actions">
          <button type="button" class="mv-btn-secondary" data-act="cancel">取消</button>
          <button type="button" class="mv-btn-primary" data-act="confirm">${mode === 'edit' ? '保存伙伴档案' : '欢迎入住小岛'}</button>
        </div>
      </div>
    </div>
  `;
  mountTo.appendChild(backdrop);

  const stageCanvas = backdrop.querySelector('.mv-stage-canvas');
  const stageCtx = stageCanvas.getContext('2d');
  const statsEl = backdrop.querySelector('.mv-stage-stats');
  const rightPane = backdrop.querySelector('.mv-atelier-right');
  const nameInput = backdrop.querySelector('.mv-input');
  const traitGrid = backdrop.querySelector('.mv-trait-grid');
  const traitCountEl = backdrop.querySelector('.mv-trait-count');

  nameInput.value = residentName;
  nameInput.addEventListener('input', () => {
    residentName = nameInput.value.trim() || '新伙伴';
  });

  backdrop.querySelector('[data-act="rand-name"]').addEventListener('click', () => {
    residentName = RANDOM_NAMES[Math.floor(Math.random() * RANDOM_NAMES.length)];
    nameInput.value = residentName;
  });

  // 渲染 8 选 2 性格按钮
  function renderTraits() {
    traitGrid.innerHTML = '';
    CHAR_PERSONALITY_TRAITS.forEach((tr) => {
      const btn = document.createElement('button');
      btn.type = 'button';
      btn.className = 'mv-trait-pill' + (selectedTraits.includes(tr.id) ? ' active' : '');
      btn.textContent = tr.label;
      btn.title = tr.hint;
      btn.addEventListener('click', () => {
        const idx = selectedTraits.indexOf(tr.id);
        if (idx >= 0) {
          if (selectedTraits.length > 1) selectedTraits.splice(idx, 1);
        } else {
          if (selectedTraits.length >= 2) selectedTraits.shift();
          selectedTraits.push(tr.id);
        }
        renderTraits();
      });
      traitGrid.appendChild(btn);
    });
    traitCountEl.textContent = `${selectedTraits.length} / 2`;
  }
  renderTraits();

  // 当前预览角色数据包（仅预设原画或 AI 导入）
  function getCurrentBuild() {
    if (activeTab === 'ai_import' && aiResult && aiResult.sprites) {
      return {
        source: 'ai_import',
        hasTail: aiResult.hasTail,
        vfx: aiResult.vfx,
        sprites: aiResult.sprites,
        previewDataUrl: aiResult.previewDataUrl
      };
    }
    const p = presetList.find((x) => x.id === selectedPresetId) || presetList[0];
    return {
      source: 'preset',
      presetId: p.id,
      hasTail: p.hasTail,
      vfx: p.vfx,
      sprites: p.sprites,
      previewDataUrl: p.thumbUrl
    };
  }

  function updateStatsBadge() {
    const cur = getCurrentBuild();
    const front = cur.sprites && cur.sprites.front;
    if (!front) return;
    const partSet = new Set();
    for (let i = 0; i < front.open.length; i++) partSet.add(front.open[i][4]);
    const tailTag = cur.hasTail ? ' · 含摆尾' : '';
    statsEl.textContent = `${front.w}×${front.h}px · ${partSet.size} 部位 · ${front.pal.length} 色${tailTag}`;
  }

  // 右侧双标签面板渲染
  let brushEditorHandle = null;

  function renderRightPane() {
    backdrop.querySelectorAll('.mv-tab-btn').forEach((b) => {
      b.classList.toggle('active', b.dataset.tab === activeTab);
    });
    rightPane.innerHTML = '';
    brushEditorHandle = null;

    if (activeTab === 'preset') {
      const note = document.createElement('div');
      note.className = 'mv-opt-section-title';
      note.textContent = mode === 'edit'
        ? '挑选绘本原画立绘，并在左侧自由修改昵称与 2 个性格标签'
        : '选择一位晴日麦谷绘本原画伙伴（可在左侧预览全部动作并定制昵称与性格）';
      rightPane.appendChild(note);

      const grid = document.createElement('div');
      grid.className = 'mv-preset-grid';
      presetList.forEach((p) => {
        const card = document.createElement('button');
        card.type = 'button';
        card.className = 'mv-preset-card' + (p.id === selectedPresetId ? ' active' : '');
        const traitChips = p.traits.map((t) => `<span class="mv-preset-trait-chip">${t}</span>`).join('');
        card.innerHTML = `
          <img class="mv-preset-thumb" src="${p.thumbUrl}" alt="${p.name}" />
          <div class="mv-preset-info">
            <div class="mv-preset-name">
              <span>${p.name}</span>
              ${p.hasTail ? '<span class="mv-preset-tag">动态摆尾</span>' : ''}
            </div>
            <div class="mv-preset-desc">${p.tagline}</div>
            <div class="mv-preset-traits">${traitChips}</div>
          </div>
        `;
        card.addEventListener('click', () => {
          selectedPresetId = p.id;
          if (mode === 'create') {
            residentName = p.name;
            nameInput.value = p.name;
            selectedTraits = p.traits.slice(0, 2);
            renderTraits();
          }
          renderRightPane();
          updateStatsBadge();
        });
        grid.appendChild(card);
      });
      rightPane.appendChild(grid);

      const tip = document.createElement('div');
      tip.className = 'mv-preset-tip';
      tip.textContent = '小提示：如果你想导入自己用 AI 绘制的三姿态 1024×1024 绘本像素立绘，可切换到上方「AI 原画导入 (实验)」标签页，内置无损抠底与 10 部位关节画笔。';
      rightPane.appendChild(tip);

      updateStatsBadge();
      return;
    }

    // AI 三姿态实验导入器面板
    const panel = document.createElement('div');
    panel.className = 'mv-ai-panel';
    panel.innerHTML = `
      <div class="mv-ai-uploads">
        <label class="mv-dropzone" data-pose="front">
          <span>① 正面站立 front *</span>
          <span class="mv-dz-sub">1024×1024 或 1:1 PNG</span>
          <input type="file" accept="image/*" hidden />
        </label>
        <label class="mv-dropzone" data-pose="back">
          <span>② 正背面 back</span>
          <span class="mv-dz-sub">向上行走背影图</span>
          <input type="file" accept="image/*" hidden />
        </label>
        <label class="mv-dropzone" data-pose="sit">
          <span>③ 乖巧坐姿 sit</span>
          <span class="mv-dz-sub">长椅/篝火落座图</span>
          <input type="file" accept="image/*" hidden />
        </label>
      </div>
      <div class="mv-ai-controls">
        <label>白底容差 <input type="range" min="12" max="72" value="${aiSettings.bgTol}" data-ctrl="tol" style="width:76px;vertical-align:middle;" /> <b data-ctrl="tol-val">${aiSettings.bgTol}</b></label>
        <label><input type="checkbox" data-ctrl="snap" ${aiSettings.snapPalette ? 'checked' : ''} /> 暖阳色板吸附</label>
        <label><input type="checkbox" data-ctrl="tail" ${aiSettings.hasTail ? 'checked' : ''} /> 启用右侧尾巴(part 9)</label>
        <button type="button" class="mv-chip mv-chip-accent" data-act="load-sample">加载示例三姿态</button>
        <span class="mv-ai-status" style="color:#5c8f46;font-weight:700;"></span>
      </div>
      <div class="mv-brush-mount"></div>
      <details class="mv-prompt-box">
        <summary>展开标准 3 姿态 AI 生图提示词模板（1024×1024 对齐 48×48 逻辑网格，一键复制）</summary>
        <div style="margin-top:7px;display:flex;gap:6px;align-items:center;">
          <input type="text" class="mv-input" data-ctrl="prompt-desc" value="${DEFAULT_PROMPT_DESC}" style="font-size:11.5px;padding:4px 8px;" />
        </div>
        <div class="mv-prompts-list"></div>
      </details>
    `;
    rightPane.appendChild(panel);

    const statusEl = panel.querySelector('.mv-ai-status');
    const brushMount = panel.querySelector('.mv-brush-mount');

    async function reprocessAi() {
      if (!aiRawFiles.front) return;
      try {
        statusEl.style.color = '#7a5844';
        statusEl.textContent = '提取中…';
        aiResult = await importThreePoses(aiRawFiles, {
          bgTol: aiSettings.bgTol,
          snapPalette: aiSettings.snapPalette,
          hasTail: aiSettings.hasTail
        });
        statusEl.style.color = '#4e8736';
        statusEl.textContent = `已提取 ${aiResult.w}×${aiResult.h} (${aiResult.sessions.front.sourceMode})`;
        if (brushEditorHandle) brushEditorHandle.setSessions(aiResult.sessions);
        refreshDropzones();
        updateStatsBadge();
      } catch (err) {
        statusEl.style.color = '#b84242';
        statusEl.textContent = err.message || '提图失败';
      }
    }

    function refreshDropzones() {
      ['front', 'back', 'sit'].forEach((p) => {
        const dz = panel.querySelector(`.mv-dropzone[data-pose="${p}"]`);
        if (!dz) return;
        const sess = aiResult && aiResult.sessions && aiResult.sessions[p];
        const prevImg = dz.querySelector('img');
        if (prevImg) prevImg.remove();
        dz.classList.toggle('loaded', Boolean(aiRawFiles[p]));
        if (sess && aiResult && aiResult.sprites && aiResult.sprites[p]) {
          const im = document.createElement('img');
          im.src = renderSpriteToDataUrl(aiResult.sprites[p], 2, false);
          dz.insertBefore(im, dz.querySelector('.mv-dz-sub'));
          dz.querySelector('.mv-dz-sub').textContent = `${sess.w}×${sess.h} (${sess.sourceMode})`;
        }
      });
    }

    ['front', 'back', 'sit'].forEach((p) => {
      const dz = panel.querySelector(`.mv-dropzone[data-pose="${p}"]`);
      const input = dz.querySelector('input');
      input.addEventListener('change', () => {
        if (input.files && input.files[0]) {
          aiRawFiles[p] = input.files[0];
          reprocessAi();
        }
      });
    });

    const tolInput = panel.querySelector('[data-ctrl="tol"]');
    const tolVal = panel.querySelector('[data-ctrl="tol-val"]');
    tolInput.addEventListener('input', () => {
      aiSettings.bgTol = Number(tolInput.value);
      tolVal.textContent = String(aiSettings.bgTol);
    });
    tolInput.addEventListener('change', () => reprocessAi());

    panel.querySelector('[data-ctrl="snap"]').addEventListener('change', (e) => {
      aiSettings.snapPalette = e.target.checked;
      reprocessAi();
    });
    panel.querySelector('[data-ctrl="tail"]').addEventListener('change', (e) => {
      aiSettings.hasTail = e.target.checked;
      reprocessAi();
    });

    panel.querySelector('[data-act="load-sample"]').addEventListener('click', () => {
      aiRawFiles.front = `${sampleBaseUrl}/clover_front.png`;
      aiRawFiles.back = `${sampleBaseUrl}/clover_back.png`;
      aiRawFiles.sit = `${sampleBaseUrl}/clover_sit.png`;
      reprocessAi();
    });

    brushEditorHandle = createPartBrushEditor(brushMount, aiResult ? aiResult.sessions : null, {
      onChange(recompiled) {
        if (recompiled) {
          aiResult = recompiled;
          updateStatsBadge();
        }
      }
    });
    refreshDropzones();

    // Prompt 复制区
    const descInput = panel.querySelector('[data-ctrl="prompt-desc"]');
    const promptsList = panel.querySelector('.mv-prompts-list');
    function renderPrompts() {
      const pMap = buildAiSpritePrompts(descInput.value);
      promptsList.innerHTML = '';
      [
        ['front', '① 正面站立 front Prompt'],
        ['back',  '② 正背面 back Prompt（请附正面图作参考）'],
        ['sit',   '③ 正面坐姿 sit Prompt（请附正面图作参考）']
      ].forEach(([key, label]) => {
        const wrap = document.createElement('div');
        wrap.innerHTML = `
          <div style="display:flex;justify-content:space-between;align-items:center;margin-top:6px;">
            <b style="font-size:11.5px;">${label}</b>
            <button type="button" class="mv-chip" style="padding:2px 8px;font-size:11px;">复制 Prompt</button>
          </div>
          <pre class="mv-prompt-pre"></pre>
        `;
        wrap.querySelector('pre').textContent = pMap[key];
        const copyBtn = wrap.querySelector('button');
        copyBtn.addEventListener('click', () => {
          if (navigator.clipboard && navigator.clipboard.writeText) {
            navigator.clipboard.writeText(pMap[key]).catch(() => {});
          }
          copyBtn.textContent = '已复制 ✓';
          setTimeout(() => { copyBtn.textContent = '复制 Prompt'; }, 1200);
        });
        promptsList.appendChild(wrap);
      });
    }
    descInput.addEventListener('input', renderPrompts);
    renderPrompts();
    updateStatsBadge();
  }

  // 顶部标签页切换
  backdrop.querySelectorAll('.mv-tab-btn').forEach((b) => {
    b.addEventListener('click', () => {
      activeTab = b.dataset.tab === 'ai_import' ? 'ai_import' : 'preset';
      renderRightPane();
    });
  });

  // 5 动作模式按钮
  const initBuild = getCurrentBuild();
  const previewActor = {
    pose: 'stand',
    facingUp: false,
    gait: 0,
    walkPhase: 0,
    vx: 0,
    z: 0,
    vz: 0,
    landSquash: 0,
    emoteTimer: 0,
    profile: { anim: { idlePhase: 0, tapPhase: 0.6 }, vfx: initBuild.vfx || {} }
  };

  backdrop.querySelectorAll('.mv-anim-btn').forEach((b) => {
    b.addEventListener('click', () => {
      animMode = b.dataset.anim;
      backdrop.querySelectorAll('.mv-anim-btn').forEach((x) => x.classList.toggle('active', x === b));
      if (animMode === 'jump') {
        previewActor.z = 0;
        previewActor.vz = 92;
        previewActor.emoteTimer = 1.25;
      }
    });
  });

  // 60fps 实时弹簧预览动画循环
  let rafId = 0;
  let closed = false;
  let lastTs = performance.now();
  let simTime = 0;
  let jumpCooldown = 0;

  function drawStageBackdrop(ctx, w, h, sitting, t) {
    ctx.clearRect(0, 0, w, h);
    ctx.fillStyle = 'rgba(255, 253, 246, 0.85)';
    const cloudX = ((t * 6) % (w + 60)) - 30;
    ctx.fillRect(Math.round(cloudX), 26, 36, 10);
    ctx.fillRect(Math.round(cloudX) + 8, 20, 20, 8);
    ctx.fillRect(Math.round((cloudX + 140) % (w + 60)) - 30, 42, 28, 8);

    const sway = Math.round(Math.sin(t * 2.2) * 1.2);
    const flowers = [[38, 165, '#fff3b0'], [238, 174, '#ffd1dc'], [66, 205, '#ffffff'], [216, 206, '#ffe27a']];
    for (let i = 0; i < flowers.length; i++) {
      const [fx, fy, fc] = flowers[i];
      ctx.fillStyle = '#538a3b';
      ctx.fillRect(fx, fy, 3, 7);
      ctx.fillStyle = fc;
      ctx.fillRect(fx - 2 + sway, fy - 3, 6, 4);
    }

    if (sitting) {
      const bx = 86;
      const by = 202;
      ctx.fillStyle = '#422a2d';
      ctx.fillRect(bx - 2, by - 2, 96, 18);
      ctx.fillRect(bx + 6, by + 14, 12, 16);
      ctx.fillRect(bx + 74, by + 14, 12, 16);
      ctx.fillStyle = '#c99361';
      ctx.fillRect(bx, by, 92, 6);
      ctx.fillStyle = '#a36e43';
      ctx.fillRect(bx, by + 6, 92, 8);
      ctx.fillStyle = '#7d5030';
      ctx.fillRect(bx + 8, by + 14, 8, 14);
      ctx.fillRect(bx + 76, by + 14, 8, 14);
    }
  }

  function tickPreview(now) {
    if (closed) return;
    const dt = Math.min(0.05, Math.max(0.001, (now - lastTs) / 1000));
    lastTs = now;
    simTime += dt;

    const cur = getCurrentBuild();
    previewActor.profile.vfx = cur.vfx || {};

    if (animMode === 'idle') {
      previewActor.pose = 'stand';
      previewActor.facingUp = false;
      previewActor.gait += (0 - previewActor.gait) * Math.min(1, dt * 10);
      previewActor.vx = 0;
      previewActor.z = 0;
      previewActor.landSquash = Math.max(0, previewActor.landSquash - dt * 5);
      previewActor.emoteTimer = 0;
    } else if (animMode === 'walk') {
      previewActor.pose = 'stand';
      previewActor.facingUp = false;
      previewActor.gait += (1.0 - previewActor.gait) * Math.min(1, dt * 8);
      previewActor.walkPhase += dt * 10.5;
      previewActor.vx = Math.sin(simTime * 1.1) * 60;
      previewActor.z = 0;
      previewActor.landSquash = 0;
      previewActor.emoteTimer = 0;
    } else if (animMode === 'back') {
      previewActor.pose = 'stand';
      previewActor.facingUp = true;
      previewActor.gait += (1.0 - previewActor.gait) * Math.min(1, dt * 8);
      previewActor.walkPhase += dt * 10.5;
      previewActor.vx = 0;
      previewActor.z = 0;
      previewActor.landSquash = 0;
      previewActor.emoteTimer = 0;
    } else if (animMode === 'sit') {
      previewActor.pose = 'sit_chair';
      previewActor.facingUp = false;
      previewActor.gait = 0;
      previewActor.vx = 0;
      previewActor.z = 0;
      previewActor.landSquash = 0;
      previewActor.emoteTimer = 0;
    } else if (animMode === 'jump') {
      previewActor.pose = 'stand';
      previewActor.facingUp = false;
      previewActor.gait = 0.25;
      previewActor.walkPhase += dt * 6;
      previewActor.vx = 0;
      if (previewActor.z > 0 || previewActor.vz > 0) {
        previewActor.z += previewActor.vz * dt;
        previewActor.vz -= 265 * dt;
        if (previewActor.z <= 0) {
          previewActor.z = 0;
          previewActor.vz = 0;
          previewActor.landSquash = 1.0;
          jumpCooldown = 0.55;
        }
      } else {
        previewActor.landSquash = Math.max(0, previewActor.landSquash - dt * 4.5);
        jumpCooldown -= dt;
        if (jumpCooldown <= 0) {
          previewActor.vz = 92;
          previewActor.emoteTimer = 1.25;
        }
      }
      previewActor.emoteTimer = Math.max(0, previewActor.emoteTimer - dt);
    }

    const sitting = previewActor.pose === 'sit_chair';
    drawStageBackdrop(stageCtx, stageCanvas.width, stageCanvas.height, sitting, simTime);

    const spPack = cur.sprites;
    if (spPack) {
      const sp = sitting ? (spPack.sit || spPack.front) : (previewActor.facingUp ? (spPack.back || spPack.front) : spPack.front);
      const blink = ((simTime + 0.5) % 3.6) > 3.45;
      renderArticulatedPreview(stageCtx, sp, previewActor, 140, sitting ? 222 : 230, 4, simTime, blink);
    }

    rafId = requestAnimationFrame(tickPreview);
  }

  renderRightPane();
  updateStatsBadge();
  rafId = requestAnimationFrame(tickPreview);

  let resolvePromise;
  const promise = new Promise((res) => { resolvePromise = res; });

  function closeModal(resultPayload) {
    if (closed) return;
    closed = true;
    cancelAnimationFrame(rafId);
    window.removeEventListener('keydown', onKeyDown);
    if (backdrop.parentNode) backdrop.parentNode.removeChild(backdrop);
    if (resultPayload) {
      if (typeof options.onConfirm === 'function') options.onConfirm(resultPayload);
    } else {
      if (typeof options.onCancel === 'function') options.onCancel();
    }
    resolvePromise(resultPayload || null);
  }

  function onKeyDown(e) {
    if (e.key === 'Escape') closeModal(null);
  }
  window.addEventListener('keydown', onKeyDown);

  backdrop.querySelector('.mv-close-btn').addEventListener('click', () => closeModal(null));
  backdrop.querySelector('[data-act="cancel"]').addEventListener('click', () => closeModal(null));
  backdrop.addEventListener('click', (e) => {
    if (e.target === backdrop) closeModal(null);
  });

  backdrop.querySelector('[data-act="confirm"]').addEventListener('click', () => {
    const cur = getCurrentBuild();
    const safeName = (nameInput.value || residentName || '新伙伴').trim();
    const baseId = (resident && resident.id)
      || (cur.source === 'preset' ? cur.presetId : `custom_${Date.now().toString(36)}`);
    const payload = {
      source: cur.source,
      id: baseId,
      name: safeName,
      shortLabel: safeName.slice(0, 6),
      traits: selectedTraits.slice(0, 2),
      recipe: null,
      presetId: cur.source === 'preset' ? cur.presetId : null,
      hasTail: Boolean(cur.hasTail),
      vfx: cur.vfx,
      sprites: cur.sprites,
      previewDataUrl: cur.previewDataUrl
    };
    closeModal(payload);
  });

  return {
    close: () => closeModal(null),
    getState: () => ({
      activeTab,
      animMode,
      name: nameInput.value,
      traits: selectedTraits.slice(),
      presetId: selectedPresetId,
      build: getCurrentBuild()
    }),
    setTab(tab) {
      activeTab = tab === 'ai_import' ? 'ai_import' : 'preset';
      renderRightPane();
    },
    setAnimMode(modeName) {
      animMode = modeName;
      backdrop.querySelectorAll('.mv-anim-btn').forEach((x) => x.classList.toggle('active', x.dataset.anim === modeName));
      if (modeName === 'jump') {
        previewActor.z = 0;
        previewActor.vz = 92;
        previewActor.emoteTimer = 1.25;
      }
    },
    promise
  };
}

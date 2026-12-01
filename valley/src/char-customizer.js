// Mai Valley · P7 分层像素捏人 (PaperDollBuilder) & P8 浏览器端实验性 AI 三姿态提图导入器 (AiSpriteImporter)
// + 绘本手账风角色工坊弹窗 (openCharacterAtelierModal)
//
// 严格遵循 Mai Valley 角色美术不变量：
// - 逻辑高度固定 46px（鞋底最后一行对齐 row 45），宽度 32..42px，1.5 头身 Q 版比例
// - 坚决不做水平镜像翻转，鼓励单侧不对称配饰与右侧 part 9 尾巴/飘带
// - 暖深褐描边 #422a2d（严禁纯黑 #000000），2~3 阶清晰赛璐珞色块 + 瞳孔纯白高光 + 暖颊腮红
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
// 2. P7 分层像素纸娃娃目录 (PAPER_DOLL_OPTIONS)
// 严格对齐 02-初版需求清单 §4.1：
// 肤色 4、发型 10 × 发色 8、眼型 6 × 瞳色 8、头饰 10、上衣 10、下装 8、鞋 6、配饰 8
// ============================================================================

export const PAPER_DOLL_OPTIONS = {
  skinTones: [
    { id: 'porcelain', name: '奶白瓷肌', hi: '#fff6ee', base: '#ffede0', shade: '#f3cbb8', blush: '#ffb8b5', mouth: '#cc6f6f', line: '#9c5a5a' },
    { id: 'peach',     name: '暖桃奶油', hi: '#fff2e5', base: '#ffe4cf', shade: '#f3be9e', blush: '#ffb2a5', mouth: '#c66863', line: '#96544f' },
    { id: 'honey',     name: '蜂蜜暖肤', hi: '#fbe0c4', base: '#f0c6a2', shade: '#d69d76', blush: '#eb9484', mouth: '#b35c55', line: '#86493f' },
    { id: 'caramel',   name: '焦糖小麦', hi: '#e6be98', base: '#d49f77', shade: '#b07855', blush: '#d67e72', mouth: '#964945', line: '#6e3b34' }
  ],

  hairstyles: [
    { id: 'fluffy_bob',    name: '蓬松波波' },
    { id: 'long_waves',    name: '海浪长卷' },
    { id: 'twin_tails',    name: '元气双马尾' },
    { id: 'side_braid',    name: '侧编麻花辫' },
    { id: 'high_bun',      name: '软萌丸子头' },
    { id: 'short_pixie',   name: '精灵短发' },
    { id: 'hime_cut',      name: '公主切直发' },
    { id: 'low_ponytail',  name: '温柔低马尾' },
    { id: 'twin_buns',     name: '双丸子包头' },
    { id: 'wavy_wolf',     name: '微卷狼尾' }
  ],

  hairColors: [
    { id: 'apricot',      name: '杏橘奶糖', hi: '#ffd099', base: '#f9a263', shade: '#de724b', deep: '#b45a3c', out: '#5a322d' },
    { id: 'chestnut',     name: '暖栗可可', hi: '#cc8a64', base: '#9e5c42', shade: '#7d4332', deep: '#5e3129', out: '#422a2d' },
    { id: 'moss_olive',   name: '森绿苔藓', hi: '#b1c276', base: '#819652', shade: '#5f733d', deep: '#465430', out: '#3d332d' },
    { id: 'ocean_blue',   name: '鲸海雾蓝', hi: '#9de0fa', base: '#62a2d9', shade: '#467ab3', deep: '#355687', out: '#383754' },
    { id: 'honey_blonde', name: '蜂蜜麦金', hi: '#fff0ad', base: '#f0c869', shade: '#cf9b42', deep: '#a1712e', out: '#573c2a' },
    { id: 'sakura_pink',  name: '樱粉草莓', hi: '#ffdbe5', base: '#f2a2b8', shade: '#d47493', deep: '#a65070', out: '#57303f' },
    { id: 'lavender',     name: '熏衣草紫', hi: '#e4d3f7', base: '#b690db', shade: '#8d68b5', deep: '#684a8c', out: '#453257' },
    { id: 'midnight_ink', name: '星夜黛墨', hi: '#827da3', base: '#5a5475', shade: '#453f5c', deep: '#352f47', out: '#3a2c3c' }
  ],

  eyeStyles: [
    { id: 'bright_round', name: '明亮圆瞳' },
    { id: 'gentle_droop', name: '温柔垂眼' },
    { id: 'cat_wink',     name: '元气猫眼' },
    { id: 'sparkle_star', name: '星星亮瞳' },
    { id: 'sleepy_half',  name: '慵懒半眯' },
    { id: 'happy_smile',  name: '笑眯弯眼' }
  ],

  eyeColors: [
    { id: 'sky_blue',     name: '晴空海蓝', deep: '#2f5cb0', mid: '#3faeed', bright: '#a6e5ff' },
    { id: 'amber_gold',   name: '琥珀蜜金', deep: '#9e5c1f', mid: '#e09a2b', bright: '#ffe38c' },
    { id: 'amethyst',     name: '紫晶星夜', deep: '#5c3c8c', mid: '#986fd1', bright: '#e2c7ff' },
    { id: 'emerald_leaf', name: '四叶翠绿', deep: '#2f7041', mid: '#56b563', bright: '#b8f2a2' },
    { id: 'berry_rose',   name: '莓果蔷薇', deep: '#8f304c', mid: '#db6384', bright: '#ffc2d1' },
    { id: 'chestnut_tea', name: '焦糖红茶', deep: '#5e3429', mid: '#9c5b43', bright: '#e6b18a' },
    { id: 'teal_mint',    name: '薄荷湖青', deep: '#286c70', mid: '#4eb3ad', bright: '#b5f2eb' },
    { id: 'sunset_coral', name: '日落珊瑚', deep: '#9e3e38', mid: '#eb785e', bright: '#ffccb0' }
  ],

  headwear: [
    { id: 'none',          name: '无头饰' },
    { id: 'beret_clover',  name: '四叶草贝雷帽' },
    { id: 'maid_frill',    name: '蕾丝发带' },
    { id: 'straw_sunhat',  name: '夏日草帽' },
    { id: 'witch_pointed', name: '小巫师尖帽' },
    { id: 'cat_ears',      name: '毛绒猫耳箍' },
    { id: 'flower_crown',  name: '野花花环' },
    { id: 'knit_beanie',   name: '绒球毛线帽' },
    { id: 'sailor_cap',    name: '海风水手帽' },
    { id: 'mushroom_cap',  name: '童话蘑菇帽' }
  ],

  tops: [
    { id: 'plaid_cardigan',  name: '格纹针织开衫', swatch: '#c9a67d' },
    { id: 'maid_blouse',     name: '蝴蝶结蓬袖衫', swatch: '#3d476e' },
    { id: 'forest_coat',     name: '森系风衣外套', swatch: '#7e8c5b' },
    { id: 'sailor_middy',    name: '学院水手服',   swatch: '#4c76b3' },
    { id: 'knit_sweater',    name: '暖阳绞花毛衣', swatch: '#f2b879' },
    { id: 'berry_hoodie',    name: '莓果连帽卫衣', swatch: '#d96e7a' },
    { id: 'pinafore_blouse', name: '田园围裙衬衫', swatch: '#739e68' },
    { id: 'denim_jacket',    name: '牛仔短夹克',   swatch: '#638ab8' },
    { id: 'tea_capelet',     name: '红茶斗篷披肩', swatch: '#a36449' },
    { id: 'star_vest',       name: '星夜背心衬衫', swatch: '#6d578f' }
  ],

  bottoms: [
    { id: 'pleated_russet',    name: '百褶酒红裙', swatch: '#993e44' },
    { id: 'frill_apron_skirt', name: '蕾丝围裙裙', swatch: '#394369' },
    { id: 'denim_shorts',      name: '牛仔短裤',   swatch: '#577ba6' },
    { id: 'long_linen_skirt',  name: '亚麻长裙',   swatch: '#d9ccb2' },
    { id: 'overalls_short',    name: '蜂蜜背带裤', swatch: '#c48a47' },
    { id: 'bloomers_puff',     name: '南瓜灯笼裤', swatch: '#f0e2ce' },
    { id: 'checkered_skirt',   name: '格纹茶裙',   swatch: '#6a8f5e' },
    { id: 'tailored_trousers', name: '灯芯绒长裤', swatch: '#6e5846' }
  ],

  footwear: [
    { id: 'mary_janes',        name: '玛丽珍圆头鞋', swatch: '#8f5232' },
    { id: 'lace_boots',        name: '暖棕系带短靴', swatch: '#6e4432' },
    { id: 'navy_ribbon_shoes', name: '深蓝蝴蝶结鞋', swatch: '#3d4c78' },
    { id: 'canvas_sneakers',   name: '奶油帆布鞋',   swatch: '#f0e6d5' },
    { id: 'rain_boots',        name: '柠檬小雨靴',   swatch: '#f0c44d' },
    { id: 'cozy_slippers',     name: '毛绒兔耳拖鞋', swatch: '#f2b8c6' }
  ],

  accessories: [
    { id: 'none',                   name: '无额外配饰',   hasTail: false },
    { id: 'whale_tail',             name: '小蓝鲸摆尾',   hasTail: true  },
    { id: 'cat_tail',               name: '绒毛猫尾巴',   hasTail: true  },
    { id: 'back_ribbon',            name: '飘逸侧丝带',   hasTail: true  },
    { id: 'crossbody_satchel',      name: '斜挎邮差小包', hasTail: false },
    { id: 'plush_scarf',            name: '暖绒围巾',     hasTail: false },
    { id: 'round_glasses',          name: '复古圆框眼镜', hasTail: false },
    { id: 'clover_badge_and_cheek', name: '四叶草贴徽章', hasTail: false }
  ],

  traits: CHAR_PERSONALITY_TRAITS,
  partMeta: PART_META
};

const DEFAULT_RECIPE = {
  skinTone: 'peach',
  hairstyle: 'fluffy_bob',
  hairColor: 'apricot',
  eyeStyle: 'bright_round',
  eyeColor: 'sky_blue',
  headwear: 'beret_clover',
  top: 'plaid_cardigan',
  bottom: 'pleated_russet',
  footwear: 'mary_janes',
  accessory: 'clover_badge_and_cheek'
};

function findOpt(list, id) {
  for (let i = 0; i < list.length; i++) {
    if (list[i].id === id) return list[i];
  }
  return list[0];
}

export function normalizePaperDollRecipe(raw) {
  const src = raw || {};
  return {
    skinTone: findOpt(PAPER_DOLL_OPTIONS.skinTones, src.skinTone || DEFAULT_RECIPE.skinTone).id,
    hairstyle: findOpt(PAPER_DOLL_OPTIONS.hairstyles, src.hairstyle || DEFAULT_RECIPE.hairstyle).id,
    hairColor: findOpt(PAPER_DOLL_OPTIONS.hairColors, src.hairColor || DEFAULT_RECIPE.hairColor).id,
    eyeStyle: findOpt(PAPER_DOLL_OPTIONS.eyeStyles, src.eyeStyle || DEFAULT_RECIPE.eyeStyle).id,
    eyeColor: findOpt(PAPER_DOLL_OPTIONS.eyeColors, src.eyeColor || DEFAULT_RECIPE.eyeColor).id,
    headwear: findOpt(PAPER_DOLL_OPTIONS.headwear, src.headwear || DEFAULT_RECIPE.headwear).id,
    top: findOpt(PAPER_DOLL_OPTIONS.tops, src.top || DEFAULT_RECIPE.top).id,
    bottom: findOpt(PAPER_DOLL_OPTIONS.bottoms, src.bottom || DEFAULT_RECIPE.bottom).id,
    footwear: findOpt(PAPER_DOLL_OPTIONS.footwear, src.footwear || DEFAULT_RECIPE.footwear).id,
    accessory: findOpt(PAPER_DOLL_OPTIONS.accessories, src.accessory || DEFAULT_RECIPE.accessory).id
  };
}

function makePrng(seed) {
  let s = 0;
  if (typeof seed === 'number' && Number.isFinite(seed)) {
    s = (seed >>> 0) || 0x9e3779b9;
  } else if (typeof seed === 'string' && seed.length > 0) {
    s = 2166136261 >>> 0;
    for (let i = 0; i < seed.length; i++) {
      s ^= seed.charCodeAt(i);
      s = Math.imul(s, 16777619) >>> 0;
    }
  } else {
    s = ((Date.now() ^ Math.floor(Math.random() * 0xffffffff)) >>> 0) || 1337;
  }
  return function next() {
    s = (s + 0x6d2b79f5) >>> 0;
    let t = Math.imul(s ^ (s >>> 15), 1 | s);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

export function randomPaperDollRecipe(seed) {
  const rnd = makePrng(seed);
  const pick = (arr) => arr[Math.floor(rnd() * arr.length)].id;
  return normalizePaperDollRecipe({
    skinTone: pick(PAPER_DOLL_OPTIONS.skinTones),
    hairstyle: pick(PAPER_DOLL_OPTIONS.hairstyles),
    hairColor: pick(PAPER_DOLL_OPTIONS.hairColors),
    eyeStyle: pick(PAPER_DOLL_OPTIONS.eyeStyles),
    eyeColor: pick(PAPER_DOLL_OPTIONS.eyeColors),
    headwear: pick(PAPER_DOLL_OPTIONS.headwear),
    top: pick(PAPER_DOLL_OPTIONS.tops),
    bottom: pick(PAPER_DOLL_OPTIONS.bottoms),
    footwear: pick(PAPER_DOLL_OPTIONS.footwear),
    accessory: pick(PAPER_DOLL_OPTIONS.accessories)
  });
}

// ============================================================================
// 3. 像素画布缓冲区与分层绘制原语 (PixelGrid)
// 内部工作画布 42x46，人物躯干对称轴位于 c=18 / c=19 (L=18, R=19)
// ============================================================================

const WORK_W = 42;
const WORK_H = 46;
const L_AX = 18;
const R_AX = 19;

class PixelGrid {
  constructor(w = WORK_W, h = WORK_H) {
    this.w = w;
    this.h = h;
    this.col = new Array(w * h).fill(null);
    this.part = new Uint8Array(w * h);
  }

  clone() {
    const g = new PixelGrid(this.w, this.h);
    g.col = this.col.slice();
    g.part.set(this.part);
    return g;
  }

  inBounds(r, c) {
    return r >= 0 && r < this.h && c >= 0 && c < this.w;
  }

  get(r, c) {
    if (!this.inBounds(r, c)) return null;
    return this.col[r * this.w + c];
  }

  getPart(r, c) {
    if (!this.inBounds(r, c)) return 0;
    return this.part[r * this.w + c];
  }

  px(r, c, hex, partId = 0) {
    const ri = Math.round(r);
    const ci = Math.round(c);
    if (!this.inBounds(ri, ci)) return;
    const idx = ri * this.w + ci;
    if (hex === null) {
      this.col[idx] = null;
      this.part[idx] = 0;
    } else {
      this.col[idx] = sanitizeNoPureBlackHex(hex);
      this.part[idx] = partId;
    }
  }

  hline(r, c0, c1, hex, partId = 0) {
    const a = Math.min(c0, c1);
    const b = Math.max(c0, c1);
    for (let c = a; c <= b; c++) this.px(r, c, hex, partId);
  }

  vline(c, r0, r1, hex, partId = 0) {
    const a = Math.min(r0, r1);
    const b = Math.max(r0, r1);
    for (let r = a; r <= b; r++) this.px(r, c, hex, partId);
  }

  rect(r0, c0, w, h, hex, partId = 0) {
    for (let r = r0; r < r0 + h; r++) {
      for (let c = c0; c < c0 + w; c++) {
        this.px(r, c, hex, partId);
      }
    }
  }

  // 对称绘制：距对称轴 (L=18, R=19) 距离 d
  sym(r, d, hex, partL = 0, partR = partL) {
    this.px(r, L_AX - d, hex, partL);
    this.px(r, R_AX + d, hex, partR);
  }

  // 对称水平段：从 d0..d1
  symSpan(r, d0, d1, hex, partL = 0, partR = partL) {
    for (let d = d0; d <= d1; d++) this.sym(r, d, hex, partL, partR);
  }

  // 按 ASCII 位图绘制局部精修像素，支持每字符映射颜色与部位
  stamp(r0, c0, rows, map, defaultPart = 0, partFn = null) {
    for (let dr = 0; dr < rows.length; dr++) {
      const line = rows[dr];
      for (let dc = 0; dc < line.length; dc++) {
        const ch = line[dc];
        if (ch === '.' || ch === ' ') continue;
        const hex = map[ch];
        if (!hex) continue;
        const r = r0 + dr;
        const c = c0 + dc;
        const pid = partFn ? partFn(r, c, ch, defaultPart) : defaultPart;
        this.px(r, c, hex, pid);
      }
    }
  }

  // 在给定局部块外围补 1px 暖褐描边（仅填充空白像素）
  outlineRegion(rMin, rMax, cMin, cMax, outlineHex, partIdFn) {
    const toAdd = [];
    for (let r = Math.max(0, rMin); r <= Math.min(this.h - 1, rMax); r++) {
      for (let c = Math.max(0, cMin); c <= Math.min(this.w - 1, cMax); c++) {
        if (this.get(r, c) !== null) continue;
        const dirs = [[-1, 0], [1, 0], [0, -1], [0, 1]];
        for (let k = 0; k < 4; k++) {
          const nr = r + dirs[k][0];
          const nc = c + dirs[k][1];
          if (this.get(nr, nc) !== null) {
            const p = partIdFn ? partIdFn(r, c, this.getPart(nr, nc)) : this.getPart(nr, nc);
            toAdd.push([r, c, p]);
            break;
          }
        }
      }
    }
    for (let i = 0; i < toAdd.length; i++) {
      this.px(toAdd[i][0], toAdd[i][1], outlineHex, toAdd[i][2]);
    }
  }
}

// ============================================================================
// 4. 分层像素纸娃娃各部位绘制模块（正面 / 背面 / 坐姿 + 眨眼）
// ============================================================================

// --- 4.1 尾部/侧飘带 (part 9) 底层绘制 ---
function drawAccessoryBehind(g, acc, pose, hairCol) {
  if (acc.id === 'whale_tail') {
    const map = {
      O: '#363b5c',
      D: '#446ca6',
      B: '#5da6de',
      H: '#9be0fa',
      W: '#dff6ff'
    };
    const rBase = pose === 'sit' ? 35 : 35;
    const rows = [
      '............OO..',
      '..........OOBHO.',
      '.........OBBHWO.',
      'O.......OBBHBDO.',
      'OO.....OBBHBDDO.',
      'OBO...OBBHBDDDO.',
      'OBBO.OBBHBDDDO..',
      '.OBBOBBHBDDDO...',
      '..OBBBBDDDDO....',
      '...OOBBBWWO.....',
      '.....OOOOO......'
    ];
    g.stamp(rBase, 25, rows, map, 9);
  } else if (acc.id === 'cat_tail') {
    const map = {
      O: OUTLINE_HEX,
      D: hairCol.deep,
      S: hairCol.shade,
      B: hairCol.base,
      H: hairCol.hi
    };
    const rows = [
      '..........OOO..',
      '.........OHBHO.',
      '........OHBSSO.',
      '........OBSSO..',
      '........OBSO...',
      '.......OHBSO...',
      'O.....OHBSO....',
      'OO...OHBSO.....',
      'OBO.OHBSO......',
      '.OBBBSSO.......',
      '..OOOOO........'
    ];
    g.stamp(33, 25, rows, map, 9);
  } else if (acc.id === 'back_ribbon') {
    const map = {
      O: OUTLINE_HEX,
      D: '#9e3e58',
      B: '#e36b88',
      H: '#ffadc0'
    };
    const rows = [
      '..OOO.........',
      '.OHBBO........',
      'OHBBDBO.......',
      '.OOBBBBO......',
      '...OBBBBO.....',
      '....OBBBBO....',
      '.....OBBBHO...',
      '......OBBBHO..',
      '.......OBBBO..',
      '........OB.O..',
      '........O.....'
    ];
    g.stamp(33, 25, rows, map, 9);
  }
}

// --- 4.2 后层长发/双马尾/双丸子（位于身体与头部后方） ---
function drawBackHairLayer(g, styleId, hc, pose) {
  const O = hc.out || OUTLINE_HEX;
  const partSide = (c) => (c <= 10 ? 2 : (c >= 27 ? 3 : 0));

  if (styleId === 'long_waves') {
    // 海浪长卷发：波浪垂至 row 39，左右外摆入 part 2/3
    for (let r = 14; r <= 39; r++) {
      const wave = Math.round(Math.sin((r - 14) * 0.45) * 1.4);
      const halfW = r < 24 ? 13 : (r < 34 ? 14 + wave : 13 - (r - 34) * 0.5 + wave);
      const cL = Math.max(2, Math.round(L_AX - halfW));
      const cR = Math.min(WORK_W - 3, Math.round(R_AX + halfW));
      for (let c = cL; c <= cR; c++) {
        const edge = (c === cL || c === cR || r === 39);
        const isTip = r >= 35;
        let col = hc.base;
        if (edge) col = O;
        else if (isTip) col = ((c + r) % 3 === 0) ? hc.hi : hc.shade;
        else if (c < cL + 2 || c > cR - 2) col = hc.shade;
        else col = hc.deep;
        // 底部波浪分叉缺口
        if (r >= 37 && (c === cL + 2 || c === cR - 2 || c === L_AX || c === R_AX)) continue;
        g.px(r, c, col, partSide(c));
      }
    }
  } else if (styleId === 'twin_tails') {
    // 两侧低垂/中位元气双马尾（完全属于 part 2 & part 3，走路摇曳！）
    const drawTail = (side) => {
      const pid = side < 0 ? 2 : 3;
      const baseC = side < 0 ? 6 : 31;
      for (let r = 14; r <= 37; r++) {
        const t = (r - 14) / 23;
        const flare = Math.round(Math.sin(t * Math.PI) * 3.2);
        const cx = baseC + side * Math.round(t * 2.4);
        const hw = Math.max(1, Math.round(1.6 + flare * 0.55));
        for (let dc = -hw; dc <= hw; dc++) {
          const c = cx + dc;
          const isEdge = (dc === -hw || dc === hw || r === 14 || r === 37);
          let col = hc.base;
          if (isEdge) col = O;
          else if (r <= 19 && dc === (side < 0 ? -hw + 1 : -hw + 1)) col = hc.hi;
          else if (dc === hw || r >= 33) col = hc.shade;
          if (r >= 35 && dc === 0) continue;
          g.px(r, c, col, pid);
        }
      }
      // 精致发圈蝴蝶结
      const tieC = side < 0 ? 7 : 30;
      g.rect(14, tieC - 1, 3, 2, '#e36b88', pid);
      g.px(14, tieC, '#ffadc0', pid);
    };
    drawTail(-1);
    drawTail(1);
  } else if (styleId === 'side_braid') {
    // 右侧（非对称！）长麻花辫，落到右胸/右肩旁（part 3）
    for (let r = 18; r <= 39; r++) {
      const k = (r - 18) % 4;
      const cx = 29 + (k < 2 ? 0 : 1);
      const hw = r >= 37 ? 1 : 2;
      for (let dc = -hw; dc <= hw; dc++) {
        const c = cx + dc;
        const isEdge = (dc === -hw || dc === hw || r === 39);
        let col = hc.base;
        if (isEdge) col = O;
        else if ((r + dc) % 3 === 0) col = hc.hi;
        else if ((r - dc) % 3 === 0) col = hc.shade;
        g.px(r, c, col, 3);
      }
    }
    // 辫尾丝带结
    g.hline(36, 28, 31, '#e87670', 3);
    g.px(36, 29, '#ffd6c7', 3);
  } else if (styleId === 'high_bun') {
    // 头顶饱满丸子头（part 1 跟随轻压或 part 0，此处用 part 0 贴合头顶）
    const bunRows = [
      '...OOOOOO...',
      '..OHHHBBBO..',
      '.OHHBBBBSSO.',
      '.OHBBBBSSSO.',
      '..OOBBBSSO..',
      '...OOOOOO...'
    ];
    g.stamp(1, 13, bunRows, { O, H: hc.hi, B: hc.base, S: hc.shade }, 0);
    // 丸子底座丝带
    g.hline(6, 15, 22, '#e87a70', 0);
    g.hline(6, 17, 19, '#ffd0bf', 0);
  } else if (styleId === 'twin_buns') {
    const bun = [
      '..OOOO..',
      '.OHHBBO.',
      'OHBBBSSO',
      'OBBBSSSO',
      '.OOBBSO.',
      '..OOOO..'
    ];
    g.stamp(2, 5, bun, { O, H: hc.hi, B: hc.base, S: hc.shade }, 2);
    g.stamp(2, 24, bun, { O, H: hc.hi, B: hc.base, S: hc.shade }, 3);
    // 可爱小飘带
    g.vline(6, 7, 10, '#f28599', 2);
    g.vline(31, 7, 10, '#f28599', 3);
  } else if (styleId === 'hime_cut') {
    // 柔顺黑长直/彩长直后发幕（齐平垂至 row 38）
    for (let r = 16; r <= 38; r++) {
      const cL = 7;
      const cR = 30;
      for (let c = cL; c <= cR; c++) {
        const edge = (c === cL || c === cR || r === 38);
        let col = hc.deep;
        if (edge) col = O;
        else if (c <= 9 || c >= 28) col = hc.shade;
        g.px(r, c, col, partSide(c));
      }
    }
  } else if (styleId === 'low_ponytail') {
    // 背面/侧边可见的温柔低马尾
    if (pose === 'back') {
      for (let r = 24; r <= 38; r++) {
        const hw = r <= 27 ? 2 : (r <= 34 ? 4 : 3);
        for (let dc = -hw; dc <= hw; dc++) {
          const c = (dc < 0 ? L_AX + 1 + dc : R_AX - 1 + dc);
          const edge = (dc === -hw || dc === hw || r === 38);
          let col = hc.base;
          if (edge) col = O;
          else if (dc === -hw + 1 && r < 34) col = hc.hi;
          else if (dc >= hw - 1 || r >= 35) col = hc.shade;
          g.px(r, c, col, 0);
        }
      }
      g.hline(25, 16, 21, '#e87a70', 0);
      g.hline(25, 18, 19, '#ffd0bf', 0);
    } else {
      // 正面右颈旁露出一束温柔低马尾
      for (let r = 27; r <= 36; r++) {
        const cx = 27 + (r > 32 ? 1 : 0);
        g.px(r, cx - 1, O, 3);
        g.px(r, cx, r < 31 ? hc.base : hc.shade, 3);
        g.px(r, cx + 1, r < 33 ? hc.hi : hc.base, 3);
        g.px(r, cx + 2, O, 3);
      }
    }
  }
}

// --- 4.3 鞋袜与圆头短靴 (part 7 左脚, part 8 右脚, 鞋底严格对齐 row 45!) ---
function drawFootwear(g, fwId, skin, pose) {
  const O = OUTLINE_HEX;
  const palettes = {
    mary_janes:        { sock: '#ffffff', sockSh: '#dedbe0', hi: '#bf7845', base: '#8c4e2b', sh: '#663621', strap: '#592d1e' },
    lace_boots:        { sock: '#f5efe4', sockSh: '#d4c9bc', hi: '#a36e4d', base: '#784a33', sh: '#573425', strap: '#ebd0a0' },
    navy_ribbon_shoes: { sock: '#ffffff', sockSh: '#d6dce6', hi: '#607bb5', base: '#3d4f80', sh: '#2d375c', strap: '#9be0fa' },
    canvas_sneakers:   { sock: '#fff8ee', sockSh: '#ded5c8', hi: '#ffffff', base: '#ebe0ce', sh: '#c9bba5', strap: '#d96b6b' },
    rain_boots:        { sock: '#fff8ee', sockSh: '#e0d6c8', hi: '#ffea94', base: '#f0c048', sh: '#c7922e', strap: '#ffffff' },
    cozy_slippers:     { sock: '#fff2e5', sockSh: '#e8d4c5', hi: '#ffe3eb', base: '#f2b3c4', sh: '#cf8299', strap: '#ffffff' }
  };
  const p = palettes[fwId] || palettes.mary_janes;

  const drawOneBoot = (cStart, partId, isLeft) => {
    if (pose === 'sit') {
      // 坐姿：小脚并拢向前微翘，露出一截白袜与圆嘟嘟鞋尖，鞋底对齐 row 45
      g.px(41, cStart, O, partId);
      g.hline(41, cStart + 1, cStart + 2, p.sock, partId);
      g.px(41, cStart + 3, p.sockSh, partId);
      g.px(41, cStart + 4, O, partId);

      g.px(42, cStart, O, partId);
      g.px(42, cStart + 1, p.hi, partId);
      g.px(42, cStart + 2, p.hi, partId);
      g.px(42, cStart + 3, p.strap, partId);
      g.px(42, cStart + 4, O, partId);

      g.px(43, cStart, O, partId);
      g.px(43, cStart + 1, p.hi, partId);
      g.px(43, cStart + 2, p.base, partId);
      g.px(43, cStart + 3, p.sh, partId);
      g.px(43, cStart + 4, O, partId);

      g.px(44, cStart, O, partId);
      g.px(44, cStart + 1, p.base, partId);
      g.px(44, cStart + 2, p.base, partId);
      g.px(44, cStart + 3, p.sh, partId);
      g.px(44, cStart + 4, O, partId);

      g.hline(45, cStart + 1, cStart + 3, O, partId);
      return;
    }

    // 站姿 & 背面：row 41 袜口，row 42..44 3阶赛璐珞短靴，row 45 鞋底描边
    const isTall = (fwId === 'rain_boots' || fwId === 'lace_boots');
    g.px(41, cStart, O, partId);
    if (isTall) {
      g.px(41, cStart + 1, p.hi, partId);
      g.px(41, cStart + 2, p.base, partId);
      g.px(41, cStart + 3, p.sh, partId);
    } else {
      g.px(41, cStart + 1, p.sock, partId);
      g.px(41, cStart + 2, p.sock, partId);
      g.px(41, cStart + 3, p.sockSh, partId);
    }
    g.px(41, cStart + 4, O, partId);

    g.px(42, cStart, O, partId);
    if (fwId === 'mary_janes' || fwId === 'navy_ribbon_shoes') {
      g.px(42, cStart + 1, p.sock, partId);
      g.px(42, cStart + 2, p.strap, partId);
      g.px(42, cStart + 3, p.sockSh, partId);
    } else {
      g.px(42, cStart + 1, p.hi, partId);
      g.px(42, cStart + 2, pose === 'back' ? p.base : p.strap, partId);
      g.px(42, cStart + 3, p.sh, partId);
    }
    g.px(42, cStart + 4, O, partId);

    g.px(43, cStart, O, partId);
    g.px(43, cStart + 1, p.hi, partId);
    g.px(43, cStart + 2, p.base, partId);
    g.px(43, cStart + 3, p.sh, partId);
    g.px(43, cStart + 4, O, partId);

    g.px(44, cStart, O, partId);
    g.px(44, cStart + 1, isLeft ? p.hi : p.base, partId);
    g.px(44, cStart + 2, p.base, partId);
    g.px(44, cStart + 3, p.sh, partId);
    g.px(44, cStart + 4, O, partId);

    g.hline(45, cStart + 1, cStart + 3, O, partId);
  };

  if (pose === 'sit') {
    // 坐姿两只小脚向中间微微并拢
    drawOneBoot(14, 7, true);
    drawOneBoot(19, 8, false);
  } else {
    drawOneBoot(13, 7, true);
    drawOneBoot(20, 8, false);
  }
}

// --- 4.4 下装 (part 4, row 35..40 站姿 / row 35..42 坐姿温柔垂覆膝盖) ---
function drawBottoms(g, bottomId, pose) {
  const O = OUTLINE_HEX;
  const isSit = (pose === 'sit');
  const rStart = 35;
  const rEnd = isSit ? 42 : 40;

  const palettes = {
    pleated_russet:    { hi: '#bf565c', base: '#94353c', sh: '#6e232a', acc: '#4f181e', trim: '#e6c8b5' },
    frill_apron_skirt: { hi: '#546394', base: '#3b4670', sh: '#2a3152', acc: '#ffffff', trim: '#dedbe6' },
    denim_shorts:      { hi: '#7da3cc', base: '#577ba6', sh: '#3e5a80', acc: '#e0b86e', trim: '#a6c4e6' },
    long_linen_skirt:  { hi: '#f2e8d5', base: '#dfd1b8', sh: '#bfb095', acc: '#94a878', trim: '#ffffff' },
    overalls_short:    { hi: '#e0aa63', base: '#bd8342', sh: '#915f2d', acc: '#f5d27a', trim: '#784c23' },
    bloomers_puff:     { hi: '#fff8ee', base: '#f0e3cf', sh: '#d1bfa6', acc: '#e698a6', trim: '#ffffff' },
    checkered_skirt:   { hi: '#8ab078', base: '#658a58', sh: '#4a6941', acc: '#d9c58c', trim: '#405436' },
    tailored_trousers: { hi: '#947862', base: '#735b49', sh: '#544034', acc: '#c9a67d', trim: '#422f26' }
  };
  const p = palettes[bottomId] || palettes.pleated_russet;
  const isPants = (bottomId === 'denim_shorts' || bottomId === 'overalls_short' || bottomId === 'tailored_trousers');

  for (let r = rStart; r <= rEnd; r++) {
    const t = (r - rStart) / Math.max(1, rEnd - rStart);
    const flare = isSit
      ? Math.round(Math.sin(t * Math.PI * 0.72) * 3.8)
      : (isPants ? Math.round(t * 0.8) : Math.round(t * 2.5));
    const cL = 12 - flare;
    const cR = 25 + flare;

    for (let c = cL; c <= cR; c++) {
      // 坐姿底部中央留出两只小脚露出的弧口
      if (isSit && r >= 41 && c >= 15 && c <= 22) continue;
      // 裤装站姿底部中央分腿口
      if (isPants && !isSit && r >= 39 && (c === L_AX || c === R_AX)) {
        if (r === 39) g.px(r, c, O, 4);
        continue;
      }
      const isEdge = (c === cL || c === cR || r === rEnd || (isSit && r === 40 && c >= 15 && c <= 22));
      if (isEdge) {
        g.px(r, c, O, 4);
        continue;
      }
      let col = p.base;
      if (bottomId === 'pleated_russet') {
        const pleat = ((c - cL) % 3 === 0);
        col = pleat ? p.sh : (c < L_AX ? p.hi : p.base);
        if (r === rEnd - 1) col = pleat ? p.acc : p.sh;
      } else if (bottomId === 'frill_apron_skirt') {
        const inApron = (pose !== 'back' && c >= 14 && c <= 23 && r <= rEnd - 1);
        if (inApron) {
          col = (r === rEnd - 1 || c === 14 || c === 23) ? p.trim : p.acc;
        } else {
          col = (r === rEnd - 1 && (c % 2 === 0)) ? p.acc : (c < L_AX ? p.hi : (c > 23 ? p.sh : p.base));
        }
      } else if (bottomId === 'checkered_skirt') {
        const gx = (c % 3 === 0);
        const gy = (r % 2 === 0);
        col = (gx && gy) ? p.acc : ((gx || gy) ? p.sh : (c < L_AX ? p.hi : p.base));
      } else if (bottomId === 'bloomers_puff') {
        col = (r === rEnd - 1) ? p.sh : (c < L_AX ? p.hi : p.base);
        if (r === rEnd - 1 && (c === cL + 2 || c === cR - 2)) col = p.acc;
      } else if (bottomId === 'overalls_short') {
        col = (c < L_AX ? p.hi : (c > 22 ? p.sh : p.base));
        if (r === rStart && (c === 15 || c === 22)) col = p.acc;
      } else {
        col = c < 16 ? p.hi : (c > 22 ? p.sh : p.base);
        if (r === rEnd - 1) col = p.sh;
      }
      g.px(r, c, col, 4);
    }
  }
  if (bottomId === 'long_linen_skirt' && !isSit) {
    g.hline(40, 11, 26, p.trim, 4);
    g.px(40, 10, O, 4);
    g.px(40, 27, O, 4);
    g.hline(41, 11, 26, O, 4);
  }
}

// --- 4.5 上衣与双臂 (躯干 part 4, 左臂 part 5, 右臂 part 6, 肩袖无缝贴合!) ---
function drawTopAndArms(g, topId, skin, pose) {
  const O = OUTLINE_HEX;
  const palettes = {
    plaid_cardigan:  { hi: '#e3c79e', base: '#c7a277', sh: '#9e7754', inner: '#f7f3eb', innerSh: '#d9d4cb', accent: '#c9535a', sleeve: '#c7a277', sleeveHi: '#e3c79e', sleeveSh: '#9e7754' },
    maid_blouse:     { hi: '#5a6899', base: '#3c4873', sh: '#2b3354', inner: '#ffffff', innerSh: '#d8dde8', accent: '#2f3757', sleeve: '#3c4873', sleeveHi: '#5a6899', sleeveSh: '#2b3354' },
    forest_coat:     { hi: '#a3b37a', base: '#7e8f5c', sh: '#5c6b42', inner: '#4f4645', innerSh: '#3d3436', accent: '#f0d890', sleeve: '#7e8f5c', sleeveHi: '#a3b37a', sleeveSh: '#5c6b42' },
    sailor_middy:    { hi: '#ffffff', base: '#f7f2e8', sh: '#d6cfc2', inner: '#4a75b3', innerSh: '#35578a', accent: '#d94e5a', sleeve: '#f7f2e8', sleeveHi: '#ffffff', sleeveSh: '#d6cfc2' },
    knit_sweater:    { hi: '#ffdba8', base: '#f0b675', sh: '#cc8c4e', inner: '#fff7eb', innerSh: '#e6d6c3', accent: '#e07a5f', sleeve: '#f0b675', sleeveHi: '#ffdba8', sleeveSh: '#cc8c4e' },
    berry_hoodie:    { hi: '#f299a4', base: '#d96c7b', sh: '#ab4c5c', inner: '#fff5ee', innerSh: '#e6cfc8', accent: '#fff0d9', sleeve: '#d96c7b', sleeveHi: '#f299a4', sleeveSh: '#ab4c5c' },
    pinafore_blouse: { hi: '#9bc48b', base: '#739e68', sh: '#52784b', inner: '#fff9f0', innerSh: '#e0d6c8', accent: '#f2c86b', sleeve: '#fff9f0', sleeveHi: '#ffffff', sleeveSh: '#dfd6c8' },
    denim_jacket:    { hi: '#8ab0db', base: '#6187b5', sh: '#46658f', inner: '#fff8ee', innerSh: '#d99066', accent: '#f0c45e', sleeve: '#6187b5', sleeveHi: '#8ab0db', sleeveSh: '#46658f' },
    tea_capelet:     { hi: '#c98969', base: '#a36449', sh: '#7a4735', inner: '#fff4e6', innerSh: '#deccb8', accent: '#f2c85b', sleeve: '#a36449', sleeveHi: '#c98969', sleeveSh: '#7a4735' },
    star_vest:       { hi: '#947db8', base: '#6f5994', sh: '#513e70', inner: '#ffffff', innerSh: '#dedae6', accent: '#f5cc64', sleeve: '#ffffff', sleeveHi: '#ffffff', sleeveSh: '#d8d4e0' }
  };
  const p = palettes[topId] || palettes.plaid_cardigan;
  const isSit = (pose === 'sit');
  const isBack = (pose === 'back');

  // 1) 躯干主体 (row 29..36, 肩部 c=11..26 饱满过渡，走路摆臂绝不露缝！)
  for (let r = 29; r <= 36; r++) {
    const cL = r === 29 ? 13 : (r <= 33 ? 11 : 12);
    const cR = r === 29 ? 24 : (r <= 33 ? 26 : 25);
    for (let c = cL; c <= cR; c++) {
      const isEdge = (c === cL || c === cR || r === 29);
      if (isEdge) {
        g.px(r, c, (r >= 30 && r <= 34 && (c === cL || c === cR)) ? p.sleeveSh : O, 4);
        continue;
      }
      let col = c < 17 ? p.hi : (c > 22 ? p.sh : p.base);

      if (isBack) {
        if (topId === 'plaid_cardigan') {
          col = ((c % 3 === 0) || (r % 2 === 1)) ? p.sh : (c < 18 ? p.hi : p.base);
        } else if (topId === 'sailor_middy' && r <= 33 && c >= 14 && c <= 23) {
          col = (r === 33 || c === 14 || c === 23) ? p.hi : p.inner;
        } else if (topId === 'berry_hoodie' && r <= 33 && c >= 14 && c <= 23) {
          col = (r === 33) ? p.sh : p.hi;
        } else if (topId === 'maid_blouse' && r >= 33 && r <= 35 && c >= 16 && c <= 21) {
          col = p.inner;
        }
      } else {
        const mid = (c >= 15 && c <= 22);
        if (topId === 'plaid_cardigan' || topId === 'forest_coat' || topId === 'denim_jacket') {
          if (mid && r >= 30 && r <= 35) {
            col = (topId === 'denim_jacket' && r % 2 === 0) ? p.innerSh : p.inner;
            if (r === 30 && c >= 17 && c <= 20) col = skin.base;
            if (topId === 'forest_coat' && (c === 15 || c === 22)) col = p.sh;
            if (topId === 'denim_jacket' && (c === 14 || c === 23) && r % 2 === 1) col = p.accent;
          } else if (topId === 'plaid_cardigan' && (r % 2 === 0)) {
            col = p.sh;
          }
        } else if (topId === 'maid_blouse') {
          if (c >= 15 && c <= 22 && r <= 35) {
            col = (r === 30 || c === 15 || c === 22) ? p.inner : p.innerSh;
            if (r >= 31 && r <= 32 && c >= 17 && c <= 20) col = p.accent;
            if (r === 31 && (c === 18 || c === 19)) col = p.hi;
          }
        } else if (topId === 'sailor_middy') {
          if (r <= 32 && c >= 14 && c <= 23) {
            const vOpen = (r === 30 && c >= 17 && c <= 20) || (r === 31 && (c === 18 || c === 19));
            col = vOpen ? p.accent : p.inner;
            if (r === 32 && (c === 18 || c === 19)) col = p.accent;
          }
        } else if (topId === 'knit_sweater') {
          if (r === 30 && c >= 15 && c <= 22) col = p.inner;
          else if ((c === 16 || c === 21) && r >= 31 && r <= 35) col = (r % 2 === 0) ? p.hi : p.sh;
        } else if (topId === 'berry_hoodie') {
          if (r >= 31 && r <= 33 && (c === 17 || c === 20)) col = p.accent;
          if (r >= 34 && r <= 35 && c >= 15 && c <= 22) col = p.sh;
        } else if (topId === 'pinafore_blouse') {
          if (r <= 31 && c >= 15 && c <= 22) col = p.inner;
          else if (c === 15 || c === 22) col = p.hi;
          if (r === 32 && (c === 15 || c === 22)) col = p.accent;
        } else if (topId === 'tea_capelet') {
          if (r <= 34) {
            col = (r === 34) ? p.sh : (c < 18 ? p.hi : p.base);
            if (r === 31 && (c === 18 || c === 19)) col = p.accent;
          } else {
            col = p.inner;
          }
        } else if (topId === 'star_vest') {
          if (r <= 31 && c >= 16 && c <= 21) col = p.inner;
          if (r === 33 && c === 18) col = p.accent;
          if (r === 34 && (c === 17 || c === 19)) col = p.accent;
        }
      }
      g.px(r, c, col, 4);
    }
  }

  // 2) 左右饱满 Q 版短袖与柔和圆手 (part 5 左臂, part 6 右臂)
  if (isSit) {
    // 坐姿：双臂自然合拢，小手乖巧并放在膝盖裙面上
    const drawSitArm = (side) => {
      const pid = side < 0 ? 5 : 6;
      for (let r = 30; r <= 37; r++) {
        const inward = r >= 34 ? (r - 33) : 0;
        const cOuter = side < 0 ? (10 - (r >= 32 && r <= 35 ? 1 : 0)) : (27 + (r >= 32 && r <= 35 ? 1 : 0));
        const cInner = side < 0 ? (12 + inward) : (25 - inward);
        const c0 = Math.min(cOuter, cInner);
        const c1 = Math.max(cOuter, cInner);
        for (let c = c0; c <= c1; c++) {
          const isOut = (c === cOuter || r === 30 || r === 37);
          let col = (side < 0 ? p.sleeveHi : p.sleeve);
          if (isOut) col = O;
          else if (c === cInner) col = p.sleeveSh;
          g.px(r, c, col, pid);
        }
      }
      // 膝上并拢小手（柔和暖棕描边）
      const hx = side < 0 ? 14 : 21;
      g.hline(36, hx, hx + 2, skin.line, pid);
      g.px(37, hx, skin.line, pid);
      g.px(37, hx + 1, skin.hi, pid);
      g.px(37, hx + 2, skin.base, pid);
      g.px(37, hx + 3, skin.line, pid);
      g.hline(38, hx + 1, hx + 2, skin.line, pid);
    };
    drawSitArm(-1);
    drawSitArm(1);
    return;
  }

  // 站姿 & 背面：圆润微张蓬袖（与躯干 1px 咬合无缝隙）+ 柔和圆手
  const drawStandArm = (side) => {
    const pid = side < 0 ? 5 : 6;
    for (let r = 30; r <= 36; r++) {
      const t = (r - 30) / 6;
      const out = Math.round(t * 3.0);
      const cOuter = (side < 0 ? 10 : 27) + side * out;
      const cInner = (side < 0 ? 12 : 25) + side * Math.max(0, out - 1);
      const c0 = Math.min(cOuter, cInner);
      const c1 = Math.max(cOuter, cInner);
      for (let c = c0; c <= c1; c++) {
        let col = (side < 0 ? p.sleeveHi : p.sleeve);
        if (c === cOuter || r === 30) col = O;
        else if (r === 36) col = (topId === 'maid_blouse' || topId === 'sailor_middy') ? '#ffffff' : p.sleeveSh;
        else if (c === cInner) col = p.sleeveSh;
        g.px(r, c, col, pid);
      }
    }
    // 萌系小圆手 (使用柔和肤色描边 skin.line，与 Clover/Whale 一致！)
    const hc = side < 0 ? 7 : 29;
    g.px(37, hc - 1, skin.line, pid);
    g.px(37, hc, skin.hi, pid);
    g.px(37, hc + 1, skin.base, pid);
    g.px(37, hc + 2, skin.line, pid);
    g.px(38, hc, skin.line, pid);
    g.px(38, hc + 1, skin.shade, pid);
    g.px(38, hc + 2, skin.line, pid);
    g.px(39, hc + 1, skin.line, pid);
  };
  drawStandArm(-1);
  drawStandArm(1);
}

// --- 4.6 头部与面部（圆润幼态下颌 + 宝石大眼 + 暖粉腮红 + 自动温和眨眼） ---
function drawHeadAndFace(g, skin, eyeStyle, eyeCol, blink, pose) {
  const O = OUTLINE_HEX;
  if (pose === 'back') return;

  // 圆润饱满 Q 版脸盘 (row 15..28)
  const faceSpans = [
    [15, 11, 26],
    [16, 10, 27],
    [17, 10, 27],
    [18, 10, 27],
    [19, 10, 27],
    [20, 10, 27],
    [21, 10, 27],
    [22, 10, 27],
    [23, 10, 27],
    [24, 10, 27],
    [25, 11, 26],
    [26, 11, 26],
    [27, 13, 24],
    [28, 15, 22]
  ];

  for (let i = 0; i < faceSpans.length; i++) {
    const [r, cL, cR] = faceSpans[i];
    for (let c = cL; c <= cR; c++) {
      const isOutline = (r === 28) || (r === 27 && (c === cL || c === cR)) || (c === cL || c === cR);
      if (isOutline) {
        g.px(r, c, (r >= 26 ? skin.line : O), 0);
        continue;
      }
      let col = skin.base;
      if (r <= 19) col = skin.shade; // 刘海下的额头暖影
      else if (r === 27 || c === cR - 1) col = skin.shade;
      else if (r >= 22 && r <= 25 && c >= 15 && c <= 22) col = skin.hi;
      g.px(r, c, col, 0);
    }
  }
  g.hline(28, 15, 22, OUTLINE_SOFT, 0);

  // 软嫩双颊暖粉腮红 (row 25..26, 3px 宽)
  g.hline(25, 11, 13, skin.blush, 0);
  g.hline(26, 12, 13, skin.blush, 0);
  g.hline(25, 24, 26, skin.blush, 0);
  g.hline(26, 24, 25, skin.blush, 0);

  // 可爱微笑小嘴 (row 26..27)
  if (pose === 'sit') {
    g.px(26, 17, skin.mouth, 0);
    g.hline(27, 18, 19, skin.mouth, 0);
    g.px(26, 20, skin.mouth, 0);
  } else {
    g.hline(26, 18, 19, skin.mouth, 0);
    g.px(27, 18, skin.blush, 0);
    g.px(27, 19, skin.blush, 0);
  }

  // 绘制大眼睛 (左眼 c=12..15, 右眼 c=22..25, row 20..24)
  const LASH = '#522c36';
  const drawEye = (c0, isLeft) => {
    if (blink || eyeStyle === 'happy_smile') {
      if (eyeStyle === 'happy_smile' && !blink) {
        g.px(22, c0, LASH, 0);
        g.hline(21, c0 + 1, c0 + 2, LASH, 0);
        g.px(22, c0 + 3, LASH, 0);
      } else {
        g.px(22, isLeft ? c0 : c0 + 3, LASH, 0);
        g.hline(23, c0, c0 + 3, LASH, 0);
      }
      return;
    }

    const outer = isLeft ? c0 : c0 + 3;
    const inner = isLeft ? c0 + 3 : c0;
    const m1 = isLeft ? c0 + 1 : c0 + 2;
    const m2 = isLeft ? c0 + 2 : c0 + 1;

    if (eyeStyle === 'sleepy_half') {
      g.hline(21, c0, c0 + 3, LASH, 0);
      g.px(21, isLeft ? c0 - 1 : c0 + 4, LASH, 0);
      g.px(22, outer, '#ffffff', 0);
      g.px(22, m1, eyeCol.deep, 0);
      g.px(22, m2, eyeCol.deep, 0);
      g.px(22, inner, eyeCol.mid, 0);
      g.px(23, outer, '#ffffff', 0);
      g.px(23, c0 + 1, '#ffffff', 0);
      g.px(23, c0 + 2, eyeCol.mid, 0);
      g.px(23, inner, eyeCol.bright, 0);
      g.px(24, m1, eyeCol.bright, 0);
      g.px(24, m2, eyeCol.bright, 0);
      return;
    }

    // 上睫毛弧线 (row 20, 带眼尾微翘/下垂)
    g.hline(20, c0, c0 + 3, LASH, 0);
    if (eyeStyle === 'cat_wink') {
      g.px(19, isLeft ? c0 - 1 : c0 + 4, LASH, 0);
      g.px(20, isLeft ? c0 - 1 : c0 + 4, LASH, 0);
    } else if (eyeStyle === 'gentle_droop') {
      g.px(21, isLeft ? c0 - 1 : c0 + 4, LASH, 0);
    } else {
      g.px(20, isLeft ? c0 - 1 : c0 + 4, LASH, 0);
    }

    // Row 21: 深宝石虹膜顶 + 外侧眼白
    g.px(21, outer, eyeStyle === 'gentle_droop' ? LASH : '#ffffff', 0);
    g.px(21, m1, eyeCol.deep, 0);
    g.px(21, m2, eyeCol.deep, 0);
    g.px(21, inner, eyeCol.deep, 0);

    // Row 22: 饱满亮瞳 + 左上纯白高光
    g.px(22, outer, '#ffffff', 0);
    g.px(22, c0 + 1, '#ffffff', 0);
    g.px(22, c0 + 2, eyeCol.mid, 0);
    g.px(22, inner, eyeCol.mid, 0);
    if (!isLeft) {
      g.px(22, c0, eyeCol.mid, 0);
      g.px(22, c0 + 1, '#ffffff', 0);
      g.px(22, c0 + 2, eyeCol.mid, 0);
      g.px(22, c0 + 3, '#ffffff', 0);
    }

    // Row 23: 中心光泽 + 星星高光
    g.px(23, outer, '#ffffff', 0);
    g.px(23, m1, eyeStyle === 'sparkle_star' ? '#ffffff' : eyeCol.mid, 0);
    g.px(23, m2, eyeCol.bright, 0);
    g.px(23, inner, eyeCol.mid, 0);

    // Row 24: 下缘通透亮色弧
    g.px(24, m1, eyeCol.bright, 0);
    g.px(24, m2, eyeCol.bright, 0);
    g.px(24, inner, eyeCol.mid, 0);
  };

  drawEye(12, true);
  drawEye(22, false);
}

// --- 4.7 主发型（圆润饱满发冠 + 蓬松层次耳发 + 无头顶裂隙分部位标注） ---
function drawMainHair(g, styleId, hc, pose) {
  const O = hc.out || OUTLINE_HEX;
  const isBack = (pose === 'back');

  // 1) 圆润饱满 Q 版发冠 (row 5..17，整体归属 part 0，走路绝不裂开 1px 缝！)
  const crownSpans = [
    [5, 13, 24],
    [6, 10, 27],
    [7, 8, 29],
    [8, 7, 30],
    [9, 6, 31],
    [10, 5, 32],
    [11, 5, 32],
    [12, 4, 33],
    [13, 4, 33],
    [14, 4, 33],
    [15, 4, 33],
    [16, 4, 33]
  ];

  for (let i = 0; i < crownSpans.length; i++) {
    const [r, cL, cR] = crownSpans[i];
    for (let c = cL; c <= cR; c++) {
      const isEdge = (r === 5 || c === cL || c === cR);
      if (isEdge) {
        g.px(r, c, O, 0);
        continue;
      }
      // 柔和弯弧天使环暖光高光 (row 9..12)
      const isHalo = (r === 9 && c >= 10 && c <= 16) ||
                     (r === 10 && ((c >= 8 && c <= 13) || (c >= 19 && c <= 25))) ||
                     (r === 11 && ((c >= 7 && c <= 10) || (c >= 22 && c <= 27)));
      let col = hc.base;
      if (isHalo) col = hc.hi;
      else if (r <= 7) col = c < 18 ? hc.base : hc.shade;
      else if (c >= cR - 2 || (c % 5 === 0 && r >= 12)) col = hc.shade;
      else if (r >= 15 && c > 25) col = hc.shade;
      g.px(r, c, col, 0);
    }
  }

  // 精灵短发 / 微卷狼尾自带俏皮呆毛 (part 1)
  if (styleId === 'short_pixie' || styleId === 'wavy_wolf') {
    const ahoge = [
      '..OOO..',
      '.OHBBO.',
      'OO..BOO',
      '....OO.'
    ];
    g.stamp(2, 16, ahoge, { O, H: hc.hi, B: hc.base }, 1);
  }

  // 2) 背面饱满圆弧发幕 (row 16..29，发尾自然收束微翘，不再方硬！)
  if (isBack) {
    const backEnd = (styleId === 'short_pixie') ? 27 : 29;
    for (let r = 16; r <= backEnd; r++) {
      const t = (r - 16) / Math.max(1, backEnd - 16);
      let curve = Math.round(Math.sin(t * Math.PI) * 2.4);
      if (styleId === 'short_pixie') curve = -Math.round(t * 2.5);
      else if (styleId === 'hime_cut') curve = 0;
      else if (r >= backEnd - 1) curve -= 1;
      const cL = Math.max(2, 5 - curve);
      const cR = Math.min(35, 32 + curve);
      for (let c = cL; c <= cR; c++) {
        const isEdge = (c === cL || c === cR || r === backEnd);
        const pid = (r >= 21 && c <= 7) ? 2 : ((r >= 21 && c >= 30) ? 3 : 0);
        if (isEdge) {
          if (r === backEnd && (c === 11 || c === 16 || c === 21 || c === 26)) continue;
          g.px(r, c, O, pid);
          continue;
        }
        let col = hc.base;
        if (r >= backEnd - 3) col = ((c + r) % 3 === 0) ? hc.deep : hc.shade;
        else if (r <= 18 && c >= 9 && c <= 16) col = hc.hi;
        else if ((c === 11 || c === 18 || c === 25) && r >= 19) col = hc.shade;
        else if (c >= cR - 2) col = hc.shade;
        g.px(r, c, col, pid);
      }
    }
    return;
  }

  // 3) 正面/坐姿错落灵动刘海（自然垂至眉眼上沿 row 15..20！）
  const bangPatterns = {
    fluffy_bob:   [5, 4, 5, 5, 3, 6, 5, 4, 6, 5, 4, 5, 5, 4, 5, 4],
    long_waves:   [5, 5, 4, 5, 5, 4, 3, 5, 5, 5, 4, 3, 4, 5, 5, 5],
    twin_tails:   [5, 4, 5, 4, 4, 5, 5, 4, 4, 5, 4, 4, 5, 4, 5, 5],
    side_braid:   [6, 5, 5, 4, 4, 3, 2, 3, 4, 5, 5, 6, 5, 5, 4, 5],
    high_bun:     [5, 4, 4, 4, 3, 5, 4, 3, 5, 4, 3, 4, 4, 4, 5, 4],
    short_pixie:  [5, 5, 4, 5, 4, 3, 5, 5, 4, 3, 4, 5, 4, 5, 5, 5],
    hime_cut:     [5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5],
    low_ponytail: [5, 4, 5, 4, 3, 4, 5, 4, 4, 5, 3, 4, 5, 4, 5, 5],
    twin_buns:    [5, 4, 5, 4, 4, 5, 5, 4, 4, 5, 4, 4, 5, 4, 5, 4],
    wavy_wolf:    [6, 5, 5, 4, 4, 3, 2, 2, 3, 4, 5, 5, 5, 5, 6, 5]
  };
  const bangs = bangPatterns[styleId] || bangPatterns.fluffy_bob;
  for (let i = 0; i < 16; i++) {
    const c = 11 + i;
    const depth = bangs[i];
    for (let dr = 0; dr < depth; dr++) {
      const r = 15 + dr;
      const isTip = (dr === depth - 1);
      let col = isTip ? hc.shade : hc.base;
      if (dr <= 1 && (i % 4 === 1)) col = hc.hi;
      if (isTip && (i % 3 === 0)) col = hc.deep;
      g.px(r, c, col, 0);
    }
  }

  // 4) 两侧蓬松卷翘耳发 (仅外翘发尾归属 part 2/3，贴脸根部归属 part 0，零撕裂！)
  const sideEnd = (styleId === 'short_pixie') ? 26
    : (styleId === 'hime_cut' ? 29
    : (styleId === 'fluffy_bob' || styleId === 'wavy_wolf' ? 29 : 28));

  for (let r = 16; r <= sideEnd; r++) {
    let flareOut = 0;
    if (styleId === 'fluffy_bob') {
      flareOut = r >= 23 && r <= 27 ? 3 : (r >= 19 && r <= 28 ? 2 : 1);
    } else if (styleId === 'wavy_wolf') {
      flareOut = r >= 21 && r <= 25 ? 3 : (r >= 26 ? 2 : 1);
    } else if (styleId === 'short_pixie') {
      flareOut = r >= 19 && r <= 23 ? 2 : 0;
    } else if (styleId === 'long_waves') {
      flareOut = r >= 20 ? 2 : 1;
    } else if (r >= 24 && r <= 27) {
      flareOut = 1;
    }
    if (r === sideEnd) flareOut = Math.max(0, flareOut - 1);

    const cL0 = Math.max(2, 5 - flareOut);
    const cL1 = r >= 25 ? 9 : 10;
    for (let c = cL0; c <= cL1; c++) {
      const isEdge = (c === cL0 || r === sideEnd || (r >= 26 && c === cL1));
      const pid = (r >= 20 && c <= 6) ? 2 : 0;
      let col = hc.base;
      if (isEdge) col = O;
      else if (c === cL0 + 1 && r < 25) col = hc.hi;
      else if (c === cL1 || r >= sideEnd - 2) col = hc.shade;
      g.px(r, c, col, pid);
    }

    const cR0 = r >= 25 ? 28 : 27;
    const cR1 = Math.min(35, 32 + flareOut);
    for (let c = cR0; c <= cR1; c++) {
      const isEdge = (c === cR1 || r === sideEnd || (r >= 26 && c === cR0));
      const pid = (r >= 20 && c >= 31) ? 3 : 0;
      let col = hc.base;
      if (isEdge) col = O;
      else if (c === cR0 + 1 && r < 25) col = hc.hi;
      else if (c === cR1 - 1 || r >= sideEnd - 2) col = hc.shade;
      g.px(r, c, col, pid);
    }
  }
}

// --- 4.8 10 种头饰 (统一标为 part 1，饱满贴合 Q 版大头圆冠!) ---
function drawHeadwear(g, hwId, pose) {
  if (hwId === 'none') return;
  const O = OUTLINE_HEX;
  const isBack = (pose === 'back');

  if (hwId === 'beret_clover') {
    // 饱满斜戴暖棕四叶草贝雷帽（完整包裹头顶圆冠，与 Clover 同款质感！）
    const m = { O, H: '#b37464', B: '#8a554a', S: '#6b403a', G: '#8cd457', D: '#4a8532' };
    const rows = [
      '........OOOOOOOOOOOO........',
      '.....OOOHHHHHHHHBBBBOO......',
      '....OHHHHHBBBBBBBBBBSSOO....',
      '...OHHHHBBBBBBBBBBBBBSSSO...',
      '..OHHHBBBBBBBBBBBBBBBBSSSO..',
      '.OHHBBBBBBBBBBBBBBBBBBBSSSO.',
      '.OOBBBBBBBBSSSSSSSSBBBBBBBO.',
      'OOBBBBSSOOOOOOOOOOOOOOSBBBBO',
      'OOBBSOO................OSBBO',
      '.OOOO....................OOO'
    ];
    g.stamp(0, 5, rows, m, 1);
    if (!isBack) {
      const leaf = [
        '.D.D.',
        'DGGGD',
        '.DGD.',
        'DGGGD',
        '.D.D.'
      ];
      g.stamp(5, 7, leaf, m, 1);
    } else {
      g.rect(0, 17, 4, 2, '#6b403a', 1);
      g.px(4, 7, '#8cd457', 1);
      g.px(5, 6, '#4a8532', 1);
      g.px(5, 7, '#8cd457', 1);
    }
  } else if (hwId === 'maid_frill') {
    // 饱满蓬松蕾丝发带 + 右侧不对称天蓝蝴蝶结
    const m = { O, W: '#ffffff', S: '#d6dce8', A: '#68c4f5', H: '#b8ebff', D: '#3a7cc2' };
    const rows = [
      '.......OO..OOOOOO..OO.......',
      '.....OOWWOOWWWWWWOOWWOO.....',
      '...OOWWSSWWWWWWWWWWSSWWOO...',
      '..OWWSSOOOWWWWWWWWOOOSSWWO..',
      '.OWSOO....OOOOOOOO....OOSWO.',
      '.OO......................OO.'
    ];
    g.stamp(3, 5, rows, m, 1);
    const bowC = isBack ? 5 : 27;
    const bow = [
      '.OO.OO.',
      'OHA.AHO',
      'OAADAOO',
      'OAA.AAO',
      '.OO.OO.'
    ];
    g.stamp(8, bowC, bow, m, 1);
  } else if (hwId === 'straw_sunhat') {
    // 宽檐暖阳夏日草帽 + 珊瑚红丝带
    const m = { O, H: '#fff0ad', B: '#ebd07c', S: '#c7a24e', R: '#e36464', P: '#ffaba3' };
    const rows = [
      '..........OOOOOOOOOO..........',
      '........OOHHHHHHHBBBOO........',
      '.......OHHHHBBBBBBBBSSOO......',
      '......OHHHBBBBBBBBBBBSSOO.....',
      '......ORRRRPPPPPPPRRRRRRO.....',
      '..OOOOBBBBBBBBBBBBBBBBBSSOOO..',
      '.OHHHHHHBBBBBBBBBBBBBBBBSSSSO.',
      'OOHHHHBBBBBBBBBBBBBBBBBBBSSSOO',
      '.OOOOOOOSSSSSSSSSSSSSSSSOOOOO.'
    ];
    g.stamp(0, 4, rows, m, 1);
  } else if (hwId === 'witch_pointed') {
    // 童话尖顶小巫师帽 + 金星帽扣
    const m = { O, H: '#8669a8', B: '#5c4678', S: '#3e3054', G: '#ffd966', D: '#cf9b36' };
    const rows = [
      '.............OOOO.............',
      '............OHBBBO............',
      '...........OHBBSSOO...........',
      '..........OHBBBSSSO...........',
      '.........OHBBBBSSSO...........',
      '........OHBBBBBBSSOO..........',
      '.......OODDDGGDDSSOO..........',
      '..OOOOOBBBBBGGGBBBBBSSOOOOO...',
      '.OHHHHBBBBBBBBBBBBBBBBBSSSSO..',
      'OOSSSSSSSSSSSSSSSSSSSSSSSSSOO.'
    ];
    g.stamp(0, 4, rows, m, 1);
  } else if (hwId === 'cat_ears') {
    // 毛绒猫耳发箍（带暖粉耳窝）
    const m = { O, H: '#fff5e6', B: '#e8d3bc', S: '#bfa38a', P: '#ffadb8', D: '#e07b8c' };
    const earL = [
      '..OO...',
      '.OHBO..',
      'OHPPBO.',
      'OBDPBSO',
      'OBBBSSO',
      '.OOOOO.'
    ];
    const earR = [
      '...OO..',
      '..OHBO.',
      '.OBPPHO',
      'OSBPDBO',
      'OSSBBBO',
      '.OOOOO.'
    ];
    g.stamp(1, 6, earL, m, 1);
    g.stamp(1, 25, earR, m, 1);
    g.hline(6, 12, 25, '#bfa38a', 1);
    g.hline(5, 13, 24, O, 1);
  } else if (hwId === 'flower_crown') {
    // 绘本野花花环（奶油雏菊、粉樱花与嫩绿叶）
    const m = { O, G: '#8cd457', D: '#4a8532', W: '#ffffff', Y: '#ffd454', P: '#ffa8c2', B: '#94d6ff' };
    const rows = [
      '......OO..OOO..OOO..OO......',
      '....OOWWOOPPPPOOWWOOYOO.....',
      '...OGWYWOOPPPPGGWYWOOBBO....',
      '..ODGGWGGDGGGGDDGWGGGBBDO...',
      '...OOOOO.OOOOOO.OOOOOOOO....'
    ];
    g.stamp(4, 5, rows, m, 1);
  } else if (hwId === 'knit_beanie') {
    // 暖橘/奶油条纹绒球毛线帽
    const m = { O, W: '#fff8ee', C: '#e6d8c3', H: '#f2986b', B: '#d96f4e', S: '#a64d38' };
    const rows = [
      '..........OOOO..........',
      '.........OWWWCO.........',
      '.........OWWWCO.........',
      '......OOOOHBBBOOOO......',
      '....OOHBHBHBHBHBSBOO....',
      '...OHBHBHBHBHBHBSBSBO...',
      '..OHBHBHBHBHBHBSBSBSBO..',
      '..OWCWCWCWCWCWCWCWCWCO..',
      '..OOCWCWCWCWCWCWCWCWOO..',
      '...OOOOOOOOOOOOOOOOOO...'
    ];
    g.stamp(0, 7, rows, m, 1);
  } else if (hwId === 'sailor_cap') {
    // 海风小水手帽（偏斜戴在左上方，不对称可爱！）
    const m = { O, W: '#ffffff', S: '#d4dce8', N: '#3c5c94', G: '#ffd257' };
    const rows = [
      '......OOOOOOOOOOOO......',
      '....OOWWWWWWWWWWSSOO....',
      '...OWWWWWWWWWWWWWSSSO...',
      '...OOWWWWWWWWWWWSSSOO...',
      '....OONNNNNGGNNNNNOO....',
      '.....OOOOOOOOOOOOOO.....'
    ];
    g.stamp(1, 5, rows, m, 1);
  } else if (hwId === 'mushroom_cap') {
    // 童话斑点红蘑菇帽（饱满圆润伞盖！）
    const m = { O, H: '#f28274', B: '#d9574e', S: '#a33736', W: '#fff8eb', C: '#e6d7be' };
    const rows = [
      '.........OOOOOOOOOOOO.........',
      '......OOOHHHHHBBBBBBBOOO......',
      '....OOHHWWWHHHBBBBWWBBSSOO....',
      '...OHHHHWWWHHHBBBBWWBBBSSSO...',
      '..OHHBBBBBBBBBBBBBBBBBBBSSSO..',
      '.OHBWWBBBBBBBWWBBBBBBBWWSSSO..',
      '.OBBWWBBBBBBBWWBBBBBBBWWSSSO..',
      '..OOCCCCCCCCCCCCCCCCCCCCCCOO..',
      '....OOOOOOOOOOOOOOOOOOOOOO....'
    ];
    g.stamp(0, 4, rows, m, 1);
  }
}

// --- 4.9 前层不对称配饰 (眼镜 / 围巾 / 斜挎包 / 四叶草贴纸徽章) ---
function drawAccessoryFront(g, acc, pose) {
  const O = OUTLINE_HEX;
  const isBack = (pose === 'back');

  if (acc.id === 'round_glasses' && !isBack) {
    // 复古金边圆框眼镜（含镜片反光，不遮挡神采）
    const G = '#d49d46';
    const H = '#fff2b8';
    const drawLens = (c0) => {
      g.hline(20, c0, c0 + 3, G, 0);
      g.hline(25, c0, c0 + 3, G, 0);
      g.vline(c0 - 1, 21, 24, G, 0);
      g.vline(c0 + 4, 21, 24, G, 0);
      g.px(21, c0, H, 0);
    };
    drawLens(12);
    drawLens(22);
    g.hline(22, 16, 21, G, 0);
  } else if (acc.id === 'plush_scarf') {
    // 暖绒围巾（不对称左侧垂尾，绝不做镜像翻转！）
    const H = '#d494db';
    const B = '#ab6bb3';
    const S = '#7d4a87';
    g.hline(29, 13, 24, O, 4);
    g.hline(30, 13, 24, H, 4);
    g.hline(31, 13, 24, B, 4);
    g.hline(32, 14, 23, S, 4);
    g.px(30, 12, O, 4); g.px(31, 12, O, 4);
    g.px(30, 25, O, 4); g.px(31, 25, O, 4);
    // 左侧围巾长垂带（正面在左胸，背面在右肩后）
    const tailC = isBack ? 21 : 13;
    for (let r = 32; r <= 37; r++) {
      g.px(r, tailC, O, 4);
      g.px(r, tailC + 1, r === 37 ? S : H, 4);
      g.px(r, tailC + 2, r === 37 ? S : B, 4);
      g.px(r, tailC + 3, O, 4);
    }
    g.hline(38, tailC, tailC + 3, O, 4);
  } else if (acc.id === 'crossbody_satchel') {
    // 斜挎棕皮邮差包（左肩斜向右胯，纯不对称！）
    const L = '#a6653d';
    const D = '#703f26';
    const G = '#f2c85b';
    for (let i = 0; i < 6; i++) {
      const r = 30 + i;
      const c = isBack ? (23 - i) : (14 + i);
      g.px(r, c, D, 4);
      g.px(r, c + 1, L, 4);
    }
    // 右胯小邮差包体
    const bagC = isBack ? 13 : 21;
    const bag = [
      '.OOOO.',
      'OLLLLO',
      'OLDGLO',
      'ODDDDO',
      '.OOOO.'
    ];
    g.stamp(35, bagC, bag, { O, L, D, G }, 4);
  } else if (acc.id === 'clover_badge_and_cheek' && !isBack) {
    // 脸颊小四叶草贴纸 + 胸前翠绿胸针（不对称！）
    const G = '#8cd457';
    const D = '#4a8532';
    // 右脸颊贴纸
    g.px(25, 25, G, 0);
    g.px(26, 24, G, 0);
    g.px(26, 25, D, 0);
    g.px(26, 26, G, 0);
    g.px(27, 25, G, 0);
    // 右胸四叶草小胸针
    g.px(32, 21, G, 4);
    g.px(33, 20, G, 4);
    g.px(33, 21, D, 4);
    g.px(33, 22, G, 4);
    g.px(34, 21, G, 4);
  }
}

// ============================================================================
// 5. PixelGrid -> RLE Sprite 编译器（与 CharacterRegistry / renderChibiArticulated 100% 对齐）
// ============================================================================

function findHorizontalBounds(grids) {
  let minC = WORK_W;
  let maxC = -1;
  for (let gi = 0; gi < grids.length; gi++) {
    const g = grids[gi];
    for (let r = 0; r < g.h; r++) {
      for (let c = 0; c < g.w; c++) {
        if (g.get(r, c) !== null) {
          if (c < minC) minC = c;
          if (c > maxC) maxC = c;
        }
      }
    }
  }
  if (maxC < minC) return { minC: 4, maxC: 37 };
  return { minC, maxC };
}

function encodePixelGridToSprite(openGrid, blinkGrid, minC, maxC) {
  const w = Math.max(24, maxC - minC + 1);
  const h = WORK_H; // 严格 46px
  const palMap = new Map();
  const pal = [];

  function getPalIdx(hex) {
    const clean = sanitizeNoPureBlackHex(hex).toLowerCase();
    let idx = palMap.get(clean);
    if (idx === undefined) {
      idx = pal.length;
      palMap.set(clean, idx);
      pal.push(clean);
    }
    return idx;
  }

  function encodeOne(grid) {
    const spans = [];
    for (let r = 0; r < h; r++) {
      let c = 0;
      while (c < w) {
        const srcC = minC + c;
        const hx = grid.get(r, srcC);
        if (!hx) {
          c++;
          continue;
        }
        const cidx = getPalIdx(hx);
        const part = grid.getPart(r, srcC);
        let len = 1;
        while (c + len < w) {
          const nhx = grid.get(r, minC + c + len);
          if (!nhx) break;
          if (getPalIdx(nhx) !== cidx) break;
          if (grid.getPart(r, minC + c + len) !== part) break;
          len++;
        }
        spans.push([r, c, len, cidx, part]);
        c += len;
      }
    }
    return spans;
  }

  const openSpans = encodeOne(openGrid);
  // 计算 anchorX（排除 part 9 尾巴，与 character-registry.js 完全一致！）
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
  if (blinkGrid) {
    sprite.blink = encodeOne(blinkGrid);
  }
  return sprite;
}

function buildPoseGrid(recipe, pose, blink) {
  const skin = findOpt(PAPER_DOLL_OPTIONS.skinTones, recipe.skinTone);
  const hc = findOpt(PAPER_DOLL_OPTIONS.hairColors, recipe.hairColor);
  const eyeCol = findOpt(PAPER_DOLL_OPTIONS.eyeColors, recipe.eyeColor);
  const acc = findOpt(PAPER_DOLL_OPTIONS.accessories, recipe.accessory);

  const g = new PixelGrid(WORK_W, WORK_H);

  // 分层顺序：后侧尾/飘带 -> 后层发幕 -> 鞋袜 -> 下装 -> 上衣与双臂 -> 头脸 -> 主发与刘海 -> 头饰 -> 前层配饰
  drawAccessoryBehind(g, acc, pose, hc);
  drawBackHairLayer(g, recipe.hairstyle, hc, pose);
  drawFootwear(g, recipe.footwear, skin, pose);
  drawBottoms(g, recipe.bottom, pose);
  drawTopAndArms(g, recipe.top, skin, pose);
  drawHeadAndFace(g, skin, recipe.eyeStyle, eyeCol, blink, pose);
  drawMainHair(g, recipe.hairstyle, hc, pose);
  drawHeadwear(g, recipe.headwear, pose);
  drawAccessoryFront(g, acc, pose);

  return g;
}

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

export function compilePaperDollRecipe(rawRecipe) {
  const recipe = normalizePaperDollRecipe(rawRecipe);
  const acc = findOpt(PAPER_DOLL_OPTIONS.accessories, recipe.accessory);
  const hasTail = Boolean(acc.hasTail);

  const gFront = buildPoseGrid(recipe, 'front', false);
  const gFrontBlink = buildPoseGrid(recipe, 'front', true);
  const gBack = buildPoseGrid(recipe, 'back', false);
  const gSit = buildPoseGrid(recipe, 'sit', false);
  const gSitBlink = buildPoseGrid(recipe, 'sit', true);

  // 统一裁边，使所有姿态共享整齐宽度且鞋底严齐 row 45
  const { minC, maxC } = findHorizontalBounds([gFront, gBack, gSit]);

  const front = encodePixelGridToSprite(gFront, gFrontBlink, minC, maxC);
  const back = encodePixelGridToSprite(gBack, null, minC, maxC);
  const sit = encodePixelGridToSprite(gSit, gSitBlink, minC, maxC);

  // 同时提供 frontBlink / sitBlink 独立 RLE 对象，并与 CharacterRegistry 完全兼容
  const frontBlink = { w: front.w, h: front.h, anchorX: front.anchorX, pal: front.pal, open: front.blink };
  const sitBlink = { w: sit.w, h: sit.h, anchorX: sit.anchorX, pal: sit.pal, open: sit.blink };

  const vfx = deriveVfxFromPalette(front.pal);
  if (recipe.headwear === 'beret_clover' || recipe.accessory === 'clover_badge_and_cheek') {
    vfx.bubbleIcon = 'leaf';
  } else if (recipe.accessory === 'whale_tail') {
    vfx.bubbleIcon = 'fish';
  } else if (recipe.accessory === 'back_ribbon' || recipe.headwear === 'maid_frill') {
    vfx.bubbleIcon = 'ribbon';
  } else if (recipe.headwear === 'flower_crown' || recipe.headwear === 'cat_ears') {
    vfx.bubbleIcon = 'heart';
  } else {
    vfx.bubbleIcon = 'star';
  }

  const previewDataUrl = renderSpriteToDataUrl(front, 4, false);

  return {
    w: front.w,
    h: 46,
    anchorX: front.anchorX,
    recipe,
    sprites: {
      front,
      frontBlink,
      back,
      sit,
      sitBlink
    },
    vfx,
    hasTail,
    previewDataUrl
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
// 8. 绘本手账风角色工坊弹窗 (openCharacterAtelierModal)
// 支持：新建居民（预设 4 人 / 分层像素捏人 / 实验性 AI 三姿态导入）& 已有居民换装
// 内置：名字 + 8选2 性格标签 + 60fps 弹簧关节实时舞台预览（5 种动作模式）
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
      width: min(1060px, 96vw); max-height: 92vh;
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
      display: flex; gap: 6px;
    }
    .mv-tab-btn {
      border: 2px solid #8a6349; background: #f8eed9; color: #5c3c2e;
      border-radius: 10px; padding: 6px 13px; font-size: 13px; font-weight: 700;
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
      height: 238px; overflow: hidden;
      display: flex; align-items: center; justify-content: center;
      box-shadow: inset 0 -10px 0 rgba(74, 117, 46, 0.25);
    }
    .mv-stage-canvas {
      width: 280px; height: 230px; image-rendering: pixelated;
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
      padding: 14px 16px; display: flex; flex-direction: column; gap: 10px;
      overflow-y: auto; min-height: 0;
    }
    .mv-cat-bar {
      display: flex; flex-wrap: wrap; gap: 5px; align-items: center;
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
      font-size: 12px; font-weight: 700; color: #7a523b; margin: 4px 0 6px;
    }
    .mv-opt-grid {
      display: grid; grid-template-columns: repeat(auto-fill, minmax(112px, 1fr));
      gap: 7px;
    }
    .mv-opt-card {
      border: 2px solid #c9aa88; background: #fffbf2; border-radius: 10px;
      padding: 8px 8px; text-align: left; cursor: pointer;
      display: flex; align-items: center; gap: 7px;
      font-size: 12px; font-weight: 700; color: #422a2d;
      transition: transform 0.08s, border-color 0.1s;
    }
    .mv-opt-card:hover { transform: translateY(-1px); border-color: #8a6349; }
    .mv-opt-card.active {
      border-color: #422a2d; background: #f2e4c2;
      box-shadow: 0 2px 0 #422a2d;
    }
    .mv-swatch {
      width: 18px; height: 18px; border-radius: 6px; flex-shrink: 0;
      border: 2px solid #422a2d;
    }
    .mv-preset-grid {
      display: grid; grid-template-columns: repeat(2, 1fr); gap: 10px;
    }
    .mv-preset-card {
      border: 2px solid #c4a380; background: #fffbf2; border-radius: 12px;
      padding: 10px; cursor: pointer; display: flex; gap: 10px; align-items: center;
      text-align: left;
    }
    .mv-preset-card.active {
      border-color: #422a2d; background: #efe0bd; box-shadow: 0 3px 0 #422a2d;
    }
    .mv-preset-thumb {
      width: 64px; height: 74px; object-fit: contain; image-rendering: pixelated;
      background: #e9f2d8; border: 1.5px solid #9c7456; border-radius: 10px;
      padding: 4px; box-sizing: border-box; flex-shrink: 0;
    }
    .mv-preset-info { display: flex; flex-direction: column; gap: 3px; }
    .mv-preset-name { font-size: 14px; font-weight: 800; color: #422a2d; }
    .mv-preset-desc { font-size: 11.5px; color: #7a5844; line-height: 1.35; }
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

  const mode = options.mode === 'wardrobe' || options.mode === 'edit' ? 'wardrobe' : 'create';
  const resident = options.resident || null;
  const mountTo = options.mountTo || document.body;
  const sampleBaseUrl = options.sampleBaseUrl || './assets/characters';

  const initialTab = options.initialTab || (mode === 'wardrobe' ? 'paper_doll' : 'paper_doll');
  let activeTab = initialTab; // 'preset' | 'paper_doll' | 'ai_import'
  let activeCategory = 'hair'; // 'skin' | 'hair' | 'eyes' | 'headwear' | 'top' | 'bottom' | 'footwear' | 'accessory'
  let animMode = 'idle'; // 'idle' | 'walk' | 'back' | 'sit' | 'jump'

  let recipe = normalizePaperDollRecipe((resident && resident.recipe) || options.recipe || DEFAULT_RECIPE);
  let compiledDoll = compilePaperDollRecipe(recipe);

  let selectedPresetId = (resident && resident.presetId) || 'clover';
  let aiResult = null;
  const aiRawFiles = { front: null, back: null, sit: null };
  const aiSettings = { bgTol: 36, snapPalette: true, hasTail: false };

  let residentName = (resident && resident.name) || options.defaultName || '小栗子';
  let selectedTraits = Array.isArray(resident && resident.traits) && resident.traits.length
    ? resident.traits.slice(0, 2)
    : ['爱读书', '浪漫'];

  // 构造内置 4 位预设的缩略图与元数据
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
      thumbUrl: frontSp ? renderSpriteToDataUrl(frontSp, 3, false) : ''
    };
  });

  // 弹窗 DOM 结构
  const backdrop = document.createElement('div');
  backdrop.className = 'mv-atelier-backdrop';
  backdrop.innerHTML = `
    <div class="mv-atelier-book" role="dialog" aria-modal="true" aria-label="麦麦谷角色手账工坊">
      <div class="mv-atelier-head">
        <div class="mv-atelier-title">
          <span>${mode === 'wardrobe' ? '居民换装衣橱' : '居民绘本工坊'}</span>
          <span class="mv-atelier-badge">46px Q版 · 10关节</span>
        </div>
        <div class="mv-atelier-tabs">
          ${mode === 'create' ? '<button type="button" class="mv-tab-btn" data-tab="preset">预设居民</button>' : ''}
          <button type="button" class="mv-tab-btn" data-tab="paper_doll">像素捏人</button>
          <button type="button" class="mv-tab-btn" data-tab="ai_import">AI 三姿态导入 (实验)</button>
        </div>
        <button type="button" class="mv-close-btn" title="关闭">×</button>
      </div>
      <div class="mv-atelier-body">
        <div class="mv-atelier-left">
          <div class="mv-stage-card">
            <canvas class="mv-stage-canvas" width="280" height="230"></canvas>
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
        <div class="mv-foot-note">无水平镜像翻转 · 暖深褐描边 #422A2D · 原生适配弹簧动作系统</div>
        <div class="mv-foot-actions">
          <button type="button" class="mv-btn-secondary" data-act="cancel">取消</button>
          <button type="button" class="mv-btn-primary" data-act="confirm">${mode === 'wardrobe' ? '保存换装' : '欢迎入住小岛'}</button>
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

  // 当前预览角色数据包
  function getCurrentBuild() {
    if (activeTab === 'preset') {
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
    if (activeTab === 'ai_import' && aiResult && aiResult.sprites) {
      return {
        source: 'ai_import',
        hasTail: aiResult.hasTail,
        vfx: aiResult.vfx,
        sprites: aiResult.sprites,
        previewDataUrl: aiResult.previewDataUrl
      };
    }
    return {
      source: 'paper_doll',
      recipe,
      hasTail: compiledDoll.hasTail,
      vfx: compiledDoll.vfx,
      sprites: compiledDoll.sprites,
      previewDataUrl: compiledDoll.previewDataUrl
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

  // 右侧三标签面板渲染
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
      note.textContent = '选择一位内置居民伙伴（可直接入住，也可切换到「像素捏人」自由创作）';
      rightPane.appendChild(note);

      const grid = document.createElement('div');
      grid.className = 'mv-preset-grid';
      presetList.forEach((p) => {
        const card = document.createElement('button');
        card.type = 'button';
        card.className = 'mv-preset-card' + (p.id === selectedPresetId ? ' active' : '');
        card.innerHTML = `
          <img class="mv-preset-thumb" src="${p.thumbUrl}" alt="${p.name}" />
          <div class="mv-preset-info">
            <div class="mv-preset-name">${p.name}</div>
            <div class="mv-preset-desc">${p.tagline}</div>
            <div class="mv-preset-desc" style="color:#5c8f46;font-weight:700;">推荐性格：${p.traits.join(' · ')}</div>
          </div>
        `;
        card.addEventListener('click', () => {
          selectedPresetId = p.id;
          residentName = p.name;
          nameInput.value = p.name;
          selectedTraits = p.traits.slice(0, 2);
          renderTraits();
          renderRightPane();
          updateStatsBadge();
        });
        grid.appendChild(card);
      });
      rightPane.appendChild(grid);
      updateStatsBadge();
      return;
    }

    if (activeTab === 'paper_doll') {
      const cats = [
        { id: 'skin',      label: '肤色 (4)' },
        { id: 'hair',      label: '发型发色 (10×8)' },
        { id: 'eyes',      label: '眉眼瞳色 (6×8)' },
        { id: 'headwear',  label: '头饰 (10)' },
        { id: 'top',       label: '上衣 (10)' },
        { id: 'bottom',    label: '下装 (8)' },
        { id: 'footwear',  label: '鞋袜 (6)' },
        { id: 'accessory', label: '配饰/尾巴 (8)' }
      ];
      const bar = document.createElement('div');
      bar.className = 'mv-cat-bar';
      cats.forEach((c) => {
        const btn = document.createElement('button');
        btn.type = 'button';
        btn.className = 'mv-chip' + (c.id === activeCategory ? ' active' : '');
        btn.textContent = c.label;
        btn.addEventListener('click', () => {
          activeCategory = c.id;
          renderRightPane();
        });
        bar.appendChild(btn);
      });
      const randBtn = document.createElement('button');
      randBtn.type = 'button';
      randBtn.className = 'mv-chip mv-chip-accent';
      randBtn.textContent = '随机灵感';
      randBtn.addEventListener('click', () => {
        recipe = randomPaperDollRecipe();
        compiledDoll = compilePaperDollRecipe(recipe);
        renderRightPane();
        updateStatsBadge();
      });
      bar.appendChild(randBtn);
      rightPane.appendChild(bar);

      const addGroup = (title, list, currentVal, onPick, getSwatch) => {
        const h = document.createElement('div');
        h.className = 'mv-opt-section-title';
        h.textContent = title;
        rightPane.appendChild(h);
        const grid = document.createElement('div');
        grid.className = 'mv-opt-grid';
        list.forEach((item) => {
          const card = document.createElement('button');
          card.type = 'button';
          card.className = 'mv-opt-card' + (item.id === currentVal ? ' active' : '');
          const sw = getSwatch ? getSwatch(item) : null;
          card.innerHTML = `${sw ? `<span class="mv-swatch" style="background:${sw}"></span>` : ''}<span>${item.name}</span>`;
          card.addEventListener('click', () => {
            onPick(item.id);
            compiledDoll = compilePaperDollRecipe(recipe);
            renderRightPane();
            updateStatsBadge();
          });
          grid.appendChild(card);
        });
        rightPane.appendChild(grid);
      };

      if (activeCategory === 'skin') {
        addGroup('选择暖阳绘本肤色', PAPER_DOLL_OPTIONS.skinTones, recipe.skinTone, (v) => { recipe.skinTone = v; }, (x) => x.base);
      } else if (activeCategory === 'hair') {
        addGroup('发型款式（自动适配正/背/坐三姿态与耳发摆动）', PAPER_DOLL_OPTIONS.hairstyles, recipe.hairstyle, (v) => { recipe.hairstyle = v; });
        addGroup('发色色阶（4 阶暖光冷影）', PAPER_DOLL_OPTIONS.hairColors, recipe.hairColor, (v) => { recipe.hairColor = v; }, (x) => x.base);
      } else if (activeCategory === 'eyes') {
        addGroup('眼型（自动合成眨眼帧）', PAPER_DOLL_OPTIONS.eyeStyles, recipe.eyeStyle, (v) => { recipe.eyeStyle = v; });
        addGroup('宝石瞳色', PAPER_DOLL_OPTIONS.eyeColors, recipe.eyeColor, (v) => { recipe.eyeColor = v; }, (x) => x.mid);
      } else if (activeCategory === 'headwear') {
        addGroup('头饰（独立 part 1，走路带 1px 滞后回弹）', PAPER_DOLL_OPTIONS.headwear, recipe.headwear, (v) => { recipe.headwear = v; });
      } else if (activeCategory === 'top') {
        addGroup('上衣与外套（part 4/5/6）', PAPER_DOLL_OPTIONS.tops, recipe.top, (v) => { recipe.top = v; }, (x) => x.swatch);
      } else if (activeCategory === 'bottom') {
        addGroup('下装与裙摆（row ≥ 37 步态自然摆动）', PAPER_DOLL_OPTIONS.bottoms, recipe.bottom, (v) => { recipe.bottom = v; }, (x) => x.swatch);
      } else if (activeCategory === 'footwear') {
        addGroup('鞋袜（part 7/8，鞋底严格对齐 row 45）', PAPER_DOLL_OPTIONS.footwear, recipe.footwear, (v) => { recipe.footwear = v; }, (x) => x.swatch);
      } else if (activeCategory === 'accessory') {
        addGroup('不对称配饰与尾巴（含 part 9 行波摆尾）', PAPER_DOLL_OPTIONS.accessories, recipe.accessory, (v) => { recipe.accessory = v; });
      }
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
      activeTab = b.dataset.tab;
      renderRightPane();
    });
  });

  // 5 动作模式按钮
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
    profile: { anim: { idlePhase: 0, tapPhase: 0.6 }, vfx: compiledDoll.vfx }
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
    // 晴空柔和云朵
    ctx.fillStyle = 'rgba(255, 253, 246, 0.85)';
    const cloudX = ((t * 6) % (w + 60)) - 30;
    ctx.fillRect(Math.round(cloudX), 26, 36, 10);
    ctx.fillRect(Math.round(cloudX) + 8, 20, 20, 8);
    ctx.fillRect(Math.round((cloudX + 140) % (w + 60)) - 30, 42, 28, 8);

    // 几株微风晃动的像素野花与草簇
    const sway = Math.round(Math.sin(t * 2.2) * 1.2);
    const flowers = [[38, 165, '#fff3b0'], [238, 174, '#ffd1dc'], [66, 205, '#ffffff'], [216, 206, '#ffe27a']];
    for (let i = 0; i < flowers.length; i++) {
      const [fx, fy, fc] = flowers[i];
      ctx.fillStyle = '#538a3b';
      ctx.fillRect(fx, fy, 3, 7);
      ctx.fillStyle = fc;
      ctx.fillRect(fx - 2 + sway, fy - 3, 6, 4);
    }

    // 坐姿时绘制暖木矮长椅（位于角色身后下方）
    if (sitting) {
      const bx = 92;
      const by = 186;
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
      renderArticulatedPreview(stageCtx, sp, previewActor, 140, sitting ? 204 : 212, 3, simTime, blink);
    }

    rafId = requestAnimationFrame(tickPreview);
  }

  renderRightPane();
  updateStatsBadge();
  rafId = requestAnimationFrame(tickPreview);

  // Promise + 回调闭环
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
      recipe: cur.source === 'paper_doll' ? normalizePaperDollRecipe(recipe) : null,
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
      recipe: normalizePaperDollRecipe(recipe),
      build: getCurrentBuild()
    }),
    setTab(tab) {
      activeTab = tab;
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

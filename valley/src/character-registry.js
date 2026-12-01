// Mai Valley · 声明式角色注册中心与运行期热加载框架 (CharacterRegistry)
// 支持编译期内置资产包 (CHARACTER_MANIFEST + CHARACTER_SPRITE_PACKS) 与运行期动态注册/PNG 热加载/实时改名。

function hashString(str) {
  let h = 2166136261 >>> 0;
  const s = String(str || '');
  for (let i = 0; i < s.length; i++) {
    h ^= s.charCodeAt(i);
    h = Math.imul(h, 16777619) >>> 0;
  }
  return h >>> 0;
}

function hexToRgbTuple(hex) {
  const clean = String(hex || '#88c070').replace('#', '');
  const v = parseInt(clean.length === 3
    ? clean[0] + clean[0] + clean[1] + clean[1] + clean[2] + clean[2]
    : clean, 16) || 0;
  return [(v >> 16) & 255, (v >> 8) & 255, v & 255];
}

function rgbToHsv(r, g, b) {
  const rf = r / 255;
  const gf = g / 255;
  const bf = b / 255;
  const max = Math.max(rf, gf, bf);
  const min = Math.min(rf, gf, bf);
  const d = max - min;
  let h = 0;
  const s = max === 0 ? 0 : d / max;
  const v = max;
  if (d > 1e-5) {
    if (max === rf) h = ((gf - bf) / d + (gf < bf ? 6 : 0)) / 6;
    else if (max === gf) h = ((bf - rf) / d + 2) / 6;
    else h = ((rf - gf) / d + 4) / 6;
  }
  return [h, s, v];
}

// 从角色调色板自动提取代表色，支持零配置注册新角色时自动匹配粒子、挥风与气泡配色
export function deriveVfxFromPalette(palList) {
  const scored = [];
  if (Array.isArray(palList)) {
    for (let i = 0; i < palList.length; i++) {
      const hx = palList[i];
      const [r, g, b] = hexToRgbTuple(hx);
      const [h, s, v] = rgbToHsv(r, g, b);
      if (v > 0.28 && v < 0.96 && s > 0.22) {
        scored.push({ score: s * (0.6 + 0.4 * v), h, hx, r, g, b });
      }
    }
  }
  scored.sort((a, b) => b.score - a.score);
  const picked = [];
  for (let i = 0; i < scored.length && picked.length < 3; i++) {
    const item = scored[i];
    if (picked.length === 0 || picked.every((p) => {
      const dh = Math.abs(item.h - p.h);
      return dh > 0.08 && dh < 0.92;
    })) {
      picked.push(item);
    }
  }
  const fallback = [
    { hx: '#7ed964', r: 126, g: 217, b: 100 },
    { hx: '#f0c454', r: 240, g: 196, b: 84 },
    { hx: '#8ec8ff', r: 142, g: 200, b: 255 }
  ];
  while (picked.length < 3) {
    picked.push(fallback[picked.length]);
  }
  const [c1, c2, c3] = picked;
  return {
    emoteBurst: [c1.hx, c2.hx, '#fff6e5'],
    slashBurst: [c1.hx, c2.hx, c3.hx, '#fff8ea', '#e8d8b8'],
    greetBurst: [c1.hx, c2.hx, '#fff5cc'],
    wandTip: `rgba(${c1.r}, ${c1.g}, ${c1.b}, 1.0)`,
    ribbonCore: 'rgba(255, 250, 232, 1.0)',
    ribbonPrimary: `rgba(${c1.r}, ${c1.g}, ${c1.b}, 1.0)`,
    ribbonSecondary: `rgba(${c2.r}, ${c2.g}, ${c2.b}, 1.0)`,
    bubbleIcon: 'star',
    bubbleColors: [
      `rgba(${c1.r}, ${c1.g}, ${c1.b}, 1.0)`,
      `rgba(${c2.r}, ${c2.g}, ${c2.b}, 1.0)`
    ]
  };
}

// 10 部位弹簧关节自动切分规则（与 tools/extract_chibi_sprite.py 严格一致，支持浏览器端直接解码 PNG）
export function classifyChibiPartId(r, c, w, h, pose, hasTail) {
  const midX = w * 0.5;
  if (r <= 5) return 1;
  if (r <= 29) {
    if (c <= 5) return 2;
    if (c >= w - 6) return 3;
    return 0;
  }
  if (hasTail && r >= 31 && c >= Math.floor(midX + 8)) return 9;
  if (r >= 41) {
    if (pose === 'sit' && Math.abs(c - (midX - 0.5)) > 6.5) return 4;
    return c < midX ? 7 : 8;
  }
  if (c < midX - 7) return 5;
  if (c > midX + 6) return 6;
  return 4;
}

// 浏览器运行期直接将 RGBA 像素缓冲（如 1:1 透明 PNG 的 ImageData）无损编码为 10 部位关节 RLE 对象
export function buildSpriteFromRGBA(width, height, rgba, opts) {
  const options = opts || {};
  const pose = options.pose || 'stand';
  const hasTail = Boolean(options.hasTail);
  const blinkRgba = options.blinkRgba || null;
  const palMap = new Map();
  const palList = [];

  function getPalIdx(r, g, b) {
    const hx = '#' +
      r.toString(16).padStart(2, '0') +
      g.toString(16).padStart(2, '0') +
      b.toString(16).padStart(2, '0');
    let idx = palMap.get(hx);
    if (idx === undefined) {
      idx = palList.length;
      palMap.set(hx, idx);
      palList.push(hx);
    }
    return idx;
  }

  function encodeBuffer(buf) {
    const spans = [];
    for (let r = 0; r < height; r++) {
      let c = 0;
      while (c < width) {
        const off = (r * width + c) * 4;
        if (buf[off + 3] <= 128) {
          c++;
          continue;
        }
        const cidx = getPalIdx(buf[off], buf[off + 1], buf[off + 2]);
        const part = classifyChibiPartId(r, c, width, height, pose, hasTail);
        let len = 1;
        while (c + len < width) {
          const nOff = (r * width + (c + len)) * 4;
          if (buf[nOff + 3] <= 128) break;
          if (getPalIdx(buf[nOff], buf[nOff + 1], buf[nOff + 2]) !== cidx) break;
          if (classifyChibiPartId(r, c + len, width, height, pose, hasTail) !== part) break;
          len++;
        }
        spans.push([r, c, len, cidx, part]);
        c += len;
      }
    }
    return spans;
  }

  const openSpans = encodeBuffer(rgba);
  let minBodyC = width;
  let maxBodyC = -1;
  for (let i = 0; i < openSpans.length; i++) {
    const sp = openSpans[i];
    if (sp[4] === 9) continue;
    if (sp[1] < minBodyC) minBodyC = sp[1];
    if (sp[1] + sp[2] - 1 > maxBodyC) maxBodyC = sp[1] + sp[2] - 1;
  }
  const anchorX = maxBodyC >= minBodyC
    ? Math.floor((minBodyC + maxBodyC + 1) * 0.5)
    : Math.floor(width * 0.5);

  const out = { w: width, h: height, anchorX, pal: palList, open: openSpans };
  if (pose !== 'back') {
    if (blinkRgba) {
      out.blink = encodeBuffer(blinkRgba);
    } else {
      out.blink = out.open;
    }
  }
  return out;
}

function loadImageRGBA(url) {
  return new Promise((resolve, reject) => {
    const img = new Image();
    img.crossOrigin = 'anonymous';
    img.onload = () => {
      const cv = document.createElement('canvas');
      cv.width = img.naturalWidth || img.width;
      cv.height = img.naturalHeight || img.height;
      const cx = cv.getContext('2d', { willReadFrequently: true });
      cx.imageSmoothingEnabled = false;
      cx.drawImage(img, 0, 0);
      const data = cx.getImageData(0, 0, cv.width, cv.height);
      resolve({ w: cv.width, h: cv.height, data: data.data });
    };
    img.onerror = () => reject(new Error(`Failed to load character PNG: ${url}`));
    img.src = url;
  });
}

// 根据总人数自动计算前院弧形错落出生点（支持 1..N 任意数量伙伴同居）
export function autoCourtyardSpawn(index, total) {
  const n = Math.max(1, total || 1);
  if (n === 1) return { x: 0, y: 44, facingX: 1 };
  const row = Math.floor(index / 4);
  const inRow = index % 4;
  const colsInRow = Math.min(4, n - row * 4);
  const spread = Math.min(92, (colsInRow - 1) * 30);
  const t = colsInRow > 1 ? (inRow / (colsInRow - 1)) - 0.5 : 0;
  const x = Math.round(t * spread * 2 * 0.5);
  const y = Math.round(38 + (1 - Math.abs(t * 2)) * 8 + row * 16);
  return { x, y, facingX: x <= 0 ? 1 : -1 };
}

// 室外推门出屋时的自动扇形落位偏移（支持任意数量伙伴，不写死固定长度数组）
export function autoOutdoorReturnOffset(slotIndex) {
  const ring = Math.floor(slotIndex / 5) + 1;
  const k = slotIndex % 5;
  const angles = [0.18, Math.PI - 0.18, Math.PI * 0.5, 0.58, Math.PI - 0.58];
  const ang = angles[k];
  const radX = 22 * ring;
  const radY = 16 * ring;
  return [Math.round(Math.cos(ang) * radX), Math.round(Math.sin(ang) * radY)];
}

// 室内进屋时自动为任意数量伙伴分配不重叠初始站位与目标座位/休息点
export function autoIndoorCompanionPlan(slotIndex, seats) {
  const entryX = ((slotIndex % 2 === 0 ? -1 : 1) * (24 + Math.floor(slotIndex / 2) * 20));
  const clampedEntryX = Math.max(-110, Math.min(110, entryX));
  const entryY = Math.max(36, 54 - Math.floor(slotIndex / 3) * 10);
  if (seats && slotIndex < seats.length) {
    const st = seats[slotIndex];
    return { x: clampedEntryX, y: entryY, tx: st.x, ty: st.y, nextPose: 'sit_indoor' };
  }
  const angle = (slotIndex * 2.39996) % (Math.PI * 2);
  const tx = Math.round(Math.cos(angle) * 68);
  const ty = Math.round(28 + Math.sin(angle) * 22);
  return { x: clampedEntryX, y: entryY, tx, ty, nextPose: 'stand' };
}

// 声明式心情气泡像素图标渲染器（支持语义形状名或自定义 bubbleRects 像素矩阵）
export function drawCharacterBubbleIcon(ctx, bx, by, vfx) {
  const cfg = vfx || {};
  const cols = (cfg.bubbleColors && cfg.bubbleColors.length > 0)
    ? cfg.bubbleColors
    : ['rgba(120, 208, 96, 1.0)', 'rgba(248, 208, 102, 1.0)'];

  if (Array.isArray(cfg.bubbleRects) && cfg.bubbleRects.length > 0) {
    for (let i = 0; i < cfg.bubbleRects.length; i++) {
      const [dx, dy, w, h, ci] = cfg.bubbleRects[i];
      ctx.fillStyle = cols[Math.max(0, Math.min(cols.length - 1, ci || 0))];
      ctx.fillRect(bx + dx, by + dy, w, h);
    }
    return;
  }

  const icon = cfg.bubbleIcon || 'star';
  if (icon === 'leaf') {
    ctx.fillStyle = cols[0];
    ctx.fillRect(bx - 2, by - 3, 2, 2);
    ctx.fillRect(bx + 1, by - 3, 2, 2);
    ctx.fillRect(bx - 2, by, 2, 2);
    ctx.fillRect(bx + 1, by, 2, 2);
    ctx.fillStyle = cols[1] || cols[0];
    ctx.fillRect(bx - 1, by - 1, 3, 1);
  } else if (icon === 'fish') {
    ctx.fillStyle = cols[0];
    ctx.fillRect(bx - 3, by - 2, 5, 4);
    ctx.fillRect(bx + 2, by - 3, 2, 2);
    ctx.fillStyle = cols[1] || cols[0];
    ctx.fillRect(bx - 1, by - 4, 1, 2);
  } else if (icon === 'ribbon') {
    ctx.fillStyle = cols[0];
    ctx.fillRect(bx - 2, by - 3, 5, 4);
    ctx.fillRect(bx - 3, by - 1, 2, 2);
    ctx.fillStyle = cols[1] || cols[0];
    ctx.fillRect(bx - 3, by + 1, 2, 2);
    ctx.fillStyle = cols[2] || cols[0];
    ctx.fillRect(bx, by - 2, 2, 2);
  } else if (icon === 'heart') {
    ctx.fillStyle = cols[0];
    ctx.fillRect(bx - 3, by - 3, 2, 2);
    ctx.fillRect(bx + 1, by - 3, 2, 2);
    ctx.fillRect(bx - 3, by - 1, 6, 2);
    ctx.fillRect(bx - 2, by + 1, 4, 1);
    ctx.fillRect(bx - 1, by + 2, 2, 1);
  } else if (icon === 'note') {
    ctx.fillStyle = cols[0];
    ctx.fillRect(bx - 2, by - 4, 5, 2);
    ctx.fillRect(bx - 2, by - 2, 1, 4);
    ctx.fillRect(bx + 2, by - 2, 1, 4);
    ctx.fillStyle = cols[1] || cols[0];
    ctx.fillRect(bx - 3, by + 1, 2, 2);
    ctx.fillRect(bx + 1, by + 1, 2, 2);
  } else {
    // Default 'star'
    ctx.fillStyle = cols[0];
    ctx.fillRect(bx - 1, by - 4, 3, 7);
    ctx.fillRect(bx - 3, by - 2, 7, 3);
    ctx.fillStyle = cols[1] || 'rgba(240, 188, 72, 1.0)';
    ctx.fillRect(bx, by - 1, 1, 1);
  }
}

export function normalizeCharacterSpec(rawSpec, index, total, spritePack) {
  if (!rawSpec || !rawSpec.id) {
    throw new Error('Character spec requires a non-empty "id" field.');
  }
  const id = String(rawSpec.id).trim();
  const name = String(rawSpec.name || id).trim();
  const shortLabel = String(rawSpec.shortLabel || name).trim();
  const h = hashString(id);
  const phaseUnit = (h % 1000) / 1000;

  const autoVfx = deriveVfxFromPalette(spritePack && spritePack.front ? spritePack.front.pal : null);
  const rawVfx = rawSpec.vfx || {};
  const vfx = {
    emoteBurst: rawVfx.emoteBurst || autoVfx.emoteBurst,
    slashBurst: rawVfx.slashBurst || autoVfx.slashBurst,
    greetBurst: rawVfx.greetBurst || autoVfx.greetBurst,
    wandTip: rawVfx.wandTip || autoVfx.wandTip,
    ribbonCore: rawVfx.ribbonCore || autoVfx.ribbonCore,
    ribbonPrimary: rawVfx.ribbonPrimary || autoVfx.ribbonPrimary,
    ribbonSecondary: rawVfx.ribbonSecondary || autoVfx.ribbonSecondary,
    bubbleIcon: rawVfx.bubbleIcon || autoVfx.bubbleIcon,
    bubbleColors: rawVfx.bubbleColors || autoVfx.bubbleColors,
    bubbleRects: rawVfx.bubbleRects || null
  };

  const rawAnim = rawSpec.anim || {};
  const anim = {
    idlePhase: Number.isFinite(rawAnim.idlePhase) ? rawAnim.idlePhase : Number((phaseUnit * 6.28).toFixed(2)),
    tapPhase: Number.isFinite(rawAnim.tapPhase) ? rawAnim.tapPhase : Number((((phaseUnit + 0.37) % 1) * 6.28).toFixed(2)),
    blinkOffset: Number.isFinite(rawAnim.blinkOffset) ? rawAnim.blinkOffset : Number((phaseUnit * 3.6).toFixed(2)),
    blinkPeriod: Number.isFinite(rawAnim.blinkPeriod) ? rawAnim.blinkPeriod : Number((3.75 + (h % 7) * 0.09).toFixed(2))
  };

  const defSpawn = autoCourtyardSpawn(index || 0, total || 1);
  const rawSpawn = rawSpec.spawn || {};
  const spawn = {
    x: Number.isFinite(rawSpawn.x) ? rawSpawn.x : defSpawn.x,
    y: Number.isFinite(rawSpawn.y) ? rawSpawn.y : defSpawn.y,
    facingX: rawSpawn.facingX === -1 ? -1 : (rawSpawn.facingX === 1 ? 1 : defSpawn.facingX)
  };

  return {
    id,
    name,
    shortLabel,
    hasTail: Boolean(rawSpec.hasTail),
    spawn,
    anim,
    vfx,
    assets: rawSpec.assets ? Object.assign({}, rawSpec.assets) : null
  };
}

export function createCharacterRegistry(manifestDoc, initialSpritePacks) {
  const specsById = new Map();
  const order = [];
  const spritesById = new Map();

  const rawList = (manifestDoc && Array.isArray(manifestDoc.characters)) ? manifestDoc.characters : [];
  let defaultActiveId = (manifestDoc && manifestDoc.defaultActiveId) || (rawList[0] && rawList[0].id) || null;

  if (initialSpritePacks) {
    const keys = Object.keys(initialSpritePacks);
    for (let i = 0; i < keys.length; i++) {
      spritesById.set(keys[i], initialSpritePacks[keys[i]]);
    }
  }

  for (let i = 0; i < rawList.length; i++) {
    const item = rawList[i];
    const pack = spritesById.get(item.id) || item.sprites || null;
    if (item.sprites && !spritesById.has(item.id)) {
      spritesById.set(item.id, item.sprites);
    }
    const norm = normalizeCharacterSpec(item, i, rawList.length, pack);
    specsById.set(norm.id, norm);
    order.push(norm.id);
  }

  function getFallbackPack() {
    for (let i = 0; i < order.length; i++) {
      const p = spritesById.get(order[i]);
      if (p && p.front) return p;
    }
    return null;
  }

  return {
    getDefaultActiveId() {
      return (defaultActiveId && specsById.has(defaultActiveId)) ? defaultActiveId : (order[0] || null);
    },
    list() {
      return order.map((id) => specsById.get(id)).filter(Boolean);
    },
    get(id) {
      return specsById.get(id) || null;
    },
    has(id) {
      return specsById.has(id);
    },
    getSprites(id) {
      return spritesById.get(id) || getFallbackPack();
    },
    selectSprite(actor) {
      const sitting = actor.pose === 'sit_chair' || actor.pose === 'sit_fire' || actor.pose === 'sit_indoor';
      const pack = spritesById.get(actor.charId) || getFallbackPack();
      if (!pack) return null;
      if (sitting) return pack.sit || pack.front;
      return actor.facingUp ? (pack.back || pack.front) : pack.front;
    },
    register(rawSpec, spritePack) {
      const id = String(rawSpec && rawSpec.id || '').trim();
      if (!id) throw new Error('register() requires spec.id');
      const pack = spritePack || rawSpec.sprites || spritesById.get(id) || getFallbackPack();
      if (pack) spritesById.set(id, pack);
      const isExisting = specsById.has(id);
      const idx = isExisting ? order.indexOf(id) : order.length;
      const norm = normalizeCharacterSpec(rawSpec, idx, isExisting ? order.length : order.length + 1, pack);
      specsById.set(id, norm);
      if (!isExisting) order.push(id);
      if (!defaultActiveId) defaultActiveId = id;
      return norm;
    },
    update(id, patch) {
      const cur = specsById.get(id);
      if (!cur) return null;
      const merged = Object.assign({}, cur, patch || {}, {
        id: cur.id,
        spawn: Object.assign({}, cur.spawn, (patch && patch.spawn) || {}),
        anim: Object.assign({}, cur.anim, (patch && patch.anim) || {}),
        vfx: Object.assign({}, cur.vfx, (patch && patch.vfx) || {})
      });
      if (patch && patch.name && !(patch && patch.shortLabel) && cur.shortLabel === cur.name) {
        merged.shortLabel = patch.name;
      }
      if (patch && patch.sprites) {
        spritesById.set(id, Object.assign({}, spritesById.get(id) || {}, patch.sprites));
      }
      const norm = normalizeCharacterSpec(merged, order.indexOf(id), order.length, spritesById.get(id));
      specsById.set(id, norm);
      return norm;
    },
    unregister(id) {
      if (!specsById.has(id)) return false;
      specsById.delete(id);
      spritesById.delete(id);
      const idx = order.indexOf(id);
      if (idx >= 0) order.splice(idx, 1);
      if (defaultActiveId === id) defaultActiveId = order[0] || null;
      return true;
    },
    async registerFromUrls(specWithUrls) {
      const urls = (specWithUrls && specWithUrls.urls) || {};
      if (!urls.front) {
        throw new Error('registerFromUrls() requires urls.front PNG path.');
      }
      const hasTail = Boolean(specWithUrls.hasTail);
      const frontImg = await loadImageRGBA(urls.front);
      const frontBlinkImg = urls.frontBlink ? await loadImageRGBA(urls.frontBlink) : null;
      const backImg = urls.back ? await loadImageRGBA(urls.back) : frontImg;
      const sitImg = urls.sit ? await loadImageRGBA(urls.sit) : frontImg;
      const sitBlinkImg = urls.sitBlink ? await loadImageRGBA(urls.sitBlink) : null;

      const pack = {
        front: buildSpriteFromRGBA(frontImg.w, frontImg.h, frontImg.data, {
          pose: 'stand',
          hasTail,
          blinkRgba: frontBlinkImg ? frontBlinkImg.data : null
        }),
        back: buildSpriteFromRGBA(backImg.w, backImg.h, backImg.data, {
          pose: 'back',
          hasTail
        }),
        sit: buildSpriteFromRGBA(sitImg.w, sitImg.h, sitImg.data, {
          pose: 'sit',
          hasTail,
          blinkRgba: sitBlinkImg ? sitBlinkImg.data : null
        })
      };
      return this.register(specWithUrls, pack);
    }
  };
}

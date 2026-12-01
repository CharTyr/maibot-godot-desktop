// Mai Valley · P4/P9 多房型切面室内渲染器（主屋 Lv1-3 + 6 种特色居民房型室内）
// 兼容 bundle_single_html.py 单文件 IIFE 打包：仅使用命名 import 与 export const/function，内部符号统一 ir 前缀。
import {
  MATERIAL_RAMPS,
  HOUSE_COLOR_SCHEMES,
  resolveHouseColorScheme
} from './palette.js';
import {
  FURNITURE_CATALOG,
  resolveWallFloorThemeId,
  renderWallFloorTheme,
  renderFurnitureSprite
} from './sprites-furniture.js';
import {
  HOUSE_TYPES,
  getHouseIndoorLayout,
  getRoomSeatSpots
} from './world-data.js';

export const INDOOR_VOID_BG = '#171210';

const IR_OUT = '#422A2D';
const IR_AO = '#39324A';

function irClamp(v, lo, hi) {
  return v < lo ? lo : (v > hi ? hi : v);
}

function irDefaultFillDepth(ctx, x, y, w, h, hex, alphaStr) {
  const rx = Math.round(x);
  const ry = Math.round(y);
  const rw = Math.round(w);
  const rh = Math.round(h);
  if (rw <= 0 || rh <= 0) return;
  const a = (alphaStr === undefined || alphaStr === null) ? '1.0' : String(alphaStr);
  if (a !== '1.0') {
    ctx.clearRect(rx, ry, rw, rh);
    const clean = hex.charAt(0) === '#' ? hex.slice(1) : hex;
    const n = parseInt(clean, 16) || 0;
    ctx.fillStyle = 'rgba(' + ((n >> 16) & 255) + ',' + ((n >> 8) & 255) + ',' + (n & 255) + ',' + a + ')';
  } else {
    ctx.fillStyle = hex;
  }
  ctx.fillRect(rx, ry, rw, rh);
}

function irMakeDrawHelpers(ctx, ox, oy) {
  const rect = (x, y, w, h, hex) => {
    const rw = Math.round(w);
    const rh = Math.round(h);
    if (rw <= 0 || rh <= 0) return;
    ctx.fillStyle = hex;
    ctx.fillRect(Math.round(ox + x), Math.round(oy + y), rw, rh);
  };
  const box = (x, y, w, h, fillHex, outHex) => {
    const rw = Math.round(w);
    const rh = Math.round(h);
    if (rw <= 0 || rh <= 0) return;
    rect(x, y, rw, rh, outHex || IR_OUT);
    if (rw > 2 && rh > 2) rect(x + 1, y + 1, rw - 2, rh - 2, fillHex);
  };
  const rgbaRect = (x, y, w, h, rgba) => {
    const rw = Math.round(w);
    const rh = Math.round(h);
    if (rw <= 0 || rh <= 0) return;
    ctx.fillStyle = rgba;
    ctx.fillRect(Math.round(ox + x), Math.round(oy + y), rw, rh);
  };
  return { rect, box, rgbaRect };
}

/**
 * 根据房型、外观配色方案与自定义覆写，解析室内壁纸、地板与建筑点缀色阶。
 */
export function resolveIndoorThemes(houseTypeId, level, colorSchemeId, wallpaperOverride, floorOverride) {
  const ht = HOUSE_TYPES[houseTypeId] || HOUSE_TYPES.wood_cottage;
  const layout = getHouseIndoorLayout(houseTypeId, level);
  const scheme = colorSchemeId
    ? resolveHouseColorScheme(colorSchemeId, ht.id, 0)
    : resolveHouseColorScheme(ht.colorSchemes && ht.colorSchemes[0], ht.id, 0);

  let wpId = wallpaperOverride || null;
  let flId = floorOverride || null;

  if ((!wpId || !flId) && colorSchemeId && ht.colorSchemeThemes && ht.colorSchemeThemes[colorSchemeId]) {
    if (!wpId) wpId = ht.colorSchemeThemes[colorSchemeId].wallpaper;
    if (!flId) flId = ht.colorSchemeThemes[colorSchemeId].floor;
  }
  if ((!wpId || !flId) && typeof colorSchemeId === 'string' && HOUSE_COLOR_SCHEMES[colorSchemeId]) {
    const sc = HOUSE_COLOR_SCHEMES[colorSchemeId];
    if (!wpId && sc.indoorWallpaper) wpId = sc.indoorWallpaper;
    if (!flId && sc.indoorFloor) flId = sc.indoorFloor;
  }
  if (!wpId) wpId = layout.defaultWallpaper || 'wall_cream_floral';
  if (!flId) flId = layout.defaultFloor || 'floor_honey_oak';

  const roofRamp = MATERIAL_RAMPS[scheme.roof] || MATERIAL_RAMPS.roof_terracotta;
  const wallRamp = MATERIAL_RAMPS[scheme.wall] || MATERIAL_RAMPS.wall_cream;
  const trimRamp = MATERIAL_RAMPS[scheme.trim] || MATERIAL_RAMPS.wood_oak;
  const doorRamp = MATERIAL_RAMPS[scheme.door] || MATERIAL_RAMPS.fabric_teal;

  return {
    wallpaperId: resolveWallFloorThemeId(wpId),
    floorId: resolveWallFloorThemeId(flId),
    scheme,
    roofRamp,
    wallRamp,
    trimRamp,
    doorRamp
  };
}

/**
 * 判断室内坐标 (x, y) 是否位于房间可行走地面范围内（支持圆形蘑菇屋与两层树屋）。
 */
export function isPointInsideRoom(houseTypeId, x, y, level) {
  const layout = getHouseIndoorLayout(houseTypeId, level);
  const b = layout.bounds;
  if (layout.roomShape === 'round' && layout.roundRadius) {
    const rr = layout.roundRadius;
    const nx = (x - rr.cx) / Math.max(1, rr.rx - 4);
    const ny = (y - rr.cy) / Math.max(1, rr.ry - 4);
    return nx * nx + ny * ny <= 1.0;
  }
  return x >= b.minX + 2 && x <= b.maxX - 2 && y >= b.minY + 2 && y <= b.maxY - 2;
}

// =========================================================================
// LIVE SKY WINDOWS + SLATTED SUNBEAMS + PASSING WINDMILL SHADOW
// =========================================================================

function irDrawLiveWindow(ctx, h, ox, oy, win, opts) {
  const {
    time = 0, duskMix = 0, nightMix = 0, rainMix = 0,
    trimRamp = MATERIAL_RAMPS.wood_oak,
    curtainRamp = MATERIAL_RAMPS.fabric_cream,
    windmillShadowPhase = null,
    isTreeLeafy = false
  } = opts;

  const wx = Math.round(win.x);
  const wy = Math.round(win.y);
  const ww = Math.round(win.w || 28);
  const wh = Math.round(win.h || 28);
  const x0 = Math.round(wx - ww * 0.5);
  const y0 = Math.round(wy - wh * 0.5);
  const shape = win.shape || 'rect';

  // Sky palette synced to sunny day / golden dusk / starry night / rain
  let skyTop = '#84B5D4';
  let skyMid = '#9CCEE8';
  let skyBot = '#D8F0FA';
  let hillCol = '#6A8F44';
  let hillLit = '#95B04C';
  if (nightMix > 0.45) {
    skyTop = '#273152';
    skyMid = '#33446D';
    skyBot = '#445D8E';
    hillCol = '#2B4036';
    hillLit = '#395244';
  } else if (duskMix > 0.3) {
    skyTop = '#AE5843';
    skyMid = '#E5816E';
    skyBot = '#F6DC8C';
    hillCol = '#466E44';
    hillLit = '#6A8F44';
  } else if (rainMix > 0.25) {
    skyTop = '#6E7B90';
    skyMid = '#94A0B0';
    skyBot = '#BCC4CE';
    hillCol = '#466E44';
    hillLit = '#5B784C';
  }

  // Subtle drop shadow under window frame
  h.rgbaRect(x0 - 2, y0 + wh, ww + 4, 3, 'rgba(34, 24, 38, 0.26)');

  const drawSkyInside = (gx, gy, gw, gh) => {
    const h1 = Math.max(1, Math.floor(gh * 0.42));
    const h2 = Math.max(1, Math.floor(gh * 0.32));
    const h3 = Math.max(1, gh - h1 - h2);
    h.rect(gx, gy, gw, h1, skyTop);
    h.rect(gx, gy + h1, gw, h2, skyMid);
    h.rect(gx, gy + h1 + h2, gw, h3, skyBot);

    if (nightMix > 0.45) {
      // Twinkling pixel stars & crescent moon
      const tw = (Math.floor(time * 2.4 + wx) & 1) === 0;
      h.rect(gx + 4, gy + 4, 2, 2, tw ? '#FFF9D6' : '#FFE58F');
      h.rect(gx + gw - 7, gy + 7, 1, 1, '#FAF4E6');
      h.rect(gx + Math.floor(gw * 0.45), gy + 9, 1, 1, '#D8F0FA');
      if (gw >= 20) {
        h.rect(gx + gw - 9, gy + 3, 4, 4, '#FFE58F');
        h.rect(gx + gw - 7, gy + 3, 3, 3, skyTop);
      }
      // Subtle night hillside
      h.rect(gx, gy + gh - 5, gw, 5, hillCol);
    } else {
      // Drifting sunlit cumulus cloud
      const cloudSpan = Math.max(8, gw - 6);
      const clX = gx + 2 + (Math.floor(time * 2.0 + Math.abs(wx) * 0.3) % cloudSpan) - 2;
      h.rect(Math.max(gx, clX), gy + 5, Math.min(7, gx + gw - Math.max(gx, clX)), 3, '#FDFBF4');
      h.rect(Math.max(gx, clX + 2), gy + 3, Math.min(4, gx + gw - Math.max(gx, clX + 2)), 2, '#FDFBF4');
      // Distant meadow hills or leafy oak canopy outside treehouse windows
      if (isTreeLeafy) {
        h.rect(gx, gy + gh - 7, gw, 7, '#466E44');
        for (let lx = gx; lx < gx + gw; lx += 5) {
          h.rect(lx, gy + gh - 9 + ((lx + wx) & 1), 4, 3, '#6A8F44');
          h.rect(lx + 1, gy + gh - 10 + ((lx + wx) & 1), 2, 1, '#95B04C');
        }
      } else {
        h.rect(gx, gy + gh - 5, gw, 5, hillCol);
        h.rect(gx, gy + gh - 6, Math.floor(gw * 0.65), 2, hillLit);
      }
    }

    // Passing windmill blade shadow across sky glass (windmill_tower signature touch!)
    if (windmillShadowPhase !== null) {
      const sweep = ((windmillShadowPhase % (Math.PI * 0.5)) / (Math.PI * 0.5));
      if (sweep < 0.34) {
        const band = Math.round((sweep / 0.34) * (gw + gh)) - gh;
        for (let dy = 0; dy < gh; dy++) {
          const sx = gx + band + Math.round(dy * 0.65);
          const bx0 = Math.max(gx, sx);
          const bx1 = Math.min(gx + gw, sx + 5);
          if (bx1 > bx0) {
            h.rgbaRect(bx0, gy + dy, bx1 - bx0, 1, 'rgba(42, 34, 58, 0.34)');
          }
        }
      }
    }

    // Live rain streaks
    if (rainMix > 0.05) {
      const drops = Math.max(3, Math.floor(gw / 6));
      for (let ri = 0; ri < drops; ri++) {
        const rx = gx + 2 + ((ri * 7 + Math.floor(time * 8)) % Math.max(2, gw - 4));
        const ry = gy + 1 + ((ri * 11 + Math.floor(time * 26)) % Math.max(2, gh - 4));
        h.rgbaRect(rx, ry, 1, 3, 'rgba(216, 240, 250, 0.85)');
      }
    }
  };

  if (shape === 'round') {
    const r = Math.floor(Math.min(ww, wh) * 0.5);
    const cx = wx;
    const cy = wy;
    // Outer warm wood porthole ring
    for (let dy = -r; dy <= r; dy++) {
      for (let dx = -r; dx <= r; dx++) {
        const d = Math.hypot(dx, dy);
        if (d <= r + 0.35) {
          if (d >= r - 0.7) {
            h.rect(cx + dx, cy + dy, 1, 1, IR_OUT);
          } else if (d >= r - 2.6) {
            h.rect(cx + dx, cy + dy, 1, 1, (dx < 0 && dy < 0) ? trimRamp[0] : (dy < 0 ? trimRamp[1] : trimRamp[3]));
          }
        }
      }
    }
    // Clipped circular sky pane
    ctx.save();
    ctx.beginPath();
    ctx.arc(Math.round(ox + cx) + 0.5, Math.round(oy + cy) + 0.5, Math.max(3, r - 2.5), 0, Math.PI * 2);
    ctx.clip();
    drawSkyInside(cx - r + 2, cy - r + 2, (r - 2) * 2, (r - 2) * 2);
    // Crisp cross mullions inside round porthole
    h.rect(cx - 1, cy - r + 2, 2, (r - 2) * 2, trimRamp[2]);
    h.rect(cx - r + 2, cy - 1, (r - 2) * 2, 2, trimRamp[2]);
    // Sunlight diagonal glass glint
    h.rgbaRect(cx - r + 4, cy - r + 4, 2, 2, 'rgba(253, 251, 244, 0.7)');
    ctx.restore();
    // Cute curved wooden sill
    h.box(cx - r - 1, cy + r - 1, (r + 1) * 2, 4, trimRamp[1], IR_OUT);
    return;
  }

  // Rectangular, Arched, or Bay window frame
  const isArch = shape === 'arch';
  const isBay = shape === 'bay';
  const gx = x0 + 3;
  const gy = y0 + 3;
  const gw = Math.max(8, ww - 6);
  const gh = Math.max(8, wh - 6);

  if (isArch) {
    const ar = Math.floor(ww * 0.5);
    const archCy = y0 + ar;
    // Outer stone/wood arch frame
    for (let yy = y0; yy < y0 + wh; yy++) {
      for (let xx = x0; xx < x0 + ww; xx++) {
        if (yy < archCy) {
          const d = Math.hypot(xx - wx, yy - archCy);
          if (d > ar + 0.3) continue;
          if (d >= ar - 0.8) h.rect(xx, yy, 1, 1, IR_OUT);
          else if (d >= ar - 3.2) h.rect(xx, yy, 1, 1, xx < wx ? trimRamp[0] : trimRamp[2]);
        } else if (xx <= x0 + 2 || xx >= x0 + ww - 3 || yy >= y0 + wh - 3) {
          const isEdge = (xx === x0 || xx === x0 + ww - 1 || yy === y0 + wh - 1);
          h.rect(xx, yy, 1, 1, isEdge ? IR_OUT : (xx <= x0 + 2 ? trimRamp[1] : trimRamp[3]));
        }
      }
    }
    ctx.save();
    ctx.beginPath();
    ctx.arc(Math.round(ox + wx), Math.round(oy + archCy), Math.max(4, ar - 3), Math.PI, 0);
    ctx.lineTo(Math.round(ox + gx + gw), Math.round(oy + gy + gh));
    ctx.lineTo(Math.round(ox + gx), Math.round(oy + gy + gh));
    ctx.closePath();
    ctx.clip();
    drawSkyInside(gx, gy, gw, gh);
    h.rect(wx - 1, gy, 2, gh, trimRamp[0]);
    h.rect(gx, y0 + Math.floor(wh * 0.52), gw, 2, trimRamp[0]);
    ctx.restore();
    // Arch keystone accent + chunky wooden sill
    h.rect(wx - 2, y0 + 1, 4, 3, MATERIAL_RAMPS.stone_warm[0]);
    h.box(x0 - 2, y0 + wh - 2, ww + 4, 5, trimRamp[1], IR_OUT);
    h.rect(x0 - 1, y0 + wh - 1, ww + 2, 1, trimRamp[0]);
    return;
  }

  // Standard Casement or Wide Bay Window
  h.box(x0, y0, ww, wh, trimRamp[3], IR_OUT);
  h.rect(x0 + 1, y0 + 1, ww - 2, 2, trimRamp[1]);
  drawSkyInside(gx, gy, gw, gh);

  // Mullions (bay window has 2 vertical mullions = 3 tall sunlit panes!)
  if (isBay && gw >= 28) {
    const m1 = gx + Math.floor(gw / 3);
    const m2 = gx + Math.floor((gw * 2) / 3);
    h.rect(m1, gy, 2, gh, '#FAF4E6');
    h.rect(m2, gy, 2, gh, '#FAF4E6');
    h.rect(gx, gy + Math.floor(gh * 0.5), gw, 2, '#FAF4E6');
  } else {
    h.rect(wx - 1, gy, 2, gh, '#FAF4E6');
    h.rect(gx, gy + Math.floor(gh * 0.48), gw, 2, '#FAF4E6');
  }

  // Soft tied-back storybook curtains tucked neatly at left & right edges
  const curW = Math.min(4, Math.max(3, Math.floor(gw * 0.16)));
  for (let cy = 0; cy < gh; cy++) {
    const pinch = (cy > gh * 0.55 && cy < gh * 0.78) ? 1 : 0;
    const cw = Math.max(2, curW - pinch);
    h.rect(gx, gy + cy, cw, 1, cy % 3 === 0 ? curtainRamp[0] : curtainRamp[1]);
    h.rect(gx + gw - cw, gy + cy, cw, 1, cy % 3 === 0 ? curtainRamp[1] : curtainRamp[2]);
  }
  // Curtain tie ribbons
  h.rect(gx, gy + Math.floor(gh * 0.65), curW, 1, MATERIAL_RAMPS.fabric_ochre[1]);
  h.rect(gx + gw - curW, gy + Math.floor(gh * 0.65), curW, 1, MATERIAL_RAMPS.fabric_ochre[1]);

  // Sunlit window sill & tiny herb pot on bay/cottage sill
  h.box(x0 - 2, y0 + wh - 2, ww + 4, 5, trimRamp[1], IR_OUT);
  h.rect(x0 - 1, y0 + wh - 1, ww + 2, 1, trimRamp[0]);
  if (isBay || ww >= 28) {
    const px = x0 + 5;
    const py = y0 + wh - 6;
    h.rect(px, py + 2, 4, 3, MATERIAL_RAMPS.terracotta_pot[1]);
    h.rect(px - 1, py, 6, 2, MATERIAL_RAMPS.foliage_meadow[1]);
    h.rect(px + 1, py - 1, 2, 1, MATERIAL_RAMPS.foliage_flower[0]);
  }
}

function irDrawWindowSunbeams(ctx, h, ox, oy, layout, opts) {
  const { time = 0, duskMix = 0, nightMix = 0, rainMix = 0, windmillShadowPhase = null } = opts;
  if (rainMix > 0.72) return;
  const windows = layout.windows || [];
  const floorTopY = layout.bounds.minY;
  const floorBotY = layout.bounds.maxY;

  let beamRgba = 'rgba(255, 245, 196, 0.14)';
  let moteHex = '#FFF9D6';
  if (nightMix > 0.45) {
    beamRgba = 'rgba(134, 174, 242, 0.11)';
    moteHex = '#D8F0FA';
  } else if (duskMix > 0.3) {
    beamRgba = 'rgba(255, 182, 92, 0.17)';
    moteHex = '#FFE58F';
  }

  for (let i = 0; i < windows.length; i++) {
    const win = windows[i];
    // Skip side/lower windows far below the main north wall except gentle floor glow
    const beamStartY = Math.max(floorTopY + 1, win.y + Math.floor((win.h || 28) * 0.5) + 4);
    if (beamStartY > floorBotY - 12) continue;
    const beamLen = Math.min(46, floorBotY - beamStartY - 8);
    const halfW = Math.floor((win.w || 28) * 0.44);

    // Optional passing windmill sail shadow dimming the floor beam gently!
    let bladeDim = 1.0;
    if (windmillShadowPhase !== null && i === 0) {
      const sw = ((windmillShadowPhase % (Math.PI * 0.5)) / (Math.PI * 0.5));
      if (sw < 0.32) bladeDim = 0.52;
    }

    ctx.save();
    if (bladeDim < 0.99) ctx.globalAlpha = bladeDim;
    // Slatted shafts (06_slatted_window vibe: split into left & right panes by mullion shadow!)
    for (let s = 0; s < beamLen; s += 2) {
      const slant = Math.round(s * 0.36);
      const sy = beamStartY + s;
      // Left pane shaft
      h.rgbaRect(win.x - halfW + slant, sy, Math.max(3, halfW - 2), 2, beamRgba);
      // Right pane shaft
      h.rgbaRect(win.x + 2 + slant, sy, Math.max(3, halfW - 2), 2, beamRgba);
    }
    ctx.restore();

    // Gentle drifting sunlit dust motes inside the shaft
    if (nightMix < 0.45) {
      for (let mi = 0; mi < 3; mi++) {
        const mx = win.x - halfW + 4 + ((mi * 9 + Math.floor(time * 2.5)) % Math.max(6, halfW * 2 - 4)) + mi * 3;
        const my = beamStartY + 4 + ((mi * 11 + Math.floor(Math.sin(time * 1.4 + mi * 2.1) * 4) + 12) % Math.max(8, beamLen - 6));
        h.rect(mx, my, 1, 1, moteHex);
      }
    }
  }
}

// =========================================================================
// BESPOKE ROOM ARCHITECTURE RENDERERS (MAIN + ALL 6 RESIDENT HOUSE TYPES)
// =========================================================================

function irDrawExitWelcomeMat(h, layout, themes, time, hovered) {
  const dw = layout.doorway;
  if (!dw) return;
  const cx = Math.round((dw.minX + dw.maxX) * 0.5);
  const matW = Math.max(38, (dw.maxX - dw.minX) - 2);
  const matX = Math.round(cx - matW * 0.5);
  const matY = Math.round(dw.y - 12);

  // Wooden door threshold strip
  h.box(matX - 4, dw.y - 2, matW + 8, 9, themes.trimRamp[2], IR_OUT);
  h.rect(matX - 3, dw.y - 1, matW + 6, 2, themes.trimRamp[0]);

  // Cozy woven welcome doormat
  h.box(matX, matY, matW, 13, hovered ? '#E6C490' : '#C99862', IR_OUT);
  h.box(matX + 2, matY + 2, matW - 4, 9, hovered ? '#F2DE9B' : '#DFB553', themes.trimRamp[3]);
  // Woven side fringe
  for (let fy = matY + 2; fy < matY + 11; fy += 2) {
    h.rect(matX - 2, fy, 2, 1, '#FAF4E6');
    h.rect(matX + matW, fy, 2, 1, '#FAF4E6');
  }
  // Subtle animated golden downward exit chevron
  const bob = Math.round(Math.sin(time * 4.2) * 0.9);
  const arrCol = hovered ? '#FFF9D6' : '#FAF4E6';
  h.rect(cx - 3, matY + 4 + bob, 7, 2, arrCol);
  h.rect(cx - 2, matY + 6 + bob, 5, 2, '#FFE58F');
  h.rect(cx - 1, matY + 8 + bob, 3, 1, '#C79642');
}

function irDrawBottomCutawayWall(h, b, dw, outerCol, capCol) {
  const y = b.maxY;
  const leftW = Math.max(0, dw.minX - (b.minX - 6));
  const rightX = dw.maxX;
  const rightW = Math.max(0, (b.maxX + 6) - dw.maxX);
  if (leftW > 0) {
    h.box(b.minX - 6, y, leftW, 8, outerCol, '#281B1D');
    h.rect(b.minX - 4, y + 1, Math.max(1, leftW - 3), 2, capCol);
  }
  if (rightW > 0) {
    h.box(rightX, y, rightW, 8, outerCol, '#281B1D');
    h.rect(rightX + 1, y + 1, Math.max(1, rightW - 3), 2, capCol);
  }
}

function irDrawStandardRectRoomShell(ctx, h, ox, oy, houseTypeId, level, layout, themes, opts) {
  const b = layout.bounds;
  const wallH = layout.wallHeight || 54;
  const topY = b.minY - wallH;
  const roomW = b.maxX - b.minX;
  const floorH = b.maxY - b.minY;

  const isStone = houseTypeId === 'stone_library';
  const isLog = houseTypeId === 'wood_cottage';
  const shellOut = isStone ? MATERIAL_RAMPS.stone_slate[4] : MATERIAL_RAMPS.wood_dark[4];
  const shellFill = isStone ? MATERIAL_RAMPS.stone_field[3] : MATERIAL_RAMPS.wood_dark[2];
  const shellCap = isStone ? MATERIAL_RAMPS.stone_field[1] : themes.trimRamp[1];

  // Outer cutaway architectural frame
  h.box(b.minX - 8, topY - 8, roomW + 16, wallH + floorH + 16, shellOut, '#24181A');
  h.box(b.minX - 5, topY - 5, roomW + 10, wallH + floorH + 10, shellFill, IR_OUT);
  // Subtle roof-colored eaves band at very top cutaway rim
  h.rect(b.minX - 4, topY - 4, roomW + 8, 3, themes.roofRamp[2]);
  h.rect(b.minX - 4, topY - 4, roomW + 8, 1, themes.roofRamp[0]);

  // Special log-cabin cross-cut notched ends along left/right exterior cutaway edges!
  if (isLog) {
    for (let ly = topY + 2; ly < b.maxY - 4; ly += 10) {
      h.box(b.minX - 10, ly, 4, 7, themes.trimRamp[2], IR_OUT);
      h.rect(b.minX - 9, ly + 1, 2, 2, themes.trimRamp[0]);
      h.box(b.maxX + 6, ly, 4, 7, themes.trimRamp[3], IR_OUT);
      h.rect(b.maxX + 7, ly + 1, 2, 2, themes.trimRamp[1]);
    }
  }

  // Back wall via sprites-furniture.js renderWallFloorTheme!
  renderWallFloorTheme(ctx, themes.wallpaperId, Math.round(ox + b.minX), Math.round(oy + topY), roomW, wallH);

  // Exposed ceiling beam + vertical half-timber posts / wainscot dado
  h.rect(b.minX, topY, roomW, 4, themes.trimRamp[4]);
  h.rect(b.minX, topY + 1, roomW, 1, themes.trimRamp[2]);
  const postStep = houseTypeId === 'main_house' ? 46 : 44;
  for (let px = b.minX + 4; px <= b.maxX - 6; px += postStep) {
    h.rect(px, topY + 3, 4, wallH - 3, themes.trimRamp[3]);
    h.rect(px + 1, topY + 3, 1, wallH - 4, themes.trimRamp[1]);
  }
  // Baseboard / wainscoting strip along bottom of north wall
  h.rect(b.minX, b.minY - 11, roomW, 2, IR_OUT);
  h.rect(b.minX, b.minY - 9, roomW, 8, themes.trimRamp[2]);
  h.rect(b.minX, b.minY - 9, roomW, 2, themes.trimRamp[0]);
  h.rect(b.minX, b.minY - 1, roomW, 1, IR_OUT);

  // Floor via renderWallFloorTheme!
  renderWallFloorTheme(ctx, themes.floorId, Math.round(ox + b.minX), Math.round(oy + b.minY), roomW, floorH);

  // Soft cool ambient occlusion strips along wall-floor seams
  h.rgbaRect(b.minX, b.minY, roomW, 5, 'rgba(34, 28, 48, 0.24)');
  h.rgbaRect(b.minX, b.minY, 5, floorH, 'rgba(34, 28, 48, 0.18)');
  h.rgbaRect(b.maxX - 5, b.minY, 5, floorH, 'rgba(34, 28, 48, 0.22)');

  // House-specific north wall storytelling features!
  if (houseTypeId === 'stone_library') {
    // Gothic stone arches flanking the tall reading windows + built-in full-wall bookshelves!
    h.box(-72, topY + 4, 144, wallH - 4, MATERIAL_RAMPS.wood_dark[3], IR_OUT);
    h.rect(-70, topY + 6, 140, 3, themes.trimRamp[1]);
    // Brass rolling library ladder rail across top!
    h.rect(-68, topY + 9, 136, 1, MATERIAL_RAMPS.brass_gold[0]);
    const bookCols = ['#CE7856', '#577090', '#5B784C', '#D26563', '#BC964E', '#7E7699', '#498A89'];
    for (let row = 0; row < 3; row++) {
      const sy = topY + 12 + row * 12;
      h.rect(-69, sy, 138, 10, '#2F2224');
      for (let bx = -67; bx <= 64; bx += 4) {
        if ((bx + row * 7) % 19 === 0) continue; // natural cozy book gap
        const bh = 7 + ((Math.abs(bx) * 3 + row * 5) % 3);
        const bc = bookCols[Math.abs(bx + row * 3) % bookCols.length];
        h.rect(bx, sy + (10 - bh), 3, bh, bc);
        h.rect(bx, sy + (10 - bh) + 1, 3, 1, '#FAF4E6');
      }
      h.rect(-70, sy + 10, 140, 2, themes.trimRamp[1]);
    }
    // Cozy arched-window reading nook carpet on left
    h.box(-122, -56, 52, 38, '#577090', '#2E3A59');
    h.box(-118, -52, 44, 30, '#7591AD', '#FAF4E6');
    h.box(-112, -46, 32, 18, '#577090', '#DFB553');
  } else if (houseTypeId === 'wood_cottage') {
    // Stone & brick chimney breast behind central hearth + hanging herb bundles
    h.box(-24, topY + 2, 48, wallH - 2, MATERIAL_RAMPS.stone_field[2], IR_OUT);
    for (let sy = topY + 6; sy < b.minY - 6; sy += 7) {
      h.rect(-22, sy, 44, 1, MATERIAL_RAMPS.stone_field[4]);
      h.rect(-18 + ((sy / 7) % 2) * 8, sy - 5, 10, 4, MATERIAL_RAMPS.stone_field[1]);
      h.rect(2 + ((sy / 7) % 2) * 4, sy - 5, 12, 4, MATERIAL_RAMPS.stone_field[0]);
    }
    // Dried herb bundle hanging on north wall left of hearth
    h.rect(-34, topY + 12, 2, 3, '#DFB553');
    h.rect(-36, topY + 15, 6, 8, '#6A8F44');
    h.rect(-35, topY + 16, 4, 5, '#95B04C');
    h.rect(-34, topY + 21, 2, 2, '#F292AF');
  } else if (houseTypeId === 'main_house') {
    // Festive bunting across north beam on Lv2 & Lv3 + cozy pendulum wall clock!
    if (level >= 2) {
      const bCols = ['#E5816E', '#DFB553', '#68AEA8', '#FAF4E6', '#F292AF'];
      for (let bx = b.minX + 10; bx < b.maxX - 10; bx += 9) {
        const sag = Math.round(Math.sin(((bx - b.minX) / roomW) * Math.PI) * 5);
        h.rect(bx, topY + 5 + sag, 5, 3, bCols[Math.abs(bx) % bCols.length]);
        h.rect(bx + 1, topY + 8 + sag, 3, 2, bCols[Math.abs(bx) % bCols.length]);
      }
    }
    // Pendulum wall clock on left parlor wall
    const clkX = b.minX + 14;
    const clkY = topY + 10;
    h.box(clkX, clkY, 12, 18, themes.trimRamp[3], IR_OUT);
    h.rect(clkX + 3, clkY + 3, 6, 6, '#FAF4E6');
    h.rect(clkX + 5, clkY + 4, 1, 3, IR_OUT);
    h.rect(clkX + 5, clkY + 6, 2, 1, IR_OUT);
    const pend = Math.round(Math.sin((opts.time || 0) * 3.14) * 1.5);
    h.rect(clkX + 5 + pend, clkY + 12, 2, 4, '#EAC465');

    // Built-in sunny tea-bar counter (main_house Lv2 & Lv3)
    const feats = layout.fixedFeatures || [];
    for (let fi = 0; fi < feats.length; fi++) {
      const f = feats[fi];
      if (f.kind === 'stove_counter') {
        const fx = Math.round(f.x - f.w * 0.5);
        const fy = Math.round(f.y - 16);
        // Mint & cream tile backsplash
        for (let tx = fx + 2; tx < fx + f.w - 2; tx += 6) {
          h.rect(tx, fy - 7, 3, 6, '#98CFC8');
          h.rect(tx + 3, fy - 7, 3, 6, '#FAF4E6');
        }
        h.box(fx, fy, f.w, 28, themes.trimRamp[2], IR_OUT);
        h.rect(fx + 2, fy + 2, f.w - 4, 6, '#FAF4E6');
        h.box(fx + 3, fy + 10, Math.floor(f.w * 0.45), 14, themes.trimRamp[1], themes.trimRamp[4]);
        h.rect(fx + Math.floor(f.w * 0.45) - 2, fy + 16, 2, 2, '#EAC465');
        // Cast-iron hearth stove side
        h.box(fx + Math.floor(f.w * 0.52), fy + 9, Math.floor(f.w * 0.44), 16, MATERIAL_RAMPS.iron_dark[3], IR_OUT);
        h.rect(fx + Math.floor(f.w * 0.58), fy + 14, Math.floor(f.w * 0.30), 6, '#FFBE55');
      }
    }
  }

  // Live windows on north wall
  const windows = layout.windows || [];
  for (let wi = 0; wi < windows.length; wi++) {
    irDrawLiveWindow(ctx, h, ox, oy, windows[wi], {
      time: opts.time, duskMix: opts.duskMix, nightMix: opts.nightMix, rainMix: opts.rainMix,
      trimRamp: themes.trimRamp, curtainRamp: MATERIAL_RAMPS.fabric_cream
    });
  }

  // Bottom cutaway rim & welcome exit mat
  irDrawBottomCutawayWall(h, b, layout.doorway, shellOut, shellCap);
  irDrawExitWelcomeMat(h, layout, themes, opts.time || 0, opts.hoverExit);
}

function irDrawMushroomRoundRoom(ctx, h, ox, oy, layout, themes, opts) {
  const rr = layout.roundRadius || { cx: 0, cy: 2, rx: 118, ry: 82 };
  const cx = rr.cx;
  const cy = rr.cy;
  const rx = rr.rx;
  const ry = rr.ry;

  // 1. Bold, Unmistakable Giant Spotted Mushroom-Cap Outer Cutaway Dome + Crisp Dark-Framed Stalk Shell!
  const capCy = cy - 42;
  const capRx = rx + 20;
  const capRy = ry + 26;
  // Upper overhanging mushroom cap dome (1px crisp scanlines, sealed in #422A2D)
  for (let y = capCy - capRy; y <= cy - 24; y++) {
    const ny = (y - capCy) / capRy;
    if (Math.abs(ny) > 1.0) continue;
    const hw = Math.floor(capRx * Math.sqrt(Math.max(0, 1 - ny * ny)));
    const col = ny < -0.58 ? themes.roofRamp[0]
      : (ny < -0.25 ? themes.roofRamp[1] : (ny < 0.05 ? themes.roofRamp[2] : themes.roofRamp[3]));
    h.rect(cx - hw - 2, y, hw * 2 + 4, 1, IR_OUT);
    if (hw > 3) h.rect(cx - hw + 1, y, hw * 2 - 2, 1, col);
  }
  // Crisp bottom cap eaves outline sealing the overhang edge
  {
    const nyE = ((cy - 24) - capCy) / capRy;
    const hwE = Math.floor(capRx * Math.sqrt(Math.max(0, 1 - nyE * nyE)));
    h.rect(cx - hwE - 2, cy - 23, hwE * 2 + 4, 2, IR_OUT);
  }

  // Curved lower cutaway stalk thickness shell (1px crisp scanlines, dark warm cutaway wood/bark rim — zero pale bleed!)
  const shellRx = rx + 7;
  const shellRy = ry + 7;
  for (let y = cy - 28; y <= cy + shellRy + 2; y++) {
    const ny = (y - cy) / (shellRy + 1);
    if (Math.abs(ny) > 1.0) continue;
    const hwOut = Math.floor((shellRx + 2) * Math.sqrt(Math.max(0, 1 - ny * ny)));
    const hwMid = Math.floor(shellRx * Math.sqrt(Math.max(0, 1 - ny * ny)));
    const hwIn  = Math.floor((rx + 2) * Math.sqrt(Math.max(0, 1 - ny * ny)));
    h.rect(cx - hwOut, y, hwOut * 2, 1, '#26181A');
    if (hwMid > 2) h.rect(cx - hwMid, y, hwMid * 2, 1, IR_OUT);
    if (hwIn > 2)  h.rect(cx - hwIn,  y, hwIn * 2,  1, themes.trimRamp[4]);
  }

  // Prominent fairytale cream mushroom cap spots clearly visible along the thick cutaway cap rim!
  const spots = [
    [-82, capCy - 72, 16, 10],
    [-26, capCy - 92, 20, 11],
    [38,  capCy - 86, 18, 10],
    [92,  capCy - 60, 14, 9],
    [-116, capCy - 36, 12, 8],
    [116,  capCy - 30, 11, 7]
  ];
  for (let i = 0; i < spots.length; i++) {
    const [sx, sy, sw, sh] = spots[i];
    h.box(sx - sw * 0.5, sy - sh * 0.5, sw, sh, '#FAF4E6', themes.roofRamp[4]);
    h.rect(sx - sw * 0.5 + 2, sy - sh * 0.5 + 2, Math.max(2, sw - 5), 2, '#FDFBF4');
  }

  // 2. Curved inner plaster wall dome — strictly bounded inside rx and stopping cleanly at cy so zero wallpaper bleeds past floor waist!
  const innerWallCy = cy - 20;
  const innerWallRy = ry + 26;
  ctx.save();
  ctx.beginPath();
  ctx.ellipse(Math.round(ox + cx), Math.round(oy + innerWallCy), rx - 1, innerWallRy, 0, Math.PI, 0);
  ctx.lineTo(Math.round(ox + cx + rx - 1), Math.round(oy + cy));
  ctx.lineTo(Math.round(ox + cx - rx + 1), Math.round(oy + cy));
  ctx.closePath();
  ctx.clip();
  renderWallFloorTheme(ctx, themes.wallpaperId, Math.round(ox + cx - rx), Math.round(oy + innerWallCy - innerWallRy), rx * 2, innerWallRy + 24);
  // Delicate cream radial mushroom-gill ribs curving beneath the cap rim!
  for (let gx = -rx + 8; gx <= rx - 8; gx += 14) {
    h.rgbaRect(cx + gx, innerWallCy - innerWallRy, 2, 20, 'rgba(134, 120, 125, 0.28)');
  }
  ctx.restore();

  // Crisp inner cap-eave rim stroke separating spotted cap dome from interior wall
  ctx.save();
  ctx.strokeStyle = IR_OUT;
  ctx.lineWidth = 2;
  ctx.beginPath();
  ctx.ellipse(Math.round(ox + cx), Math.round(oy + innerWallCy), rx - 1, innerWallRy, 0, Math.PI, 0);
  ctx.stroke();
  ctx.restore();

  // Warm wood wainscot molding curving along the north wall-to-floor arc (strictly inside rx - 1)!
  for (let a = Math.PI; a <= Math.PI * 2; a += 0.02) {
    const px = Math.round(cx + Math.cos(a) * (rx - 2));
    const py = Math.round(cy + Math.sin(a) * (ry - 1));
    h.rect(px - 1, py - 6, 3, 7, themes.trimRamp[2]);
    h.rect(px, py - 6, 2, 1, themes.trimRamp[0]);
  }

  // 3. Elliptical wooden floor (strictly clipped inside rx - 2, ry - 2 so outer #422A2D cutaway border cleanly seals 100% of pixels!)
  ctx.save();
  ctx.beginPath();
  ctx.ellipse(Math.round(ox + cx), Math.round(oy + cy), rx - 2, ry - 2, 0, 0, Math.PI * 2);
  ctx.clip();
  renderWallFloorTheme(ctx, themes.floorId, Math.round(ox + cx - rx), Math.round(oy + cy - ry), rx * 2, ry * 2);
  ctx.strokeStyle = 'rgba(42, 30, 52, 0.28)';
  ctx.lineWidth = 6;
  ctx.beginPath();
  ctx.ellipse(Math.round(ox + cx), Math.round(oy + cy), rx - 2, ry - 2, 0, 0, Math.PI * 2);
  ctx.stroke();
  // Cozy warm center circular medallion inlay under central round table
  ctx.strokeStyle = 'rgba(234, 196, 101, 0.35)';
  ctx.lineWidth = 2;
  ctx.beginPath();
  ctx.ellipse(Math.round(ox + cx), Math.round(oy + cy + 6), 44, 28, 0, 0, Math.PI * 2);
  ctx.stroke();
  ctx.restore();

  // Crisp #422A2D inner floor sealing stroke so zero floor pixels ever leak into the outer rim!
  ctx.save();
  ctx.strokeStyle = IR_OUT;
  ctx.lineWidth = 2;
  ctx.beginPath();
  ctx.ellipse(Math.round(ox + cx), Math.round(oy + cy), rx - 1, ry - 1, 0, 0, Math.PI * 2);
  ctx.stroke();
  ctx.restore();

  // Warm spore-dot fairy beads curving along upper inner dome
  for (let i = -4; i <= 4; i++) {
    const bx = cx + i * 22;
    const by = innerWallCy - innerWallRy + 12 + Math.round((i * i) * 1.6);
    h.rect(bx - 1, by, 3, 3, '#FFE58F');
    h.rect(bx, by, 1, 1, '#FFF9D6');
  }

  // 4. Twin Round Porthole Windows nested cleanly inside the curved plaster dome!
  const windows = layout.windows || [];
  for (let wi = 0; wi < windows.length; wi++) {
    const wShift = Object.assign({}, windows[wi], { y: Math.max(windows[wi].y, innerWallCy - innerWallRy + 26) });
    irDrawLiveWindow(ctx, h, ox, oy, wShift, {
      time: opts.time, duskMix: opts.duskMix, nightMix: opts.nightMix, rainMix: opts.rainMix,
      trimRamp: themes.trimRamp, curtainRamp: MATERIAL_RAMPS.fabric_cream
    });
  }

  // Curved bottom doorway cutout + Exit Mat
  irDrawExitWelcomeMat(h, layout, themes, opts.time || 0, opts.hoverExit);
}

function irDrawTreeHouseTwoFloor(ctx, h, ox, oy, layout, themes, opts) {
  const b = layout.bounds;
  const wallH = layout.wallHeight || 46;
  const topY = b.minY - wallH;
  const roomW = b.maxX - b.minX;
  const loftY = layout.loftFloorY || -18;
  const groundY = layout.groundFloorY || 10;

  // 1. Painterly sunlit oak canopy leaf clusters peeking around exterior treehouse cutaway!
  const boughs = [
    [b.minX - 10, topY + 6, 18, 12],
    [b.maxX + 10, topY + 8, 18, 12],
    [b.minX + 36, topY - 10, 24, 11],
    [b.maxX - 38, topY - 8, 24, 11],
    [0, topY - 12, 26, 10],
    [b.minX - 12, loftY + 14, 14, 10],
    [b.maxX + 12, loftY + 16, 14, 10]
  ];
  for (let bi = 0; bi < boughs.length; bi++) {
    const [bx, by, brx, bry] = boughs[bi];
    for (let dy = -bry; dy <= bry; dy += 2) {
      const hw = Math.floor(brx * Math.sqrt(Math.max(0, 1 - (dy / bry) * (dy / bry))));
      const col = dy < -bry * 0.35 ? '#95B04C' : (dy < bry * 0.25 ? '#6A8F44' : '#466E44');
      h.rect(bx - hw - 1, by + dy, hw * 2 + 2, 2, IR_OUT);
      if (hw > 2) h.rect(bx - hw + 1, by + dy, hw * 2 - 2, 2, col);
    }
    h.rect(bx - Math.floor(brx * 0.4), by - Math.floor(bry * 0.55), Math.floor(brx * 0.6), 3, '#C6CC62');
  }

  // 2. Timber cutaway outer shell
  h.box(b.minX - 7, topY - 7, roomW + 14, (b.maxY - topY) + 14, MATERIAL_RAMPS.wood_dark[4], '#24181A');
  h.box(b.minX - 4, topY - 4, roomW + 8, (b.maxY - topY) + 8, MATERIAL_RAMPS.wood_cedar[3], IR_OUT);
  h.rect(b.minX - 4, topY - 4, roomW + 8, 3, themes.roofRamp[2]);
  h.rect(b.minX - 4, topY - 4, roomW + 8, 1, themes.roofRamp[0]);

  // 3. UPPER LEVEL: Sleeping Loft north wall + loft floorboards (topY..loftY)
  renderWallFloorTheme(ctx, themes.wallpaperId, Math.round(ox + b.minX), Math.round(oy + topY), roomW, wallH);
  h.rect(b.minX, topY, roomW, 4, themes.trimRamp[4]);
  h.rect(b.minX, b.minY - 8, roomW, 8, themes.trimRamp[2]);
  h.rect(b.minX, b.minY - 8, roomW, 2, themes.trimRamp[0]);
  renderWallFloorTheme(ctx, themes.floorId, Math.round(ox + b.minX), Math.round(oy + b.minY), roomW, loftY - b.minY);
  h.rgbaRect(b.minX, b.minY, roomW, 4, 'rgba(34, 28, 48, 0.22)');

  // 4. LOWER LEVEL: Downstairs timber wall strip (under loft beam, loftY..groundY) + ground living floor (groundY..b.maxY)
  // Thick exposed loft deck floor joist beam separating 2F & 1F!
  const beamH = groundY - loftY; // ~28px cutaway elevation drop!
  renderWallFloorTheme(ctx, themes.wallpaperId, Math.round(ox + b.minX), Math.round(oy + loftY + 6), roomW, Math.max(4, beamH - 6));
  // Heavy horizontal loft floor edge beam & underside shadow
  h.box(b.minX, loftY, roomW, 8, themes.trimRamp[2], IR_OUT);
  h.rect(b.minX + 1, loftY + 1, roomW - 2, 2, themes.trimRamp[0]);
  h.rgbaRect(b.minX, loftY + 8, roomW, 5, 'rgba(34, 24, 44, 0.32)');
  // Exposed timber support brackets under loft deck
  for (let kx = b.minX + 16; kx < b.maxX - 14; kx += 48) {
    if (kx > -32 && kx < 12) continue; // clear ladder bay!
    h.box(kx, loftY + 8, 6, beamH - 8, themes.trimRamp[3], IR_OUT);
    h.rect(kx + 1, loftY + 9, 2, beamH - 10, themes.trimRamp[1]);
  }
  // Tiny warm rope fairy lights hanging beneath loft floor beam!
  for (let fx = b.minX + 20; fx <= b.maxX - 24; fx += 24) {
    if (fx > -28 && fx < 8) continue;
    h.rect(fx, loftY + 9, 2, 2, '#FFE58F');
    h.rect(fx, loftY + 9, 1, 1, '#FFF9D6');
  }

  // Downstairs living floor
  renderWallFloorTheme(ctx, themes.floorId, Math.round(ox + b.minX), Math.round(oy + groundY), roomW, b.maxY - groundY);
  h.rgbaRect(b.minX, groundY, roomW, 5, 'rgba(34, 28, 48, 0.24)');

  // 5. Gnarled living oak tree trunk pillar rising right through the house (x = 96) with spreading boughs!
  const trX = 83;
  const trW = 28;
  // Spreading upper oak canopy boughs bracing the loft ceiling
  for (let d = 0; d < 18; d++) {
    h.box(trX - d, topY + Math.floor(d * 0.45), 6, 6, MATERIAL_RAMPS.wood_cedar[2], IR_OUT);
    h.rect(trX - d + 1, topY + Math.floor(d * 0.45) + 1, 3, 2, MATERIAL_RAMPS.wood_cedar[0]);
  }
  h.box(trX, topY, trW, (groundY + 12) - topY, MATERIAL_RAMPS.wood_cedar[2], IR_OUT);
  // Organic curving wood-bark ridges (instead of stiff uniform stripes!)
  for (let ty = topY + 2; ty < groundY + 10; ty += 3) {
    const wob = Math.round(Math.sin(ty * 0.16) * 2);
    h.rect(trX + 2, ty, 5 + wob, 3, MATERIAL_RAMPS.wood_cedar[0]);
    h.rect(trX + 8 + wob, ty, 8, 3, MATERIAL_RAMPS.wood_cedar[1]);
    h.rect(trX + 18 + Math.min(2, wob), ty, 7, 3, MATERIAL_RAMPS.wood_cedar[3]);
    if (ty % 9 === 0) h.rect(trX + 10 + wob, ty + 1, 2, 2, MATERIAL_RAMPS.wood_cedar[4]);
  }
  // Cute carved knot hole + tiny red shelf mushrooms + leafy sprout growing on the trunk!
  h.box(trX + 10, loftY - 38, 6, 7, MATERIAL_RAMPS.wood_dark[4], IR_OUT);
  h.rect(trX + 3, loftY - 12, 7, 3, MATERIAL_RAMPS.roof_berry_red[1]);
  h.rect(trX + 4, loftY - 12, 2, 1, '#FAF4E6');
  h.rect(trX - 5, topY + 14, 7, 4, '#6A8F44');
  h.rect(trX - 4, topY + 13, 4, 2, '#95B04C');
  // Flared oak roots anchoring trunk to downstairs floor
  h.box(trX - 6, groundY + 4, trW + 12, 12, MATERIAL_RAMPS.wood_cedar[2], IR_OUT);
  h.rect(trX - 4, groundY + 6, 9, 4, MATERIAL_RAMPS.wood_cedar[1]);
  h.rect(trX + 20, groundY + 7, 8, 5, MATERIAL_RAMPS.wood_cedar[3]);

  // 6. Round leafy windows (2 upstairs loft + 1 downstairs carved trunk-nook porthole)
  const windows = layout.windows || [];
  for (let wi = 0; wi < windows.length; wi++) {
    const wObj = windows[wi];
    // For the downstairs east porthole (y > 0), anchor it cleanly onto the carved oak-bark wall niche!
    if (wObj.y > 0) {
      h.box(wObj.x - 16, groundY - 4, 34, 44, MATERIAL_RAMPS.wood_cedar[3], IR_OUT);
      h.rect(wObj.x - 14, groundY - 2, 10, 40, MATERIAL_RAMPS.wood_cedar[1]);
    }
    irDrawLiveWindow(ctx, h, ox, oy, wObj, {
      time: opts.time, duskMix: opts.duskMix, nightMix: opts.nightMix, rainMix: opts.rainMix,
      trimRamp: themes.trimRamp, curtainRamp: MATERIAL_RAMPS.fabric_cream, isTreeLeafy: true
    });
  }

  // 7. Sturdy Wooden Ladder connecting Ground Floor <-> Sleeping Loft!
  const ladX = -22;
  const ladW = 22;
  const ladTop = loftY - 4;
  const ladBot = groundY + 12;
  // Soft cast shadow behind ladder
  h.rgbaRect(ladX + 3, ladTop + 4, ladW, ladBot - ladTop - 2, 'rgba(34, 24, 42, 0.24)');
  // Left & right ladder rails
  h.box(ladX, ladTop, 4, ladBot - ladTop, themes.trimRamp[1], IR_OUT);
  h.rect(ladX + 1, ladTop + 1, 1, ladBot - ladTop - 2, themes.trimRamp[0]);
  h.box(ladX + ladW - 4, ladTop, 4, ladBot - ladTop, themes.trimRamp[2], IR_OUT);
  h.rect(ladX + ladW - 3, ladTop + 1, 1, ladBot - ladTop - 2, themes.trimRamp[1]);
  // Horizontal rungs
  for (let ry = ladTop + 4; ry <= ladBot - 4; ry += 6) {
    h.box(ladX + 3, ry, ladW - 6, 4, themes.trimRamp[1], IR_OUT);
    h.rect(ladX + 4, ry + 1, ladW - 8, 1, themes.trimRamp[0]);
  }

  // Bottom cutaway rim & welcome exit mat
  irDrawBottomCutawayWall(h, b, layout.doorway, MATERIAL_RAMPS.wood_dark[4], themes.trimRamp[1]);
  irDrawExitWelcomeMat(h, layout, themes, opts.time || 0, opts.hoverExit);
}

function irDrawTreeHouseLoftRailings(h, layout, themes) {
  // Drawn cleanly in Y-sort right at y = loftFloorY + 2 so characters upstairs walk BEHIND the railing!
  const loftY = layout.loftFloorY || -18;
  const segments = [
    [layout.bounds.minX + 1, -28],
    [6, 82]
  ];
  for (let si = 0; si < segments.length; si++) {
    const [x0, x1] = segments[si];
    const rw = x1 - x0;
    // Top wooden handrail
    h.box(x0, loftY - 12, rw, 4, themes.trimRamp[1], IR_OUT);
    h.rect(x0 + 1, loftY - 11, rw - 2, 1, themes.trimRamp[0]);
    // Baluster posts
    for (let px = x0 + 3; px < x1 - 3; px += 9) {
      h.box(px, loftY - 8, 3, 9, themes.trimRamp[2], IR_OUT);
      h.rect(px + 1, loftY - 7, 1, 7, themes.trimRamp[0]);
    }
  }
}

function irDrawWindmillTowerRoom(ctx, h, ox, oy, layout, themes, opts) {
  const b = layout.bounds;
  const wallH = layout.wallHeight || 56;
  const topY = b.minY - wallH;
  const roomW = b.maxX - b.minX;
  const floorH = b.maxY - b.minY;
  const bladeAngle = Number.isFinite(opts.windmillAngle) ? opts.windmillAngle : ((opts.time || 0) * 0.65);

  // Tapered conical roof cap silhouette above cutaway tower!
  h.box(b.minX - 9, topY - 10, roomW + 18, wallH + floorH + 18, MATERIAL_RAMPS.stone_slate[4], '#24181A');
  h.box(b.minX - 5, topY - 6, roomW + 10, wallH + floorH + 10, MATERIAL_RAMPS.stone_field[3], IR_OUT);
  // Roof color eaves rim + top bevel
  h.rect(b.minX - 5, topY - 6, roomW + 10, 4, themes.roofRamp[2]);
  h.rect(b.minX - 5, topY - 6, roomW + 10, 1, themes.roofRamp[0]);

  // North wall (upper plaster + timber truss) & stone-and-timber tower floor
  renderWallFloorTheme(ctx, themes.wallpaperId, Math.round(ox + b.minX), Math.round(oy + topY), roomW, wallH);
  // Heavy windmill ceiling truss cross-beams
  h.rect(b.minX, topY, roomW, 5, themes.trimRamp[4]);
  h.rect(b.minX, topY + 1, roomW, 2, themes.trimRamp[2]);
  h.rect(b.minX, b.minY - 10, roomW, 10, MATERIAL_RAMPS.stone_field[2]);
  h.rect(b.minX, b.minY - 10, roomW, 2, MATERIAL_RAMPS.stone_field[0]);
  h.rect(b.minX, b.minY - 1, roomW, 1, IR_OUT);

  // Slowly rotating Brass Windmill Drive Gear Emblem on north-west wall (-62, -146)!
  const gcx = -62;
  const gcy = -146;
  const gr = 9;
  for (let i = 0; i < 8; i++) {
    const a = bladeAngle * 0.8 + i * (Math.PI * 0.25);
    const tx = Math.round(gcx + Math.cos(a) * gr);
    const ty = Math.round(gcy + Math.sin(a) * gr);
    h.box(tx - 1, ty - 1, 3, 3, MATERIAL_RAMPS.brass_gold[1], IR_OUT);
  }
  for (let dy = -7; dy <= 7; dy++) {
    for (let dx = -7; dx <= 7; dx++) {
      const d = Math.hypot(dx, dy);
      if (d <= 7.2) {
        const col = d >= 6.1 ? IR_OUT
          : (d <= 2.4 ? MATERIAL_RAMPS.wood_dark[3]
            : ((dx + dy) < 0 ? MATERIAL_RAMPS.brass_gold[0] : MATERIAL_RAMPS.brass_gold[2]));
        h.rect(gcx + dx, gcy + dy, 1, 1, col);
      }
    }
  }

  // Floorboards / cobblestone floor
  renderWallFloorTheme(ctx, themes.floorId, Math.round(ox + b.minX), Math.round(oy + b.minY), roomW, floorH);
  h.rgbaRect(b.minX, b.minY, roomW, 5, 'rgba(34, 28, 48, 0.24)');
  h.rgbaRect(b.minX, b.minY, 5, floorH, 'rgba(34, 28, 48, 0.18)');
  h.rgbaRect(b.maxX - 5, b.minY, 5, floorH, 'rgba(34, 28, 48, 0.22)');

  // Built-in Curved Spiral Wooden Staircase along west tower wall (-90..-46, -64..+14)!
  const stCx = -68;
  const stTop = -62;
  const stBot = 12;
  // Soft stair cast shadow
  h.rgbaRect(stCx - 20, stTop + 4, 42, stBot - stTop + 4, 'rgba(32, 24, 44, 0.24)');
  // Sweeping curved steps climbing around oak center pillar
  const numSteps = 9;
  for (let si = 0; si < numSteps; si++) {
    const sy = stTop + si * 8;
    const wave = Math.round(Math.sin(si * 0.72) * 5);
    const sx0 = Math.max(b.minX + 2, stCx - 19 + Math.max(0, wave));
    const sw = 34 - Math.abs(wave);
    h.box(sx0, sy, sw, 8, si % 2 === 0 ? themes.trimRamp[1] : themes.trimRamp[2], IR_OUT);
    h.rect(sx0 + 1, sy + 1, sw - 2, 2, themes.trimRamp[0]);
    h.rect(sx0 + 1, sy + 6, sw - 2, 1, themes.trimRamp[4]);
  }
  // Central turned oak spiral newel post + brass finial knob
  h.box(stCx - 4, stTop - 8, 9, (stBot - stTop) + 12, themes.trimRamp[2], IR_OUT);
  h.rect(stCx - 2, stTop - 6, 2, (stBot - stTop) + 8, themes.trimRamp[0]);
  h.box(stCx - 3, stTop - 12, 7, 5, MATERIAL_RAMPS.brass_gold[1], IR_OUT);
  h.rect(stCx - 2, stTop - 11, 3, 2, MATERIAL_RAMPS.brass_gold[0]);
  // Curved outer handrail
  for (let ry = stTop; ry <= stBot; ry += 4) {
    const hx = stCx + 16 + Math.round(Math.sin((ry - stTop) * 0.09) * 3);
    h.box(hx, ry, 3, 5, themes.trimRamp[3], IR_OUT);
  }

  // High bay window + recessed stone east tower window alcove (anchoring the east window to the stone tower wall!)
  const windows = layout.windows || [];
  for (let wi = 0; wi < windows.length; wi++) {
    const win = windows[wi];
    if (wi > 0 && win.x > 30) {
      // Built-in stone embrasure buttress anchoring east arched window solidly to right cutaway wall!
      const alX = win.x - 16;
      const alY = win.y - 20;
      const alW = (b.maxX + 2) - alX;
      h.box(alX, alY, alW, 42, MATERIAL_RAMPS.stone_field[2], IR_OUT);
      h.rect(alX + 2, alY + 2, alW - 4, 4, MATERIAL_RAMPS.stone_field[0]);
      h.rgbaRect(alX + 2, alY + 42, alW - 4, 4, 'rgba(30, 22, 42, 0.28)');
    }
    irDrawLiveWindow(ctx, h, ox, oy, win, {
      time: opts.time, duskMix: opts.duskMix, nightMix: opts.nightMix, rainMix: opts.rainMix,
      trimRamp: themes.trimRamp, curtainRamp: MATERIAL_RAMPS.fabric_cream,
      windmillShadowPhase: wi === 0 ? bladeAngle : null
    });
  }

  irDrawBottomCutawayWall(h, b, layout.doorway, MATERIAL_RAMPS.stone_slate[4], MATERIAL_RAMPS.stone_field[1]);
  irDrawExitWelcomeMat(h, layout, themes, opts.time || 0, opts.hoverExit);
}

function irDrawCaravanWagonRoom(ctx, h, ox, oy, layout, themes, opts) {
  const b = layout.bounds;
  const wallH = layout.wallHeight || 48;
  const topY = b.minY - wallH;
  const roomW = b.maxX - b.minX;
  const floorH = b.maxY - b.minY;

  // 1. Protruding Rounded Spoked Wooden Wagon Wheels peeking cleanly beneath undercarriage!
  const wheelXs = [b.minX + 28, b.maxX - 28];
  for (let wi = 0; wi < wheelXs.length; wi++) {
    const wx = wheelXs[wi];
    const wy = b.maxY + 6;
    for (let dy = 0; dy <= 11; dy++) {
      const hw = Math.floor(14 * Math.sqrt(Math.max(0, 1 - (dy / 11.5) * (dy / 11.5))));
      h.rect(wx - hw - 1, wy + dy, hw * 2 + 2, 1, IR_OUT);
      if (hw > 2) h.rect(wx - hw + 1, wy + dy, hw * 2 - 2, 1, dy > 7 ? MATERIAL_RAMPS.iron_dark[3] : MATERIAL_RAMPS.wood_drift[1]);
    }
    h.box(wx - 3, wy + 1, 6, 5, MATERIAL_RAMPS.brass_gold[1], IR_OUT);
    h.rect(wx - 2, wy + 2, 2, 2, MATERIAL_RAMPS.brass_gold[0]);
  }

  // 2. Curved Barrel-Vault Arched Caravan Cutaway Shell (1px crisp columns sealed cleanly in #422A2D)!
  const archRise = 14;
  const shellHalf = Math.round(roomW * 0.5 + 9);
  for (let dx = -shellHalf; dx <= shellHalf; dx++) {
    const nx = dx / shellHalf;
    const domeY = Math.round(topY - archRise * (1 - nx * nx));
    h.rect(dx, domeY - 2, 1, (b.maxY + 9) - domeY, '#26181A');
    h.rect(dx, domeY - 1, 1, (b.maxY + 8) - domeY, IR_OUT);
    if (Math.abs(dx) <= shellHalf - 2) {
      h.rect(dx, domeY + 1, 1, 5, themes.roofRamp[nx < 0.2 ? 1 : 2]);
      h.rect(dx, domeY + 6, 1, 1, IR_OUT);
    }
    if (Math.abs(dx) <= Math.round(roomW * 0.5 + 4)) {
      h.rect(dx, domeY + 7, 1, (b.maxY + 5) - (domeY + 7), themes.trimRamp[3]);
    }
  }
  // Stovepipe chimney stub rising out top-left of caravan roof!
  h.box(b.minX + 18, topY - archRise - 10, 8, 12, MATERIAL_RAMPS.iron_dark[2], IR_OUT);
  h.box(b.minX + 16, topY - archRise - 12, 12, 4, MATERIAL_RAMPS.iron_dark[1], IR_OUT);

  // 3. Arched Interior Caravan Back Wall (strictly below domeY + 7 at corners so zero wallpaper touches roof rim!)
  const innerCornerY = Math.round(topY - archRise * (1 - Math.pow((roomW * 0.5) / shellHalf, 2)) + 7);
  const innerMidY = topY - archRise + 7;
  const quadCtrlY = 2 * innerMidY - innerCornerY; // Exact Bezier midpoint formula!
  ctx.save();
  ctx.beginPath();
  ctx.moveTo(Math.round(ox + b.minX), Math.round(oy + b.minY));
  ctx.lineTo(Math.round(ox + b.minX), Math.round(oy + innerCornerY));
  ctx.quadraticCurveTo(Math.round(ox), Math.round(oy + quadCtrlY), Math.round(ox + b.maxX), Math.round(oy + innerCornerY));
  ctx.lineTo(Math.round(ox + b.maxX), Math.round(oy + b.minY));
  ctx.closePath();
  ctx.clip();
  renderWallFloorTheme(ctx, themes.wallpaperId, Math.round(ox + b.minX), Math.round(oy + topY - archRise), roomW, wallH + archRise + 2);
  // Curved oak wagon ceiling ribs
  for (let rx = b.minX + 24; rx < b.maxX - 16; rx += 38) {
    h.rect(rx, topY - archRise, 4, wallH + archRise, themes.trimRamp[3]);
    h.rect(rx + 1, topY - archRise, 1, wallH + archRise, themes.trimRamp[1]);
  }
  ctx.restore();

  // Crisp #422A2D sealing stroke around the arched interior caravan ceiling & side walls!
  ctx.save();
  ctx.strokeStyle = IR_OUT;
  ctx.lineWidth = 2;
  ctx.beginPath();
  ctx.moveTo(Math.round(ox + b.minX), Math.round(oy + b.maxY));
  ctx.lineTo(Math.round(ox + b.minX), Math.round(oy + innerCornerY));
  ctx.quadraticCurveTo(Math.round(ox), Math.round(oy + quadCtrlY), Math.round(ox + b.maxX), Math.round(oy + innerCornerY));
  ctx.lineTo(Math.round(ox + b.maxX), Math.round(oy + b.maxY));
  ctx.stroke();
  ctx.restore();

  // Warm wood wainscot rail
  h.rect(b.minX, b.minY - 8, roomW, 8, themes.trimRamp[2]);
  h.rect(b.minX, b.minY - 8, roomW, 2, themes.trimRamp[0]);
  h.rect(b.minX, b.minY - 1, roomW, 1, IR_OUT);

  // 4. Compact Cozy Wagon Floor
  renderWallFloorTheme(ctx, themes.floorId, Math.round(ox + b.minX), Math.round(oy + b.minY), roomW, floorH);
  h.rgbaRect(b.minX, b.minY, roomW, 4, 'rgba(34, 28, 48, 0.24)');

  // 5. Coach Windows
  const windows = layout.windows || [];
  for (let wi = 0; wi < windows.length; wi++) {
    irDrawLiveWindow(ctx, h, ox, oy, windows[wi], {
      time: opts.time, duskMix: opts.duskMix, nightMix: opts.nightMix, rainMix: opts.rainMix,
      trimRamp: themes.trimRamp, curtainRamp: themes.doorRamp
    });
  }

  // 6. Glowing Warm Fairy String Lights draped across arched ceiling!
  const bulbCols = ['#FFF9D6', '#FFE58F', '#FFBE55', '#F9B7A2', '#FFE58F'];
  for (let i = 0; i <= 14; i++) {
    const t = i / 14;
    const lx = Math.round(b.minX + 8 + t * (roomW - 16));
    const sag = Math.round(Math.sin(t * Math.PI) * 10);
    const ly = topY - 2 + sag;
    h.rect(lx, ly - 1, 6, 1, themes.trimRamp[4]);
    if (i > 0 && i < 14) {
      const twinkle = Math.sin((opts.time || 0) * 4.5 + i * 1.4) > 0.3;
      h.rect(lx - 1, ly, 3, 3, twinkle ? '#FFF9D6' : bulbCols[i % bulbCols.length]);
      h.rgbaRect(lx - 3, ly - 2, 7, 7, 'rgba(255, 214, 112, 0.22)');
    }
  }

  // 7. Built-In Gypsy Bunk Sofa Nook (back-left: wagon_bunk_sofa) & Folding Tea Counter (back-right: wagon_tea_fold)!
  // Built-in Bunk Bed / Daybed Sofa (-92..-18, -56..-32)
  h.box(-92, -56, 74, 24, themes.trimRamp[2], IR_OUT);
  // Under-bunk wooden storage drawers with brass pulls
  h.box(-89, -41, 32, 8, themes.trimRamp[1], themes.trimRamp[4]);
  h.rect(-75, -38, 4, 2, MATERIAL_RAMPS.brass_gold[0]);
  h.box(-53, -41, 32, 8, themes.trimRamp[1], themes.trimRamp[4]);
  h.rect(-39, -38, 4, 2, MATERIAL_RAMPS.brass_gold[0]);
  // Plush patchwork mattress & throw blanket!
  h.box(-90, -55, 70, 14, '#FAF4E6', IR_OUT);
  h.rect(-88, -53, 20, 10, themes.doorRamp[1]);
  h.rect(-68, -53, 22, 10, MATERIAL_RAMPS.fabric_ochre[1]);
  h.rect(-46, -53, 24, 10, themes.roofRamp[1]);
  // 3 plump backrest pillows tucked along back edge
  h.box(-87, -60, 16, 8, MATERIAL_RAMPS.fabric_coral[1], IR_OUT);
  h.rect(-85, -59, 10, 2, MATERIAL_RAMPS.fabric_coral[0]);
  h.box(-67, -60, 18, 8, MATERIAL_RAMPS.fabric_teal[1], IR_OUT);
  h.rect(-65, -59, 12, 2, MATERIAL_RAMPS.fabric_teal[0]);
  h.box(-45, -60, 16, 8, MATERIAL_RAMPS.fabric_ochre[0], IR_OUT);

  // Built-in Folding Oak Tea Counter (+34..+96, -56..-34)
  h.box(34, -56, 62, 22, themes.trimRamp[2], IR_OUT);
  h.rect(36, -54, 58, 6, '#FAF4E6');
  h.box(37, -46, 26, 10, themes.trimRamp[1], themes.trimRamp[4]);
  h.box(67, -46, 26, 10, themes.trimRamp[1], themes.trimRamp[4]);
  // Tiny hanging copper pans & herb mug rack above counter
  h.rect(42, -62, 44, 2, MATERIAL_RAMPS.iron_dark[2]);
  h.box(46, -60, 5, 5, MATERIAL_RAMPS.terracotta_pot[1], IR_OUT);
  h.box(58, -60, 6, 5, MATERIAL_RAMPS.brass_gold[1], IR_OUT);
  h.box(74, -60, 5, 4, MATERIAL_RAMPS.fabric_teal[1], IR_OUT);

  irDrawBottomCutawayWall(h, b, layout.doorway, themes.trimRamp[4], themes.trimRamp[1]);
  irDrawExitWelcomeMat(h, layout, themes, opts.time || 0, opts.hoverExit);
}

// =========================================================================
// FURNITURE PLACEMENT GRID OVERLAY (DECORATION MODE)
// =========================================================================

function irDrawPlacementOverlay(ctx, fillDepthRectFn, h, ox, oy, layout, preview) {
  if (!preview) return;
  const grid = layout.placeableGrid;
  if (preview.gridVisible && grid) {
    const cs = grid.cellSize || 16;
    const zones = grid.allowedZones || [];
    for (let zi = 0; zi < zones.length; zi++) {
      const z = zones[zi];
      if (z.shape === 'ellipse') {
        for (let gy = z.cy - z.ry; gy <= z.cy + z.ry; gy += cs) {
          for (let gx = z.cx - z.rx; gx <= z.cx + z.rx; gx += cs) {
            const nx = (gx + cs * 0.5 - z.cx) / Math.max(1, z.rx);
            const ny = (gy + cs * 0.5 - z.cy) / Math.max(1, z.ry);
            if (nx * nx + ny * ny <= 0.96) {
              h.rgbaRect(gx, gy, cs - 1, cs - 1, 'rgba(250, 244, 230, 0.12)');
              h.rgbaRect(gx, gy, cs, 1, 'rgba(250, 244, 230, 0.20)');
              h.rgbaRect(gx, gy, 1, cs, 'rgba(250, 244, 230, 0.20)');
            }
          }
        }
      } else {
        for (let gy = z.minY; gy < z.maxY; gy += cs) {
          for (let gx = z.minX; gx < z.maxX; gx += cs) {
            const cw = Math.min(cs, z.maxX - gx);
            const ch = Math.min(cs, z.maxY - gy);
            h.rgbaRect(gx, gy, cw - 1, ch - 1, 'rgba(250, 244, 230, 0.10)');
            h.rgbaRect(gx, gy, cw, 1, 'rgba(250, 244, 230, 0.18)');
            h.rgbaRect(gx, gy, 1, ch, 'rgba(250, 244, 230, 0.18)');
          }
        }
      }
    }
  }

  // Hover tile highlight + translucent furniture ghost preview
  let hx = null;
  let hy = null;
  const cs = (grid && grid.cellSize) || 16;
  if (preview.hoverTile && Number.isFinite(preview.hoverTile.col) && Number.isFinite(preview.hoverTile.row) && grid) {
    hx = Math.round(grid.originX + (preview.hoverTile.col + 0.5) * cs);
    hy = Math.round(grid.originY + (preview.hoverTile.row + 0.5) * cs);
  } else if (preview.hoverTile && Number.isFinite(preview.hoverTile.x) && Number.isFinite(preview.hoverTile.y)) {
    hx = Math.round(preview.hoverTile.x);
    hy = Math.round(preview.hoverTile.y);
  } else if (Number.isFinite(preview.hoverWorldX) && Number.isFinite(preview.hoverWorldY)) {
    hx = Math.round(preview.hoverWorldX);
    hy = Math.round(preview.hoverWorldY);
  }

  if (hx !== null && hy !== null) {
    const valid = preview.valid !== false;
    const def = preview.itemId ? FURNITURE_CATALOG[preview.itemId] : null;
    const fw = (def && def.footprint && def.footprint.w) || cs;
    const fh = (def && def.footprint && def.footprint.h) || cs;
    const fillCol = valid ? 'rgba(149, 176, 76, 0.34)' : 'rgba(226, 98, 88, 0.38)';
    const edgeCol = valid ? '#C6CC62' : '#F9B7A2';

    h.rgbaRect(hx - fw * 0.5, hy - fh, fw, fh, fillCol);
    h.rect(hx - fw * 0.5, hy - fh, fw, 1, edgeCol);
    h.rect(hx - fw * 0.5, hy - 1, fw, 1, edgeCol);
    h.rect(hx - fw * 0.5, hy - fh, 1, fh, edgeCol);
    h.rect(hx + fw * 0.5 - 1, hy - fh, 1, fh, edgeCol);

    if (def) {
      ctx.save();
      ctx.globalAlpha = valid ? 0.68 : 0.45;
      renderFurnitureSprite(ctx, fillDepthRectFn, preview.itemId, ox + hx, oy + hy, '1.0', { time: 0 });
      ctx.restore();
    }
  }
}

// =========================================================================
// MAIN EXPORT: renderHouseInteriorScene
// =========================================================================

/**
 * 渲染任意房型的精致切面室内场景，返回供 HD-2D 后期管线使用的动态点光源数组与布局信息。
 *
 * @param {CanvasRenderingContext2D} ctx
 * @param {Function} fillDepthRectFn
 * @param {object} sceneParams
 *   {
 *     houseTypeId: 'main_house' | 'wood_cottage' | 'stone_library' | 'mushroom_house' | 'tree_house' | 'windmill_tower' | 'caravan_wagon',
 *     level?: 1 | 2 | 3,
 *     colorSchemeId?: string,
 *     wallpaperId?: string,
 *     floorId?: string,
 *     placedFurniture?: Array<{ id?, itemId, x, y, floorLevel?, state? }>,
 *     residents?: Array<object>,
 *     renderResidentCallback?: (ctx, actor, screenX, screenY) => void,
 *     camPixX?: number,
 *     camPixY?: number,
 *     viewW?: number,
 *     viewH?: number,
 *     time?: number,
 *     duskMix?: number,
 *     nightMix?: number,
 *     rainMix?: number,
 *     windmillAngle?: number,
 *     indoorFireLit?: boolean,
 *     focusProgress?: number,
 *     starCount?: number,
 *     kettleState?: 'cold' | 'brewing' | 'steaming',
 *     photos?: number | Array,
 *     gifts?: number | Array,
 *     placementPreview?: { gridVisible?, hoverTile?, hoverWorldX?, hoverWorldY?, itemId?, valid? },
 *     hoverExit?: boolean,
 *     selectedFurnitureId?: string
 *   }
 */
export function renderHouseInteriorScene(ctx, fillDepthRectFn, sceneParams) {
  if (!ctx) return null;
  const p = sceneParams || {};
  const houseTypeId = HOUSE_TYPES[p.houseTypeId] ? p.houseTypeId : 'wood_cottage';
  const level = Math.max(1, Math.min(3, Math.floor(Number(p.level) || 1)));
  const layout = getHouseIndoorLayout(houseTypeId, level);
  const themes = resolveIndoorThemes(houseTypeId, level, p.colorSchemeId, p.wallpaperId, p.floorId);

  const viewW = Math.round(p.viewW || (ctx.canvas && ctx.canvas.width) || 640);
  const viewH = Math.round(p.viewH || (ctx.canvas && ctx.canvas.height) || 400);
  const camPixX = Number.isFinite(p.camPixX) ? p.camPixX : -Math.floor(viewW * 0.5);
  const camPixY = Number.isFinite(p.camPixY) ? p.camPixY : -Math.floor(viewH * 0.5);
  const ox = -camPixX;
  const oy = -camPixY;

  const time = Number(p.time || 0);
  const duskMix = irClamp(Number(p.duskMix || 0), 0, 1);
  const nightMix = irClamp(Number(p.nightMix || 0), 0, 1);
  const rainMix = irClamp(Number(p.rainMix || 0), 0, 1);
  const drawDepth = typeof fillDepthRectFn === 'function' ? fillDepthRectFn : irDefaultFillDepth;
  const h = irMakeDrawHelpers(ctx, ox, oy);

  // 1. Cozy hearth-void background (exact #171210 for shaders.js roomInteriorMask!)
  ctx.fillStyle = INDOOR_VOID_BG;
  ctx.fillRect(0, 0, viewW, viewH);

  // 2. Render Bespoke Room Cutaway Shell, Wall/Floor Themes, Fixed Architecture, Live Windows & Exit Mat
  const shellOpts = {
    time, duskMix, nightMix, rainMix,
    windmillAngle: p.windmillAngle,
    hoverExit: Boolean(p.hoverExit)
  };
  if (layout.roomShape === 'round') {
    irDrawMushroomRoundRoom(ctx, h, ox, oy, layout, themes, shellOpts);
  } else if (layout.roomShape === 'two_floor') {
    irDrawTreeHouseTwoFloor(ctx, h, ox, oy, layout, themes, shellOpts);
  } else if (layout.roomShape === 'tall_narrow') {
    irDrawWindmillTowerRoom(ctx, h, ox, oy, layout, themes, shellOpts);
  } else if (layout.roomShape === 'compact') {
    irDrawCaravanWagonRoom(ctx, h, ox, oy, layout, themes, shellOpts);
  } else {
    irDrawStandardRectRoomShell(ctx, h, ox, oy, houseTypeId, level, layout, themes, shellOpts);
  }

  // 3. Collect Placed Furniture & Split into Floor / Wall / Y-Sorted Solid+Tabletop Passes
  const placed = Array.isArray(p.placedFurniture) ? p.placedFurniture : (layout.starterFurniture || []);
  const floorItems = [];
  const wallItems = [];
  const solidEntries = [];
  const supportItems = [];

  for (let i = 0; i < placed.length; i++) {
    const pf = placed[i];
    const def = FURNITURE_CATALOG[pf.itemId];
    if (!def) continue;
    if (def.category === 'tables' || def.category === 'storage') {
      supportItems.push({ pf, def });
    }
  }

  const buildLiveStateOpts = (pf, def) => {
    const st = Object.assign({ time }, pf.state || {});
    if (pf.itemId === 'fireplace_brick' && p.indoorFireLit !== undefined && pf.state?.lit === undefined) {
      st.lit = Boolean(p.indoorFireLit);
    }
    if ((pf.itemId === 'hourglass_wood' || pf.itemId === 'clock_tomato' || pf.itemId === 'candle_timer') && Number.isFinite(p.focusProgress)) {
      st.progress = p.focusProgress;
    }
    if (pf.itemId === 'star_jar' && Number.isFinite(p.starCount) && pf.state?.stars === undefined) {
      st.stars = p.starCount;
    }
    if (pf.itemId === 'kettle_copper' && p.kettleState && pf.state?.kettleState === undefined) {
      st.kettleState = p.kettleState;
    }
    if (pf.itemId === 'photo_wall' && p.photos !== undefined && pf.state?.photos === undefined) {
      st.photos = p.photos;
    }
    if (pf.itemId === 'gift_shelf' && p.gifts !== undefined && pf.state?.gifts === undefined) {
      st.gifts = p.gifts;
    }
    return st;
  };

  // Point lights collected for HD-2D shader pass (fireplace, lamps, candles, star jar, fairy lights, windows)
  const pointLights = [];
  const pushLight = (x, y, radius, color, intensity, flickerSeed) => {
    if (pointLights.length >= 16) return;
    pointLights.push({
      x: Math.round(x),
      y: Math.round(y),
      radius: Math.round(radius),
      color,
      intensity,
      flickerSeed: flickerSeed || 0
    });
  };

  // Window sky / sunbeam lights
  const windows = layout.windows || [];
  const winLightCol = nightMix > 0.45
    ? [0.46, 0.65, 0.96]
    : (duskMix > 0.3 ? [1.0, 0.68, 0.36] : [1.0, 0.94, 0.78]);
  const winLightInt = nightMix > 0.45 ? 0.42 : (rainMix > 0.4 ? 0.30 : 0.56);
  for (let wi = 0; wi < windows.length; wi++) {
    const win = windows[wi];
    pushLight(win.x, win.y + 22, 68, winLightCol, winLightInt, wi * 0.7);
  }

  // Caravan fairy string lights & treehouse loft fairy lights emit cozy warm pools!
  if (layout.roomShape === 'compact') {
    const warmAmt = 0.55 + nightMix * 0.45;
    pushLight(-42, layout.bounds.minY - 38, 64, [1.0, 0.80, 0.44], warmAmt, 2.3);
    pushLight(42, layout.bounds.minY - 38, 64, [1.0, 0.80, 0.44], warmAmt, 4.1);
  } else if (layout.roomShape === 'two_floor') {
    const warmAmt = 0.40 + nightMix * 0.45;
    pushLight(-64, (layout.loftFloorY || -18) + 12, 56, [1.0, 0.80, 0.44], warmAmt, 3.1);
    pushLight(46, (layout.loftFloorY || -18) + 12, 56, [1.0, 0.80, 0.44], warmAmt, 5.2);
  }

  for (let i = 0; i < placed.length; i++) {
    const pf = placed[i];
    const def = FURNITURE_CATALOG[pf.itemId];
    if (!def) continue;
    const stateOpts = buildLiveStateOpts(pf, def);

    // Emit dynamic point light if furniture has lightSource & is lit!
    if (def.lightSource && stateOpts.lit !== false) {
      const ls = def.lightSource;
      const boost = nightMix > 0.35 ? 1.05 : (duskMix > 0.25 ? 0.88 : 0.70);
      const starsScale = pf.itemId === 'star_jar' ? Math.min(1, 0.25 + (Number(stateOpts.stars || 0) / 14)) : 1;
      if (starsScale > 0.26) {
        pushLight(
          pf.x + (ls.dx || 0),
          pf.y + (ls.dy || -10),
          (ls.radius || 52),
          ls.color || [1.0, 0.72, 0.36],
          boost * starsScale,
          (i + 1) * 1.37
        );
      }
    }

    if (def.layer === 'floor') {
      floorItems.push({ pf, def, stateOpts, idx: i });
    } else if (def.layer === 'wall') {
      wallItems.push({ pf, def, stateOpts, idx: i });
    } else {
      // Lift tabletop items cleanly in front of supporting tables/desks so they NEVER vanish behind desks!
      // And nudge seat furniture slightly behind seated residents so sitting characters rest ON TOP of cushions!
      let sortY = pf.y;
      if (def.isSeatFurniture) {
        sortY = pf.y - 6.5;
      } else if (def.layer === 'tabletop') {
        for (let si = 0; si < supportItems.length; si++) {
          const sup = supportItems[si];
          const sw = (sup.def.footprint && sup.def.footprint.w) || 28;
          if (Math.abs(pf.x - sup.pf.x) <= sw * 0.5 + 10 && pf.y >= sup.pf.y - 28 && pf.y <= sup.pf.y + 4) {
            sortY = Math.max(sortY, sup.pf.y + 0.6);
          }
        }
      }
      solidEntries.push({ kind: 'furniture', y: sortY, pf, def, stateOpts, idx: i });
    }
  }

  // 4. Draw Floor-Layer Furniture (rugs, floor cushions, mats)
  for (let i = 0; i < floorItems.length; i++) {
    const it = floorItems[i];
    renderFurnitureSprite(ctx, drawDepth, it.pf.itemId, ox + it.pf.x, oy + it.pf.y, '1.0', it.stateOpts);
  }

  // 5. Draw Wall-Layer Furniture (photo wall, paintings, wind chimes)
  for (let i = 0; i < wallItems.length; i++) {
    const it = wallItems[i];
    renderFurnitureSprite(ctx, drawDepth, it.pf.itemId, ox + it.pf.x, oy + it.pf.y, '1.0', it.stateOpts);
  }

  // 6. Slanted Window Sunbeams / Moonbeams over floor & rugs (with passing windmill blade shadow!)
  const wmPhase = layout.roomShape === 'tall_narrow'
    ? (Number.isFinite(p.windmillAngle) ? p.windmillAngle : time * 0.65)
    : null;
  irDrawWindowSunbeams(ctx, h, ox, oy, layout, {
    time, duskMix, nightMix, rainMix, windmillShadowPhase: wmPhase
  });

  // 7. Optional Furniture Placement Grid Overlay (under solid furniture & residents)
  if (p.placementPreview && p.placementPreview.gridVisible) {
    irDrawPlacementOverlay(ctx, drawDepth, h, ox, oy, layout, {
      gridVisible: true
    });
  }

  // 8. Soft floor warm glow pool under any lit fireplace
  for (let i = 0; i < solidEntries.length; i++) {
    const e = solidEntries[i];
    if (e.pf.itemId === 'fireplace_brick' && e.stateOpts.lit !== false) {
      const flick = 0.16 + 0.04 * Math.sin(time * 10.5);
      h.rgbaRect(e.pf.x - 28, e.pf.y - 4, 56, 26, 'rgba(255, 162, 62, ' + flick.toFixed(3) + ')');
      h.rgbaRect(e.pf.x - 16, e.pf.y, 32, 14, 'rgba(255, 212, 108, ' + (flick * 0.7).toFixed(3) + ')');
    }
  }

  // 9. Combine Solid/Tabletop Furniture + Treehouse Loft Railings + Residents for Strict Back-to-Front Y-Sort!
  const yList = solidEntries.slice();
  if (layout.roomShape === 'two_floor') {
    yList.push({ kind: 'loft_railing', y: (layout.loftFloorY || -18) + 2 });
  }
  const residents = Array.isArray(p.residents) ? p.residents : [];
  for (let i = 0; i < residents.length; i++) {
    const r = residents[i];
    yList.push({ kind: 'resident', y: Number(r.y || 0), ref: r });
  }
  yList.sort((a, b) => a.y - b.y);

  for (let i = 0; i < yList.length; i++) {
    const node = yList[i];
    if (node.kind === 'loft_railing') {
      irDrawTreeHouseLoftRailings(h, layout, themes);
    } else if (node.kind === 'furniture') {
      // Subtle grounded contact shadow beneath solid furniture (never under tabletop props!)
      if (node.def.layer === 'solid' && node.def.footprint) {
        const sw = Math.round(node.def.footprint.w * 0.9);
        const sh = Math.max(4, Math.round(node.def.footprint.h * 0.42));
        h.rgbaRect(node.pf.x - sw * 0.5, node.pf.y - sh + 2, sw, sh, 'rgba(26, 18, 28, 0.24)');
      }
      renderFurnitureSprite(ctx, drawDepth, node.pf.itemId, ox + node.pf.x, oy + node.pf.y, '1.0', node.stateOpts);
      // Optional crisp selection frame when decorating/moving furniture
      if (p.selectedFurnitureId && (node.pf.id === p.selectedFurnitureId)) {
        const fw = (node.def.footprint && node.def.footprint.w) || 20;
        const fh = (node.def.footprint && node.def.footprint.h) || 14;
        h.rect(node.pf.x - fw * 0.5 - 1, node.pf.y - fh - 1, fw + 2, 1, '#FFF9D6');
        h.rect(node.pf.x - fw * 0.5 - 1, node.pf.y + 1, fw + 2, 1, '#FFF9D6');
      }
    } else if (node.kind === 'resident' && typeof p.renderResidentCallback === 'function') {
      p.renderResidentCallback(ctx, node.ref, Math.round(ox + node.ref.x), Math.round(oy + node.ref.y));
    }
  }

  // 10. Subtle Cozy Dusk / Moonlit Night Indoor Atmosphere Wash (clipped neatly inside room interior!)
  if (nightMix > 0.12 || duskMix > 0.25) {
    const b = layout.bounds;
    const wh = layout.wallHeight || 54;
    ctx.save();
    if (layout.roomShape === 'round' && layout.roundRadius) {
      const rr = layout.roundRadius;
      ctx.beginPath();
      ctx.ellipse(Math.round(ox + rr.cx), Math.round(oy + rr.cy - 12), rr.rx + 4, rr.ry + 32, 0, 0, Math.PI * 2);
      ctx.clip();
    } else {
      ctx.beginPath();
      ctx.rect(Math.round(ox + b.minX), Math.round(oy + b.minY - wh - 12), b.maxX - b.minX, (b.maxY - b.minY) + wh + 14);
      ctx.clip();
    }
    if (nightMix > 0.12) {
      ctx.fillStyle = 'rgba(24, 34, 66, ' + (nightMix * 0.26).toFixed(3) + ')';
      ctx.fillRect(0, 0, viewW, viewH);
    } else if (duskMix > 0.25) {
      ctx.fillStyle = 'rgba(232, 138, 72, ' + ((duskMix - 0.25) * 0.12).toFixed(3) + ')';
      ctx.fillRect(0, 0, viewW, viewH);
    }
    ctx.restore();
  }

  // 11. Placement hover ghost drawn cleanly on top so the player always sees placement feedback!
  if (p.placementPreview && (p.placementPreview.hoverTile || Number.isFinite(p.placementPreview.hoverWorldX))) {
    irDrawPlacementOverlay(ctx, drawDepth, h, ox, oy, layout, Object.assign({}, p.placementPreview, { gridVisible: false }));
  }

  return {
    houseTypeId,
    level,
    roomShape: layout.roomShape,
    wallpaperId: themes.wallpaperId,
    floorId: themes.floorId,
    bounds: layout.bounds,
    doorway: layout.doorway,
    pointLights
  };
}

// =========================================================================
// INTERACTIVE HIT-TESTING: hitTestIndoorScene
// =========================================================================

/**
 * 室内交互命中检测（退出地垫、树屋爬梯、可交互/可落座家具、固定设施与可行走地面）。
 * 默认接受室内世界坐标 (px, py)；若 sceneParams.isScreenCoords 为 true，则自动按 camPixX/Y 换算。
 */
export function hitTestIndoorScene(px, py, sceneParams) {
  const p = sceneParams || {};
  const houseTypeId = HOUSE_TYPES[p.houseTypeId] ? p.houseTypeId : 'wood_cottage';
  const level = Math.max(1, Math.min(3, Math.floor(Number(p.level) || 1)));
  const layout = getHouseIndoorLayout(houseTypeId, level);

  const wx = p.isScreenCoords ? (px + (Number(p.camPixX) || 0)) : px;
  const wy = p.isScreenCoords ? (py + (Number(p.camPixY) || 0)) : py;

  // 1. Exit Welcome Mat at doorway
  const dw = layout.doorway;
  if (dw && wx >= dw.minX - 6 && wx <= dw.maxX + 6 && wy >= dw.y - 16 && wy <= dw.y + 12) {
    return {
      kind: 'exit',
      id: 'exit_mat',
      label: '走出小屋',
      x: Math.round((dw.minX + dw.maxX) * 0.5),
      y: dw.y
    };
  }

  // 2. Treehouse Ladder / Loft Transition
  const feats = layout.fixedFeatures || [];
  for (let i = 0; i < feats.length; i++) {
    const f = feats[i];
    if (f.kind === 'wooden_ladder' && f.climbZone) {
      const cz = f.climbZone;
      if (wx >= cz.minX && wx <= cz.maxX && wy >= cz.minY && wy <= cz.maxY) {
        const actorY = Number(p.actorY || 0);
        const goingUp = actorY > (layout.loftFloorY || -18);
        return {
          kind: 'ladder',
          id: f.id,
          label: goingUp ? '爬上树屋阁楼' : '下楼去起居室',
          feature: f,
          goingUp,
          x: Math.round((cz.minX + cz.maxX) * 0.5),
          y: goingUp ? (layout.loftFloorY - 12) : (layout.groundFloorY + 14)
        };
      }
    }
  }

  // 3. Placed Furniture (frontmost highest Y checked first!)
  const placed = Array.isArray(p.placedFurniture) ? p.placedFurniture : (layout.starterFurniture || []);
  const seatSpots = getRoomSeatSpots(houseTypeId, placed, level);
  const candidates = [];
  for (let i = 0; i < placed.length; i++) {
    const pf = placed[i];
    const def = FURNITURE_CATALOG[pf.itemId];
    if (!def || !def.sprite) continue;
    const sp = def.sprite;
    const minX = pf.x - sp.anchorX - 2;
    const maxX = pf.x + (sp.w - sp.anchorX) + 2;
    const minY = pf.y - sp.anchorY - 2;
    const maxY = pf.y + (sp.h - sp.anchorY) + 3;
    if (wx >= minX && wx <= maxX && wy >= minY && wy <= maxY) {
      candidates.push({ pf, def, idx: i, layerPri: def.layer === 'floor' ? 0 : (def.layer === 'tabletop' ? 2 : 1) });
    }
  }
  if (candidates.length > 0) {
    candidates.sort((a, b) => (b.layerPri - a.layerPri) || (b.pf.y - a.pf.y));
    const best = candidates[0];
    // Find closest seat spot belonging to this furniture (e.g. bench_garden has 2 seats!)
    let bestSeat = null;
    let bestSeatDist = Infinity;
    for (let si = 0; si < seatSpots.length; si++) {
      const st = seatSpots[si];
      if (st.itemId === best.pf.itemId && st.id.indexOf('_' + best.idx + '_') >= 0) {
        const d = Math.hypot(wx - st.x, wy - st.y);
        if (d < bestSeatDist) {
          bestSeatDist = d;
          bestSeat = st;
        }
      }
    }
    return {
      kind: 'furniture',
      id: best.pf.id || (best.pf.itemId + '_' + best.idx),
      itemId: best.pf.itemId,
      index: best.idx,
      label: best.def.name,
      def: best.def,
      furniture: best.pf,
      affords: best.def.affords || [],
      isSeat: Boolean(bestSeat),
      seatSpot: bestSeat,
      x: best.pf.x,
      y: best.pf.y
    };
  }

  // 4. Fixed Architectural Features (hearth, tea bar, caravan bunk sofa, library shelves, spiral stair)
  for (let i = 0; i < feats.length; i++) {
    const f = feats[i];
    if (!f.interactive && !Array.isArray(f.seats)) continue;
    const hw = Math.max(12, (f.w || 28) * 0.5);
    const hh = Math.max(10, (f.h || 20) * 0.5);
    if (wx >= f.x - hw && wx <= f.x + hw && wy >= f.y - hh - 8 && wy <= f.y + hh + 6) {
      let bestSeat = null;
      if (Array.isArray(f.seats)) {
        let bd = Infinity;
        for (let si = 0; si < seatSpots.length; si++) {
          const st = seatSpots[si];
          if (st.id.startsWith(f.id + '_seat_')) {
            const d = Math.hypot(wx - st.x, wy - st.y);
            if (d < bd) {
              bd = d;
              bestSeat = st;
            }
          }
        }
      }
      return {
        kind: 'feature',
        id: f.id,
        featureKind: f.kind,
        interactive: f.interactive || (bestSeat ? 'sit' : null),
        label: f.label || f.kind,
        feature: f,
        isSeat: Boolean(bestSeat),
        seatSpot: bestSeat,
        x: f.x,
        y: f.y
      };
    }
  }

  // 5. Walkable Floor / Loft Point
  if (isPointInsideRoom(houseTypeId, wx, wy, level)) {
    let floorLevel = 1;
    if (layout.roomShape === 'two_floor') {
      floorLevel = wy < (layout.loftFloorY || -18) ? 2 : 1;
    }
    return {
      kind: 'floor',
      floorLevel,
      x: Math.round(wx),
      y: Math.round(wy)
    };
  }

  return null;
}

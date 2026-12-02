// WebGL2 GLSL ES 3.00 全屏三角形顶点着色器、程序化草海/地表边缘/镇中心棋盘格石板/上层石阶/浅水岸浪/动态光影 Pass 1
// 与 Eastward 锐利 HD-2D 氛围后期 Pass 2（全屏零模糊 100% 锐利像素、资产环境接地融合、暖光泛光/溢光、光尘萤火虫、像素级前景剪影、统一分割调色）
//
// 上游开源着色器溯源 (https://github.com/gokayfem/glsl-studies, MIT):
// - common/wind.glsl (四阶阻尼受迫谐振子草海阵风波)
// - construction/lib/14_cobblestones.glsl (斑岩鹅卵石路面与湿润水膜)
// - construction/lib/04_tongue_and_groove_boards.glsl (企口橡木栈道与倒角木纹)
// - liquids/lib/14_rain_rings_on_a_pond.glsl (雨滴扩散波包涟漪)
// - liquids/lib/15_river_riffle_over_cobbles.glsl (晴日浅滩溪流折光、水底卵石与焦散)
// - liquids/lib/08_shoreline_swash_and_retreat.glsl (岸线进退轻浪与蕾丝海沫)
// - liquids/lib/02_expanding_capillary_wave_packet.glsl (浅水毛细波包与微风涟漪)
// - volumes/lib/17_embedded_lantern.glsl (平方反比暖光衰减池)
// - volumes/lib/18_mist_against_backdrop.glsl (山谷远景层次晨雾)
// - volumes/lib/06_slatted_window.glsl (斜向格栅/林隙体积光束)
// - volumes/lib/34_fogbow_to_rainbow.glsl (雨后雾虹/彩虹光谱弧)
// - thermal/lib/06_cooling_blackbody_ember_cracks.glsl (余烬黑体呼吸闪烁)

export const HD2D_QUALITY = {
  OFF: 0,
  LOW: 1,
  HIGH: 2
};

export const HD2D_MAX_POINT_LIGHTS = 16;
export const HD2D_MAX_CANOPIES = 16;

export const VERT_SRC = `#version 300 es
precision highp float;
void main() {
  vec2 p = vec2((gl_VertexID << 1) & 2, gl_VertexID & 2);
  gl_Position = vec4(p * 2.0 - 1.0, 0.0, 1.0);
}`;

export const FRAG_SRC = `#version 300 es
precision highp float;
precision highp int;

// Core uniforms (100% backward-compatible with single-pass callers)
uniform vec2 uRes;
uniform vec2 uCamPix;
uniform float uTime;
uniform float uGrassDensity;
uniform float uFlowerDensity;
uniform float uWindStrength;
uniform float uWindPeriod;
uniform float uCloudShadow;
uniform float uRainAmount;
uniform float uDuskMix;
uniform float uNightMix;
uniform float uIndoorMix;
uniform float uTransitionFade;

// HD-2D Pass 1 extended atmosphere & dynamic lighting uniforms (safe zero defaults)
uniform int uSkipFinalGrade;            // 0: legacy single-pass output; 1: Pass 1 FBO output
uniform float uSunbeamMix;              // 0..1 diagonal warm volumetric sun shafts
uniform float uMistMix;                 // 0..1 gentle northern horizon morning/post-rain mist
uniform float uRainbowMix;              // 0..1 post-rain fogbow-to-rainbow arc
uniform int uCanopyCount;               // 0..16 tree canopy dapple shadow patches
uniform vec4 uTreeCanopies[16];         // xy = world center, z = rx, w = ry
uniform int uPointLightCount;           // 0..16 dynamic warm point lights
uniform vec4 uPointLights[16];          // xy = worldPos, z = radiusPx, w = flickerSeed
uniform vec4 uPointLightColors[16];     // rgb = color, a = intensity

uniform sampler2D uInteractTex;         // 256x256 toroidal interaction field
uniform sampler2D uEntityTex;           // Sprite & depth-encoded alpha buffer
uniform sampler2D uHomesteadTex;        // 128x128 homestead tile (0..6) & light/breeze map

out vec4 fragColor;

float sq(float x) { return x * x; }

float hash21(vec2 p) {
  vec3 p3 = fract(vec3(p.xyx) * 0.1031);
  p3 += dot(p3, p3.yzx + 33.33);
  return fract((p3.x + p3.y) * p3.z);
}

vec2 hash22(vec2 p) {
  vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
  p3 += dot(p3, p3.yzx + 33.33);
  return fract((p3.xx + p3.yz) * p3.zy);
}

float vnoise(vec2 p) {
  vec2 i = floor(p);
  vec2 f = p - i;
  f = f * f * (3.0 - 2.0 * f);
  return mix(
    mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
    mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x),
    f.y
  );
}

float fbm(vec2 p) {
  float v = 0.0;
  float a = 0.5;
  mat2 rot = mat2(0.8, -0.6, 0.6, 0.8);
  for (int i = 0; i < 4; i++) {
    v += a * vnoise(p);
    p = rot * p * 2.03 + vec2(19.1, 7.7);
    a *= 0.5;
  }
  return v;
}

float windSpringHarmonic(float phase, float n) {
  float ratio = n / 3.35;
  float realPart = 1.0 - ratio * ratio;
  float loss = 2.0 * 0.24 * ratio;
  return (realPart * cos(n * phase) + loss * sin(n * phase))
         / (realPart * realPart + loss * loss);
}

vec3 windResponse(float seconds, float period, float intensity, float flutterPhase) {
  float strength = clamp(intensity, 0.0, 1.0);
  if (strength <= 0.0 || period <= 0.0) return vec3(0.0);
  float phase = 6.2831853 * (mod(seconds, period) / period);
  float gust = 0.5 - 0.5 * cos(phase);
  gust *= gust;
  gust *= gust;
  float bend = (35.0
    - 56.0 * windSpringHarmonic(phase, 1.0)
    + 28.0 * windSpringHarmonic(phase, 2.0)
    -  8.0 * windSpringHarmonic(phase, 3.0)
    +        windSpringHarmonic(phase, 4.0)) / 128.0;
  float load = strength * gust;
  float flutter = smoothstep(0.16, 0.75, load);
  return vec3(
    strength * bend,
    0.16 * load + 0.42 * flutter * sin(8.0 * phase + flutterPhase - 0.55),
    flutter
  );
}

float windTrait(highp uint id, highp uint stream) {
  highp uint x = id * 747796405u + stream * 2891336453u + 1u;
  x ^= x >> 16u;
  x *= 2246822519u;
  x ^= x >> 13u;
  x *= 3266489917u;
  x ^= x >> 16u;
  return float(x >> 8u) / 16777216.0;
}

ivec4 fetchTileRaw(ivec2 tc) {
  if (tc.x < 0 || tc.x >= 128 || tc.y < 0 || tc.y >= 128) return ivec4(0);
  vec4 t = texelFetch(uHomesteadTex, tc, 0);
  return ivec4(
    int(t.r * 255.0 + 0.5),
    int(t.g * 255.0 + 0.5),
    int(t.b * 255.0 + 0.5),
    int(t.a * 255.0 + 0.5)
  );
}

// Bilinear warm firelight (x) and windmill breeze boost (y)
vec2 sampleHomesteadFields(vec2 worldPos) {
  vec2 gf = (worldPos + 1536.0) / 24.0 - 0.5;
  ivec2 g0 = ivec2(floor(gf));
  vec2 f = gf - vec2(g0);
  vec2 s00 = vec2(fetchTileRaw(g0).ba) / 255.0;
  vec2 s10 = vec2(fetchTileRaw(g0 + ivec2(1, 0)).ba) / 255.0;
  vec2 s01 = vec2(fetchTileRaw(g0 + ivec2(0, 1)).ba) / 255.0;
  vec2 s11 = vec2(fetchTileRaw(g0 + ivec2(1, 1)).ba) / 255.0;
  return mix(mix(s00, s10, f.x), mix(s01, s11, f.x), f.y);
}

bool isPavedOrDeckTile(int t) {
  return (t == 1 || t == 2 || t == 5 || t == 6);
}

bool tilesConnectFlush(int myType, int nbType) {
  if (nbType == myType) return true;
  // Water flows continuously beneath wooden harbor piers
  if (myType == 4 && nbType == 2) return true;
  // Architectural town plaza (5) and upper stone terrace (6) connect flush with paved lanes/decks (zero grass seam!)
  if ((myType == 5 || myType == 6) && isPavedOrDeckTile(nbType)) return true;
  // Cobblestone lanes (1) and oak piers (2) plug cleanly into stone plaza (5) and terrace (6)
  if ((myType == 1 || myType == 2) && (nbType == 5 || nbType == 6)) return true;
  return false;
}

// Smooth organic / architectural signed distance to the boundary of a tile type (negative = inside tile).
// Eliminates ruler-straight rectangular cuts on cobblestone/soil/water while keeping crisp stone curbs on plaza (5) & terrace (6).
float evalTileSignedDist(vec2 worldPos, out int surfType, out int adjWaterMask) {
  vec2 gp = (worldPos + 1536.0) / 24.0;
  ivec2 tc = ivec2(floor(gp));
  int myType = fetchTileRaw(tc).r;
  surfType = myType;
  adjWaterMask = 0;
  if (myType == 0) return 10.0;

  vec2 u = (gp - vec2(tc)) * 24.0 - 12.0; // -12..+12

  int tL  = fetchTileRaw(tc + ivec2(-1,  0)).r;
  int tR  = fetchTileRaw(tc + ivec2( 1,  0)).r;
  int tU  = fetchTileRaw(tc + ivec2( 0, -1)).r;
  int tD  = fetchTileRaw(tc + ivec2( 0,  1)).r;
  int tLU = fetchTileRaw(tc + ivec2(-1, -1)).r;
  int tRU = fetchTileRaw(tc + ivec2( 1, -1)).r;
  int tLD = fetchTileRaw(tc + ivec2(-1,  1)).r;
  int tRD = fetchTileRaw(tc + ivec2( 1,  1)).r;

  if (tL == 4 || tR == 4 || tU == 4 || tD == 4) adjWaterMask = 1;

  bool sameL = tilesConnectFlush(myType, tL);
  bool sameR = tilesConnectFlush(myType, tR);
  bool sameU = tilesConnectFlush(myType, tU);
  bool sameD = tilesConnectFlush(myType, tD);

  // Conservative fast-path: deep interior tile with matching 8-neighborhood needs zero noise/corner work
  if (sameL && sameR && sameU && sameD) {
    bool diagSame = tilesConnectFlush(myType, tLU)
                 && tilesConnectFlush(myType, tRU)
                 && tilesConnectFlush(myType, tLD)
                 && tilesConnectFlush(myType, tRD);
    if (diagSame) return -12.0;
  }

  // Material-tailored organic edge modulation strictly kept inside tile margin (never clips flat at 24px grid!)
  float orgWave = (vnoise(worldPos * 0.11 + vec2(4.1, 9.7)) - 0.5) * 3.6
                + (vnoise(worldPos * 0.27 + vec2(17.3, 2.5)) - 0.5) * 1.4;
  float edgePerturbX = 0.0;
  float edgePerturbY = 0.0;
  float inset = 3.2;
  float cornerR = 6.0;

  if (myType == 1) {
    // Cobblestone: whole-sett nibs jut organically into meadow instead of flat ruler cuts
    float row = floor(worldPos.y / 4.0);
    float col = floor((worldPos.x + mod(row, 2.0) * 2.5) / 5.0);
    float stoneNibX = (hash21(vec2(row * 1.7, float(tc.x) * 3.1)) - 0.5) * 3.2;
    float stoneNibY = (hash21(vec2(col * 1.9, float(tc.y) * 2.9)) - 0.5) * 2.8;
    edgePerturbX = clamp(orgWave * 0.65 + stoneNibX, -2.8, 2.8);
    edgePerturbY = clamp(orgWave * 0.55 + stoneNibY, -2.6, 2.6);
    inset = 3.0;
    cornerR = 6.8;
  } else if (myType == 2) {
    // Oak wood deck: weathered hand-sawn per-plank end stagger on L/R, crisp bevels on U/D
    float plankRow = floor(worldPos.y / 4.0);
    float plankStagger = (hash21(vec2(plankRow, float(tc.x) * 5.3 + 11.0)) - 0.5) * 2.8;
    edgePerturbX = clamp(plankStagger, -1.8, 1.8);
    edgePerturbY = clamp((vnoise(vec2(worldPos.x * 0.15, float(tc.y))) - 0.5) * 1.0, -0.7, 0.7);
    inset = 2.1;
    cornerR = 3.0;
  } else if (myType == 3) {
    // Garden soil bed: soft rounded hand-dug edge
    edgePerturbX = clamp(orgWave * 0.95, -2.8, 2.8);
    edgePerturbY = clamp(orgWave * 0.90, -2.6, 2.6);
    inset = 3.4;
    cornerR = 7.4;
  } else if (myType == 4) {
    // Shallow harbor / creek water: gracefully undulating sandy cove shoreline (never hits flat 24px grid!)
    float shoreCurve = (vnoise(worldPos * 0.052 + vec2(12.4, -7.2)) - 0.5) * 6.8
                     + (vnoise(worldPos * 0.145 + vec2(-3.1, 14.8)) - 0.5) * 2.2;
    edgePerturbX = clamp(shoreCurve, -3.6, 3.6);
    edgePerturbY = clamp(shoreCurve, -3.6, 3.6);
    inset = 4.2;
    cornerR = 9.2;
  } else if (myType == 5) {
    // Eastward town plaza checkered flagstones: crisp straight architectural stone curb aligned to 12px grid
    edgePerturbX = 0.0;
    edgePerturbY = 0.0;
    inset = 1.0;
    cornerR = 2.4;
  } else if (myType == 6) {
    // Elevated upper stone terrace deck: razor-crisp sunlit limestone coping border
    edgePerturbX = 0.0;
    edgePerturbY = 0.0;
    inset = 1.0;
    cornerR = 2.0;
  }

  float limL = 12.0 - inset + edgePerturbX;
  float limR = 12.0 - inset - edgePerturbX;
  float limU = 12.0 - inset + edgePerturbY;
  float limD = 12.0 - inset - edgePerturbY;

  // Connected neighbor directions have NO edge (-100.0) so internal 24px tile seams NEVER trigger edge rims/foam!
  float dL = sameL ? -100.0 : (-u.x - limL);
  float dR = sameR ? -100.0 : ( u.x - limR);
  float dU = sameU ? -100.0 : (-u.y - limU);
  float dD = sameD ? -100.0 : ( u.y - limD);

  float sd = max(max(dL, dR), max(dU, dD));

  // Round exposed 90-degree outer corners smoothly
  if (!sameL && !sameU) {
    vec2 q = vec2(-u.x - (limL - cornerR), -u.y - (limU - cornerR));
    if (q.x > 0.0 && q.y > 0.0) sd = max(sd, length(q) - cornerR);
  }
  if (!sameR && !sameU) {
    vec2 q = vec2(u.x - (limR - cornerR), -u.y - (limU - cornerR));
    if (q.x > 0.0 && q.y > 0.0) sd = max(sd, length(q) - cornerR);
  }
  if (!sameL && !sameD) {
    vec2 q = vec2(-u.x - (limL - cornerR), u.y - (limD - cornerR));
    if (q.x > 0.0 && q.y > 0.0) sd = max(sd, length(q) - cornerR);
  }
  if (!sameR && !sameD) {
    vec2 q = vec2(u.x - (limR - cornerR), u.y - (limD - cornerR));
    if (q.x > 0.0 && q.y > 0.0) sd = max(sd, length(q) - cornerR);
  }

  // Softly carve concave inner corner notches when diagonal neighbor differs (tight for architectural paving)
  float innerR = (myType == 4) ? 5.2 : ((myType == 5 || myType == 6) ? 1.2 : 2.2);
  if (sameL && sameU && !tilesConnectFlush(myType, tLU)) {
    float dc = innerR - length(u - vec2(-12.0, -12.0));
    sd = max(sd, dc);
  }
  if (sameR && sameU && !tilesConnectFlush(myType, tRU)) {
    float dc = innerR - length(u - vec2(12.0, -12.0));
    sd = max(sd, dc);
  }
  if (sameL && sameD && !tilesConnectFlush(myType, tLD)) {
    float dc = innerR - length(u - vec2(-12.0, 12.0));
    sd = max(sd, dc);
  }
  if (sameR && sameD && !tilesConnectFlush(myType, tRD)) {
    float dc = innerR - length(u - vec2(12.0, 12.0));
    sd = max(sd, dc);
  }

  return sd;
}

bool isInsideTileSurface(vec2 worldPos, out int surfType) {
  int dummyWater = 0;
  float sd = evalTileSignedDist(worldPos, surfType, dummyWater);
  return surfType != 0 && sd <= 0.0;
}

// Compute approximate distance into nearest non-water bank (for shoreline swash & depth)
float sampleWaterShoreDepth(vec2 worldPos) {
  vec2 gp = (worldPos + 1536.0) / 24.0;
  ivec2 tc = ivec2(floor(gp));
  vec2 f = gp - vec2(tc);
  float minD = 3.0;
  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      int nb = fetchTileRaw(tc + ivec2(i, j)).r;
      if (nb != 4) {
        // Nearest point on neighbor tile square [i, i+1] x [j, j+1]
        vec2 cMin = vec2(float(i), float(j));
        vec2 cMax = cMin + 1.0;
        vec2 clamped = clamp(f, cMin, cMax);
        float d = length(f - clamped);
        minD = min(minD, d);
      }
    }
  }
  return minD * 24.0; // pixels inward from land bank
}

// Check if a meadow pixel sits just outside a path/deck/water tile for organic rim transition
void sampleNeighborEdgeRim(vec2 worldPos, out float pathRim, out float deckSouthShadow, out float sandyBank) {
  pathRim = 0.0;
  deckSouthShadow = 0.0;
  sandyBank = 0.0;

  vec2 gp = (worldPos + 1536.0) / 24.0;
  ivec2 tc = ivec2(floor(gp));
  int myType = fetchTileRaw(tc).r;

  // Check if we are in the outer margin of our own non-zero tile (sd > 0) or adjacent to a tile
  int tmpT = 0;
  int tmpW = 0;
  if (myType != 0) {
    float sd = evalTileSignedDist(worldPos, tmpT, tmpW);
    if (sd > 0.0) {
      if (myType == 4) {
        sandyBank = max(sandyBank, 1.0 - smoothstep(0.0, 4.5, sd));
      } else {
        pathRim = max(pathRim, 1.0 - smoothstep(0.0, 3.2, sd));
      }
    }
  }

  // Check north neighbor for deck/pier or raised stone curb overhang contact shadow & shoreline sandy bank
  int sN = 0;
  bool inN = isInsideTileSurface(worldPos + vec2(0.0, -2.5), sN);
  if (inN && (sN == 2 || sN == 5 || sN == 6)) {
    deckSouthShadow = (sN == 2) ? 1.0 : 0.72;
  } else if (inN && sN == 4) {
    sandyBank = max(sandyBank, 0.82);
  }

  int sL = 0, sR = 0, sD = 0;
  if (isInsideTileSurface(worldPos + vec2(-2.6, 0.0), sL)) {
    if (sL == 4) sandyBank = max(sandyBank, 0.72);
    else if (sL != 0) pathRim = max(pathRim, 0.62);
  }
  if (isInsideTileSurface(worldPos + vec2(2.6, 0.0), sR)) {
    if (sR == 4) sandyBank = max(sandyBank, 0.72);
    else if (sR != 0) pathRim = max(pathRim, 0.62);
  }
  if (isInsideTileSurface(worldPos + vec2(0.0, 2.6), sD)) {
    if (sD == 4) sandyBank = max(sandyBank, 0.78);
    else if (sD != 0) pathRim = max(pathRim, 0.58);
  }
}

vec3 sampleMeadowWind(vec2 worldRoot, highp uint tuftID, float localBoost) {
  float effStrength = clamp(uWindStrength + localBoost * 0.36, 0.0, 1.0);
  if (effStrength <= 0.001) return vec3(0.0);
  vec2 waveVec = vec2(0.78, 0.42) / 135.0;
  float cycles = mod(uTime, 3.0 * uWindPeriod) / uWindPeriod - dot(worldRoot, waveVec);
  float envelope = 0.82 + 0.18 * cos(2.0943951 * cycles);
  float lag = 0.045 * (windTrait(tuftID, 0u) - 0.5);
  float flutterPhase = 6.2831853 * windTrait(tuftID, 1u);
  float breeze = 0.22 * effStrength * sin(uTime * 1.65 - dot(worldRoot, vec2(0.028, 0.019)) + flutterPhase * 0.4);
  vec3 resp = windResponse((cycles - lag) * uWindPeriod, uWindPeriod, effStrength * envelope, flutterPhase);
  resp.x = resp.x * mix(0.82, 1.22, windTrait(tuftID, 2u)) + breeze;
  return resp;
}

vec4 sampleInteraction(vec2 worldPos) {
  vec2 uv = fract(worldPos / (256.0 * 3.0));
  vec4 raw = texture(uInteractTex, uv);
  vec2 push = (raw.rg - (128.0 / 255.0)) * 2.0;
  return vec4(push, raw.b, raw.a);
}

// Procedural porphyry cobblestone setts adapted from construction/lib/14_cobblestones.glsl
// Enhanced with warm-lit / cool-shadow palette, mossy border joints, and weathered nib edges.
vec3 shadeCobblestone(vec2 wp, float rain, float insideDist) {
  float row = floor(wp.y / 4.0);
  float stagger = mod(row, 2.0) * 2.5;
  vec2 cell = vec2(floor((wp.x + stagger) / 5.0), row);
  vec2 local = vec2(mod(wp.x + stagger, 5.0) - 2.5, mod(wp.y, 4.0) - 2.0);
  float seed = hash21(cell + 17.3);
  vec2 q = abs(local) - vec2(1.75, 1.25);
  float edgeD = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0);

  float borderMoss = (1.0 - smoothstep(0.0, 3.8, insideDist)) * (0.45 + 0.55 * vnoise(wp * 0.22));
  vec3 dryMortar = mix(vec3(0.24, 0.24, 0.20), vec3(0.19, 0.29, 0.16), borderMoss * 0.78);
  vec3 mortar = mix(dryMortar, vec3(0.16, 0.21, 0.24), rain * 0.65);

  if (edgeD > 0.18) {
    return mortar;
  }

  vec3 warmStone = mix(vec3(0.51, 0.46, 0.40), vec3(0.64, 0.58, 0.50), seed);
  vec3 slateStone = vec3(0.46, 0.50, 0.53);
  vec3 stone = mix(warmStone, slateStone, smoothstep(0.48, 0.82, seed));

  // Top-left sunlit bevel vs cool-tinted shaded bevel
  bool isSunCrown = (local.y < -0.3 || local.x < -0.5);
  stone *= isSunCrown ? vec3(1.10, 1.08, 1.03) : vec3(0.91, 0.93, 0.96);

  // Gentle moss speckling on outer border setts
  if (borderMoss > 0.35 && hash21(floor(wp) + 3.7) > 0.72) {
    stone = mix(stone, vec3(0.29, 0.43, 0.23), borderMoss * 0.55);
  }
  // Subtle contact grounding right at meadow edge
  stone *= mix(0.87, 1.0, smoothstep(0.0, 2.2, insideDist));

  if (rain > 0.02 && isSunCrown) {
    stone = mix(stone, stone * 0.88 + vec3(0.13, 0.16, 0.20), rain * 0.65);
  }
  return stone;
}

// Procedural oiled oak planks adapted from construction/lib/04_tongue_and_groove_boards.glsl
// Enhanced with warm sunlit wear, clean end-grain bevels, and subtle border grounding.
vec3 shadeWoodPlank(vec2 wp, float rain, float insideDist) {
  float boardRow = floor(wp.y / 4.0);
  float jointShift = mod(boardRow, 2.0) * 6.0;
  float boardCol = floor((wp.x + jointShift) / 12.0);
  float ly = mod(wp.y, 4.0);
  float lx = mod(wp.x + jointShift, 12.0);
  float seed = hash21(vec2(boardCol, boardRow) + 53.1);

  // Subtle dark warm-brown outer timber trim along deck border (matches #422A2D palette)
  if (insideDist < 0.85) {
    return vec3(0.28, 0.19, 0.14);
  }
  // Groove seam
  if (ly < 0.75 || lx < 0.75) {
    return vec3(0.27, 0.18, 0.12);
  }
  vec3 lightOak = vec3(0.71, 0.52, 0.33);
  vec3 lateOak  = vec3(0.55, 0.38, 0.23);
  float fibre = vnoise(vec2(wp.x * 0.35 + seed * 9.0, wp.y * 1.6));
  vec3 wood = mix(lateOak, lightOak, clamp(0.35 + 0.55 * seed + (fibre - 0.5) * 0.35, 0.0, 1.0));
  if (ly < 1.6) wood *= vec3(1.08, 1.06, 1.01); // warm top-left bevel highlight
  if (ly > 3.2) wood *= vec3(0.92, 0.92, 0.95); // cool lower plank edge
  // Subtle sun-bleached edge wear near outer rim
  if (insideDist < 2.2 && ly < 2.0) {
    wood = mix(wood, vec3(0.78, 0.64, 0.45), 0.22);
  }
  // Tiny nail heads near plank ends
  if ((lx > 1.4 && lx < 2.3) && (ly > 1.8 && ly < 2.8)) {
    wood *= 0.68;
  }
  wood *= mix(1.0, 0.86, rain * 0.6);
  return wood;
}

// Eastward-inspired calm 12x12 Town Plaza Checkered Flagstones (tile == 5)
// Broad warm-sandstone & cool-sage-gray alternating flagstones, subtle 1px mortar joints,
// gentle lived-in wear/dust patches, and crisp sunlit dressed stone-curb borders against grass/water.
vec3 shadePlazaFlagstone(vec2 wp, float rain, float insideDist, int adjWaterMask) {
  vec2 p = floor(wp);
  vec2 gp = (wp + 1536.0) / 24.0;
  ivec2 tc = ivec2(floor(gp));
  vec2 u = (gp - vec2(tc)) * 24.0 - 12.0; // -12..+12

  int tU = fetchTileRaw(tc + ivec2( 0, -1)).r;
  int tD = fetchTileRaw(tc + ivec2( 0,  1)).r;
  int tL = fetchTileRaw(tc + ivec2(-1,  0)).r;
  int tR = fetchTileRaw(tc + ivec2( 1,  0)).r;

  // 12x12 logical-pixel alternating checkerboard (aligns cleanly 2x2 per 24px world tile!)
  vec2 cell = floor(p / 12.0);
  vec2 loc = p - cell * 12.0; // exact integer 0..11
  float checker = mod(cell.x + cell.y, 2.0);
  float slabSeed = hash21(cell + vec2(37.1, 83.7));

  // Restrained warm-sandstone vs cool-sage-gray stone palette (calm low-noise ground like Eastward!)
  vec3 warmSlab = mix(vec3(0.828, 0.768, 0.635), vec3(0.790, 0.732, 0.608), slabSeed * 0.65);
  vec3 coolSlab = mix(vec3(0.678, 0.720, 0.692), vec3(0.648, 0.692, 0.672), slabSeed * 0.65);
  vec3 col = mix(warmSlab, coolSlab, checker);

  // Broad, calm lived-in sandstone dust / foot-traffic wear patches
  float dustPatch = smoothstep(0.56, 0.82, fbm(p * 0.022 + vec2(11.3, -4.7)));
  vec3 dustCol = vec3(0.765, 0.735, 0.655);
  col = mix(col, dustCol, dustPatch * 0.34);

  // Crisp 1px recessed mortar joint & gentle sunlit top-left bevel
  bool onMortar = (loc.x < 0.5 || loc.y < 0.5);
  if (onMortar) {
    vec3 mortar = col * vec3(0.83, 0.835, 0.86);
    col = mix(mortar, col * vec3(0.92, 0.92, 0.93), dustPatch * 0.55);
  } else {
    if (loc.x < 1.5 || loc.y < 1.5) {
      col *= mix(vec3(1.036, 1.028, 1.010), vec3(1.012, 1.010, 1.005), dustPatch);
    } else if (loc.x > 10.5 || loc.y > 10.5) {
      col *= vec3(0.968, 0.972, 0.988);
    }
    // Very sparse subtle stone grain speck (never noisy!)
    float grain = hash21(p + vec2(5.1, 19.7));
    if (grain > 0.986) {
      col *= 0.94;
    } else if (grain < 0.012) {
      col *= 1.035;
    }
  }

  // Subtle cool terrace drop shadow when directly south of elevated Upper Terrace (tile == 6)
  if (tU == 6 && u.y < -8.0) {
    float dropSh = 1.0 - smoothstep(-12.0, -8.0, u.y);
    col = mix(col, col * vec3(0.64, 0.69, 0.83), dropSh * 0.82);
  }

  // Crisp sunlit dressed stone-curb border where plaza meets grass (0), soil (3), or water (4)
  if (insideDist < 4.2) {
    bool expU = !tilesConnectFlush(5, tU);
    bool expL = !tilesConnectFlush(5, tL);
    bool expD = !tilesConnectFlush(5, tD);
    bool expR = !tilesConnectFlush(5, tR);
    bool sunlitCurb = (expU && u.y < -6.0) || (expL && u.x < -6.0);
    bool shadedCurb = (expD && u.y > 6.0) || (expR && u.x > 6.0);

    if (insideDist < 1.05) {
      // Crisp outer curb edge outline (matches warm-slate stone palette, zero #000000!)
      vec3 curbEdge = (adjWaterMask == 1)
        ? vec3(0.365, 0.376, 0.427)
        : mix(vec3(0.376, 0.345, 0.357), vec3(0.310, 0.392, 0.294), smoothstep(0.55, 0.85, vnoise(p * 0.24)) * 0.45);
      col = curbEdge;
    } else if (insideDist < 3.25) {
      // Dressed sunlit limestone curbstone segmented cleanly every 12px
      vec3 curbLit   = vec3(0.894, 0.863, 0.784);
      vec3 curbShade = vec3(0.792, 0.769, 0.718);
      vec3 curbCol = sunlitCurb ? curbLit : (shadedCurb ? curbShade : mix(curbLit, curbShade, 0.40));
      if (insideDist < 2.05 && sunlitCurb) curbCol *= vec3(1.03, 1.02, 1.0);
      // 12px curbstone block joint
      bool curbJoint = ((expU || expD) && mod(p.x, 12.0) < 0.5)
                    || ((expL || expR) && mod(p.y, 12.0) < 0.5);
      if (curbJoint) curbCol *= vec3(0.80, 0.80, 0.84);
      col = curbCol;
    } else {
      // Crisp 1px inner gutter line between curbstone and checkered flagstones
      col *= vec3(0.86, 0.865, 0.89);
    }
  }

  // Wet rain sheen (keeps checkerboard crisp while cooling stone slightly)
  if (rain > 0.02) {
    vec3 wetCol = col * vec3(0.84, 0.88, 0.94) + vec3(0.03, 0.05, 0.07) * (1.0 - float(onMortar));
    col = mix(col, wetCol, rain * 0.54);
  }
  return col;
}

// Elevated Upper Stone Terrace Deck (tile == 6)
// Brighter, cleaner sunlit warm-limestone running-bond terrace slabs with crisp pale coping rim,
// giving instant architectural elevation clarity over the lower checkered town plaza (tile == 5).
vec3 shadeUpperTerrace(vec2 wp, float rain, float insideDist, int adjWaterMask) {
  vec2 p = floor(wp);
  vec2 gp = (wp + 1536.0) / 24.0;
  ivec2 tc = ivec2(floor(gp));
  vec2 u = (gp - vec2(tc)) * 24.0 - 12.0; // -12..+12

  int tU = fetchTileRaw(tc + ivec2( 0, -1)).r;
  int tD = fetchTileRaw(tc + ivec2( 0,  1)).r;
  int tL = fetchTileRaw(tc + ivec2(-1,  0)).r;
  int tR = fetchTileRaw(tc + ivec2( 1,  0)).r;

  // Broad 16x12 running-bond sunlit warm-limestone slabs (visibly brighter & calmer than tile == 5!)
  float row = floor(p.y / 12.0);
  float stagger = mod(row, 2.0) * 8.0;
  vec2 slabId = vec2(floor((p.x + stagger) / 16.0), row);
  float lx = mod(p.x + stagger, 16.0);
  float ly = mod(p.y, 12.0);
  float sSeed = hash21(slabId + vec2(61.3, 19.4));

  vec3 limeBright = vec3(0.855, 0.820, 0.735); // #DAD1BB sunlit limestone (brighter than plaza, never washes out cream walls!)
  vec3 limeWarm   = vec3(0.816, 0.784, 0.706); // #D0C8B4 calm warm limestone
  vec3 limeCool   = vec3(0.780, 0.765, 0.714); // #C7C3B6 subtle cool stone slab
  vec3 col = mix(limeWarm, limeBright, smoothstep(0.18, 0.82, sSeed));
  col = mix(col, limeCool, smoothstep(0.72, 0.98, sSeed) * 0.55);

  // Subtle low-frequency sunlit limestone warmth variation
  float sunSweep = fbm(p * 0.018 + vec2(-7.2, 13.5));
  col *= mix(0.975, 1.020, sunSweep);

  // Delicate 1px warm-taupe mortar joint & crisp top-left sunlit bevel
  bool onJoint = (lx < 0.5 || ly < 0.5);
  if (onJoint) {
    col *= vec3(0.850, 0.852, 0.875);
  } else {
    if (ly < 1.5 || lx < 1.5) {
      col *= vec3(1.032, 1.026, 1.012);
    } else if (ly > 10.5) {
      col *= vec3(0.972, 0.974, 0.986);
    }
    if (hash21(p + vec2(29.3, 43.1)) > 0.988) {
      col *= 0.955;
    }
  }

  // Crisp elevated pale-limestone terrace coping border along ANY edge where neighbor != 6
  // (shows a clean architectural platform edge over lower plaza tile == 5, grass, or water!)
  float rimL = (tL != 6) ? (u.x + 12.0) : 99.0;
  float rimR = (tR != 6) ? (12.0 - u.x) : 99.0;
  float rimU = (tU != 6) ? (u.y + 12.0) : 99.0;
  float rimD = (tD != 6) ? (12.0 - u.y) : 99.0;
  float edgeDist = min(min(rimL, rimR), min(rimU, rimD));
  float curbD = min(insideDist, edgeDist);

  if (curbD < 4.0) {
    bool isTopOrLeft = (rimU < 4.0 || rimL < 4.0);
    bool isBottomOrRight = (rimD < 4.0 || rimR < 4.0);
    if (curbD < 1.05) {
      // Crisp warm-indigo stone coping outer rim (zero #000000!)
      col = (adjWaterMask == 1) ? vec3(0.365, 0.380, 0.439) : vec3(0.392, 0.365, 0.396);
    } else if (curbD < 3.15) {
      // Bright sunlit dressed limestone coping slab
      vec3 copeLit   = vec3(0.914, 0.882, 0.804); // #E9E1CD crisp sunlit coping
      vec3 copeShade = vec3(0.812, 0.784, 0.733); // #CFC8BB shaded coping lip
      vec3 copeCol = isTopOrLeft ? copeLit : (isBottomOrRight ? copeShade : mix(copeLit, copeShade, 0.35));
      bool copeJoint = ((rimU < 4.0 || rimD < 4.0) && mod(p.x, 12.0) < 0.5)
                    || ((rimL < 4.0 || rimR < 4.0) && mod(p.y, 12.0) < 0.5);
      if (copeJoint) copeCol *= vec3(0.82, 0.82, 0.85);
      col = copeCol;
    } else {
      // Subtle 1px inner coping groove
      col *= vec3(0.88, 0.88, 0.90);
    }
  }

  if (rain > 0.02) {
    vec3 wetCol = col * vec3(0.85, 0.89, 0.95) + vec3(0.035, 0.055, 0.075) * (1.0 - float(onJoint));
    col = mix(col, wetCol, rain * 0.50);
  }
  return col;
}

// Unified Cool Sky-Blue-Violet Cast Shadow (03-风格统一规范: warm near-white sun vs cool blue-violet shadow, never muddy gray-brown!)
vec3 applyCoolCastShadow(vec3 baseCol, float shadowAmt, int surfType, bool onConstructed, float dusk, float night) {
  if (shadowAmt <= 0.002) return baseCol;
  float eff = shadowAmt * (1.0 - 0.32 * night);
  float lum = dot(baseCol, vec3(0.299, 0.587, 0.114));

  // Cool sky-blue-violet shadow attenuation tuned per ground material
  vec3 multDay = vec3(0.50, 0.60, 0.78);
  vec3 skyLift = vec3(0.26, 0.31, 0.50);
  float liftMix = 0.18;

  if (onConstructed && (surfType == 5 || surfType == 6 || surfType == 1)) {
    // Warm sandstone & limestone: push decisively toward cool periwinkle/slate-violet shadow (never muddy olive-brown!)
    multDay = vec3(0.55, 0.62, 0.80);
    skyLift = vec3(0.31, 0.35, 0.54);
    liftMix = 0.25;
  } else if (onConstructed && surfType == 2) {
    multDay = vec3(0.54, 0.60, 0.77);
    skyLift = vec3(0.27, 0.30, 0.47);
    liftMix = 0.20;
  } else if (onConstructed && surfType == 4) {
    multDay = vec3(0.62, 0.72, 0.86);
    skyLift = vec3(0.18, 0.32, 0.52);
    liftMix = 0.14;
  }

  // Dusk shifts cast shadows slightly more plum-indigo
  vec3 mult = mix(multDay, multDay * vec3(1.04, 0.92, 1.06), dusk);
  vec3 tintTarget = mix(skyLift, vec3(0.33, 0.27, 0.49), dusk) * (0.42 + 0.76 * lum);
  vec3 shadowed = mix(baseCol * mult, tintTarget, liftMix);
  return mix(baseCol, shadowed, eff);
}

// Probe Pass-0 shadow buffer at wide offsets around an entity's foot so furniture/characters
// standing inside a broad building or tree cast shadow cool & dim cohesively with the ground!
float probeShadowCell(ivec2 p, ivec2 maxPix) {
  float a = texelFetch(uEntityTex, clamp(p, ivec2(0), maxPix), 0).a;
  return (a > 0.08 && a < 0.40) ? smoothstep(0.08, 0.34, a) : 0.0;
}

float probeAmbientCastShadow(ivec2 fragPix, int footFragY, ivec2 maxPix) {
  // Probe strictly SOUTH of & flanking the entity's feet (never upward into the sprite's own body!)
  // Wide offsets clear a character/bench's own small oval shadow while reliably detecting broad building/tree cast shadows.
  float pL  = probeShadowCell(ivec2(fragPix.x - 15, footFragY - 3), maxPix);
  float pR  = probeShadowCell(ivec2(fragPix.x + 15, footFragY - 3), maxPix);
  float pS1 = probeShadowCell(ivec2(fragPix.x - 5,  footFragY - 6), maxPix);
  float pS2 = probeShadowCell(ivec2(fragPix.x + 5,  footFragY - 6), maxPix);
  float hits = step(0.16, pL) + step(0.16, pR) + step(0.16, pS1) + step(0.16, pS2);
  return (hits >= 2.0) ? ((pL + pR + pS1 + pS2) / hits) : 0.0;
}

// Voronoi foam bubble cells adapted from liquids/lib/08_shoreline_swash_and_retreat.glsl
float foamBubbleWalls(vec2 p) {
  vec2 cell = floor(p);
  vec2 f = p - cell;
  float d1 = 4.0;
  float d2 = 4.0;
  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      vec2 id = vec2(float(i), float(j));
      vec2 q = id + 0.15 + 0.70 * hash22(cell + id) - f;
      float d = dot(q, q);
      if (d < d1) {
        d2 = d1;
        d1 = d;
      } else {
        d2 = min(d2, d);
      }
    }
  }
  return sqrt(max(d2, 0.0)) - sqrt(max(d1, 0.0));
}

// Clear sunlit shallow harbor/creek water adapted from:
// - liquids/lib/15_river_riffle_over_cobbles.glsl (submerged cobbles, Beer-Lambert depth, caustics, Fresnel)
// - liquids/lib/08_shoreline_swash_and_retreat.glsl (rhythmic swash excursion & lacy foam lip)
// - liquids/lib/02_expanding_capillary_wave_packet.glsl (gentle capillary wave shimmer)
vec3 shadeShorelineWater(vec2 wp, float insideDist, float rain, float dusk, float night) {
  float tileShore = max(0.0, sampleWaterShoreDepth(wp) - 4.0);
  float shorePx = (insideDist < 11.5) ? insideDist : max(insideDist, tileShore);
  float depthNorm = clamp(shorePx / 24.0, 0.0, 1.0);

  // Rhythmic swash wave advancing and retreating along shore (08_shoreline_swash_and_retreat)
  float swashPhase = uTime * 1.35 + sin(wp.x * 0.045 + wp.y * 0.032) * 1.1;
  float excursion = (-0.34 * cos(swashPhase) - 0.085 * cos(2.0 * swashPhase + 0.35)) * 2.6;
  float swashD = shorePx + excursion + (vnoise(wp * 0.14) - 0.5) * 2.2;

  // Dual-layer riffle + capillary surface slope (15_river_riffle & 02_capillary_wave_packet)
  vec2 pW = wp * 0.095;
  float flowT = uTime * 0.95;
  float h0 = sin(pW.y * 2.4 + flowT + 1.8 * vnoise(pW * 0.9 + vec2(0.0, flowT * 0.35))) * 0.55
           + sin(pW.x * 1.9 - pW.y * 1.3 + flowT * 1.45) * 0.30
           + sin((pW.x + pW.y) * 3.1 - flowT * 1.9) * 0.15;
  float hX = sin((pW.y) * 2.4 + flowT + 1.8 * vnoise((pW + vec2(0.18, 0.0)) * 0.9 + vec2(0.0, flowT * 0.35))) * 0.55
           + sin((pW.x + 0.18) * 1.9 - pW.y * 1.3 + flowT * 1.45) * 0.30;
  float hY = sin((pW.y + 0.18) * 2.4 + flowT + 1.8 * vnoise((pW + vec2(0.0, 0.18)) * 0.9 + vec2(0.0, flowT * 0.35))) * 0.55
           + sin(pW.x * 1.9 - (pW.y + 0.18) * 1.3 + flowT * 1.45) * 0.30;
  vec2 slope = vec2(hX - h0, hY - h0) * 1.65;

  // Refracted submerged riverbed cobbles & shell sand
  vec2 bedPos = wp - slope * (1.8 + 2.4 * depthNorm);
  vec2 pebGrid = bedPos / 6.0;
  vec2 pebId = floor(pebGrid);
  vec2 pebF = (pebGrid - pebId) - (0.22 + 0.56 * hash22(pebId + 4.3));
  float pebSeed = hash21(pebId + 11.7);
  float pebR = length(pebF * vec2(1.0, 1.35));
  vec3 sandCol = mix(vec3(0.68, 0.62, 0.46), vec3(0.84, 0.76, 0.58), vnoise(bedPos * 0.25));
  vec3 cobbleCol = mix(vec3(0.45, 0.44, 0.39), vec3(0.66, 0.58, 0.48), pebSeed);
  float pebMask = (1.0 - smoothstep(0.18, 0.32, pebR)) * smoothstep(0.35, 0.72, pebSeed);
  vec3 bedCol = mix(sandCol, cobbleCol, pebMask);

  // Sunlit refractive caustic webs dancing across shallow stones
  float causticWave = sin(bedPos.y * 0.24 + bedPos.x * 0.11 + slope.y * 3.8 - uTime * 1.55
                        + 2.4 * vnoise(bedPos * 0.08 + uTime * 0.18));
  float caustic = exp(-sq(causticWave / 0.26)) * (1.0 - 0.55 * depthNorm) * (1.0 - night * 0.85) * (1.0 - rain * 0.6);
  bedCol += vec3(0.24, 0.27, 0.18) * caustic * 0.85;

  // Beer-Lambert absorption from warm shallow sand into crystal-clear cerulean-turquoise water
  vec3 transmit = exp(-depthNorm * 1.85 * vec3(0.78, 0.24, 0.16));
  vec3 deepWater = vec3(0.14, 0.48, 0.64);
  vec3 shallowTint = bedCol * vec3(0.84, 0.95, 0.96);
  vec3 water = mix(deepWater, shallowTint, transmit * 0.76);

  // Sky reflection tuned to clear sunny day / golden dusk / starry night
  vec3 skyDay  = vec3(0.56, 0.82, 0.96);
  vec3 skyDusk = vec3(0.95, 0.68, 0.49);
  vec3 skyNite = vec3(0.18, 0.29, 0.52);
  vec3 skyRefl = mix(skyDay, skyDusk, dusk);
  skyRefl = mix(skyRefl, skyNite, night);
  skyRefl = mix(skyRefl, vec3(0.55, 0.64, 0.72), rain * 0.55);

  float tilt = clamp(0.14 + 0.38 * smoothstep(-0.35, 0.65, slope.y + 0.35 * slope.x) + 0.18 * depthNorm, 0.0, 0.72);
  water = mix(water, skyRefl, tilt * 0.46);

  // Subtle stepped 16-bit water band clarity (keeps painterly pixel readability!)
  float bandWave = smoothstep(0.32, 0.78, h0 * 0.5 + 0.5);
  water += vec3(0.06, 0.11, 0.13) * bandWave * (0.35 + 0.65 * depthNorm) * (1.0 - night * 0.5);

  // Crisp pixel-art sunlit diamond sparkles on wave crests
  vec2 sparkCell = floor(wp / vec2(3.0, 2.0));
  float sparkSeed = hash21(sparkCell + floor(uTime * 2.4) * 0.0);
  float sparkBlink = 0.5 + 0.5 * sin(uTime * 3.4 + sparkSeed * 25.13 + wp.x * 0.17);
  float crestMask = smoothstep(0.52, 0.86, h0 * 0.5 + 0.5) * smoothstep(0.15, 0.45, depthNorm);
  if (sparkSeed > 0.91 && sparkBlink > 0.82 && crestMask > 0.35 && rain < 0.45) {
    vec3 glintCol = mix(vec3(1.0, 0.99, 0.92), vec3(1.0, 0.86, 0.58), dusk);
    glintCol = mix(glintCol, vec3(0.76, 0.88, 1.0), night);
    water = mix(water, glintCol, 0.88);
  }

  // Lacy shoreline swash foam & retreating froth bubbles (08_shoreline_swash_and_retreat)
  float lip = exp(-abs(swashD - 2.0) / 1.45);
  float foamBand = exp(-abs(swashD - 4.8) / 2.6) * smoothstep(0.38, 0.72, vnoise(wp * 0.18 + vec2(uTime * 0.25, 0.0)));
  float cells = foamBubbleWalls(wp * 0.22 + vec2(0.0, excursion * 0.35));
  float foamAmt = clamp(lip * 0.95 + foamBand * (1.0 - smoothstep(0.08, 0.26, cells)) * 0.78, 0.0, 1.0);
  // Crisp sunlit cream-white foam
  vec3 foamCol = mix(vec3(0.84, 0.94, 0.95), vec3(0.98, 0.98, 0.95), clamp(lip, 0.0, 1.0));
  water = mix(water, foamCol, smoothstep(0.28, 0.68, foamAmt) * 0.86);

  // Subtle pier/bank contact ambient occlusion where wood deck borders water
  int nUp = 0;
  if (isInsideTileSurface(wp + vec2(0.0, -3.0), nUp) && nUp == 2) {
    water *= 0.72;
  }

  return water;
}

// Expanding rain ring wave packets adapted from liquids/lib/14_rain_rings_on_a_pond.glsl
float sampleRainRipples(vec2 wp) {
  if (uRainAmount <= 0.02) return 0.0;
  vec2 gp = wp / 18.0;
  vec2 base = floor(gp);
  float sum = 0.0;
  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      vec2 id = base + vec2(float(i), float(j));
      float tick = uTime * (0.75 + 0.55 * uRainAmount) + hash21(id + 9.7);
      vec2 evt = id + floor(tick) * 13.37;
      if (hash21(evt + 3.3) > uRainAmount * 0.85) continue;
      float t = fract(tick);
      vec2 center = id + 0.18 + 0.64 * hash22(evt + 1.1);
      float r = length(gp - center);
      float wave = abs(r - 0.68 * t);
      float ring = exp(-wave * 22.0) * (1.0 - t) * smoothstep(0.0, 0.08, t);
      sum += ring;
    }
  }
  return clamp(sum, 0.0, 1.0);
}

// Evaluate dynamic point lights (17_embedded_lantern inverse-square + 06_cooling_blackbody breathing)
void evalDynamicPointLights(vec2 wp, out vec3 lightRGB, out float lightEnergy) {
  lightRGB = vec3(0.0);
  lightEnergy = 0.0;
  if (uPointLightCount <= 0) return;

  for (int i = 0; i < 16; i++) {
    if (i >= uPointLightCount) break;
    vec4 pl = uPointLights[i];
    float rad = pl.z;
    if (rad <= 0.5) continue;
    vec2 d = wp - pl.xy;
    float d2 = dot(d, d);
    if (d2 >= rad * rad) continue;

    float dist = sqrt(max(d2, 0.0));
    float rNorm = dist / rad;
    float edge = clamp(1.0 - rNorm, 0.0, 1.0);
    // Normalized inverse-square pool: exact peak 1.0 at center (never blows out!), smooth 0.0 at radius
    float att = (edge * edge) / (1.0 + 3.4 * rNorm * rNorm);

    // Breathing blackbody ember modulation when flickerSeed > 0
    float fSeed = pl.w;
    float flicker = 1.0;
    vec3 lCol = uPointLightColors[i].rgb;
    if (fSeed > 0.001) {
      float breath = sin(uTime * 3.2 + fSeed * 11.3) * 0.045
                   + sin(uTime * 9.7 + fSeed * 23.7 + wp.x * 0.025) * 0.045
                   + cos(uTime * 6.3 - fSeed * 7.1 + wp.y * 0.025) * 0.03;
      flicker = 0.94 + breath;
      // Subtle Planck-inspired warm shift toward deeper amber on low beats
      lCol = mix(lCol * vec3(1.06, 0.88, 0.72), lCol * vec3(1.02, 1.04, 1.06), clamp(0.5 + breath * 4.0, 0.0, 1.0));
    }

    float amp = att * uPointLightColors[i].a * flicker;
    lightRGB += lCol * amp;
    lightEnergy += amp;
  }
}

// Evaluate canopy dappled sunlight under trees (modulates value & warm/cool tint only!)
void evalTreeCanopyDapple(vec2 wp, float daySunMask, out float shadeAmt, out float fleckAmt) {
  shadeAmt = 0.0;
  fleckAmt = 0.0;
  if (uCanopyCount <= 0 || daySunMask <= 0.02) return;

  // Wind-drifting leaf-canopy pattern synced to valley breeze
  float swayX = sin(uTime * 1.15 + wp.y * 0.014) * (1.8 + 2.4 * uWindStrength);
  float swayY = cos(uTime * 0.92 + wp.x * 0.012) * (1.0 + 1.2 * uWindStrength);
  vec2 leafCoord = (wp + vec2(swayX, swayY)) * 0.082;

  for (int i = 0; i < 16; i++) {
    if (i >= uCanopyCount) break;
    vec4 can = uTreeCanopies[i];
    if (can.z <= 1.0 || can.w <= 1.0) continue;
    vec2 rel = (wp - can.xy) / can.zw;
    float d2 = dot(rel, rel);
    if (d2 >= 1.38) continue;

    float d = sqrt(max(d2, 0.0));
    float env = 1.0 - smoothstep(0.32, 1.15, d);
    float n1 = vnoise(leafCoord + float(i) * 5.7);
    float n2 = vnoise(leafCoord * 1.95 - vec2(swayX * 0.12, -swayY * 0.10) + float(i) * 11.3);
    float pattern = n1 * 0.62 + n2 * 0.38;

    // Bright sunlit pinholes through foliage vs cool sky-tinted leaf shade
    float gap = smoothstep(0.50, 0.72, pattern);
    float leafShade = (1.0 - gap) * env;
    float sunFleck = gap * env * (1.0 - smoothstep(0.68, 1.08, d));

    shadeAmt = max(shadeAmt, leafShade);
    fleckAmt = max(fleckAmt, sunFleck);
  }
  shadeAmt *= daySunMask;
  fleckAmt *= daySunMask;
}

// Analytical post-rain fogbow-to-rainbow arc adapted from volumes/lib/34_fogbow_to_rainbow.glsl
vec3 evalPostRainRainbow(vec2 normUV, float mixAmt) {
  if (mixAmt <= 0.005) return vec3(0.0);
  // Wide arch spanning upper northern sky/horizon band
  vec2 archCenter = vec2(0.56, 0.88);
  vec2 p = (normUV - archCenter) * vec2(1.0, 1.18);
  float r = length(p);
  float bandCenter = 0.66;
  float bandWidth = 0.082;
  float u = (r - (bandCenter - bandWidth * 0.5)) / bandWidth; // 0 = inner violet, 1 = outer red
  if (u < -0.15 || u > 1.15) return vec3(0.0);

  // Smooth Mie-scattering spectral profile (outer red -> orange -> yellow -> green -> cyan -> violet)
  float specR = exp(-sq((u - 0.80) / 0.22)) + 0.28 * exp(-sq((u - 0.14) / 0.16));
  float specG = exp(-sq((u - 0.52) / 0.24));
  float specB = exp(-sq((u - 0.22) / 0.22));
  vec3 rainbowCol = vec3(specR, specG, specB);

  // Subtle pastel fogbow lift (soft misty whiteness blending into pure spectral arch)
  float env = smoothstep(0.0, 0.22, u) * (1.0 - smoothstep(0.78, 1.0, u));
  float topFade = smoothstep(0.62, 0.12, normUV.y);
  float shimmer = 0.82 + 0.18 * vnoise(normUV * vec2(7.0, 5.0) + vec2(uTime * 0.15, 0.0));
  vec3 fogTint = mix(vec3(0.95, 0.97, 1.0), rainbowCol, 0.78);
  return fogTint * env * topFade * shimmer * mixAmt * 0.28;
}

// Diagonal top-left volumetric sunbeams adapted from volumes/lib/06_slatted_window.glsl
vec3 evalDiagonalSunbeams(vec2 normUV, vec2 wp, float strength, float dusk, float night, float rain) {
  if (strength <= 0.005 || night > 0.92) return vec3(0.0);
  // Slanted projection aligned with unified top-left sunlight
  float diag = normUV.x * 0.82 - normUV.y * 0.58 + uCamPix.x * 0.00018;
  float drift = 0.045 * sin(uTime * 0.28);
  float shaft1 = smoothstep(0.32, 0.88, 0.5 + 0.5 * sin((diag + drift) * 18.5));
  float shaft2 = smoothstep(0.42, 0.94, 0.5 + 0.5 * sin((diag - drift * 0.7) * 31.0 + 1.7));
  float beamNoise = 0.65 + 0.35 * vnoise(vec2(diag * 7.5 + uTime * 0.08, normUV.y * 2.5));
  // Strongest across upper-left to mid-right, tapering softly near bottom edge
  float topLeftOrigin = smoothstep(1.08, 0.04, normUV.y * 0.85 + normUV.x * 0.32);
  float shafts = (shaft1 * 0.68 + shaft2 * 0.32) * beamNoise * topLeftOrigin;

  vec3 dayRay  = vec3(1.00, 0.97, 0.88); // Warm near-white sunlight (zero sepia!)
  vec3 duskRay = vec3(1.00, 0.76, 0.44); // Golden-hour apricot sunbeams
  vec3 rayCol = mix(dayRay, duskRay, dusk);
  float att = strength * (1.0 - night) * (1.0 - rain * 0.85);
  return rayCol * shafts * att * mix(0.11, 0.21, dusk);
}

void main() {
  ivec2 maxPix = ivec2(max(1, int(uRes.x)) - 1, max(1, int(uRes.y)) - 1);
  ivec2 fragPix = clamp(ivec2(gl_FragCoord.xy), ivec2(0), maxPix);
  ivec2 sp = ivec2(fragPix.x, maxPix.y - fragPix.y);
  vec2 wp = vec2(sp) + uCamPix;
  vec2 normUV = (vec2(sp) + 0.5) / max(uRes, vec2(1.0));

  // 1. Decode Entity & Contact Shadow buffer
  vec4 ent = texelFetch(uEntityTex, fragPix, 0);

  // Cozy Indoor Scene with Eastward-Grade Atmospheric Cohesion (directional window/hearth lighting,
  // crisp screen-space furniture contact AO & warm floorboard bounce, zero pixel blur!)
  if (uIndoorMix > 0.5) {
    vec3 inCol = ent.a > 0.01 ? ent.rgb : vec3(0.0902, 0.0706, 0.0627);

    // Exact room interior mask (isolates room interior including dark outlines while keeping #171210 hearth void pure)
    float voidDist = length(inCol - vec3(0.0902, 0.0706, 0.0627));
    float roomInteriorMask = smoothstep(0.016, 0.048, voidDist);

    if (roomInteriorMask > 0.005) {
      float inLum = dot(inCol, vec3(0.299, 0.587, 0.114));
      float inEmissive = smoothstep(0.76, 0.94, inCol.r) * smoothstep(0.10, 0.34, inCol.r - inCol.b * 0.72);

      // 1) Crisp Screen-Space Micro Contact AO & Warm Floorboard Bounce (modulates shading only, NEVER blurs!)
      vec3 up0 = texelFetch(uEntityTex, clamp(fragPix + ivec2(0, 1), ivec2(0), maxPix), 0).rgb;
      vec3 up1 = texelFetch(uEntityTex, clamp(fragPix + ivec2(0, 2), ivec2(0), maxPix), 0).rgb;
      vec3 up2 = texelFetch(uEntityTex, clamp(fragPix + ivec2(0, 4), ivec2(0), maxPix), 0).rgb;
      vec3 dn1 = texelFetch(uEntityTex, clamp(fragPix + ivec2(0, -3), ivec2(0), maxPix), 0).rgb;
      float up0Void = smoothstep(0.016, 0.048, length(up0 - vec3(0.0902, 0.0706, 0.0627)));
      float up1Void = smoothstep(0.016, 0.048, length(up1 - vec3(0.0902, 0.0706, 0.0627)));
      float up2Void = smoothstep(0.016, 0.048, length(up2 - vec3(0.0902, 0.0706, 0.0627)));
      float dn1Void = smoothstep(0.016, 0.048, length(dn1 - vec3(0.0902, 0.0706, 0.0627)));

      float lumUp0 = dot(up0, vec3(0.299, 0.587, 0.114));
      float lumUp1 = dot(up1, vec3(0.299, 0.587, 0.114));
      float lumUp2 = dot(up2, vec3(0.299, 0.587, 0.114));
      float lumDn1 = dot(dn1, vec3(0.299, 0.587, 0.114));

      // Subtle floor/wall contact AO right underneath dark furniture outlines, chair legs & undersides
      float darkAbove = max(
        max(up0Void * smoothstep(0.30, 0.16, lumUp0), up1Void * smoothstep(0.29, 0.16, lumUp1) * 0.85),
        up2Void * smoothstep(0.26, 0.15, lumUp2) * 0.55
      );
      float litBelowMask = smoothstep(0.28, 0.48, inLum) * (1.0 - inEmissive);
      float contactCreviceAO = darkAbove * litBelowMask;
      inCol = mix(inCol, inCol * vec3(0.81, 0.79, 0.89), contactCreviceAO * 0.78 * roomInteriorMask);

      // Gentle warm floorboard bounce bleeding upward onto lower furniture/wall bases
      float warmFloorBelow = dn1Void * smoothstep(0.36, 0.68, lumDn1) * smoothstep(0.02, 0.22, dn1.r - dn1.b);
      float midFurnMask = smoothstep(0.16, 0.34, inLum) * (1.0 - 0.55 * smoothstep(0.76, 0.94, inLum)) * (1.0 - inEmissive);
      vec3 floorHue = clamp(dn1 / max(lumDn1, 0.12), 0.75, 1.32);
      inCol = mix(inCol, inCol * mix(vec3(1.0), floorHue, 0.45) + dn1 * 0.05, warmFloorBelow * midFurnMask * 0.20 * roomInteriorMask);

      // 2) Unified Room Light Envelope (natural upper-window daylight vs cozy lower-corner warmth/falloff)
      vec3 dynLightRGB;
      float dynLightEnergy;
      evalDynamicPointLights(wp, dynLightRGB, dynLightEnergy);
      float localLit = clamp(dynLightEnergy * 1.15, 0.0, 1.0);

      // Gentle directional top-window skylight -> cozy lower-corner room falloff
      float topWindowBand = smoothstep(0.88, 0.18, normUV.y);
      float roomCorner = smoothstep(0.26, 0.78, length((normUV - vec2(0.5, 0.48)) * vec2(1.15, 1.25)));
      vec3 dayRoomEnv = mix(vec3(0.95, 0.94, 0.96), vec3(1.04, 1.02, 0.97), topWindowBand);
      vec3 duskRoomEnv = mix(vec3(0.90, 0.86, 0.95), vec3(1.08, 0.94, 0.80), topWindowBand);
      vec3 nightRoomEnv = mix(vec3(0.60, 0.66, 0.84), vec3(0.76, 0.82, 0.96), topWindowBand);
      vec3 roomEnv = mix(dayRoomEnv, duskRoomEnv, uDuskMix);
      roomEnv = mix(roomEnv, nightRoomEnv, uNightMix);
      // Softly deepen unlit corners (lifted cleanly wherever fireplace/lamps/windows illuminate!)
      roomEnv *= mix(1.0, mix(0.87, 0.72, uNightMix), roomCorner * (1.0 - localLit * 0.82));
      inCol = mix(inCol, inCol * roomEnv, roomInteriorMask * (1.0 - inEmissive * 0.85));

      // 3) Rich Dynamic Hearth, Lamp, Star-Jar & Window Point Light Pools (lights floor AND furniture together!)
      if (dynLightEnergy > 0.002) {
        float indoorGain = mix(0.38, 0.62, max(uNightMix, uDuskMix * 0.65));
        vec3 softPool = (dynLightRGB * indoorGain) / (vec3(1.0) + dynLightRGB * 0.50);
        inCol += softPool * roomInteriorMask * (vec3(1.0) - inCol * 0.58);
      }

      // 4) Slatted Sunlit Window Shafts crossing both floorboards and furniture cohesively
      float inBeamStrength = max(uSunbeamMix * 0.52, (1.0 - uNightMix) * (1.0 - uRainAmount * 0.8) * mix(0.24, 0.44, uDuskMix));
      if (inBeamStrength > 0.01 && uNightMix < 0.72) {
        vec3 inBeams = evalDiagonalSunbeams(normUV, wp, inBeamStrength, uDuskMix, uNightMix, uRainAmount);
        // Stronger across upper-mid room where cutaway windows pour light onto floor & furniture
        float winSpill = smoothstep(0.94, 0.16, normUV.y) * smoothstep(0.06, 0.24, normUV.y);
        inCol += inBeams * roomInteriorMask * (0.42 + 0.58 * winSpill);
      }
    }

    if (uSkipFinalGrade == 0) {
      float inVig = smoothstep(1.06, 0.24, length((normUV - 0.5) * vec2(1.04, 1.12)));
      inCol *= mix(0.84, 1.02, inVig);
      inCol = mix(inCol, vec3(0.07, 0.05, 0.04), clamp(uTransitionFade, 0.0, 1.0));
    }
    fragColor = vec4(clamp(inCol, 0.0, 1.0), 1.0);
    return;
  }

  bool isVfxTop = ent.a > 0.96;
  bool hasSprite = ent.a >= 0.45 && !isVfxTop;
  // Expanded dynamic range across 0.08..0.34 so architectural cast shadows (~0.20..0.32) stratify cleanly
  float shadowAmt = (ent.a > 0.08 && ent.a < 0.40) ? smoothstep(0.08, 0.34, ent.a) : 0.0;
  float entityFootWorldY = uCamPix.y + ((clamp(ent.a, 0.48, 0.94) - 0.48) / 0.46) * uRes.y;
  float hAboveFoot = hasSprite ? max(0.0, entityFootWorldY - wp.y) : 0.0;

  // 2. Homestead Surface, Organic Ground Edge Polish & Base Meadow Turf
  vec2 homeFields = sampleHomesteadFields(wp);
  float warmField = homeFields.x;

  float macroPatch = fbm(wp * 0.012);
  float midPatch   = vnoise(wp * 0.055 + vec2(31.4, 12.8));
  float microGrain = hash21(wp);

  vec3 turfDeep = vec3(0.192, 0.314, 0.169);
  vec3 turfMid  = vec3(0.247, 0.388, 0.212);
  vec3 turfWarm = vec3(0.298, 0.447, 0.239);

  float turfMix = clamp(macroPatch * 0.72 + midPatch * 0.38 - 0.12, 0.0, 1.0);
  float qTurf = floor(turfMix * 5.0 + (microGrain - 0.5) * 0.45) / 5.0;
  vec3 baseTurf = mix(turfDeep, turfMid, clamp(qTurf * 1.5, 0.0, 1.0));
  baseTurf = mix(baseTurf, turfWarm, clamp((qTurf - 0.45) * 1.6, 0.0, 1.0));
  baseTurf *= mix(1.0, 0.88, uRainAmount * 0.55);

  int hereSurf = 0;
  int hereAdjWater = 0;
  float hereSD = evalTileSignedDist(wp, hereSurf, hereAdjWater);
  bool onConstructed = (hereSurf != 0 && hereSD <= 0.0);
  float insideDist = max(0.0, -hereSD);

  if (onConstructed) {
    if (hereSurf == 1) {
      baseTurf = shadeCobblestone(wp, uRainAmount, insideDist);
    } else if (hereSurf == 2) {
      baseTurf = shadeWoodPlank(wp, uRainAmount, insideDist);
    } else if (hereSurf == 3) {
      // Tilled garden flowerbed soil with organic feathered rim
      float furrow = 0.94 + 0.08 * sin(wp.y * 2.1 + vnoise(wp * 0.18) * 0.9);
      vec3 soil = mix(vec3(0.28, 0.20, 0.14), vec3(0.36, 0.27, 0.19), microGrain) * furrow;
      soil *= mix(1.0, 0.78, uRainAmount * 0.7);
      // Soft mossy/earthy feather right at bed border
      float edgeBlend = smoothstep(0.0, 2.0, insideDist);
      baseTurf = mix(mix(baseTurf, vec3(0.22, 0.25, 0.15), 0.55), soil, edgeBlend);
    } else if (hereSurf == 4) {
      baseTurf = shadeShorelineWater(wp, insideDist, uRainAmount, uDuskMix, uNightMix);
    } else if (hereSurf == 5) {
      baseTurf = shadePlazaFlagstone(wp, uRainAmount, insideDist, hereAdjWater);
    } else if (hereSurf == 6) {
      baseTurf = shadeUpperTerrace(wp, uRainAmount, insideDist, hereAdjWater);
    }
  } else {
    // Organic packed-earth / mossy transition rim & sandy water bank outside tile edges
    float pathRim, deckSouthShadow, sandyBank;
    sampleNeighborEdgeRim(wp, pathRim, deckSouthShadow, sandyBank);

    if (sandyBank > 0.02) {
      // Warm damp sandy pebble beach bank along shoreline water (08_shoreline_swash_and_retreat)
      vec3 drySand = mix(vec3(0.64, 0.56, 0.40), vec3(0.76, 0.67, 0.49), vnoise(wp * 0.28));
      vec3 wetSand = drySand * vec3(0.74, 0.78, 0.80);
      vec3 bankCol = mix(drySand, wetSand, smoothstep(0.35, 0.95, sandyBank));
      baseTurf = mix(baseTurf, bankCol, smoothstep(0.08, 0.78, sandyBank));
    } else if (pathRim > 0.02) {
      // Soft mossy-earth contact transition around cobblestone/wood/soil/stone-curb borders
      vec3 rimCol = mix(vec3(0.23, 0.30, 0.17), vec3(0.31, 0.28, 0.20), vnoise(wp * 0.35));
      baseTurf = mix(baseTurf, rimCol, pathRim * 0.44);
    }

    if (deckSouthShadow > 0.1) {
      // Cool blue-violet contact overhang shadow beneath raised oak deck or stone curb lip
      baseTurf *= mix(vec3(1.0), vec3(0.72, 0.77, 0.86), deckSouthShadow);
    }

    vec2 pebbleCell = floor(wp / vec2(2.0, 1.0));
    float pHash = hash21(pebbleCell + 71.3);
    if (pHash > 0.9915 && macroPatch < 0.56) {
      baseTurf = (pHash > 0.996) ? vec3(0.510, 0.486, 0.396) : vec3(0.396, 0.420, 0.318);
    } else if (microGrain > 0.965) {
      baseTurf *= 0.91;
    }
  }

  // Preserve unshadowed surface albedo for ground bounce-light bleeding onto sprites above!
  vec3 surfaceBounceCol = baseTurf;

  float ripple = sampleRainRipples(wp);
  if (ripple > 0.01) {
    float ripBoost = (hereSurf == 4 && onConstructed) ? 1.25 : (onConstructed ? 0.95 : 0.52);
    baseTurf += vec3(0.14, 0.18, 0.21) * ripple * ripBoost;
  }

  // Cool sky-blue-violet cast shadow over grass, checkered plaza (5), upper terrace (6), cobbles & deck
  baseTurf = applyCoolCastShadow(baseTurf, shadowAmt, hereSurf, onConstructed, uDuskMix, uNightMix);

  // 3. Zero-Polygon Cell-Grid Pixel Grass & Wildflower Raycast (Back-to-Front Y-Sort)
  //    SACRED: Preserves dense meadow grass blades, clover/wildflowers & 4-harmonic wind waves!
  const float CELL = 4.0;
  ivec2 baseCell = ivec2(floor(wp / CELL));

  vec3 behindCol = baseTurf;
  vec4 frontGrass = vec4(0.0);

  for (int dy = -1; dy <= 3; dy++) {
    for (int dx = -2; dx <= 2; dx++) {
      ivec2 cid = baseCell + ivec2(dx, dy);
      vec2 cf = vec2(cid);
      vec2 rnd = hash22(cf);

      vec2 root = floor((cf + vec2(0.15 + 0.70 * rnd.x, 0.15 + 0.70 * rnd.y)) * CELL + 0.5);

      int rootSurf = 0;
      int rootAdjWater = 0;
      float rootSD = evalTileSignedDist(root, rootSurf, rootAdjWater);
      bool rootOnSurf = (rootSurf != 0 && rootSD <= 0.0);
      float pathBorderFactor = 1.0;
      float pathOutwardPush = 0.0;

      // Never grow grass inside shoreline water (4), town plaza flagstones (5), or upper stone terrace (6)
      if (rootOnSurf && (rootSurf == 4 || rootSurf == 5 || rootSurf == 6)) {
        continue;
      }

      if (rootOnSurf && (rootSurf == 1 || rootSurf == 2)) {
        // Organic edge tufts: cleanly flatten interior, keep parted short tufts hugging the rim!
        if (rootSD < -2.6) {
          continue;
        }
        int sL = 0, sR = 0;
        bool inL = isInsideTileSurface(root + vec2(-3.2, 0.0), sL);
        bool inR = isInsideTileSurface(root + vec2( 3.2, 0.0), sR);
        pathBorderFactor = (rootSurf == 2) ? 0.54 : 0.64;
        pathOutwardPush = (!inL ? -2.3 : 0.0) + (!inR ? 2.3 : 0.0);
      } else if (!rootOnSurf && rootSurf == 4 && rootSD < 2.2) {
        // Short soft shoreline tufts along wet sandy bank
        pathBorderFactor = 0.58;
      } else if (!rootOnSurf && (rootSurf == 5 || rootSurf == 6) && rootSD < 2.4) {
        // Neat trimmed grass hugging the outer edge of the sunlit town stone curb
        pathBorderFactor = 0.66;
      }

      float clumpNoise = fbm(root * 0.021 + vec2(5.2, -9.4));
      float subClump   = vnoise(root * 0.085);
      float densityVal = clumpNoise * 0.72 + subClump * 0.28;
      if (rootOnSurf && rootSurf == 3) {
        densityVal = max(densityVal, 0.84); // Cultivated flowerbed is always lush
      }

      float spawnThresh = 0.78 - uGrassDensity * 0.56;
      if (densityVal < spawnThresh) continue;

      float lushness = clamp((densityVal - spawnThresh) / max(0.001, 1.0 - spawnThresh), 0.0, 1.0);
      highp uint tuftID = uint(cid.x) * 198491317u + uint(cid.y) * 6542989u;

      vec2 rootFields = sampleHomesteadFields(root);
      vec3 wind = sampleMeadowWind(root, tuftID, rootFields.y);
      vec4 inter = sampleInteraction(root);

      float windPushX = wind.x * (3.6 + 2.4 * lushness);
      float interactPushX = inter.x * 5.8 + pathOutwardPush;
      float interactPushY = inter.y * 3.2;
      float trample = clamp(inter.z + length(inter.xy) * 0.45, 0.0, 1.0);

      float totalBendX = clamp(windPushX + interactPushX, -6.5, 6.5);
      float bendDrop = abs(totalBendX) * 0.28 + trample * 2.6 + max(0.0, interactPushY) * 0.65;

      bool hitTuft = false;
      vec3 tuftCol = vec3(0.0);

      for (int b = 0; b < 3; b++) {
        float bf = float(b) - 1.0;
        float bSeed = hash21(cf * 13.7 + float(b) * 7.1);
        if (b != 1 && bSeed > 0.35 + 0.60 * lushness) continue;

        float baseH = floor((3.0 + lushness * 4.8 + bSeed * 2.2) * pathBorderFactor);
        float effH  = max(1.4, baseH - bendDrop * (0.75 + 0.25 * bSeed));

        float relY = root.y - wp.y;
        if (relY >= -0.2 && relY <= effH) {
          float hFrac = clamp(relY / max(1.0, effH), 0.0, 1.0);
          float curve = hFrac * hFrac;
          float bladeSplay = bf * (1.0 + 0.65 * hFrac);
          float bx = floor(root.x + bladeSplay + totalBendX * curve + 0.5);

          if (abs(wp.x - bx) < 0.5) {
            vec3 colRoot = vec3(0.145, 0.255, 0.133);
            vec3 colMid  = vec3(0.298, 0.467, 0.243);
            vec3 colTip  = vec3(0.478, 0.627, 0.329);
            if (bSeed > 0.65) {
              colMid *= vec3(0.93, 1.02, 0.96);
              colTip *= vec3(1.06, 1.05, 0.94);
            }
            vec3 bCol = mix(colRoot, colMid, smoothstep(0.0, 0.52, hFrac));
            bCol = mix(bCol, colTip, smoothstep(0.48, 1.0, hFrac));
            float glint = (wind.z * 0.14 + inter.w * 0.28) * hFrac;
            bCol += vec3(0.16, 0.20, 0.08) * glint;
            // Cool sky-blue-violet cast shadow on grass blades matching ground shadow
            bCol *= mix(vec3(1.0), vec3(0.54, 0.64, 0.80), shadowAmt * (1.0 - hFrac * 0.45));

            hitTuft = true;
            tuftCol = bCol;
          }
        }
      }

      float flowerPatch = fbm(root * 0.0135 + vec2(42.0, 18.5));
      float flowerSpeciesNoise = fbm(root * 0.011 - vec2(23.4, 61.2));
      float fSeed = hash21(cf + vec2(91.7, 37.2));
      bool onGardenBed = rootOnSurf && rootSurf == 3;
      float flowerThresh = onGardenBed ? 0.34 : (0.96 - uFlowerDensity * 0.46);

      if ((onGardenBed || (uFlowerDensity > 0.01 && flowerPatch > 0.43)) && pathBorderFactor > 0.8 && fSeed > flowerThresh) {
        float stemH = max(2.0, floor(4.5 + lushness * 3.5) - bendDrop * 0.85);
        vec2 tipCenter = floor(vec2(root.x + totalBendX * 0.95, root.y - stemH) + 0.5);
        vec2 fd = wp - tipCenter;
        float manhattan = abs(fd.x) + abs(fd.y);

        bool isFullBloom = onGardenBed ? (fSeed > 0.48) : (fSeed > (flowerThresh + 0.11));
        bool onPetal = false;
        bool onStamen = false;

        if (isFullBloom) {
          if (manhattan < 0.5) {
            onStamen = true;
          } else if (manhattan < 1.5) {
            onPetal = true;
          }
        } else {
          if (fd.x >= 0.0 && fd.x <= 1.0 && fd.y >= -1.0 && fd.y <= 0.0 && (fd.x + abs(fd.y) < 1.6)) {
            onPetal = true;
          }
        }

        if (onStamen || onPetal) {
          vec3 petalLight, petalShade, stamenCol;
          float specMix = onGardenBed ? fract(fSeed * 31.7) : flowerSpeciesNoise;
          if (specMix < 0.45) {
            if (fract(fSeed * 13.37) < 0.62) {
              petalLight = vec3(0.935, 0.834, 0.355);
              petalShade = vec3(0.796, 0.667, 0.220);
              stamenCol  = vec3(0.675, 0.486, 0.145);
            } else {
              petalLight = vec3(0.960, 0.950, 0.865);
              petalShade = vec3(0.824, 0.816, 0.718);
              stamenCol  = vec3(0.847, 0.706, 0.267);
            }
          } else {
            float sub = fract(fSeed * 19.73);
            if (sub < 0.38) {
              petalLight = vec3(0.895, 0.520, 0.695);
              petalShade = vec3(0.725, 0.369, 0.545);
              stamenCol  = vec3(0.945, 0.867, 0.510);
            } else if (sub < 0.72) {
              petalLight = vec3(0.725, 0.545, 0.885);
              petalShade = vec3(0.557, 0.388, 0.733);
              stamenCol  = vec3(0.933, 0.875, 0.545);
            } else {
              petalLight = vec3(0.545, 0.675, 0.925);
              petalShade = vec3(0.396, 0.518, 0.788);
              stamenCol  = vec3(0.949, 0.918, 0.620);
            }
          }

          bool sunlitSide = (fd.y < -0.2) || (fd.x < -0.2);
          vec3 fCol = onStamen ? stamenCol : (sunlitSide ? petalLight : petalShade);
          fCol += vec3(0.10) * inter.w;
          hitTuft = true;
          tuftCol = fCol;
        }
      }

      if (hitTuft) {
        if (!hasSprite || root.y <= entityFootWorldY + 0.5) {
          behindCol = tuftCol;
        } else {
          frontGrass = vec4(tuftCol, 1.0);
        }
      }
    }
  }

  // 4. Composite Isometric Depth Layers + Eastward 2.5D Asset-Environment Integration
  vec3 col = behindCol;
  float spriteEmissive = 0.0;
  if (hasSprite) {
    vec3 spCol = ent.rgb;
    float spLum = dot(spCol, vec3(0.299, 0.587, 0.114));
    float minC = min(spCol.r, min(spCol.g, spCol.b));
    // Protect incandescent warm flames/lamps/windows & pure-white character eye catchlights
    spriteEmissive = smoothstep(0.76, 0.94, spCol.r) * smoothstep(0.10, 0.34, spCol.r - spCol.b * 0.72);
    float eyeCatchlightProtect = smoothstep(0.89, 0.97, minC);
    float integrateMask = (1.0 - spriteEmissive) * (1.0 - eyeCatchlightProtect * 0.85);

    // 4a. Ground-Contact Ambient Occlusion (hAboveFoot 0..5.2px: settles furniture legs, walls & shoes INTO the ground!)
    float contactBand = 1.0 - smoothstep(0.0, 5.2, hAboveFoot);
    vec3 contactTint = mix(vec3(1.0), vec3(0.69, 0.73, 0.84), contactBand * 0.90 * integrateMask);
    spCol *= contactTint;

    // 4b. Ground Bounce-Light Bleeding (hAboveFoot 0..14px: bleeds true turf/sandstone/oak/water bounce into lower sprite planes!)
    float bounceBand = 1.0 - smoothstep(0.8, 14.0, hAboveFoot);
    float midToneMask = smoothstep(0.14, 0.32, spLum) * (1.0 - 0.55 * smoothstep(0.78, 0.96, spLum));
    float bLum = max(dot(surfaceBounceCol, vec3(0.299, 0.587, 0.114)), 0.08);
    vec3 bounceChroma = clamp(surfaceBounceCol / bLum, 0.65, 1.38);
    vec3 bouncedCol = spCol * mix(vec3(1.0), bounceChroma, 0.58) + surfaceBounceCol * 0.105;
    float bounceStrength = bounceBand * midToneMask * 0.27 * integrateMask * (1.0 - uNightMix * 0.65);
    spCol = mix(spCol, bouncedCol, bounceStrength);

    // 4c. Sunlit Sky Crown Lift (hAboveFoot > 20px: gentle warm atmospheric gradient on upper roofs & tree crowns)
    float crownBand = smoothstep(20.0, 62.0, hAboveFoot) * (1.0 - uNightMix * 0.85) * (1.0 - uRainAmount * 0.55) * integrateMask;
    vec3 crownTint = mix(vec3(1.055, 1.045, 1.010), vec3(1.085, 1.015, 0.925), uDuskMix);
    spCol = mix(spCol, spCol * crownTint + vec3(0.013, 0.014, 0.011), crownBand * 0.76);

    // 4d. Ambient Architectural Cast-Shadow Reception (furniture/characters standing inside a house/tree cast shadow cool & dim with ground!)
    if (hAboveFoot < 44.0 && integrateMask > 0.05) {
      int footFragY = clamp(maxPix.y - int(floor(entityFootWorldY - uCamPix.y + 0.5)), 0, maxPix.y);
      float ambCast = probeAmbientCastShadow(fragPix, footFragY, maxPix);
      if (ambCast > 0.05) {
        float castHeightFade = 1.0 - smoothstep(14.0, 44.0, hAboveFoot);
        vec3 castShdCol = applyCoolCastShadow(spCol, ambCast * castHeightFade * 0.72 * integrateMask, 5, true, uDuskMix, uNightMix);
        spCol = castShdCol;
      }
    }

    col = mix(spCol, frontGrass.rgb, frontGrass.a);
  }
  if (isVfxTop) {
    col = ent.rgb;
  }

  // 5. Canopy Dappled Sunlight (daytime under trees — ground AND sprites receive cohesive leafy shade & flecks!)
  if (!isVfxTop && uCanopyCount > 0) {
    float daySunMask = clamp((1.0 - uNightMix) * (1.0 - uDuskMix * 0.45) * (1.0 - uRainAmount * 0.75), 0.0, 1.0);
    float dappleShade, dappleFleck;
    evalTreeCanopyDapple(wp, daySunMask, dappleShade, dappleFleck);
    // Ground & low-to-mid furniture/characters share cohesive dappled light; tall sunlit roofs rise above ground canopy shade
    float spriteHeightWeight = hasSprite
      ? mix(0.84, 0.36, smoothstep(18.0, 48.0, hAboveFoot)) * (1.0 - spriteEmissive)
      : 1.0;
    if (dappleShade > 0.005) {
      // Cool sky-blue-violet tinted canopy shade (never muddy olive)
      col = mix(col, col * vec3(0.69, 0.79, 0.94), dappleShade * 0.88 * spriteHeightWeight);
    }
    if (dappleFleck > 0.005) {
      // Warm sunlit leaf-gap pinholes
      col = mix(col, col * vec3(1.13, 1.10, 0.96), dappleFleck * 0.84 * spriteHeightWeight);
    }
  }

  // 6. Drifting Cumulus Cloud Shadows (unified cool sky-blue-violet shadow across BOTH ground & sprites!)
  if (uCloudShadow > 0.005) {
    vec2 cloudUV = (wp + vec2(-uTime * 16.0, -uTime * 7.5)) * 0.0038;
    float cloudVal = fbm(cloudUV);
    float cloudMask = smoothstep(0.45, 0.69, cloudVal) * uCloudShadow * (1.0 - uNightMix * 0.65);
    vec3 shadowed = col * vec3(0.64, 0.72, 0.88);
    float cloudWeight = isVfxTop ? 0.22 : (hasSprite ? 0.86 * (1.0 - spriteEmissive) : 0.90);
    col = mix(col, shadowed, cloudMask * cloudWeight);
  }

  // 7. Slash Gust Ring Highlight
  vec4 hereInter = sampleInteraction(wp);
  if (hereInter.w > 0.02 && !hasSprite && !isVfxTop) {
    col += vec3(0.14, 0.18, 0.11) * hereInter.w;
  }

  // 8. Dynamic Point Lights + Time-of-Day Atmosphere (17_embedded_lantern & blackbody glow)
  vec3 dynLightRGB;
  float dynLightEnergy;
  evalDynamicPointLights(wp, dynLightRGB, dynLightEnergy);

  if (!isVfxTop) {
    if (uDuskMix > 0.005) {
      // Golden sunlit highlights (with soft shoulder so pale limestone never clips!) + soft lavender-indigo twilight shadows
      float lumD = dot(col, vec3(0.299, 0.587, 0.114));
      vec3 duskLitGain = mix(vec3(1.14, 0.93, 0.73), vec3(1.03, 0.92, 0.76), smoothstep(0.66, 0.94, lumD));
      vec3 duskLit = col * duskLitGain;
      vec3 duskShd = col * vec3(0.76, 0.75, 0.94);
      vec3 duskCol = mix(duskShd, duskLit, smoothstep(0.18, 0.66, lumD));
      duskCol = pow(max(duskCol, vec3(1e-6)), vec3(0.97, 1.0, 1.05));
      col = mix(col, duskCol, uDuskMix);
    }
    if (uNightMix > 0.005) {
      float lum = dot(col, vec3(0.299, 0.587, 0.114));
      // Clear moonlit blue-violet night (preserves silhouette & eye readability)
      vec3 nightCol = mix(col * vec3(0.32, 0.43, 0.69), vec3(lum) * vec3(0.26, 0.39, 0.65), 0.30);
      // Warm emissive sprite pixels (lantern cores, fire flames, glowing windows) resist night darkening!
      float emissiveKeep = hasSprite
        ? smoothstep(0.74, 0.92, col.r) * smoothstep(0.08, 0.34, col.r - col.b * 0.75)
        : 0.0;
      float poolEnergy = warmField * 0.95 + dynLightEnergy * 0.85;
      float warmPoolKeep = 1.0 - exp(-poolEnergy * 1.15);
      // Firelight-protected surfaces warm toward rich cozy amber-gold instead of pale white!
      vec3 warmLitSurface = mix(col * vec3(0.98, 0.80, 0.56), col, emissiveKeep);
      float localProtected = clamp(max(warmPoolKeep * 0.80, emissiveKeep), 0.0, 0.94);
      col = mix(col, mix(nightCol, warmLitSurface, localProtected), uNightMix);
    }
    if (uRainAmount > 0.01) {
      col = mix(col, col * vec3(0.84, 0.92, 0.99), uRainAmount * 0.40);
    }
  }

  // Baked warm homestead ember glow + dynamic point-light pools (cohesive ground + sprite illumination!)
  if (!isVfxTop) {
    float nightDuskBoost = 0.14 + 0.82 * max(uNightMix, uDuskMix * 0.58);
    if (warmField > 0.008) {
      float flicker = 0.93 + 0.07 * sin(uTime * 10.5 + wp.x * 0.07) * cos(uTime * 7.1 + wp.y * 0.08);
      // When dynamic point lights are supplied, keep baked field gentle so lights never double-stack
      float bakedScale = (uPointLightCount > 0) ? 0.14 : 0.42;
      vec3 bakedAdd = vec3(0.96, 0.55, 0.20) * (warmField * flicker * nightDuskBoost * bakedScale);
      col += bakedAdd * (vec3(1.0) - col * 0.55);
    }
    if (dynLightEnergy > 0.004) {
      // Furniture, walls & characters near lanterns/campfires share warm light with the ground!
      float spriteDamp = hasSprite ? mix(0.82, 0.52, smoothstep(14.0, 50.0, hAboveFoot)) : 1.0;
      float dynGain = (0.12 + 0.78 * max(uNightMix, uDuskMix * 0.56)) * 0.50 * spriteDamp;
      vec3 poolAdd = (dynLightRGB * dynGain) / (vec3(1.0) + dynLightRGB * 0.55);
      col += poolAdd * (vec3(1.0) - col * 0.60);
    }
  }

  // 9. Northern Horizon Morning/Post-Rain Mist (volumes/lib/18_mist_against_backdrop.glsl)
  if (uMistMix > 0.005) {
    float mistBand = exp(-sq((normUV.y - 0.06) / 0.22));
    float mistWave = 0.52 + 0.48 * vnoise(vec2(wp.x * 0.008 - uTime * 0.09, wp.y * 0.014));
    vec3 mistCol = mix(vec3(0.84, 0.93, 0.99), vec3(0.98, 0.82, 0.68), uDuskMix);
    mistCol = mix(mistCol, vec3(0.24, 0.34, 0.54), uNightMix);
    col = mix(col, mistCol, mistBand * mistWave * uMistMix * (hasSprite ? 0.22 : 0.28));
  }

  // 10. Diagonal Volumetric Sunbeams & Optional Post-Rain Rainbow Arc (ground AND sprites glow warmly together!)
  if (uSunbeamMix > 0.005) {
    vec3 beams = evalDiagonalSunbeams(normUV, wp, uSunbeamMix, uDuskMix, uNightMix, uRainAmount);
    col += beams * (isVfxTop ? 0.25 : 1.0);
  }
  if (uRainbowMix > 0.005) {
    vec3 rainbow = evalPostRainRainbow(normUV, uRainbowMix);
    col += rainbow * (hasSprite ? 0.36 : 0.85);
  }

  // 11. Legacy single-pass vignette + transition fade (skipped when Pass 2 handles them)
  if (uSkipFinalGrade == 0) {
    float vig = smoothstep(0.96, 0.26, length((normUV - 0.5) * vec2(1.05, 1.15)));
    col *= mix(0.86, 1.02, vig);
    col = mix(col, vec3(0.07, 0.05, 0.04), clamp(uTransitionFade, 0.0, 1.0));
  }

  fragColor = vec4(clamp(col, 0.0, 1.0), 1.0);
}`;

// Quarter-resolution warm emissive highlight extraction shader (campfire, lanterns, night windows, fireplace, star jar)
export const BLOOM_EXTRACT_FRAG_SRC = `#version 300 es
precision highp float;
precision highp int;

uniform sampler2D uSceneTex;
uniform vec2 uSceneRes;
uniform float uDuskMix;
uniform float uNightMix;
uniform float uIndoorMix;

out vec4 fragColor;

vec3 extractWarmPixel(vec3 c, float thresh, float nightBoost, float dayStrict) {
  float maxC = max(c.r, max(c.g, c.b));
  float minC = min(c.r, min(c.g, c.b));
  float warmth = clamp((c.r - c.b) * 1.35 + (c.g - c.b) * 0.35, 0.0, 1.0);
  float sat = (maxC - minC) / max(maxC, 0.001);

  // Strict warm emissive gate: blooms campfire flames, golden lanterns, glowing night windows & star jars,
  // while NEVER blooming sunlit limestone/sandstone plazas, cream plaster walls, or daytime flowers!
  float warmFloor = mix(0.28, 0.44, dayStrict);
  float satFloor  = mix(0.26, 0.42, dayStrict);
  float warmMask = smoothstep(warmFloor, warmFloor + 0.30, warmth) * smoothstep(satFloor, satFloor + 0.26, sat);
  // Incandescent flame/lamp/window core (very bright R & G, clearly warmer than B)
  float hotCore = smoothstep(0.95, 0.995, c.r) * smoothstep(0.86, 0.98, c.g) * (1.0 - smoothstep(0.68, 0.84, c.b));
  float mask = max(warmMask, hotCore);

  float energy = max(0.0, maxC - thresh) / max(1.0 - thresh, 0.08);
  energy = energy * energy * (0.45 + 0.55 * energy);
  vec3 tint = mix(vec3(1.0, 0.76, 0.38), c, 0.45);
  return tint * energy * mask * nightBoost;
}

void main() {
  // Sample a 4x4 box of scene pixels per quarter-res texel so 2x2 lantern flames NEVER vanish!
  ivec2 maxPix = ivec2(max(1, int(uSceneRes.x)) - 1, max(1, int(uSceneRes.y)) - 1);
  ivec2 basePix = ivec2(floor(gl_FragCoord.xy)) * 4;

  float darkFactor = max(uNightMix, uDuskMix * 0.62);
  float dayStrict = clamp(1.0 - max(darkFactor, uIndoorMix * 0.85), 0.0, 1.0);
  float thresh = mix(0.90, 0.68, darkFactor);
  if (uIndoorMix > 0.5) thresh = mix(0.82, 0.72, darkFactor);
  float nightBoost = mix(0.24, 1.52, darkFactor);
  if (uIndoorMix > 0.5) nightBoost = max(nightBoost, 0.92);

  vec3 acc = vec3(0.0);
  vec3 peak = vec3(0.0);
  for (int y = 0; y < 4; y++) {
    for (int x = 0; x < 4; x++) {
      ivec2 tp = clamp(basePix + ivec2(x, y), ivec2(0), maxPix);
      vec3 e = extractWarmPixel(texelFetch(uSceneTex, tp, 0).rgb, thresh, nightBoost, dayStrict);
      acc += e;
      peak = max(peak, e);
    }
  }
  // Blend average & peak so tiny point lanterns and broad campfires both bloom smoothly
  vec3 outBloom = mix(acc / 16.0, peak, 0.44);
  fragColor = vec4(clamp(outBloom, 0.0, 1.8), 1.0);
}`;

// Quarter-resolution separable 9-tap Gaussian bloom blur shader
export const BLOOM_BLUR_FRAG_SRC = `#version 300 es
precision highp float;

uniform sampler2D uInputTex;
uniform vec2 uTexelStep; // (1/w, 0) for horizontal pass, (0, 1/h) for vertical pass

out vec4 fragColor;

void main() {
  vec2 tSize = vec2(textureSize(uInputTex, 0));
  vec2 uv = gl_FragCoord.xy / max(tSize, vec2(1.0));

  vec3 sum = texture(uInputTex, uv).rgb * 0.227027;
  sum += texture(uInputTex, uv + uTexelStep * 1.384615).rgb * 0.316216;
  sum += texture(uInputTex, uv - uTexelStep * 1.384615).rgb * 0.316216;
  sum += texture(uInputTex, uv + uTexelStep * 3.230769).rgb * 0.070270;
  sum += texture(uInputTex, uv - uTexelStep * 3.230769).rgb * 0.070270;
  fragColor = vec4(sum, 1.0);
}`;

// Pass 2 Eastward-Crisp HD-2D Atmosphere Post-Processing Fragment Shader
// Reads low-res Pass 1 sceneFboTex + optional quarter-res warm uBloomTex.
// SACRED: ZERO scene pixel blurring (blurAmt == 0.0 ALWAYS, 100% razor-sharp texelFetch from top to bottom edge!).
export const POST_FRAG_SRC = `#version 300 es
precision highp float;
precision highp int;

uniform sampler2D uSceneTex;        // Low-res Pass 1 scene buffer (NEAREST)
uniform sampler2D uEntityTex;       // Retained for API compatibility (zero blur applied!)
uniform sampler2D uBloomTex;        // Optional smooth quarter-res warm bloom buffer (LINEAR)
uniform int uHasBloomTex;           // 1 when bloom FBO provided; 0 uses built-in fallback bloom

uniform vec2 uRes;                  // Low-res framebuffer size (lowW, lowH)
uniform vec2 uCamPix;               // World camera offset for parallax motes & crisp silhouettes
uniform float uTime;
uniform float uWindStrength;
uniform float uRainAmount;
uniform float uDuskMix;
uniform float uNightMix;
uniform float uIndoorMix;
uniform float uTransitionFade;

uniform int uHd2dQuality;           // 0 = off (100% crisp NEAREST passthrough), 1 = low, 2 = high
uniform float uFocusScreenY;        // Retained for backward compatibility (zero tilt-shift blur!)
uniform float uFocusModeMix;        // 0..1 cozy focus/pomodoro mode subtle framing & vignette

out vec4 fragColor;

float sq(float x) { return x * x; }

float hash21(vec2 p) {
  vec3 p3 = fract(vec3(p.xyx) * 0.1031);
  p3 += dot(p3, p3.yzx + 33.33);
  return fract((p3.x + p3.y) * p3.z);
}

vec2 hash22(vec2 p) {
  vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
  p3 += dot(p3, p3.yzx + 33.33);
  return fract((p3.xx + p3.yz) * p3.zy);
}

float vnoise(vec2 p) {
  vec2 i = floor(p);
  vec2 f = p - i;
  f = f * f * (3.0 - 2.0 * f);
  return mix(
    mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
    mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x),
    f.y
  );
}

// Standalone fallback warm highlight bloom when uHasBloomTex == 0
vec3 sampleFallbackWarmBloom(ivec2 fragPix, ivec2 maxPix, float nightMix, float duskMix, float indoorMix) {
  float darkFactor = max(nightMix, duskMix * 0.60);
  float thresh = mix(0.89, 0.68, darkFactor);
  if (indoorMix > 0.5) thresh = mix(0.80, 0.72, darkFactor);
  vec3 acc = vec3(0.0);
  float wSum = 0.0;

  for (int i = 0; i < 8; i++) {
    float ang = float(i) * 0.78539816 + 0.3927;
    vec2 dir = vec2(cos(ang), sin(ang));
    for (int r = 1; r <= 2; r++) {
      float rad = (r == 1) ? 2.5 : 5.5;
      ivec2 tp = clamp(fragPix + ivec2(round(dir * rad)), ivec2(0), maxPix);
      vec3 c = texelFetch(uSceneTex, tp, 0).rgb;
      float maxC = max(c.r, max(c.g, c.b));
      float warmth = clamp((c.r - c.b) * 1.35 + (c.g - c.b) * 0.45, 0.0, 1.0);
      float e = max(0.0, maxC - thresh) / max(1.0 - thresh, 0.10);
      float w = (r == 1) ? 1.0 : 0.55;
      acc += mix(vec3(1.0, 0.82, 0.52), c, 0.5) * e * smoothstep(0.24, 0.52, warmth) * w;
      wSum += w;
    }
  }
  return (acc / max(wSum, 1.0)) * mix(0.26, 1.42, max(darkFactor, indoorMix * 0.55));
}

// Drifting daytime sunbeam dust motes & glowing night fireflies (zero grid-edge clipping via 2x2 search)
vec3 evalLightMotesAndFireflies(vec2 sp, vec2 normUV, float time, float dusk, float night, float rain, float indoor, int quality) {
  vec3 glow = vec3(0.0);

  // 1. Daytime / Dusk Floating Sunbeam Pollen & Light Motes (delicate crisp sparkles, never cloudy)
  float moteVis = (1.0 - night * 0.90) * (1.0 - rain * 0.80);
  if (indoor > 0.5) moteVis *= 0.72;
  if (moteVis > 0.05) {
    float cellSz = (quality >= 2) ? 40.0 : 54.0;
    vec2 driftPos = sp + uCamPix * 1.06 + vec2(-time * 4.8, -time * 1.9);
    vec2 baseCell = floor(driftPos / cellSz);

    for (int j = 0; j <= 1; j++) {
      for (int i = 0; i <= 1; i++) {
        vec2 cid = baseCell + vec2(float(i), float(j)) - 0.5;
        vec2 h = hash22(cid + vec2(17.3, 41.9));
        if (h.x > (quality >= 2 ? 0.44 : 0.30)) continue;

        vec2 wobble = vec2(
          sin(time * (0.7 + h.y * 0.6) + h.x * 19.0) * 5.0,
          cos(time * (0.6 + h.x * 0.5) + h.y * 23.0) * 4.0
        );
        vec2 center = (cid + 0.25 + 0.50 * h) * cellSz + wobble;
        vec2 d = driftPos - center;
        float dist2 = dot(d, d);
        if (dist2 > 14.0) continue;

        float pulse = 0.36 + 0.64 * (0.5 + 0.5 * sin(time * (1.4 + h.y * 1.8) + h.x * 31.4));
        float beamZone = smoothstep(1.15, 0.12, normUV.y * 0.8 + normUV.x * 0.35);
        float core = exp(-dist2 * 1.35);
        float halo = exp(-dist2 * 0.32) * 0.24;
        vec3 mCol = mix(vec3(1.0, 0.98, 0.86), vec3(1.0, 0.84, 0.52), dusk);
        glow += mCol * (core + halo) * pulse * moteVis * (0.45 + 0.55 * beamZone) * 0.26;
      }
    }
  }

  // 2. Night / Late-Dusk Wandering Golden-Lime Fireflies (outdoors only)
  float flyVis = clamp(max(night, (dusk - 0.35) * 0.85), 0.0, 1.0) * (1.0 - rain * 0.85) * (1.0 - indoor);
  if (flyVis > 0.05) {
    float cellSz = (quality >= 2) ? 46.0 : 62.0;
    vec2 worldP = sp + uCamPix * 1.04;
    vec2 baseCell = floor(worldP / cellSz);

    for (int j = 0; j <= 1; j++) {
      for (int i = 0; i <= 1; i++) {
        vec2 cid = baseCell + vec2(float(i), float(j)) - 0.5;
        vec2 h = hash22(cid + vec2(73.1, 19.7));
        if (h.x > (quality >= 2 ? 0.52 : 0.34)) continue;

        float t0 = time * (0.55 + h.y * 0.45) + h.x * 25.13;
        vec2 wander = vec2(sin(t0) * 9.0, sin(t0 * 1.7 + 1.1) * 6.5);
        vec2 center = (cid + 0.25 + 0.50 * h) * cellSz + wander;
        vec2 d = worldP - center;
        float dist2 = dot(d, d);
        if (dist2 > 42.0) continue;

        float blink = smoothstep(0.18, 0.92, 0.5 + 0.5 * sin(time * (1.6 + h.y * 1.4) + h.x * 41.0));
        float core = exp(-dist2 * 1.25);
        float halo = exp(-dist2 * 0.16) * 0.44;
        vec3 flyCore = vec3(1.00, 0.94, 0.48);
        vec3 flyHalo = vec3(0.90, 0.84, 0.28);
        glow += (flyCore * core + flyHalo * halo) * blink * flyVis * 0.72;
      }
    }
  }

  return glow;
}

// Integer-pixel primitive helpers for Eastward-style crisp foreground corner silhouettes (ZERO blurry gradients!)
float pixDisk(vec2 p, vec2 c, float r) {
  vec2 d = p - floor(c + 0.5);
  return step(dot(d, d), r * r);
}

float pixBox(vec2 p, vec2 mn, vec2 mx) {
  vec2 s1 = step(floor(mn + 0.5), p);
  vec2 s2 = step(p, floor(mx + 0.5));
  return s1.x * s1.y * s2.x * s2.y;
}

// Binary pixel-art foreground corner silhouette mask: leafy boughs + nostalgic bottom-right village utility pole
// Strictly snapped to integer lowRes pixels so EVERY edge is crisp pixel art and extreme corners stay unobtrusive.
float sampleCornerSilhouetteMask(vec2 spInt, vec2 res, float swayPx, float parX, float sc, float focusBoost) {
  float m = 0.0;
  float grow = focusBoost * 3.0 * sc;

  // 1) Extreme Bottom-Left Leafy Bough & Fern Cluster (tucked into ~0..48 x H-34..H)
  if (spInt.x < 68.0 * sc && spInt.y > res.y - 54.0 * sc) {
    vec2 bl = vec2(0.0, res.y);
    m = max(m, pixDisk(spInt, bl + vec2( 4.0, -5.0) * sc + vec2(parX * 0.3, 0.0), 17.0 * sc + grow));
    m = max(m, pixDisk(spInt, bl + vec2(19.0 + swayPx, -6.0) * sc + vec2(parX * 0.4, 0.0), 13.0 * sc + grow * 0.8));
    m = max(m, pixDisk(spInt, bl + vec2(34.0 + swayPx, -2.0) * sc + vec2(parX * 0.5, 0.0), 10.0 * sc + grow * 0.6));
    m = max(m, pixDisk(spInt, bl + vec2( 8.0 + swayPx, -21.0) * sc + vec2(parX * 0.3, 0.0), 11.0 * sc + grow * 0.7));
    m = max(m, pixDisk(spInt, bl + vec2(21.0 + swayPx, -17.0) * sc + vec2(parX * 0.4, 0.0),  7.0 * sc + grow * 0.4));
    m = max(m, pixDisk(spInt, bl + vec2( 3.0, -31.0 + swayPx * 0.5) * sc,  6.0 * sc + grow * 0.3));
    // Crisp overhanging pixel twig tip
    m = max(m, pixDisk(spInt, bl + vec2(44.0 + swayPx, -1.0) * sc + vec2(parX * 0.5, 0.0), 5.0 * sc));
  }

  // 2) Extreme Bottom-Right Leafy Shrub + Nostalgic Village Utility/Lantern Pole (Eastward framing motif!)
  if (spInt.x > res.x - 74.0 * sc && spInt.y > res.y - 68.0 * sc) {
    vec2 br = res;
    // Layered dark leafy foreground shrub hugging extreme corner
    m = max(m, pixDisk(spInt, br + vec2(-5.0, -6.0) * sc + vec2(parX * 0.3, 0.0), 18.0 * sc + grow));
    m = max(m, pixDisk(spInt, br + vec2(-22.0 - swayPx, -5.0) * sc + vec2(parX * 0.4, 0.0), 13.0 * sc + grow * 0.8));
    m = max(m, pixDisk(spInt, br + vec2(-38.0 - swayPx, -1.0) * sc + vec2(parX * 0.5, 0.0), 10.0 * sc + grow * 0.6));
    m = max(m, pixDisk(spInt, br + vec2(-10.0 - swayPx, -22.0) * sc + vec2(parX * 0.3, 0.0), 11.0 * sc + grow * 0.7));
    m = max(m, pixDisk(spInt, br + vec2(-24.0 - swayPx, -17.0) * sc + vec2(parX * 0.4, 0.0),  7.0 * sc + grow * 0.4));
    m = max(m, pixDisk(spInt, br + vec2(-4.0, -34.0) * sc,  6.0 * sc + grow * 0.3));

    // Crisp miniature foreground wooden utility/streetlamp pole silhouette at extreme right
    float poleX = floor(br.x - 20.0 * sc + parX * 0.7);
    float poleTop = floor(br.y - 52.0 * sc);
    // Vertical timber shaft (3px crisp wide)
    m = max(m, pixBox(spInt, vec2(poleX - 1.0, poleTop), vec2(poleX + 1.0, br.y)));
    // Upper horizontal crossarm + tiny pixel insulators
    float armY = floor(poleTop + 7.0 * sc);
    m = max(m, pixBox(spInt, vec2(poleX - 8.0 * sc, armY), vec2(poleX + 8.0 * sc, armY + 1.0)));
    m = max(m, pixBox(spInt, vec2(poleX - 7.0 * sc, armY - 2.0), vec2(poleX - 6.0 * sc, armY)));
    m = max(m, pixBox(spInt, vec2(poleX + 6.0 * sc, armY - 2.0), vec2(poleX + 7.0 * sc, armY)));
    // Lower short crossarm
    float arm2Y = floor(poleTop + 15.0 * sc);
    m = max(m, pixBox(spInt, vec2(poleX - 6.0 * sc, arm2Y), vec2(poleX + 6.0 * sc, arm2Y + 1.0)));
    // Tiny hanging lantern silhouette under left tip of upper crossarm
    m = max(m, pixBox(spInt, vec2(poleX - 7.0 * sc, armY + 2.0), vec2(poleX - 5.0 * sc, armY + 5.0)));
  }

  // 3) Compact Extreme Top-Left & Top-Right Overhanging Bough Tips (never touches HUD or roofs!)
  if (spInt.x < 38.0 * sc && spInt.y < 28.0 * sc) {
    m = max(m, pixDisk(spInt, vec2( 2.0,  2.0) * sc, 11.0 * sc + grow * 0.4));
    m = max(m, pixDisk(spInt, vec2(15.0 + swayPx,  1.0) * sc,  8.0 * sc + grow * 0.3));
    m = max(m, pixDisk(spInt, vec2( 4.0 + swayPx, 12.0) * sc,  6.0 * sc + grow * 0.2));
  }
  if (spInt.x > res.x - 38.0 * sc && spInt.y < 28.0 * sc) {
    m = max(m, pixDisk(spInt, vec2(res.x -  2.0,  2.0) * sc, 11.0 * sc + grow * 0.4));
    m = max(m, pixDisk(spInt, vec2(res.x - 15.0 - swayPx,  1.0) * sc,  8.0 * sc + grow * 0.3));
    m = max(m, pixDisk(spInt, vec2(res.x -  4.0 - swayPx, 12.0) * sc,  6.0 * sc + grow * 0.2));
  }

  return m;
}

// Crisp Pixel-Snapped Eastward Foreground Framing Silhouettes (ZERO blur, hard integer pixel edges + 1px sunlit rim!)
void evalForegroundSilhouette(ivec2 sp, vec2 res, float time, float wind, float dusk, float night, float focusMode, int quality, out float alpha, out vec3 silCol) {
  alpha = 0.0;
  silCol = vec3(0.0);

  vec2 spInt = vec2(sp);
  float baseScale = clamp(min(res.x / 640.0, res.y / 400.0), 0.58, 1.12);
  if (quality == 1) baseScale *= 0.80;

  // Bounded integer parallax + integer 1px wind sway (never drifts into center playfield or blurs!)
  float swayPx = floor(sin(time * 1.35) * (0.55 + 0.95 * wind) + 0.5);
  float parX = floor(sin(uCamPix.x * 0.008) * 5.0 + 0.5);

  float here = sampleCornerSilhouetteMask(spInt, res, swayPx, parX, baseScale, focusMode);
  if (here < 0.5) return;

  // Check 1px toward top-left sunlight for crisp 1px pixel-art sunlit silhouette rim!
  float tlNeighbor = sampleCornerSilhouetteMask(spInt + vec2(-1.0, -1.0), res, swayPx, parX, baseScale, focusMode);
  float deepCheck  = sampleCornerSilhouetteMask(spInt + vec2(-3.0, -3.0), res, swayPx, parX, baseScale, focusMode);
  bool isSunlitRim = (tlNeighbor < 0.5);

  // Rich forest / twilight / moonlit dark foreground silhouette tones (NEVER #000000!)
  vec3 dayCore  = vec3(0.071, 0.125, 0.122);
  vec3 dayMid   = vec3(0.094, 0.165, 0.149);
  vec3 duskCore = vec3(0.102, 0.078, 0.133);
  vec3 duskMid  = vec3(0.137, 0.102, 0.169);
  vec3 niteCore = vec3(0.047, 0.071, 0.125);
  vec3 niteMid  = vec3(0.067, 0.102, 0.173);

  vec3 baseCore = mix(mix(dayCore, duskCore, dusk), niteCore, night);
  vec3 baseMid  = mix(mix(dayMid,  duskMid,  dusk), niteMid,  night);
  silCol = (deepCheck > 0.5) ? baseCore : baseMid;

  if (isSunlitRim) {
    vec3 dayRim  = vec3(0.204, 0.345, 0.255);
    vec3 duskRim = vec3(0.365, 0.243, 0.247);
    vec3 niteRim = vec3(0.145, 0.224, 0.369);
    silCol = mix(mix(dayRim, duskRim, dusk), niteRim, night);
  }

  // Tiny warm glowing lantern pixel + 1px amber catchlight on the bottom-right foreground utility pole at dusk/night!
  float glowMix = clamp(max(night, dusk * 0.78), 0.0, 1.0);
  if (glowMix > 0.12) {
    float poleX = floor(res.x - 20.0 * baseScale + parX * 0.7);
    float armY  = floor(res.y - 52.0 * baseScale + 7.0 * baseScale);
    vec2 lampCenter = floor(vec2(poleX - 6.0 * baseScale, armY + 3.5) + 0.5);
    float dLamp = max(abs(spInt.x - lampCenter.x), abs(spInt.y - lampCenter.y));
    if (dLamp <= 1.0) {
      silCol = mix(silCol, vec3(1.0, 0.89, 0.50), glowMix);
    } else if (dLamp <= 2.5) {
      silCol = mix(silCol, vec3(0.68, 0.44, 0.22), glowMix * 0.55);
    }
  }

  // Bold crisp pixel-art opacity (hard silhouette edge, zero blurry gradient feather!)
  alpha = 0.94;
}

void main() {
  ivec2 maxPix = ivec2(max(1, int(uRes.x)) - 1, max(1, int(uRes.y)) - 1);
  ivec2 fragPix = clamp(ivec2(gl_FragCoord.xy), ivec2(0), maxPix);
  ivec2 sp = ivec2(fragPix.x, maxPix.y - fragPix.y);
  vec2 normUV = (vec2(sp) + 0.5) / max(uRes, vec2(1.0));
  vec2 uv = (vec2(fragPix) + 0.5) / max(uRes, vec2(1.0));

  // 100% RAZOR-SHARP exact integer pixel fetch from top edge to bottom edge (blurAmt == 0.0 ALWAYS!)
  vec3 sharpCol = texelFetch(uSceneTex, fragPix, 0).rgb;

  // QUALITY 0 (OFF): 100% crisp NEAREST passthrough with light legacy vignette + transition fade
  if (uHd2dQuality <= 0) {
    vec3 outOff = sharpCol;
    float vigOff = (uIndoorMix > 0.5)
      ? smoothstep(1.06, 0.24, length((normUV - 0.5) * vec2(1.04, 1.12)))
      : smoothstep(0.96, 0.26, length((normUV - 0.5) * vec2(1.05, 1.15)));
    outOff *= mix(uIndoorMix > 0.5 ? 0.84 : 0.86, 1.02, vigOff);
    outOff = mix(outOff, vec3(0.07, 0.05, 0.04), clamp(uTransitionFade, 0.0, 1.0));
    fragColor = vec4(clamp(outOff, 0.0, 1.0), 1.0);
    return;
  }

  float focusMode = clamp(uFocusModeMix, 0.0, 1.0);
  vec3 col = sharpCol;

  // Preserve pure indoor void (#171210) outside cutaway room shell
  float indoorRoomMask = (uIndoorMix > 0.5)
    ? smoothstep(0.016, 0.048, length(sharpCol - vec3(0.0902, 0.0706, 0.0627)))
    : 1.0;

  // 1. Warm Emissive Bloom + Delicate Eastward Warm Film Halation (PURE additive light halo — NEVER blurs pixel art!)
  vec3 bloom = vec3(0.0);
  vec3 halation = vec3(0.0);
  if (uHasBloomTex == 1) {
    bloom = texture(uBloomTex, uv).rgb;
    vec2 tStep = 1.5 / max(uRes, vec2(1.0));
    bloom = bloom * 0.78 + 0.22 * (
      texture(uBloomTex, clamp(uv + vec2( tStep.x,  tStep.y), 0.0, 1.0)).rgb +
      texture(uBloomTex, clamp(uv + vec2(-tStep.x, -tStep.y), 0.0, 1.0)).rgb
    ) * 0.5;
    // Wide whisper-soft Eastward warm halation around emissive lights & window shafts
    if (uHd2dQuality >= 2) {
      vec2 hStep = 5.5 / max(uRes, vec2(1.0));
      vec3 wide = (
        texture(uBloomTex, clamp(uv + vec2( hStep.x,  0.0), 0.0, 1.0)).rgb +
        texture(uBloomTex, clamp(uv + vec2(-hStep.x,  0.0), 0.0, 1.0)).rgb +
        texture(uBloomTex, clamp(uv + vec2( 0.0,  hStep.y), 0.0, 1.0)).rgb +
        texture(uBloomTex, clamp(uv + vec2( 0.0, -hStep.y), 0.0, 1.0)).rgb
      ) * 0.25;
      halation = wide * vec3(1.04, 0.84, 0.62) * mix(0.08, 0.20, max(max(uNightMix, uDuskMix * 0.7), uIndoorMix * 0.65));
    }
  } else {
    bloom = sampleFallbackWarmBloom(fragPix, maxPix, uNightMix, uDuskMix, uIndoorMix);
  }
  float bloomTimeScale = mix(0.28, 0.62, clamp(max(max(uNightMix, uDuskMix * 0.65), uIndoorMix * 0.72), 0.0, 1.0));
  float bloomGain = (uHd2dQuality >= 2) ? bloomTimeScale : (bloomTimeScale * 0.70);
  vec3 softBloom = ((bloom * bloomGain) + halation) / (vec3(1.0) + bloom * 0.55);
  col += softBloom * (vec3(1.0) - col * 0.34) * (uIndoorMix > 0.5 ? (0.35 + 0.65 * indoorRoomMask) : 1.0);

  // 2. Drifting Light Motes & Night Fireflies (indoors: strictly confined inside lit room interior!)
  vec3 motes = evalLightMotesAndFireflies(vec2(sp), normUV, uTime, uDuskMix, uNightMix, uRainAmount, uIndoorMix, uHd2dQuality);
  if (uIndoorMix > 0.5) {
    motes *= indoorRoomMask;
  }
  col += motes;

  // 3. Subtle Top-Horizon Atmospheric Depth Veil (outdoors only, crisp zero-blur aerial perspective!)
  if (uIndoorMix < 0.5) {
    float horizonDepth = smoothstep(0.26, 0.0, normUV.y);
    vec3 airDay  = vec3(0.90, 0.94, 0.96);
    vec3 airDusk = vec3(0.96, 0.79, 0.62);
    vec3 airNite = vec3(0.16, 0.24, 0.42);
    vec3 airCol = mix(mix(airDay, airDusk, uDuskMix), airNite, uNightMix);
    col = mix(col, airCol, horizonDepth * mix(0.065, 0.105, max(uDuskMix, uRainAmount * 0.5)));
  }

  // 4. Unified Eastward Atmospheric Split-Tone Curve & Velvet Shadow Floor
  //    Ties grass, checkered plaza, terrace, houses, furniture & characters into ONE cohesive color space!
  float dayWeight = clamp((1.0 - uDuskMix) * (1.0 - uNightMix) * (1.0 - uIndoorMix), 0.0, 1.0);
  float luma = dot(col, vec3(0.299, 0.587, 0.114));

  // 4a. Cohesive Velvet Shadow Floor (harmonizes darkest shadows across all assets to one shared shadow hue!)
  float deepShadowMask = (1.0 - smoothstep(0.04, 0.30, luma)) * indoorRoomMask;
  vec3 floorDay  = vec3(0.020, 0.024, 0.044); // cool indigo-teal velvet shadow floor
  vec3 floorDusk = vec3(0.032, 0.020, 0.046); // warm twilight plum shadow floor
  vec3 floorNite = vec3(0.015, 0.024, 0.052); // deep moonlit sapphire shadow floor
  vec3 floorIn   = vec3(0.024, 0.018, 0.026); // warm hearth-umber velvet shadow floor
  vec3 shadowFloor = (uIndoorMix > 0.5)
    ? floorIn
    : mix(mix(floorDay, floorDusk, uDuskMix), floorNite, uNightMix);
  col += shadowFloor * deepShadowMask;

  // 4b. Unified Warm-Sun / Cool-Shadow Split-Toning & Gentle S-Curve Contrast
  if (dayWeight > 0.01) {
    vec3 sCurve = col * col * (3.0 - 2.0 * col);
    vec3 sunny = mix(col, sCurve, 0.09 * dayWeight);
    vec3 coolShadowTint = vec3(0.955, 0.988, 1.048);
    vec3 warmSunTint    = vec3(1.032, 1.012, 0.968);
    vec3 splitTint = mix(coolShadowTint, warmSunTint, smoothstep(0.22, 0.70, luma));
    sunny *= mix(vec3(1.0), splitTint, dayWeight * (1.0 - uRainAmount * 0.45));
    col = sunny;
  }

  if (uDuskMix > 0.01 && uIndoorMix < 0.5) {
    vec3 duskSplit = mix(vec3(0.94, 0.93, 1.07), vec3(1.07, 0.99, 0.90), smoothstep(0.22, 0.72, luma));
    col *= mix(vec3(1.0), duskSplit, uDuskMix * 0.88);
  }

  if (uNightMix > 0.01 && uIndoorMix < 0.5) {
    float warmPix = clamp((col.r - col.b) * 2.0, 0.0, 1.0);
    vec3 nightGrade = mix(vec3(0.92, 0.96, 1.06), vec3(1.06, 1.01, 0.94), warmPix);
    col *= mix(vec3(1.0), nightGrade, uNightMix * 0.78);
  }

  if (uIndoorMix > 0.5) {
    // Cohesive warm-hearth highlight & cool-plum shadow balance inside room interior only
    vec3 indoorTint = mix(vec3(0.96, 0.95, 1.03), vec3(1.04, 1.01, 0.96), smoothstep(0.24, 0.72, luma));
    col = mix(col, col * indoorTint, indoorRoomMask);
  }

  // 5. Crisp Pixel-Snapped Eastward Foreground Corner Framing Silhouettes (outdoors only, extreme corners!)
  if (uIndoorMix < 0.5) {
    float silAlpha;
    vec3 silCol;
    evalForegroundSilhouette(sp, uRes, uTime, uWindStrength, uDuskMix, uNightMix, focusMode, uHd2dQuality, silAlpha, silCol);
    col = mix(col, silCol, silAlpha);
  }

  // 6. Subtle Light Vignette (respects 03 Section 三·补2: "暗角很轻") & Transition Fade
  float vigDist = length((normUV - 0.5) * vec2(1.02, 1.12));
  float vig = smoothstep(1.05, 0.28, vigDist);
  float vigDark = (uIndoorMix > 0.5)
    ? mix(0.86, 0.79, focusMode)
    : mix(0.91, 0.82, focusMode);
  col *= mix(vigDark, 1.015, vig);

  col = mix(col, vec3(0.07, 0.05, 0.04), clamp(uTransitionFade, 0.0, 1.0));
  fragColor = vec4(clamp(col, 0.0, 1.0), 1.0);
}`;

export function compileShader(gl, type, src) {
  const sh = gl.createShader(type);
  gl.shaderSource(sh, src);
  gl.compileShader(sh);
  if (!gl.getShaderParameter(sh, gl.COMPILE_STATUS)) {
    const info = gl.getShaderInfoLog(sh);
    gl.deleteShader(sh);
    throw new Error('GLSL Compile Error: ' + info);
  }
  return sh;
}

export function createProgram(gl, vertSrc, fragSrc) {
  const vs = compileShader(gl, gl.VERTEX_SHADER, vertSrc);
  const fs = compileShader(gl, gl.FRAGMENT_SHADER, fragSrc);
  const prog = gl.createProgram();
  gl.attachShader(prog, vs);
  gl.attachShader(prog, fs);
  gl.linkProgram(prog);
  gl.deleteShader(vs);
  gl.deleteShader(fs);
  if (!gl.getProgramParameter(prog, gl.LINK_STATUS)) {
    const info = gl.getProgramInfoLog(prog);
    gl.deleteProgram(prog);
    throw new Error('GLSL Link Error: ' + info);
  }
  return prog;
}

function normalizeQuality(q, fallback) {
  if (q === undefined || q === null) return fallback;
  if (typeof q === 'string') {
    const s = q.trim().toLowerCase();
    if (s === 'off' || s === '0' || s === 'none') return HD2D_QUALITY.OFF;
    if (s === 'low' || s === '1') return HD2D_QUALITY.LOW;
    return HD2D_QUALITY.HIGH;
  }
  const n = Math.round(Number(q));
  if (!Number.isFinite(n)) return fallback;
  return Math.max(0, Math.min(2, n));
}

function createRenderTarget(gl, width, height, filter) {
  const tex = gl.createTexture();
  gl.bindTexture(gl.TEXTURE_2D, tex);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, filter);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, filter);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
  gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA8, width, height, 0, gl.RGBA, gl.UNSIGNED_BYTE, null);

  const fbo = gl.createFramebuffer();
  gl.bindFramebuffer(gl.FRAMEBUFFER, fbo);
  gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, tex, 0);
  const status = gl.checkFramebufferStatus(gl.FRAMEBUFFER);
  gl.bindFramebuffer(gl.FRAMEBUFFER, null);
  gl.bindTexture(gl.TEXTURE_2D, null);
  if (status !== gl.FRAMEBUFFER_COMPLETE) {
    gl.deleteFramebuffer(fbo);
    gl.deleteTexture(tex);
    throw new Error('HD2D Framebuffer incomplete: 0x' + status.toString(16));
  }
  return { fbo, tex, width, height };
}

/**
 * Self-contained 2-Pass Low-Res FBO Eastward-Crisp HD-2D Atmosphere Pipeline for WebGL2.
 *
 * Pass 1 (`FRAG_SRC` -> `sceneFboTex`, `lowW x lowH`, `NEAREST`):
 *   Meadow grass, wildflowers, organic ground edges, town plaza checkered flagstones (tile == 5),
 *   upper stone terrace deck (tile == 6), sunlit shoreline water (tile == 4), cool sky-blue-violet
 *   cast shadows, 2.5D asset-environment integration (ground-contact AO, surface bounce-light,
 *   crown lift, unified shadow/sunbeam/indoor transport), canopy dapple, dynamic point lights & rainbow.
 * Optional Quarter-Res Warm Bloom (`BLOOM_EXTRACT_FRAG_SRC` + `BLOOM_BLUR_FRAG_SRC`, `LINEAR`):
 *   Silky additive warm glow & film halation around campfires, lanterns, night windows, star jar & fireplace.
 * Pass 2 (`POST_FRAG_SRC` -> screen):
 *   100% razor-sharp zero-blur pixel fetch (edge-to-edge), additive warm bloom & halation, light motes &
 *   fireflies, subtle horizon aerial depth, unified split-tone velvet shadow/sunlit LUT & crisp pixel-snapped
 *   Eastward foreground corner silhouettes.
 */
export function createHd2dPipeline(gl, options = {}) {
  const sceneProg = createProgram(gl, VERT_SRC, FRAG_SRC);
  const bloomExtractProg = createProgram(gl, VERT_SRC, BLOOM_EXTRACT_FRAG_SRC);
  const bloomBlurProg = createProgram(gl, VERT_SRC, BLOOM_BLUR_FRAG_SRC);
  const postProg = createProgram(gl, VERT_SRC, POST_FRAG_SRC);

  const vao = gl.createVertexArray();

  const uScene = {
    uRes: gl.getUniformLocation(sceneProg, 'uRes'),
    uCamPix: gl.getUniformLocation(sceneProg, 'uCamPix'),
    uTime: gl.getUniformLocation(sceneProg, 'uTime'),
    uGrassDensity: gl.getUniformLocation(sceneProg, 'uGrassDensity'),
    uFlowerDensity: gl.getUniformLocation(sceneProg, 'uFlowerDensity'),
    uWindStrength: gl.getUniformLocation(sceneProg, 'uWindStrength'),
    uWindPeriod: gl.getUniformLocation(sceneProg, 'uWindPeriod'),
    uCloudShadow: gl.getUniformLocation(sceneProg, 'uCloudShadow'),
    uRainAmount: gl.getUniformLocation(sceneProg, 'uRainAmount'),
    uDuskMix: gl.getUniformLocation(sceneProg, 'uDuskMix'),
    uNightMix: gl.getUniformLocation(sceneProg, 'uNightMix'),
    uIndoorMix: gl.getUniformLocation(sceneProg, 'uIndoorMix'),
    uTransitionFade: gl.getUniformLocation(sceneProg, 'uTransitionFade'),
    uSkipFinalGrade: gl.getUniformLocation(sceneProg, 'uSkipFinalGrade'),
    uSunbeamMix: gl.getUniformLocation(sceneProg, 'uSunbeamMix'),
    uMistMix: gl.getUniformLocation(sceneProg, 'uMistMix'),
    uRainbowMix: gl.getUniformLocation(sceneProg, 'uRainbowMix'),
    uCanopyCount: gl.getUniformLocation(sceneProg, 'uCanopyCount'),
    uTreeCanopies: gl.getUniformLocation(sceneProg, 'uTreeCanopies'),
    uPointLightCount: gl.getUniformLocation(sceneProg, 'uPointLightCount'),
    uPointLights: gl.getUniformLocation(sceneProg, 'uPointLights'),
    uPointLightColors: gl.getUniformLocation(sceneProg, 'uPointLightColors'),
    uInteractTex: gl.getUniformLocation(sceneProg, 'uInteractTex'),
    uEntityTex: gl.getUniformLocation(sceneProg, 'uEntityTex'),
    uHomesteadTex: gl.getUniformLocation(sceneProg, 'uHomesteadTex')
  };

  const uExtract = {
    uSceneTex: gl.getUniformLocation(bloomExtractProg, 'uSceneTex'),
    uSceneRes: gl.getUniformLocation(bloomExtractProg, 'uSceneRes'),
    uDuskMix: gl.getUniformLocation(bloomExtractProg, 'uDuskMix'),
    uNightMix: gl.getUniformLocation(bloomExtractProg, 'uNightMix'),
    uIndoorMix: gl.getUniformLocation(bloomExtractProg, 'uIndoorMix')
  };

  const uBlur = {
    uInputTex: gl.getUniformLocation(bloomBlurProg, 'uInputTex'),
    uTexelStep: gl.getUniformLocation(bloomBlurProg, 'uTexelStep')
  };

  const uPost = {
    uSceneTex: gl.getUniformLocation(postProg, 'uSceneTex'),
    uEntityTex: gl.getUniformLocation(postProg, 'uEntityTex'),
    uBloomTex: gl.getUniformLocation(postProg, 'uBloomTex'),
    uHasBloomTex: gl.getUniformLocation(postProg, 'uHasBloomTex'),
    uRes: gl.getUniformLocation(postProg, 'uRes'),
    uCamPix: gl.getUniformLocation(postProg, 'uCamPix'),
    uTime: gl.getUniformLocation(postProg, 'uTime'),
    uWindStrength: gl.getUniformLocation(postProg, 'uWindStrength'),
    uRainAmount: gl.getUniformLocation(postProg, 'uRainAmount'),
    uDuskMix: gl.getUniformLocation(postProg, 'uDuskMix'),
    uNightMix: gl.getUniformLocation(postProg, 'uNightMix'),
    uIndoorMix: gl.getUniformLocation(postProg, 'uIndoorMix'),
    uTransitionFade: gl.getUniformLocation(postProg, 'uTransitionFade'),
    uHd2dQuality: gl.getUniformLocation(postProg, 'uHd2dQuality'),
    uFocusScreenY: gl.getUniformLocation(postProg, 'uFocusScreenY'),
    uFocusModeMix: gl.getUniformLocation(postProg, 'uFocusModeMix')
  };

  // Pre-bind constant sampler units per program
  gl.useProgram(sceneProg);
  gl.uniform1i(uScene.uInteractTex, 0);
  gl.uniform1i(uScene.uEntityTex, 1);
  gl.uniform1i(uScene.uHomesteadTex, 2);

  gl.useProgram(bloomExtractProg);
  gl.uniform1i(uExtract.uSceneTex, 3);

  gl.useProgram(bloomBlurProg);
  gl.uniform1i(uBlur.uInputTex, 4);

  gl.useProgram(postProg);
  gl.uniform1i(uPost.uEntityTex, 1);
  gl.uniform1i(uPost.uSceneTex, 3);
  gl.uniform1i(uPost.uBloomTex, 4);

  let quality = normalizeQuality(options.quality, HD2D_QUALITY.HIGH);
  let curW = 0;
  let curH = 0;
  let sceneRT = null;
  let bloomA = null;
  let bloomB = null;
  let disposed = false;

  // Reusable flat typed arrays (zero per-frame GC allocation)
  const canopyData = new Float32Array(HD2D_MAX_CANOPIES * 4);
  const lightPosData = new Float32Array(HD2D_MAX_POINT_LIGHTS * 4);
  const lightColData = new Float32Array(HD2D_MAX_POINT_LIGHTS * 4);

  function releaseTargets() {
    for (const rt of [sceneRT, bloomA, bloomB]) {
      if (!rt) continue;
      gl.deleteFramebuffer(rt.fbo);
      gl.deleteTexture(rt.tex);
    }
    sceneRT = null;
    bloomA = null;
    bloomB = null;
  }

  function resize(lowW, lowH) {
    if (disposed) return;
    const w = Math.max(16, Math.round(lowW || gl.drawingBufferWidth || 320));
    const h = Math.max(16, Math.round(lowH || gl.drawingBufferHeight || 200));
    if (w === curW && h === curH && sceneRT && bloomA && bloomB) return;

    releaseTargets();
    curW = w;
    curH = h;
    const bw = Math.max(16, Math.ceil(w / 4));
    const bh = Math.max(16, Math.ceil(h / 4));

    // Bind unit 5 temporarily while creating FBO textures so units 0/1/2 stay intact
    gl.activeTexture(gl.TEXTURE5);
    sceneRT = createRenderTarget(gl, w, h, gl.NEAREST);
    bloomA = createRenderTarget(gl, bw, bh, gl.LINEAR);
    bloomB = createRenderTarget(gl, bw, bh, gl.LINEAR);
    gl.activeTexture(gl.TEXTURE0);
  }

  if (options.width && options.height) {
    resize(options.width, options.height);
  }

  function setQuality(q) {
    quality = normalizeQuality(q, quality);
    return quality;
  }

  function getQuality() {
    return quality;
  }

  function render(params = {}) {
    if (disposed) return;
    const w = Math.max(16, Math.round(params.width || gl.drawingBufferWidth || curW || 320));
    const h = Math.max(16, Math.round(params.height || gl.drawingBufferHeight || curH || 200));
    if (w !== curW || h !== curH || !sceneRT) {
      resize(w, h);
    }

    const activeQ = normalizeQuality(params.hd2dQuality, quality);
    const camPixX = Number(params.camPixX || 0);
    const camPixY = Number(params.camPixY || 0);
    const time = Number(params.time || 0);
    const grassDensity = params.grassDensity !== undefined ? Number(params.grassDensity) : 0.72;
    const flowerDensity = params.flowerDensity !== undefined ? Number(params.flowerDensity) : 0.56;
    const windStrength = params.windStrength !== undefined ? Number(params.windStrength) : 0.62;
    const windPeriod = params.windPeriod !== undefined ? Number(params.windPeriod) : 4.8;
    const cloudShadow = params.cloudShadow !== undefined ? Number(params.cloudShadow) : 0.42;
    const rainAmount = Number(params.rainAmount || 0);
    const duskMix = Number(params.duskMix || 0);
    const nightMix = Number(params.nightMix || 0);
    const indoorMix = Number(params.indoorMix || 0);
    const transitionFade = Number(params.transitionFade || 0);
    const focusScreenY = params.focusScreenY !== undefined ? Number(params.focusScreenY) : 0.62;
    const focusModeMix = Number(params.focusModeMix || 0);
    const rainbowMix = Number(params.rainbowMix || 0);

    // Auto sunbeams & gentle horizon mist when not explicitly overridden
    const autoSunbeams = activeQ > 0
      ? Math.max(0, (1.0 - nightMix) * (1.0 - rainAmount * 0.85) * (0.28 + 0.52 * duskMix))
      : 0.0;
    const sunbeamMix = params.sunbeamMix !== undefined ? Number(params.sunbeamMix) : autoSunbeams;

    const autoMist = activeQ > 0
      ? Math.max(0, (0.14 * (1.0 - nightMix) + 0.24 * duskMix + 0.28 * rainAmount) * (1.0 - indoorMix))
      : 0.0;
    const mistMix = params.mistMix !== undefined ? Number(params.mistMix) : autoMist;

    // Bind caller-provided scene textures if passed (otherwise keep caller's units 0/1/2)
    if (params.interactTex) {
      gl.activeTexture(gl.TEXTURE0);
      gl.bindTexture(gl.TEXTURE_2D, params.interactTex);
    }
    if (params.entityTex) {
      gl.activeTexture(gl.TEXTURE1);
      gl.bindTexture(gl.TEXTURE_2D, params.entityTex);
    }
    if (params.homesteadTex) {
      gl.activeTexture(gl.TEXTURE2);
      gl.bindTexture(gl.TEXTURE_2D, params.homesteadTex);
    }

    // Pack tree canopies
    const canopies = Array.isArray(params.treeCanopies) ? params.treeCanopies : null;
    const canopyCount = (canopies && activeQ > 0) ? Math.min(HD2D_MAX_CANOPIES, canopies.length) : 0;
    for (let i = 0; i < canopyCount; i++) {
      const c = canopies[i];
      const o = i * 4;
      canopyData[o]     = Number(c.x || 0);
      canopyData[o + 1] = Number(c.y || 0);
      canopyData[o + 2] = Number(c.rx || c.radius || 38);
      canopyData[o + 3] = Number(c.ry || (c.radius ? c.radius * 0.62 : 24));
    }

    // Pack dynamic point lights
    const lights = Array.isArray(params.pointLights) ? params.pointLights : null;
    const lightCount = lights ? Math.min(HD2D_MAX_POINT_LIGHTS, lights.length) : 0;
    for (let i = 0; i < lightCount; i++) {
      const l = lights[i];
      const o = i * 4;
      lightPosData[o]     = Number(l.x || 0);
      lightPosData[o + 1] = Number(l.y || 0);
      lightPosData[o + 2] = Number(l.radius || 84);
      lightPosData[o + 3] = l.flickerSeed !== undefined ? Number(l.flickerSeed) : 0.0;
      const col = l.color || [1.0, 0.68, 0.30];
      lightColData[o]     = Number(col[0] !== undefined ? col[0] : 1.0);
      lightColData[o + 1] = Number(col[1] !== undefined ? col[1] : 0.68);
      lightColData[o + 2] = Number(col[2] !== undefined ? col[2] : 0.30);
      lightColData[o + 3] = l.intensity !== undefined ? Number(l.intensity) : 1.0;
    }

    gl.bindVertexArray(vao);

    // -------------------------------------------------------------------------
    // PASS 1: Render Meadow + Paths + Water + Entities + Lights -> sceneRT
    // -------------------------------------------------------------------------
    gl.bindFramebuffer(gl.FRAMEBUFFER, sceneRT.fbo);
    gl.viewport(0, 0, curW, curH);
    gl.useProgram(sceneProg);

    gl.uniform2f(uScene.uRes, curW, curH);
    gl.uniform2f(uScene.uCamPix, camPixX, camPixY);
    gl.uniform1f(uScene.uTime, time);
    gl.uniform1f(uScene.uGrassDensity, grassDensity);
    gl.uniform1f(uScene.uFlowerDensity, flowerDensity);
    gl.uniform1f(uScene.uWindStrength, windStrength);
    gl.uniform1f(uScene.uWindPeriod, windPeriod);
    gl.uniform1f(uScene.uCloudShadow, cloudShadow);
    gl.uniform1f(uScene.uRainAmount, rainAmount);
    gl.uniform1f(uScene.uDuskMix, duskMix);
    gl.uniform1f(uScene.uNightMix, nightMix);
    gl.uniform1f(uScene.uIndoorMix, indoorMix);
    gl.uniform1f(uScene.uTransitionFade, transitionFade);
    gl.uniform1i(uScene.uSkipFinalGrade, 1);
    gl.uniform1f(uScene.uSunbeamMix, sunbeamMix);
    gl.uniform1f(uScene.uMistMix, mistMix);
    gl.uniform1f(uScene.uRainbowMix, rainbowMix);

    gl.uniform1i(uScene.uCanopyCount, canopyCount);
    if (canopyCount > 0) {
      gl.uniform4fv(uScene.uTreeCanopies, canopyData);
    }
    gl.uniform1i(uScene.uPointLightCount, lightCount);
    if (lightCount > 0) {
      gl.uniform4fv(uScene.uPointLights, lightPosData);
      gl.uniform4fv(uScene.uPointLightColors, lightColData);
    }

    gl.drawArrays(gl.TRIANGLES, 0, 3);

    // -------------------------------------------------------------------------
    // OPTIONAL QUARTER-RES WARM BLOOM PRE-PASS (activeQ >= 1)
    // -------------------------------------------------------------------------
    let hasBloomTex = 0;
    if (activeQ >= 1 && bloomA && bloomB) {
      hasBloomTex = 1;

      // Extract warm emissive pixels into bloomA
      gl.bindFramebuffer(gl.FRAMEBUFFER, bloomA.fbo);
      gl.viewport(0, 0, bloomA.width, bloomA.height);
      gl.activeTexture(gl.TEXTURE3);
      gl.bindTexture(gl.TEXTURE_2D, sceneRT.tex);
      gl.useProgram(bloomExtractProg);
      gl.uniform2f(uExtract.uSceneRes, curW, curH);
      gl.uniform1f(uExtract.uDuskMix, duskMix);
      gl.uniform1f(uExtract.uNightMix, nightMix);
      gl.uniform1f(uExtract.uIndoorMix, indoorMix);
      gl.drawArrays(gl.TRIANGLES, 0, 3);

      // Horizontal blur: bloomA -> bloomB
      gl.bindFramebuffer(gl.FRAMEBUFFER, bloomB.fbo);
      gl.activeTexture(gl.TEXTURE4);
      gl.bindTexture(gl.TEXTURE_2D, bloomA.tex);
      gl.useProgram(bloomBlurProg);
      gl.uniform2f(uBlur.uTexelStep, 1.0 / bloomA.width, 0.0);
      gl.drawArrays(gl.TRIANGLES, 0, 3);

      // Vertical blur: bloomB -> bloomA
      gl.bindFramebuffer(gl.FRAMEBUFFER, bloomA.fbo);
      gl.activeTexture(gl.TEXTURE4);
      gl.bindTexture(gl.TEXTURE_2D, bloomB.tex);
      gl.uniform2f(uBlur.uTexelStep, 0.0, 1.0 / bloomA.height);
      gl.drawArrays(gl.TRIANGLES, 0, 3);

      // Second wide pass in HIGH quality for lush, silky warm halo
      if (activeQ >= 2) {
        gl.bindFramebuffer(gl.FRAMEBUFFER, bloomB.fbo);
        gl.activeTexture(gl.TEXTURE4);
        gl.bindTexture(gl.TEXTURE_2D, bloomA.tex);
        gl.uniform2f(uBlur.uTexelStep, 1.65 / bloomA.width, 0.0);
        gl.drawArrays(gl.TRIANGLES, 0, 3);

        gl.bindFramebuffer(gl.FRAMEBUFFER, bloomA.fbo);
        gl.activeTexture(gl.TEXTURE4);
        gl.bindTexture(gl.TEXTURE_2D, bloomB.tex);
        gl.uniform2f(uBlur.uTexelStep, 0.0, 1.65 / bloomA.height);
        gl.drawArrays(gl.TRIANGLES, 0, 3);
      }
    }

    // -------------------------------------------------------------------------
    // PASS 2: HD-2D Post-Process Composite -> Default Screen Framebuffer
    // -------------------------------------------------------------------------
    gl.bindFramebuffer(gl.FRAMEBUFFER, null);
    gl.viewport(0, 0, curW, curH);

    gl.activeTexture(gl.TEXTURE3);
    gl.bindTexture(gl.TEXTURE_2D, sceneRT.tex);
    if (hasBloomTex) {
      gl.activeTexture(gl.TEXTURE4);
      gl.bindTexture(gl.TEXTURE_2D, bloomA.tex);
    }

    gl.useProgram(postProg);
    gl.uniform1i(uPost.uHasBloomTex, hasBloomTex);
    gl.uniform2f(uPost.uRes, curW, curH);
    gl.uniform2f(uPost.uCamPix, camPixX, camPixY);
    gl.uniform1f(uPost.uTime, time);
    gl.uniform1f(uPost.uWindStrength, windStrength);
    gl.uniform1f(uPost.uRainAmount, rainAmount);
    gl.uniform1f(uPost.uDuskMix, duskMix);
    gl.uniform1f(uPost.uNightMix, nightMix);
    gl.uniform1f(uPost.uIndoorMix, indoorMix);
    gl.uniform1f(uPost.uTransitionFade, transitionFade);
    gl.uniform1i(uPost.uHd2dQuality, activeQ);
    gl.uniform1f(uPost.uFocusScreenY, focusScreenY);
    gl.uniform1f(uPost.uFocusModeMix, focusModeMix);

    gl.drawArrays(gl.TRIANGLES, 0, 3);

    // Unbind internal FBO textures cleanly & restore TEXTURE0
    gl.activeTexture(gl.TEXTURE4);
    gl.bindTexture(gl.TEXTURE_2D, null);
    gl.activeTexture(gl.TEXTURE3);
    gl.bindTexture(gl.TEXTURE_2D, null);
    gl.activeTexture(gl.TEXTURE0);
  }

  function dispose() {
    if (disposed) return;
    disposed = true;
    releaseTargets();
    gl.deleteProgram(sceneProg);
    gl.deleteProgram(bloomExtractProg);
    gl.deleteProgram(bloomBlurProg);
    gl.deleteProgram(postProg);
    gl.deleteVertexArray(vao);
  }

  return {
    resize,
    setQuality,
    getQuality,
    render,
    dispose,
    isReady: () => !disposed && Boolean(sceneProg && postProg && bloomExtractProg && bloomBlurProg),
    programs: {
      scene: sceneProg,
      bloomExtract: bloomExtractProg,
      bloomBlur: bloomBlurProg,
      post: postProg
    }
  };
}

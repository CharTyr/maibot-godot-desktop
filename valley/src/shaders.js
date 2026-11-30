// WebGL2 GLSL ES 3.00 全屏三角形顶点着色器与程序化草海/石板/雨涟漪/暖光片元着色器
export const VERT_SRC = `#version 300 es
      precision highp float;
      void main() {
        vec2 p = vec2((gl_VertexID << 1) & 2, gl_VertexID & 2);
        gl_Position = vec4(p * 2.0 - 1.0, 0.0, 1.0);
      }`;

      export const FRAG_SRC = `#version 300 es
      precision highp float;
      precision highp int;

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

      uniform sampler2D uInteractTex;  // 256x256 toroidal interaction field
      uniform sampler2D uEntityTex;    // Sprite & depth-encoded alpha buffer
      uniform sampler2D uHomesteadTex; // 128x128 homestead tile & light/breeze map

      out vec4 fragColor;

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
        vec2 f = fract(p);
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
        vec2 f = fract(gf);
        vec2 s00 = vec2(fetchTileRaw(g0).ba) / 255.0;
        vec2 s10 = vec2(fetchTileRaw(g0 + ivec2(1, 0)).ba) / 255.0;
        vec2 s01 = vec2(fetchTileRaw(g0 + ivec2(0, 1)).ba) / 255.0;
        vec2 s11 = vec2(fetchTileRaw(g0 + ivec2(1, 1)).ba) / 255.0;
        return mix(mix(s00, s10, f.x), mix(s01, s11, f.x), f.y);
      }

      // Check organic rounded tile coverage so paths seamlessly connect without sharp corners
      bool isInsideTileSurface(vec2 worldPos, out int surfType) {
        vec2 gp = (worldPos + 1536.0) / 24.0;
        ivec2 tc = ivec2(floor(gp));
        int myType = fetchTileRaw(tc).r;
        surfType = myType;
        if (myType == 0) return false;

        vec2 u = fract(gp) * 24.0 - 12.0; // -12..+12
        int tL = fetchTileRaw(tc + ivec2(-1, 0)).r;
        int tR = fetchTileRaw(tc + ivec2( 1, 0)).r;
        int tU = fetchTileRaw(tc + ivec2( 0,-1)).r;
        int tD = fetchTileRaw(tc + ivec2( 0, 1)).r;

        float jitter = (hash21(floor(worldPos * 0.5)) - 0.5) * 1.1;
        float limL = (tL == myType) ? 12.5 : (10.2 + jitter);
        float limR = (tR == myType) ? 12.5 : (10.2 - jitter);
        float limU = (tU == myType) ? 12.5 : (10.2 + jitter * 0.8);
        float limD = (tD == myType) ? 12.5 : (10.2 - jitter * 0.8);

        if (u.x < -limL || u.x > limR || u.y < -limU || u.y > limD) return false;

        // Soften exposed outer 90-degree corners
        if (tL != myType && tU != myType && length(max(vec2(-u.x - 7.5, -u.y - 7.5), 0.0)) > 3.2) return false;
        if (tR != myType && tU != myType && length(max(vec2( u.x - 7.5, -u.y - 7.5), 0.0)) > 3.2) return false;
        if (tL != myType && tD != myType && length(max(vec2(-u.x - 7.5,  u.y - 7.5), 0.0)) > 3.2) return false;
        if (tR != myType && tD != myType && length(max(vec2( u.x - 7.5,  u.y - 7.5), 0.0)) > 3.2) return false;

        return true;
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
      vec3 shadeCobblestone(vec2 wp, float rain) {
        float row = floor(wp.y / 4.0);
        float stagger = mod(row, 2.0) * 2.5;
        vec2 cell = vec2(floor((wp.x + stagger) / 5.0), row);
        vec2 local = vec2(mod(wp.x + stagger, 5.0) - 2.5, mod(wp.y, 4.0) - 2.0);
        float seed = hash21(cell + 17.3);
        vec2 q = abs(local) - vec2(1.75, 1.25);
        float edgeD = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0);

        vec3 mortar = mix(vec3(0.22, 0.23, 0.19), vec3(0.16, 0.20, 0.22), rain * 0.7);
        if (edgeD > 0.18) {
          return mortar;
        }
        vec3 warmStone = mix(vec3(0.49, 0.44, 0.39), vec3(0.61, 0.55, 0.48), seed);
        vec3 slateStone = vec3(0.45, 0.49, 0.50);
        vec3 stone = mix(warmStone, slateStone, smoothstep(0.48, 0.82, seed));
        float crown = (local.y < -0.3 || local.x < -0.5) ? 1.09 : 0.93;
        stone *= crown;
        // Rain sheen on worn crowns
        if (rain > 0.02 && crown > 1.0) {
          stone = mix(stone, stone * 0.88 + vec3(0.12, 0.15, 0.18), rain * 0.65);
        }
        return stone;
      }

      // Procedural oiled oak planks adapted from construction/lib/04_tongue_and_groove_boards.glsl
      vec3 shadeWoodPlank(vec2 wp, float rain) {
        float boardRow = floor(wp.y / 4.0);
        float jointShift = mod(boardRow, 2.0) * 6.0;
        float boardCol = floor((wp.x + jointShift) / 12.0);
        float ly = mod(wp.y, 4.0);
        float lx = mod(wp.x + jointShift, 12.0);
        float seed = hash21(vec2(boardCol, boardRow) + 53.1);

        // Groove seam
        if (ly < 0.75 || lx < 0.75) {
          return vec3(0.27, 0.18, 0.11);
        }
        vec3 lightOak = vec3(0.69, 0.50, 0.31);
        vec3 lateOak  = vec3(0.54, 0.37, 0.21);
        float fibre = vnoise(vec2(wp.x * 0.35 + seed * 9.0, wp.y * 1.6));
        vec3 wood = mix(lateOak, lightOak, clamp(0.35 + 0.55 * seed + (fibre - 0.5) * 0.35, 0.0, 1.0));
        if (ly < 1.6) wood *= 1.07; // top bevel highlight
        // Tiny nail heads near plank ends
        if ((lx > 1.4 && lx < 2.3) && (ly > 1.8 && ly < 2.8)) {
          wood *= 0.68;
        }
        wood *= mix(1.0, 0.86, rain * 0.6);
        return wood;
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

      void main() {
        ivec2 maxPix = ivec2(max(1, int(uRes.x)) - 1, max(1, int(uRes.y)) - 1);
        ivec2 fragPix = clamp(ivec2(gl_FragCoord.xy), ivec2(0), maxPix);
        ivec2 sp = ivec2(fragPix.x, maxPix.y - fragPix.y);
        vec2 wp = vec2(sp) + uCamPix;

        // 1. Decode Entity & Contact Shadow buffer
        vec4 ent = texelFetch(uEntityTex, fragPix, 0);

        // Cozy Stardew Indoor Scene Bypass (skips outdoor grass raycast at 60 FPS)
        if (uIndoorMix > 0.5) {
          vec3 inCol = ent.a > 0.01 ? ent.rgb : vec3(0.090, 0.068, 0.058);
          vec2 inUV = vec2(sp) / uRes;
          float inVig = smoothstep(1.06, 0.24, length((inUV - 0.5) * vec2(1.04, 1.12)));
          inCol *= mix(0.82, 1.02, inVig);
          inCol = mix(inCol, vec3(0.07, 0.05, 0.04), clamp(uTransitionFade, 0.0, 1.0));
          fragColor = vec4(clamp(inCol, 0.0, 1.0), 1.0);
          return;
        }
        bool isVfxTop = ent.a > 0.96;
        bool hasSprite = ent.a >= 0.45 && !isVfxTop;
        float shadowAmt = (ent.a > 0.08 && ent.a < 0.40) ? smoothstep(0.08, 0.28, ent.a) : 0.0;
        float entityFootWorldY = uCamPix.y + ((clamp(ent.a, 0.48, 0.94) - 0.48) / 0.46) * uRes.y;

        // 2. Homestead Surface & Base Meadow Turf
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
        bool onConstructed = isInsideTileSurface(wp, hereSurf);
        if (onConstructed) {
          if (hereSurf == 1) {
            baseTurf = shadeCobblestone(wp, uRainAmount);
          } else if (hereSurf == 2) {
            baseTurf = shadeWoodPlank(wp, uRainAmount);
          } else if (hereSurf == 3) {
            // Tilled garden flowerbed soil
            float furrow = 0.94 + 0.08 * sin(wp.y * 2.1);
            baseTurf = mix(vec3(0.28, 0.20, 0.14), vec3(0.35, 0.26, 0.18), microGrain) * furrow;
            baseTurf *= mix(1.0, 0.78, uRainAmount * 0.7);
          }
        } else {
          vec2 pebbleCell = floor(wp / vec2(2.0, 1.0));
          float pHash = hash21(pebbleCell + 71.3);
          if (pHash > 0.9915 && macroPatch < 0.56) {
            baseTurf = (pHash > 0.996) ? vec3(0.510, 0.486, 0.396) : vec3(0.396, 0.420, 0.318);
          } else if (microGrain > 0.965) {
            baseTurf *= 0.91;
          }
        }

        float ripple = sampleRainRipples(wp);
        if (ripple > 0.01) {
          baseTurf += vec3(0.14, 0.18, 0.21) * ripple * (onConstructed ? 0.95 : 0.52);
        }

        baseTurf *= (1.0 - shadowAmt * 0.42);

        // 3. Zero-Polygon Cell-Grid Pixel Grass & Wildflower Raycast (Back-to-Front Y-Sort)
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
            bool rootOnSurf = isInsideTileSurface(root, rootSurf);
            float pathBorderFactor = 1.0;
            float pathOutwardPush = 0.0;

            if (rootOnSurf && (rootSurf == 1 || rootSurf == 2)) {
              // Check if root is deep inside path vs hugging the edge (Animal Crossing border grass)
              int sL = 0, sR = 0, sU = 0, sD = 0;
              bool inL = isInsideTileSurface(root + vec2(-3.2, 0.0), sL);
              bool inR = isInsideTileSurface(root + vec2( 3.2, 0.0), sR);
              bool inU = isInsideTileSurface(root + vec2(0.0, -3.2), sU);
              bool inD = isInsideTileSurface(root + vec2(0.0,  3.2), sD);
              if (inL && inR && inU && inD) {
                continue; // Cleanly flatten interior of cobblestone / wood path
              }
              pathBorderFactor = 0.62;
              pathOutwardPush = (!inL ? -2.2 : 0.0) + (!inR ? 2.2 : 0.0);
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
                  bCol *= (1.0 - shadowAmt * 0.36 * (1.0 - hFrac * 0.5));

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

        // 4. Composite Isometric Depth Layers
        vec3 col = behindCol;
        if (hasSprite) {
          col = mix(ent.rgb, frontGrass.rgb, frontGrass.a);
        }
        if (isVfxTop) {
          col = ent.rgb;
        }

        // 5. Drifting Cumulus Cloud Shadows
        if (uCloudShadow > 0.005) {
          vec2 cloudUV = (wp + vec2(-uTime * 16.0, -uTime * 7.5)) * 0.0038;
          float cloudVal = fbm(cloudUV);
          float cloudMask = smoothstep(0.44, 0.68, cloudVal) * uCloudShadow;
          vec3 shadowed = col * vec3(0.64, 0.70, 0.78);
          col = mix(col, shadowed, cloudMask * (isVfxTop ? 0.25 : 1.0));
        }

        // 6. Slash Gust Ring Highlight
        vec4 hereInter = sampleInteraction(wp);
        if (hereInter.w > 0.02 && !hasSprite && !isVfxTop) {
          col += vec3(0.14, 0.18, 0.11) * hereInter.w;
        }

        // 7. Continuous Time-of-Day Atmosphere + Campfire Warm Radiance (17_embedded_lantern)
        if (!isVfxTop) {
          if (uDuskMix > 0.005) {
            vec3 duskCol = col * vec3(1.15, 0.95, 0.76);
            duskCol = pow(max(duskCol, vec3(0.0)), vec3(0.95, 1.0, 1.06));
            col = mix(col, duskCol, uDuskMix);
          }
          if (uNightMix > 0.005) {
            float lum = dot(col, vec3(0.299, 0.587, 0.114));
            vec3 nightCol = mix(col * vec3(0.33, 0.45, 0.68), vec3(lum) * vec3(0.27, 0.41, 0.62), 0.34);
            // Campfire & tent lantern warm light pushes back night darkness
            float localProtected = clamp(warmField * 1.25, 0.0, 0.88);
            col = mix(col, nightCol, uNightMix * (1.0 - localProtected));
          }
          if (uRainAmount > 0.01) {
            col = mix(col, col * vec3(0.84, 0.91, 0.98), uRainAmount * 0.42);
          }
        }

        // Inverse-square warm ember glow tint on grass tips, cobblestones, and sprites
        if (warmField > 0.008 && !isVfxTop) {
          float flicker = 0.91 + 0.09 * sin(uTime * 10.5 + wp.x * 0.07) * cos(uTime * 7.1 + wp.y * 0.08);
          float glowAmp = warmField * flicker * (0.28 + 0.62 * max(uNightMix, uDuskMix * 0.65));
          col += vec3(0.96, 0.53, 0.18) * glowAmp * 0.44;
        }

        vec2 normUV = vec2(sp) / uRes;
        float vig = smoothstep(0.96, 0.26, length((normUV - 0.5) * vec2(1.05, 1.15)));
        col *= mix(0.84, 1.03, vig);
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

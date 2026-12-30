import { describe, expect, it } from "vitest";
import {
  CAFE_DOOR_OUTDOOR_POS,
  CAFE_EARSHOT_RADIUS_M,
  CAFE_EARSHOT_RADIUS_SQ,
  CAFE_MAX_X,
  CAFE_MAX_Z,
  CAFE_MIN_X,
  CAFE_MIN_Z,
  DEFAULT_CAFE_SPAWN,
  DEFAULT_HARBOR_SPAWN,
  EARSHOT_RADIUS_SQ,
  EARSHOT_RADIUS_TILES,
  HARBOR_NO_PLACE_ZONES,
  STAGE_SEAT_UID_RE,
  checkDropTileAllowed,
  checkFurniturePlacementBounds,
  findBlockingNoPlaceZone,
  isValidCafePos,
  isValidGridPos,
  isValidSeatForZone,
  isValidZonePos,
} from "../../src/harbor_map_bounds";
import {
  DEFAULT_HARBOR_AUTO_SOFT_CAP,
  DEFAULT_HARBOR_HARD_CAP,
  normalizeHarborZone,
  resolveHarborCaps,
} from "../../src/protocol";

describe("Phase 5 & 6 Harbor zones, caps, dual bounds, 48 stage seats & 16 no-place rectangles", () => {
  it("normalizes canonical HarborZone values strictly", () => {
    expect(normalizeHarborZone("outdoors")).toBe("outdoors");
    expect(normalizeHarborZone("cafe")).toBe("cafe");

    for (const invalid of [
      "",
      "OUTDOORS",
      "Cafe",
      "indoor",
      "indoors",
      " cafe",
      "cafe ",
      null,
      undefined,
      0,
      1,
      true,
      {},
      [],
    ]) {
      expect(normalizeHarborZone(invalid)).toBeNull();
    }
  });

  it("exports exact outdoor & cafe coordinate bounds and spatial earshot constants", () => {
    expect(DEFAULT_HARBOR_SPAWN).toEqual({ cx: 56, cz: 73 });
    expect(EARSHOT_RADIUS_TILES).toBe(14.0);
    expect(EARSHOT_RADIUS_SQ).toBe(196.0);

    expect(CAFE_MIN_X).toBe(-14.5);
    expect(CAFE_MAX_X).toBe(14.5);
    expect(CAFE_MIN_Z).toBe(-11.5);
    expect(CAFE_MAX_Z).toBe(11.5);
    expect(DEFAULT_CAFE_SPAWN).toEqual({ cx: 0.0, cz: 8.6 });
    expect(CAFE_DOOR_OUTDOOR_POS).toEqual({ cx: 56.0, cz: 55.2 });
    expect(CAFE_EARSHOT_RADIUS_M).toBe(7.2);
    expect(CAFE_EARSHOT_RADIUS_SQ).toBeCloseTo(51.84, 6);
  });

  it("validates dual coordinate bounds for outdoors and cafe zones", () => {
    // Cafe bounds inclusive: [-14.5, 14.5] x [-11.5, 11.5]
    expect(isValidCafePos(0, 8.6)).toBe(true);
    expect(isValidCafePos(-14.5, -11.5)).toBe(true);
    expect(isValidCafePos(14.5, 11.5)).toBe(true);
    expect(isValidCafePos(-13.0, 10.0)).toBe(true);
    expect(isValidCafePos(-14.51, 0)).toBe(false);
    expect(isValidCafePos(14.51, 0)).toBe(false);
    expect(isValidCafePos(0, -11.51)).toBe(false);
    expect(isValidCafePos(0, 11.51)).toBe(false);
    expect(isValidCafePos(56, 73)).toBe(false);
    expect(isValidCafePos(Number.NaN, 0)).toBe(false);
    expect(isValidCafePos(0, Number.POSITIVE_INFINITY)).toBe(false);

    // Outdoor grid bounds inclusive: [0, 111] x [0, 95]
    expect(isValidGridPos(56, 73)).toBe(true);
    expect(isValidGridPos(56.0, 55.2)).toBe(true);
    expect(isValidGridPos(-0.1, 10)).toBe(false);
    expect(isValidGridPos(111.1, 10)).toBe(false);

    // Zone dispatcher
    expect(isValidZonePos("cafe", -7.0, 0.5)).toBe(true);
    expect(isValidZonePos("cafe", 56, 55.2)).toBe(false);
    expect(isValidZonePos("outdoors", 56, 55.2)).toBe(true);
    expect(isValidZonePos("outdoors", -7.0, 0.5)).toBe(false);
  });

  it("enforces strict seat_uid zone prefixes and max length", () => {
    expect(isValidSeatForZone("outdoors", "")).toBe(true);
    expect(isValidSeatForZone("cafe", "")).toBe(true);

    // Cafe seats must start with "cafe:" (with non-empty suffix, <= 48 chars)
    expect(isValidSeatForZone("cafe", "cafe:cf_stool1:0")).toBe(true);
    expect(isValidSeatForZone("cafe", "cafe:cf_sofa_e:1")).toBe(true);
    expect(isValidSeatForZone("cafe", "cafe:")).toBe(false);
    expect(isValidSeatForZone("cafe", `cafe:${"a".repeat(43)}`)).toBe(true); // 48 chars
    expect(isValidSeatForZone("cafe", `cafe:${"a".repeat(44)}`)).toBe(false); // 49 chars
    expect(isValidSeatForZone("cafe", "furn:f_123456:0")).toBe(false);
    expect(isValidSeatForZone("cafe", "bench:plaza:0")).toBe(false);

    // Outdoor seats must NOT start with "cafe:"
    expect(isValidSeatForZone("outdoors", "furn:f_123456:0")).toBe(true);
    expect(isValidSeatForZone("outdoors", "bench:plaza:0")).toBe(true);
    expect(isValidSeatForZone("outdoors", "hb_0123456789abcdef")).toBe(true);
    expect(isValidSeatForZone("outdoors", "cafe:cf_stool1:0")).toBe(false);
    expect(isValidSeatForZone("outdoors", "a".repeat(49))).toBe(false);
  });

  it("validates all 48 Phase 6 photo stage seats (stage:<w|e>:<0..2>:<0..7>) and rejects invalid or indoor stage seats", () => {
    let validCount = 0;
    for (const wing of ["w", "e"]) {
      for (let tier = 0; tier <= 2; tier++) {
        for (let slot = 0; slot <= 7; slot++) {
          const seatUid = `stage:${wing}:${tier}:${slot}`;
          expect(STAGE_SEAT_UID_RE.test(seatUid), seatUid).toBe(true);
          expect(isValidSeatForZone("outdoors", seatUid), `outdoors ${seatUid}`).toBe(true);
          expect(isValidSeatForZone("cafe", seatUid), `cafe rejects ${seatUid}`).toBe(false);
          validCount += 1;
        }
      }
    }
    expect(validCount).toBe(48);

    for (const invalidStageSeat of [
      "stage:",
      "stage:w",
      "stage:w:0",
      "stage:w:3:0",
      "stage:e:0:8",
      "stage:n:0:0",
      "stage:s:1:2",
      "stage:W:0:0",
      "stage:E:2:7",
      "stage:w:-1:0",
      "stage:w:0:-1",
      "stage:w:00:0",
      "stage:w:0:0:extra",
      "stage:w:0:0 ",
    ]) {
      expect(STAGE_SEAT_UID_RE.test(invalidStageSeat), invalidStageSeat).toBe(false);
      expect(isValidSeatForZone("outdoors", invalidStageSeat), `outdoors rejects ${invalidStageSeat}`).toBe(false);
      expect(isValidSeatForZone("cafe", invalidStageSeat), `cafe rejects ${invalidStageSeat}`).toBe(false);
    }
  });

  it("resolves HARBOR_HARD_CAP and HARBOR_AUTO_SOFT_CAP with clamping, auto-scaling, and safe fallbacks", () => {
    // Defaults
    expect(resolveHarborCaps()).toEqual({
      hardCap: DEFAULT_HARBOR_HARD_CAP,
      softCap: DEFAULT_HARBOR_AUTO_SOFT_CAP,
    });
    expect(resolveHarborCaps({})).toEqual({ hardCap: 24, softCap: 18 });
    expect(resolveHarborCaps({ HARBOR_HARD_CAP: "24", HARBOR_AUTO_SOFT_CAP: "18" })).toEqual({
      hardCap: 24,
      softCap: 18,
    });

    // Small & large custom hard caps auto-scale softCap when omitted
    expect(resolveHarborCaps({ HARBOR_HARD_CAP: "4" })).toEqual({ hardCap: 4, softCap: 3 });
    expect(resolveHarborCaps({ HARBOR_HARD_CAP: "60" })).toEqual({ hardCap: 60, softCap: 45 });
    expect(resolveHarborCaps({ HARBOR_HARD_CAP: "2" })).toEqual({ hardCap: 2, softCap: 2 });
    expect(resolveHarborCaps({ HARBOR_HARD_CAP: "99" })).toEqual({ hardCap: 99, softCap: 74 });

    // Explicit softCap honored and clamped to 1..hardCap
    expect(resolveHarborCaps({ HARBOR_HARD_CAP: "60", HARBOR_AUTO_SOFT_CAP: "50" })).toEqual({
      hardCap: 60,
      softCap: 50,
    });
    expect(resolveHarborCaps({ HARBOR_HARD_CAP: "4", HARBOR_AUTO_SOFT_CAP: "18" })).toEqual({
      hardCap: 4,
      softCap: 4,
    });
    expect(resolveHarborCaps({ HARBOR_HARD_CAP: "4", HARBOR_AUTO_SOFT_CAP: "0" })).toEqual({
      hardCap: 4,
      softCap: 1,
    });
    expect(resolveHarborCaps({ HARBOR_HARD_CAP: "4", HARBOR_AUTO_SOFT_CAP: "-10" })).toEqual({
      hardCap: 4,
      softCap: 1,
    });
    expect(resolveHarborCaps({ HARBOR_AUTO_SOFT_CAP: "30" })).toEqual({ hardCap: 24, softCap: 24 });

    // Out-of-range clamping (2..99)
    expect(resolveHarborCaps({ HARBOR_HARD_CAP: "1" })).toEqual({ hardCap: 2, softCap: 2 });
    expect(resolveHarborCaps({ HARBOR_HARD_CAP: "0" })).toEqual({ hardCap: 2, softCap: 2 });
    expect(resolveHarborCaps({ HARBOR_HARD_CAP: "-5" })).toEqual({ hardCap: 2, softCap: 2 });
    expect(resolveHarborCaps({ HARBOR_HARD_CAP: "100" })).toEqual({ hardCap: 99, softCap: 74 });
    expect(resolveHarborCaps({ HARBOR_HARD_CAP: "9999" })).toEqual({ hardCap: 99, softCap: 74 });

    // Invalid / non-integer values fall back cleanly
    for (const bad of ["", "   ", "abc", "NaN", "Infinity", "12.5", "24px"]) {
      expect(resolveHarborCaps({ HARBOR_HARD_CAP: bad })).toEqual({ hardCap: 24, softCap: 18 });
      expect(resolveHarborCaps({ HARBOR_HARD_CAP: "40", HARBOR_AUTO_SOFT_CAP: bad })).toEqual({
        hardCap: 40,
        softCap: 30,
      });
    }

    // Whitespace around valid integers is trimmed
    expect(resolveHarborCaps({ HARBOR_HARD_CAP: " 48 ", HARBOR_AUTO_SOFT_CAP: " 36 " })).toEqual({
      hardCap: 48,
      softCap: 36,
    });

    // Explicit "auto" (case-insensitive / whitespace) derives softCap from hardCap cleanly
    expect(resolveHarborCaps({ HARBOR_HARD_CAP: "24", HARBOR_AUTO_SOFT_CAP: "auto" })).toEqual({
      hardCap: 24,
      softCap: 18,
    });
    expect(resolveHarborCaps({ HARBOR_HARD_CAP: "60", HARBOR_AUTO_SOFT_CAP: "auto" })).toEqual({
      hardCap: 60,
      softCap: 45,
    });
    expect(resolveHarborCaps({ HARBOR_HARD_CAP: "99", HARBOR_AUTO_SOFT_CAP: " AUTO " })).toEqual({
      hardCap: 99,
      softCap: 74,
    });
    expect(resolveHarborCaps({ HARBOR_HARD_CAP: "60", HARBOR_AUTO_SOFT_CAP: "" })).toEqual({
      hardCap: 60,
      softCap: 45,
    });
  });

  it("keeps all 11 existing no-place zones, 4 Phase 5 architectural footprints, and appends the 16th harbor_photo_stage zone", () => {
    expect(HARBOR_NO_PLACE_ZONES).toHaveLength(16);

    const last5 = HARBOR_NO_PLACE_ZONES.slice(-5);
    expect(last5).toEqual([
      {
        name: "harbor_cafe_plaza",
        min_x: 51,
        max_x: 61,
        min_z: 48,
        max_z: 55,
        reason: "building",
      },
      {
        name: "harbor_port_arch",
        min_x: 51,
        max_x: 61,
        min_z: 67,
        max_z: 71,
        reason: "building",
      },
      {
        name: "harbor_hill_pavilion",
        min_x: 68,
        max_x: 73,
        min_z: 28,
        max_z: 33,
        reason: "building",
      },
      {
        name: "harbor_grand_lighthouse",
        min_x: 75,
        max_x: 78,
        min_z: 55,
        max_z: 58,
        reason: "building",
      },
      {
        name: "harbor_photo_stage",
        min_x: 50,
        max_x: 62,
        min_z: 55,
        max_z: 58,
        reason: "photo_stage",
      },
    ]);

    // Corners & interior of all 4 Phase 5 architectural rectangles + 16th harbor_photo_stage block both furn_place and item_drop
    const phase5And6BlockedSamples: Array<[number, number, string, string]> = [
      // harbor_cafe_plaza (51..61, 48..55)
      [51, 48, "harbor_cafe_plaza", "building"],
      [56, 52, "harbor_cafe_plaza", "building"],
      [61, 55, "harbor_cafe_plaza", "building"],
      // harbor_port_arch wings outside arrival_promenade (51..52 and 60..61, 67..71)
      [51, 67, "harbor_port_arch", "building"],
      [52, 69, "harbor_port_arch", "building"],
      [60, 70, "harbor_port_arch", "building"],
      [61, 71, "harbor_port_arch", "building"],
      // harbor_hill_pavilion (68..73, 28..33)
      [68, 28, "harbor_hill_pavilion", "building"],
      [70, 30, "harbor_hill_pavilion", "building"],
      [73, 33, "harbor_hill_pavilion", "building"],
      // harbor_grand_lighthouse (75..78, 55..58)
      [75, 55, "harbor_grand_lighthouse", "building"],
      [77, 56, "harbor_grand_lighthouse", "building"],
      [78, 58, "harbor_grand_lighthouse", "building"],
      // harbor_photo_stage (50..62, 55..58) west & east wings outside cafe_plaza / plaza_ns_artery
      [50, 55, "harbor_photo_stage", "photo_stage"],
      [50, 58, "harbor_photo_stage", "photo_stage"],
      [52, 56, "harbor_photo_stage", "photo_stage"],
      [53, 57, "harbor_photo_stage", "photo_stage"],
      [59, 56, "harbor_photo_stage", "photo_stage"],
      [61, 57, "harbor_photo_stage", "photo_stage"],
      [62, 55, "harbor_photo_stage", "photo_stage"],
      [62, 58, "harbor_photo_stage", "photo_stage"],
    ];

    for (const [gx, gz, expectedName, expectedReason] of phase5And6BlockedSamples) {
      const zone = findBlockingNoPlaceZone(gx, gz);
      expect(zone?.name, `blocking zone at (${gx},${gz})`).toBe(expectedName);
      expect(zone?.reason).toBe(expectedReason);

      const furnRes = checkFurniturePlacementBounds(gx, gz, 1, 1, 0);
      expect(furnRes.ok, `furn blocked at (${gx},${gz})`).toBe(false);
      if (!furnRes.ok) {
        expect(furnRes.code).toBe("no_place_zone");
        expect(furnRes.zone).toBe(expectedName);
      }

      const dropRes = checkDropTileAllowed(gx, gz);
      expect(dropRes.ok, `drop blocked at (${gx},${gz})`).toBe(false);
      if (!dropRes.ok) {
        expect(dropRes.code).toBe("no_place_zone");
        expect(dropRes.zone).toBe(expectedName);
      }
    }

    // Center of arrival_promenade (56, 69) still matches arrival_promenade first (existing order preserved)
    expect(findBlockingNoPlaceZone(56, 69)?.name).toBe("arrival_promenade");
    // Center aisle of stage (56, 56) still blocked (matched by earlier plaza_ns_artery)
    expect(findBlockingNoPlaceZone(56, 56)?.name).toBe("plaza_ns_artery");

    // Multi-tile footprint touching harbor_hill_pavilion or harbor_photo_stage edge is blocked
    const overlapCheck = checkFurniturePlacementBounds(67, 28, 2, 1, 0);
    expect(overlapCheck).toEqual({
      ok: false,
      code: "no_place_zone",
      zone: "harbor_hill_pavilion",
    });
    const stageOverlapCheck = checkFurniturePlacementBounds(49, 58, 2, 1, 0);
    expect(stageOverlapCheck).toEqual({
      ok: false,
      code: "no_place_zone",
      zone: "harbor_photo_stage",
    });

    // Adjacent open meadow/plaza-side tiles right outside each of the Phase 5 buildings & Phase 6 stage remain allowed
    const adjacentAllowed: Array<[number, number]> = [
      [50, 54], // north of harbor_photo_stage west edge / west of harbor_cafe_plaza
      [62, 54], // north of harbor_photo_stage east edge / east of harbor_cafe_plaza
      [49, 58], // west of harbor_photo_stage (south of arterial_nw_bridge, north of arterial_west)
      [63, 58], // east of harbor_photo_stage (south of arterial_ne_bridge, north of arterial_east)
      [50, 69], // west of harbor_port_arch
      [62, 69], // east of harbor_port_arch
      [67, 30], // west of harbor_hill_pavilion
      [70, 34], // south of harbor_hill_pavilion
      [74, 30], // east of harbor_hill_pavilion
      [74, 56], // west of harbor_grand_lighthouse
      [75, 60], // south of harbor_grand_lighthouse (SE headland quiet corner)
      [75, 54], // north of harbor_grand_lighthouse
    ];
    for (const [gx, gz] of adjacentAllowed) {
      expect(checkFurniturePlacementBounds(gx, gz, 1, 1, 0).ok, `allowed furn (${gx},${gz})`).toBe(
        true,
      );
      expect(checkDropTileAllowed(gx, gz).ok, `allowed drop (${gx},${gz})`).toBe(true);
    }

    // P2-1: Rounding-boundary consistency along harbor_photo_stage northwest edges
    expect(checkDropTileAllowed(49.996, 58.0)).toEqual({
      ok: false,
      code: "no_place_zone",
      zone: "harbor_photo_stage",
    });
    expect(checkDropTileAllowed(50.0, 54.996)).toEqual({
      ok: false,
      code: "no_place_zone",
      zone: "harbor_photo_stage",
    });
    // Coordinates that genuinely round outside the stage remain allowed
    expect(checkDropTileAllowed(49.994, 58.0)).toEqual({ ok: true });
    expect(checkDropTileAllowed(50.0, 54.994)).toEqual({ ok: true });
  });
});

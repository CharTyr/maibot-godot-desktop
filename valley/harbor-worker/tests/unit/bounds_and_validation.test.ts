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
  checkDropTileAllowed,
  checkFurniturePlacementBounds,
  findBlockingNoPlaceZone,
  isValidCafePos,
  isValidGridPos,
  isValidSeatForZone,
  isValidZonePos,
} from "../../src/harbor_map_bounds";
import { normalizeHarborZone } from "../../src/protocol";

describe("Phase 5 Harbor zones, dual coordinate bounds, seat validation & 15 no-place rectangles", () => {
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

  it("keeps all 11 existing no-place zones and appends all 4 Phase 5 architectural footprints", () => {
    expect(HARBOR_NO_PLACE_ZONES).toHaveLength(15);

    const last4 = HARBOR_NO_PLACE_ZONES.slice(-4);
    expect(last4).toEqual([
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
    ]);

    // Corners & interior of all 4 Phase 5 architectural rectangles block both furn_place and item_drop
    const phase5BlockedSamples: Array<[number, number, string]> = [
      // harbor_cafe_plaza (51..61, 48..55)
      [51, 48, "harbor_cafe_plaza"],
      [56, 52, "harbor_cafe_plaza"],
      [61, 55, "harbor_cafe_plaza"],
      // harbor_port_arch wings outside arrival_promenade (51..52 and 60..61, 67..71)
      [51, 67, "harbor_port_arch"],
      [52, 69, "harbor_port_arch"],
      [60, 70, "harbor_port_arch"],
      [61, 71, "harbor_port_arch"],
      // harbor_hill_pavilion (68..73, 28..33)
      [68, 28, "harbor_hill_pavilion"],
      [70, 30, "harbor_hill_pavilion"],
      [73, 33, "harbor_hill_pavilion"],
      // harbor_grand_lighthouse (75..78, 55..58)
      [75, 55, "harbor_grand_lighthouse"],
      [77, 56, "harbor_grand_lighthouse"],
      [78, 58, "harbor_grand_lighthouse"],
    ];

    for (const [gx, gz, expectedName] of phase5BlockedSamples) {
      const zone = findBlockingNoPlaceZone(gx, gz);
      expect(zone?.name, `blocking zone at (${gx},${gz})`).toBe(expectedName);
      expect(zone?.reason).toBe("building");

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

    // Multi-tile footprint touching harbor_hill_pavilion edge is blocked
    const overlapCheck = checkFurniturePlacementBounds(67, 28, 2, 1, 0);
    expect(overlapCheck).toEqual({
      ok: false,
      code: "no_place_zone",
      zone: "harbor_hill_pavilion",
    });

    // Adjacent open meadow/plaza-side tiles right outside each of the 4 new buildings remain allowed
    const adjacentAllowed: Array<[number, number]> = [
      [50, 54], // west of harbor_cafe_plaza (east of arterial_nw_bridge)
      [62, 54], // east of harbor_cafe_plaza (west of arterial_ne_bridge)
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
  });
});

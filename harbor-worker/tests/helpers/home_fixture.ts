import { sha256Hex } from "../../src/crypto";
import type { Frame } from "../../src/home_snapshot";

export async function homeFixture(put: (hash: string, body: string) => Promise<void>,
  opts: {
    cafe?: boolean; missing?: boolean; gridLength?: number; tableHash?: string;
    patterns?: Record<string, string>;
    outdoorExtra?: Frame;
    indoorItems?: Frame[];
    extraTables?: { zone: string; furn_uid: string; manifest_hash: string }[];
  } = {}) {
  async function blob(value: Frame, skip = false) {
    const body = JSON.stringify(value);
    const hash = await sha256Hex(new TextEncoder().encode(body));
    if (!skip) await put(hash, body);
    return hash;
  }
  async function section(bands: Frame[], extra: Frame = {}) {
    const parts: string[] = [];
    for (const [band, value] of bands.entries()) {
      const bytes = Buffer.from(JSON.stringify(opts.missing && band === 5 ? { absent: true } : value));
      for (let i = 0; i < bytes.length; i += 18000) {
        parts.push(await blob({ band, seq: i / 18000, data: bytes.subarray(i, i + 18000).toString("base64") },
          opts.missing && band === 5));
      }
    }
    return blob({ ...extra, parts });
  }
  const tables = [
    ...(opts.tableHash ? [{ zone: "home:main", furn_uid: "chess", manifest_hash: opts.tableHash }] : []),
    ...(opts.extraTables ?? []),
  ];
  const root = {
    v: 1, home_rooms: { main: { w: 10.4, d: 8 } }, cafe_shop: !!opts.cafe,
    doors: { home: { cx: 17, cz: 18 }, cabin: { cx: 55, cz: 52 } },
    terrain_chunk: await section([{ ground: [3, opts.gridLength ?? 10752], height: [1, 10752],
      path: [0, 10752], chamfer: [0, 10752], island_name: "南湾" }]),
    outdoor_world_chunk: await section([{}, {}, {
      board: { id: "board", cx: 30, cz: 45, def_id: "furn_bulletin_board", meta: { locked: true } },
      ...(opts.outdoorExtra ?? {}),
    }, {}, {}, {}]),
    interiors_and_shop_chunk: await section([{
      home: { rooms: { main: { items: opts.indoorItems ?? [{uid: "desk"}, {uid: "chess", host_uid: "desk"}] } } },
      cabin: { rooms: { furniture: ["furn_stool"], tools: ["tool_net"] },
        stock: { furn_stool: "cabin_1", tool_net: "cabin_2" }, prices: { furn_stool: 500, tool_net: 300 } },
    }], { bulletin: true, notes: [], tables }),
    assets: await section([{ patterns: opts.patterns ?? {}, people: {}, blueprints: {} }]),
  };
  return { root, hash: await blob(root) };
}

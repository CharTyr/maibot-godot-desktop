import {
  FP_ID_RE,
  HARBOR_UTC_OFFSET_SEC,
  HARBOR_WEATHER_SEED,
  type HarborZone,
  MAX_BLOB_BYTES,
  MAX_TABLE_BUNDLE_HASHES,
  SHA256_HEX_RE,
  TABLETOP_LICENSES,
  TABLETOP_PLAY_MODES,
  type TabletopLicense,
  type TabletopPlayMode,
  type TabletopPublicSummary,
  type TabletopSeatSummary,
  type TabletopSourceKind,
  type TabletopTableStatus,
  normalizeTabletopLicense,
  normalizeTabletopPlayMode,
} from "./protocol";

// ============================================================================
// Shared Tabletop Box Schema v1 Constants (100% aligned with Godot Worktree 1)
// ============================================================================

export const SCHEMA_VERSION = 1;
export const TABLETOP_SCHEMA_VERSION = SCHEMA_VERSION;
export const TABLETOP_MAX_BLOB_BYTES = MAX_BLOB_BYTES; // 24_576
export const MAX_BUNDLE_HASHES = MAX_TABLE_BUNDLE_HASHES; // 4
export const MAX_INSTANCES = 256;
export const MAX_GAMES_PER_BOX = 8;
export const MAX_STOPS = 64;
export const MAX_PIECE_TEMPLATES = 32;
export const MAX_CARD_TEMPLATES = 64;
export const MAX_DECK_CARDS = 120;
export const MAX_DICE_TEMPLATES = 12;
export const MAX_DIE_FACES = 24;
export const MAX_RULES_PER_GAME = 48;
export const MAX_CONDS_PER_RULE = 8;
export const MAX_ACTIONS_PER_RULE = 8;
export const MAX_VARS = 32;
export const MAX_PLAYERS = 8;
export const MAX_STEPS_PER_ACTION = 64;
export const MAX_ATTRIBUTION_CHAIN = 8;
export const MAX_ACTION_CACHE_ENTRIES = 64;
export const MAX_PUBLIC_LOG_ENTRIES = 64;
export const MAX_PRIVATE_NOTICES_PER_SEAT = 32;

export const LICENSES = TABLETOP_LICENSES;
export const PLAY_MODES = TABLETOP_PLAY_MODES;

export const RULES_MODE_OPS = [
  "move_piece",
  "use_skill",
  "play_card",
  "draw_card",
  "roll_dice",
  "submit_answer",
  "end_turn",
] as const;

export const FREE_MODE_OPS = [
  "free_move_piece",
  "free_spawn_piece",
  "free_remove_piece",
  "free_set_piece_attr",
  "free_draw_card",
  "free_play_card",
  "free_discard_card",
  "free_reveal_card",
  "free_shuffle_deck",
  "free_roll_dice",
  "free_toggle_stop_tag",
  "free_add_score",
  "free_set_var",
  "free_next_turn",
] as const;

export const TABLE_EVENTS = [
  "game_start",
  "turn_start",
  "turn_end",
  "piece_move",
  "piece_skill",
  "card_play",
  "card_draw",
  "dice_roll",
  "stop_enter",
  "stop_leave",
  "score_change",
  "var_change",
  "table_answer_submitted",
] as const;

export const WORLD_EVENTS = [
  "world_weather_changed",
  "world_time_phase",
  "world_tide_changed",
  "world_wind_changed",
  "world_actor_emote",
  "world_actor_action",
] as const;

export const CONDITION_OPS = [
  "turn_is",
  "phase_is",
  "var_cmp",
  "score_cmp",
  "piece_attr_cmp",
  "piece_at",
  "stop_has_tag",
  "hand_count_cmp",
  "card_has_tag",
  "dice_face_is",
  "dice_tag_has",
  "answer_equals",
  "world_weather_is",
  "world_time_is",
  "world_tide_is",
  "world_wind_cmp",
  "player_count_cmp",
  "and",
  "or",
  "not",
] as const;

export const ACTION_PRIMITIVES = [
  "move_piece",
  "spawn_piece",
  "remove_piece",
  "set_piece_attr",
  "add_piece_attr",
  "draw_card",
  "discard_card",
  "reveal_card",
  "shuffle_deck",
  "roll_dice",
  "add_stop_tag",
  "remove_stop_tag",
  "add_score",
  "set_var",
  "add_var",
  "set_dice_mod",
  "next_turn",
  "skip_next_turn",
  "set_phase",
  "emit_public_notice",
  "emit_private_notice",
  "declare_winner",
] as const;

export type RulesModeOp = (typeof RULES_MODE_OPS)[number];
export type FreeModeOp = (typeof FREE_MODE_OPS)[number];
export type TabletopActionOp = RulesModeOp | FreeModeOp;
export type TabletopTableEvent = (typeof TABLE_EVENTS)[number];
export type TabletopWorldEvent = (typeof WORLD_EVENTS)[number];
export type TabletopEventType = TabletopTableEvent | TabletopWorldEvent;
export type TabletopConditionOp = (typeof CONDITION_OPS)[number];
export type TabletopActionPrimitiveOp = (typeof ACTION_PRIMITIVES)[number];

const RULES_MODE_OP_SET = new Set<string>(RULES_MODE_OPS);
const FREE_MODE_OP_SET = new Set<string>(FREE_MODE_OPS);
const TABLE_EVENT_SET = new Set<string>(TABLE_EVENTS);
const WORLD_EVENT_SET = new Set<string>(WORLD_EVENTS);
const ALL_EVENT_SET = new Set<string>([...TABLE_EVENTS, ...WORLD_EVENTS]);
const CONDITION_OP_SET = new Set<string>(CONDITION_OPS);
const ACTION_PRIMITIVE_SET = new Set<string>(ACTION_PRIMITIVES);

const SAFE_ID_RE = /^[A-Za-z0-9_.:-]{1,64}$/;
const SAFE_TAG_RE = /^[A-Za-z0-9_.:-]{1,48}$/;

export function isWhitelistedWorldEvent(raw: unknown): raw is TabletopWorldEvent {
  return typeof raw === "string" && WORLD_EVENT_SET.has(raw);
}

// ============================================================================
// Schema Types
// ============================================================================

export type PrimitiveValue = number | string | boolean;

export type CmpOp =
  | "eq"
  | "=="
  | "neq"
  | "!="
  | "gt"
  | ">"
  | "gte"
  | ">="
  | "lt"
  | "<"
  | "lte"
  | "<=";

export interface TabletopAttributionEntry {
  author_fp: string;
  author_name: string;
  box_id?: string;
  box_version_hash?: string;
}

export interface TabletopStopDef {
  id: string;
  label: string;
  x: number;
  y: number;
  z: number;
  next: string[];
  tags: string[];
  capacity: number;
}

export interface TabletopPieceSkillDef {
  id: string;
  label: string;
  cost_attr?: string;
  cost_amount?: number;
  target_kind?: "none" | "self" | "stop" | "piece" | "seat";
}

export interface TabletopPieceTemplateDef {
  id: string;
  label: string;
  sketch_id?: string;
  attrs: Record<string, PrimitiveValue>;
  skills: TabletopPieceSkillDef[];
  tags: string[];
}

export interface TabletopCardTemplateDef {
  id: string;
  label: string;
  tags: string[];
  attrs: Record<string, PrimitiveValue>;
  text: string;
}

export interface TabletopDieFaceDef {
  id: string;
  label: string;
  value: number;
  weight: number;
  tags: string[];
}

export interface TabletopDieTemplateDef {
  id: string;
  label: string;
  faces: TabletopDieFaceDef[];
}

export interface TabletopInitialPieceDef {
  id?: string;
  template_id: string;
  owner_seat?: number | "shared" | "each_player";
  stop_id: string;
  attrs?: Record<string, PrimitiveValue>;
}

export interface TabletopInitialDeckDef {
  id: string;
  cards: string[];
  shuffle: boolean;
}

export interface TabletopCondition {
  op: TabletopConditionOp;
  seat?: number | string;
  phase?: string;
  var?: string;
  cmp?: CmpOp;
  value?: PrimitiveValue;
  piece?: string;
  attr?: string;
  stop_id?: string;
  stop?: string;
  tag?: string;
  card?: string;
  die_id?: string;
  face_id?: string;
  case_insensitive?: boolean;
  weather?: string;
  time_phase?: string;
  tide?: string;
  conds?: TabletopCondition[];
  cond?: TabletopCondition;
}

export interface TabletopRuleAction {
  op: TabletopActionPrimitiveOp;
  piece?: string;
  to_stop?: string;
  steps?: number | "last_dice_value";
  template_id?: string;
  stop?: string;
  owner?: number | string;
  piece_id?: string;
  attrs?: Record<string, PrimitiveValue>;
  attr?: string;
  value?: PrimitiveValue;
  delta?: number;
  seat?: number | string;
  deck_id?: string;
  count?: number;
  card_uid?: string;
  index?: number;
  visibility?: "public" | "seat";
  target_seat?: number | string;
  include_discard?: boolean;
  die_id?: string;
  tag?: string;
  var?: string;
  mod_id?: string;
  face_id?: string;
  clear?: boolean;
  duration_turns?: number;
  phase?: string;
  text?: string;
  code?: string;
  reason?: string;
}

export interface TabletopRuleDef {
  id: string;
  on: TabletopEventType;
  when?: TabletopCondition[];
  do: TabletopRuleAction[];
  filter?: {
    skill_id?: string;
    die_id?: string;
    var?: string;
    stop_id?: string;
    card_tag?: string;
    emote?: string;
    action?: string;
  };
}

export interface TabletopGameDef {
  id: string;
  title: string;
  min_players: number;
  max_players: number;
  default_play_mode: TabletopPlayMode;
  initial_phase: string;
  initial_hand_size: number;
  initial_hand_deck_id: string;
  reshuffle_discard_on_empty: boolean;
  allow_free_stop_move: boolean;
  allow_submit_answer: boolean;
  turn_strict_answer: boolean;
  play_to_discard: boolean;
  stops: TabletopStopDef[];
  piece_templates: TabletopPieceTemplateDef[];
  card_templates: TabletopCardTemplateDef[];
  dice_templates: TabletopDieTemplateDef[];
  initial_pieces: TabletopInitialPieceDef[];
  initial_decks: TabletopInitialDeckDef[];
  initial_vars: Record<string, PrimitiveValue>;
  rules: TabletopRuleDef[];
}

export interface TabletopBoxManifest {
  schema_version: 1;
  box_id: string;
  box_version_hash?: string;
  title: string;
  license: TabletopLicense;
  original_author_fp: string;
  original_author_name: string;
  attribution_chain: TabletopAttributionEntry[];
  appearance_bp_hash: string;
  sketch_bundle_hashes: string[];
  layout_bundle_hashes: string[];
  games: TabletopGameDef[];
}

// ============================================================================
// Runtime State & View Types
// ============================================================================

export interface TabletopCardInstance {
  card_uid: string;
  template_id: string;
  owner_seat_id: number | null;
  revealed: boolean;
  visible_to_seats: number[];
  stop_id: string;
}

export interface TabletopDeckState {
  id: string;
  draw_pile: TabletopCardInstance[];
  discard_pile: TabletopCardInstance[];
}

export interface TabletopPieceInstance {
  id: string;
  template_id: string;
  owner_seat_id: number | null;
  stop_id: string;
  x: number;
  y: number;
  z: number;
  attrs: Record<string, PrimitiveValue>;
}

export interface TabletopDiceMod {
  mod_id: string;
  die_id: string;
  face_id: string;
  delta: number;
  remaining_turns: number | null;
}

export interface TabletopSeatState {
  seat_id: number;
  fp_id: string;
  name: string;
  connected: boolean;
  in_grace: boolean;
  score: number;
  hand: TabletopCardInstance[];
  private_notices: TabletopPrivateNotice[];
  skip_next_turn: boolean;
  last_control_gen: number;
}

export interface TabletopSpectatorState {
  fp_id: string;
  name: string;
}

export interface TabletopPublicLogEntry {
  seq: number;
  rev: number;
  type: string;
  seat_id: number | null;
  code?: string;
  text?: string;
  data?: Record<string, PrimitiveValue>;
}

export interface TabletopPrivateNotice {
  seq: number;
  rev: number;
  code?: string;
  text: string;
}

export interface TabletopWorldSnapshot {
  weather: string;
  time_phase: string;
  tide: string;
  wind: number;
  last_emote?: { actor_fp: string; emote: string; at_ms: number };
  last_action?: { actor_fp: string; action: string; at_ms: number };
}

export interface TabletopLastDiceRoll {
  die_id: string;
  seat_id: number | null;
  face_id: string;
  label: string;
  value: number;
  tags: string[];
  rolled_at_rev: number;
}

export interface TabletopActionCacheEntry {
  cache_key: string;
  req_id: string;
  actor_fp: string;
  op: string;
  rev: number;
  result_summary?: Record<string, PrimitiveValue>;
}

export interface TabletopSessionState {
  table_id: string;
  host_fp: string;
  host_name: string;
  zone: HarborZone;
  source_kind: TabletopSourceKind;
  furn_uid: string;
  box_id: string;
  box_version_hash: string;
  manifest_hash: string;
  sketch_bundle_hashes: string[];
  layout_bundle_hashes: string[];
  title: string;
  license: TabletopLicense;
  original_author_fp: string;
  original_author_name: string;
  attribution_chain: TabletopAttributionEntry[];
  game: TabletopGameDef;
  play_mode: TabletopPlayMode;
  status: TabletopTableStatus;
  rev: number;
  round: number;
  phase: string;
  turn_seat_idx: number;
  max_players: number;
  winner_seat_id: number | null;
  winner_fp: string;
  win_reason: string;
  next_uid_seq: number;
  next_log_seq: number;
  seats: TabletopSeatState[];
  spectators: TabletopSpectatorState[];
  stop_tags: Record<string, string[]>;
  pieces: TabletopPieceInstance[];
  decks: Record<string, TabletopDeckState>;
  table_cards: TabletopCardInstance[];
  dice_mods: TabletopDiceMod[];
  last_dice: TabletopLastDiceRoll | null;
  vars: Record<string, PrimitiveValue>;
  world: TabletopWorldSnapshot;
  public_log: TabletopPublicLogEntry[];
  action_cache: TabletopActionCacheEntry[];
  updated_ms: number;
}

export interface EffectiveDieFaceEntry {
  id: string;
  label: string;
  value: number;
  base_weight: number;
  effective_weight: number;
  prob: number;
  tags: string[];
}

export interface EffectiveDieDistribution {
  die_id: string;
  label: string;
  total_weight: number;
  valid: boolean;
  faces: EffectiveDieFaceEntry[];
}

export interface PublicCardView {
  card_uid: string;
  template_id: string;
  label: string;
  tags: string[];
  attrs: Record<string, PrimitiveValue>;
  text: string;
  owner_seat_id: number | null;
  revealed: boolean;
  stop_id: string;
}

export interface HiddenTableCardView {
  card_uid: string;
  owner_seat_id: number | null;
  revealed: false;
  stop_id: string;
}

export interface PrivateCardView {
  card_uid: string;
  template_id: string;
  label: string;
  tags: string[];
  attrs: Record<string, PrimitiveValue>;
  text: string;
}

export interface TabletopLegalActionHint {
  op: TabletopActionOp;
  piece_ids?: string[];
  stop_ids?: string[];
  skill_ids?: string[];
  card_uids?: string[];
  deck_ids?: string[];
  die_ids?: string[];
}

export interface TabletopView {
  table_id: string;
  host_fp: string;
  host_name: string;
  zone: HarborZone;
  source_kind: TabletopSourceKind;
  furn_uid: string;
  box_id: string;
  box_version_hash: string;
  manifest_hash: string;
  sketch_bundle_hashes: string[];
  layout_bundle_hashes: string[];
  title: string;
  license: TabletopLicense;
  original_author_fp: string;
  original_author_name: string;
  attribution_chain: TabletopAttributionEntry[];
  game_id: string;
  game_title: string;
  play_mode: TabletopPlayMode;
  status: TabletopTableStatus;
  rev: number;
  round: number;
  phase: string;
  turn_seat_id: number | null;
  winner_seat_id: number | null;
  winner_fp: string;
  win_reason: string;
  max_players: number;
  min_players: number;
  viewer_role: "player" | "spectator" | "observer";
  my_seat_id: number | null;
  seats: Array<{
    seat_id: number;
    fp_id: string;
    name: string;
    connected: boolean;
    in_grace: boolean;
    score: number;
    hand_count: number;
    skip_next_turn: boolean;
  }>;
  spectator_count: number;
  spectators: TabletopSpectatorState[];
  stops: Array<{
    id: string;
    label: string;
    x: number;
    y: number;
    z: number;
    next: string[];
    tags: string[];
    capacity: number;
  }>;
  pieces: TabletopPieceInstance[];
  decks: Record<
    string,
    {
      draw_count: number;
      discard_count: number;
      discard_top: PublicCardView | null;
    }
  >;
  table_cards: Array<PublicCardView | HiddenTableCardView>;
  dice_odds: Record<string, EffectiveDieDistribution>;
  last_dice: TabletopLastDiceRoll | null;
  vars: Record<string, PrimitiveValue>;
  world: TabletopWorldSnapshot;
  public_log: TabletopPublicLogEntry[];
  my_hand: PrivateCardView[];
  private_notices: TabletopPrivateNotice[];
  legal_actions: TabletopLegalActionHint[];
  updated_ms: number;
}

// ============================================================================
// Deterministic RNG (Crypto Default + Injectable Float Stream for Golden Replay)
// ============================================================================

export interface TabletopRng {
  nextFloat(): number;
}

export function createTabletopRng(rngFloats?: readonly number[]): TabletopRng {
  let cursor = 0;
  return {
    nextFloat(): number {
      if (rngFloats && cursor < rngFloats.length) {
        const raw = rngFloats[cursor++]!;
        if (!Number.isFinite(raw)) {
          return 0;
        }
        if (raw <= 0) {
          return 0;
        }
        if (raw >= 1) {
          return 1 - Number.EPSILON;
        }
        return raw;
      }
      const buf = new Uint32Array(1);
      crypto.getRandomValues(buf);
      return (buf[0]! >>> 0) / 4_294_967_296;
    },
  };
}

/**
 * Fisher-Yates shuffle matching Godot Worktree 1 verbatim:
 *   for i = n - 1 down to 1:
 *     j = Math.floor(u * (i + 1))
 *     swap(arr[i], arr[j])
 */
export function fisherYatesShuffle<T>(arr: T[], rng: TabletopRng): T[] {
  for (let i = arr.length - 1; i >= 1; i--) {
    const u = rng.nextFloat();
    const j = Math.floor(u * (i + 1));
    const clampedJ = Math.max(0, Math.min(i, j));
    const tmp = arr[i]!;
    arr[i] = arr[clampedJ]!;
    arr[clampedJ] = tmp;
  }
  return arr;
}

// ============================================================================
// Effective Dice Weight Calculation & Sampling (Advisor Red Line #2)
// ============================================================================

export function computeEffectiveDiceDistribution(
  die: TabletopDieTemplateDef,
  mods: readonly TabletopDiceMod[],
): EffectiveDieDistribution {
  const effectiveWeights: number[] = [];
  let totalWeight = 0;

  for (const face of die.faces) {
    let modSum = 0;
    for (const m of mods) {
      if (m.die_id === die.id && m.face_id === face.id) {
        modSum += m.delta;
      }
    }
    const eff = Math.max(0, face.weight + modSum);
    effectiveWeights.push(eff);
    totalWeight += eff;
  }

  const valid = Number.isFinite(totalWeight) && totalWeight > 0;
  const faces: EffectiveDieFaceEntry[] = die.faces.map((face, idx) => {
    const eff = effectiveWeights[idx] ?? 0;
    const prob = valid ? eff / totalWeight : 0;
    return {
      id: face.id,
      label: face.label,
      value: face.value,
      base_weight: face.weight,
      effective_weight: eff,
      prob,
      tags: [...face.tags],
    };
  });

  return {
    die_id: die.id,
    label: die.label,
    total_weight: valid ? totalWeight : 0,
    valid,
    faces,
  };
}

export type DiceRollResult =
  | { ok: true; face: EffectiveDieFaceEntry; distribution: EffectiveDieDistribution }
  | { ok: false; error: "invalid_dice_zero_weight" };

/**
 * Samples a die face using the exact same effective weights as displayed odds:
 *   acc += effective_weight / total_weight; first u < acc;
 *   floating-point boundary falls back to last positive-weight face.
 */
export function sampleEffectiveDie(
  die: TabletopDieTemplateDef,
  mods: readonly TabletopDiceMod[],
  rng: TabletopRng,
): DiceRollResult {
  const dist = computeEffectiveDiceDistribution(die, mods);
  if (!dist.valid) {
    return { ok: false, error: "invalid_dice_zero_weight" };
  }

  let lastPositive: EffectiveDieFaceEntry | null = null;
  for (const entry of dist.faces) {
    if (entry.effective_weight > 0) {
      lastPositive = entry;
    }
  }
  if (!lastPositive) {
    return { ok: false, error: "invalid_dice_zero_weight" };
  }

  const u = rng.nextFloat();
  let acc = 0;
  let picked = lastPositive;
  for (const entry of dist.faces) {
    if (entry.effective_weight <= 0) {
      continue;
    }
    acc += entry.prob;
    if (u < acc) {
      picked = entry;
      break;
    }
  }

  return { ok: true, face: picked, distribution: dist };
}

// ============================================================================
// License & Attribution Helpers
// ============================================================================

export function canCopyTabletopBox(manifest: Pick<TabletopBoxManifest, "license">): boolean {
  return manifest.license === "allow_copy" || manifest.license === "allow_remix";
}

export function canRemixTabletopBox(manifest: Pick<TabletopBoxManifest, "license">): boolean {
  return manifest.license === "allow_remix";
}

export function buildDerivedAttributionChain(
  parent: Pick<
    TabletopBoxManifest,
    "box_id" | "box_version_hash" | "original_author_fp" | "original_author_name" | "attribution_chain"
  >,
  remixerFp: string,
  remixerName: string,
): TabletopAttributionEntry[] {
  const chain: TabletopAttributionEntry[] =
    parent.attribution_chain.length > 0
      ? parent.attribution_chain.map((e) => ({ ...e }))
      : [
          {
            author_fp: parent.original_author_fp,
            author_name: parent.original_author_name,
            box_id: parent.box_id,
            ...(parent.box_version_hash ? { box_version_hash: parent.box_version_hash } : {}),
          },
        ];

  const cleanName = sanitizeText(remixerName, 32) || "旅人";
  if (
    FP_ID_RE.test(remixerFp) &&
    chain.length < MAX_ATTRIBUTION_CHAIN &&
    chain[chain.length - 1]?.author_fp !== remixerFp
  ) {
    chain.push({ author_fp: remixerFp, author_name: cleanName });
  }
  return chain.slice(0, MAX_ATTRIBUTION_CHAIN);
}

// ============================================================================
// Deterministic Harbor World Snapshot (aligned with UTC+8 & weather seed)
// ============================================================================

export function computeHarborWorldSnapshot(utcMs: number): TabletopWorldSnapshot {
  const localSec = Math.floor(utcMs / 1000) + HARBOR_UTC_OFFSET_SEC;
  const secOfDay = ((localSec % 86400) + 86400) % 86400;
  const hour = Math.floor(secOfDay / 3600);

  let timePhase = "day";
  if (hour >= 5 && hour < 8) {
    timePhase = "dawn";
  } else if (hour >= 8 && hour < 17) {
    timePhase = "day";
  } else if (hour >= 17 && hour < 20) {
    timePhase = "dusk";
  } else {
    timePhase = "night";
  }

  const slot = Math.floor(localSec / 3600);
  const hashVal = Math.abs(Math.imul(slot ^ HARBOR_WEATHER_SEED, 2654435761)) >>> 0;
  const weatherBucket = hashVal % 10;
  let weather = "sunny";
  if (weatherBucket < 5) {
    weather = "sunny";
  } else if (weatherBucket < 8) {
    weather = "cloudy";
  } else {
    weather = "rain";
  }

  const tidePhase = Math.sin((secOfDay / 43200) * Math.PI * 2);
  const tide = tidePhase > 0.35 ? "high" : tidePhase < -0.35 ? "low" : "mid";
  const wind = Math.round((((hashVal >>> 8) % 100) / 10) * 10) / 10;

  return { weather, time_phase: timePhase, tide, wind };
}

// ============================================================================
// Schema v1 Manifest Validation
// ============================================================================

export type ManifestValidationResult =
  | { ok: true; manifest: TabletopBoxManifest }
  | { ok: false; error: string; detail?: string };

function sanitizeText(raw: unknown, maxLen: number): string {
  if (typeof raw !== "string") {
    return "";
  }
  return raw.replace(/[\x00-\x1f\x7f]/g, " ").trim().slice(0, maxLen);
}

function isPlainObject(v: unknown): v is Record<string, unknown> {
  return Boolean(v) && typeof v === "object" && !Array.isArray(v);
}

function parsePrimitive(v: unknown): PrimitiveValue | null {
  if (typeof v === "boolean") {
    return v;
  }
  if (typeof v === "number") {
    return Number.isFinite(v) ? v : null;
  }
  if (typeof v === "string") {
    return sanitizeText(v, 96);
  }
  return null;
}

function parsePrimitiveMap(
  raw: unknown,
  maxKeys: number,
): { ok: true; map: Record<string, PrimitiveValue> } | { ok: false; detail: string } {
  if (raw === undefined) {
    return { ok: true, map: {} };
  }
  if (!isPlainObject(raw)) {
    return { ok: false, detail: "expected object map" };
  }
  const entries = Object.entries(raw);
  if (entries.length > maxKeys) {
    return { ok: false, detail: `map exceeds max keys (${maxKeys})` };
  }
  const map: Record<string, PrimitiveValue> = {};
  for (const [k, v] of entries) {
    if (!SAFE_ID_RE.test(k)) {
      return { ok: false, detail: `invalid map key '${k}'` };
    }
    const pv = parsePrimitive(v);
    if (pv === null) {
      return { ok: false, detail: `invalid primitive value for '${k}'` };
    }
    map[k] = pv;
  }
  return { ok: true, map };
}

function parseTagArray(raw: unknown, maxTags = 16): string[] | null {
  if (raw === undefined) {
    return [];
  }
  if (!Array.isArray(raw) || raw.length > maxTags) {
    return null;
  }
  const out: string[] = [];
  for (const item of raw) {
    if (typeof item !== "string" || !SAFE_TAG_RE.test(item)) {
      return null;
    }
    if (!out.includes(item)) {
      out.push(item);
    }
  }
  return out;
}

function parseBundleHashList(raw: unknown): string[] | null {
  if (raw === undefined) {
    return [];
  }
  if (!Array.isArray(raw) || raw.length > MAX_BUNDLE_HASHES) {
    return null;
  }
  const out: string[] = [];
  for (const h of raw) {
    if (typeof h !== "string" || !SHA256_HEX_RE.test(h)) {
      return null;
    }
    out.push(h);
  }
  return out;
}

function validateConditionNode(
  raw: unknown,
  budget: { remaining: number },
): { ok: true; cond: TabletopCondition } | { ok: false; detail: string } {
  if (budget.remaining <= 0) {
    return { ok: false, detail: `condition count exceeds ${MAX_CONDS_PER_RULE}` };
  }
  budget.remaining -= 1;

  if (!isPlainObject(raw) || typeof raw.op !== "string" || !CONDITION_OP_SET.has(raw.op)) {
    return { ok: false, detail: `invalid condition op '${String((raw as Record<string, unknown>)?.op)}'` };
  }
  const op = raw.op as TabletopConditionOp;
  const out: TabletopCondition = { op };

  if (op === "and" || op === "or") {
    if (!Array.isArray(raw.conds) || raw.conds.length === 0) {
      return { ok: false, detail: `${op} requires non-empty conds array` };
    }
    const parsedConds: TabletopCondition[] = [];
    for (const child of raw.conds) {
      const res = validateConditionNode(child, budget);
      if (!res.ok) {
        return res;
      }
      parsedConds.push(res.cond);
    }
    out.conds = parsedConds;
    return { ok: true, cond: out };
  }

  if (op === "not") {
    const child = raw.cond;
    const res = validateConditionNode(child, budget);
    if (!res.ok) {
      return res;
    }
    out.cond = res.cond;
    return { ok: true, cond: out };
  }

  if (raw.seat !== undefined) {
    if (typeof raw.seat === "number" || typeof raw.seat === "string") {
      out.seat = raw.seat;
    } else {
      return { ok: false, detail: "invalid condition seat selector" };
    }
  }
  if (typeof raw.phase === "string") out.phase = sanitizeText(raw.phase, 48);
  if (typeof raw.var === "string") out.var = raw.var;
  if (typeof raw.cmp === "string") out.cmp = raw.cmp as CmpOp;
  if (raw.value !== undefined) {
    const pv = parsePrimitive(raw.value);
    if (pv === null) return { ok: false, detail: "invalid condition value" };
    out.value = pv;
  }
  if (typeof raw.piece === "string") out.piece = raw.piece;
  if (typeof raw.attr === "string") out.attr = raw.attr;
  if (typeof raw.stop_id === "string") out.stop_id = raw.stop_id;
  if (typeof raw.stop === "string") out.stop = raw.stop;
  if (typeof raw.tag === "string") out.tag = raw.tag;
  if (typeof raw.card === "string") out.card = raw.card;
  if (typeof raw.die_id === "string") out.die_id = raw.die_id;
  if (typeof raw.face_id === "string") out.face_id = raw.face_id;
  if (typeof raw.case_insensitive === "boolean") out.case_insensitive = raw.case_insensitive;
  if (typeof raw.weather === "string") out.weather = sanitizeText(raw.weather, 32);
  if (typeof raw.time_phase === "string") out.time_phase = sanitizeText(raw.time_phase, 32);
  if (typeof raw.tide === "string") out.tide = sanitizeText(raw.tide, 32);

  return { ok: true, cond: out };
}

function validateRuleAction(
  raw: unknown,
): { ok: true; action: TabletopRuleAction } | { ok: false; detail: string } {
  if (!isPlainObject(raw) || typeof raw.op !== "string" || !ACTION_PRIMITIVE_SET.has(raw.op)) {
    return { ok: false, detail: `invalid action primitive '${String((raw as Record<string, unknown>)?.op)}'` };
  }
  const op = raw.op as TabletopActionPrimitiveOp;
  const out: TabletopRuleAction = { op };

  if (typeof raw.piece === "string") out.piece = raw.piece;
  if (typeof raw.to_stop === "string") out.to_stop = raw.to_stop;
  if (raw.steps === "last_dice_value" || (typeof raw.steps === "number" && Number.isInteger(raw.steps))) {
    out.steps = raw.steps;
  }
  if (typeof raw.template_id === "string") out.template_id = raw.template_id;
  if (typeof raw.stop === "string") out.stop = raw.stop;
  if (typeof raw.owner === "number" || typeof raw.owner === "string") out.owner = raw.owner;
  if (typeof raw.piece_id === "string") out.piece_id = raw.piece_id;
  if (raw.attrs !== undefined) {
    const attrsRes = parsePrimitiveMap(raw.attrs, 16);
    if (!attrsRes.ok) return { ok: false, detail: attrsRes.detail };
    out.attrs = attrsRes.map;
  }
  if (typeof raw.attr === "string") out.attr = raw.attr;
  if (raw.value !== undefined) {
    const pv = parsePrimitive(raw.value);
    if (pv === null) return { ok: false, detail: "invalid action value" };
    out.value = pv;
  }
  if (typeof raw.delta === "number" && Number.isFinite(raw.delta)) out.delta = raw.delta;
  if (typeof raw.seat === "number" || typeof raw.seat === "string") out.seat = raw.seat;
  if (typeof raw.deck_id === "string") out.deck_id = raw.deck_id;
  if (typeof raw.count === "number" && Number.isInteger(raw.count) && raw.count >= 1 && raw.count <= 20) {
    out.count = raw.count;
  }
  if (typeof raw.card_uid === "string") out.card_uid = raw.card_uid;
  if (typeof raw.index === "number" && Number.isInteger(raw.index) && raw.index >= 0) out.index = raw.index;
  if (raw.visibility === "public" || raw.visibility === "seat") out.visibility = raw.visibility;
  if (typeof raw.target_seat === "number" || typeof raw.target_seat === "string") {
    out.target_seat = raw.target_seat;
  }
  if (typeof raw.include_discard === "boolean") out.include_discard = raw.include_discard;
  if (typeof raw.die_id === "string") out.die_id = raw.die_id;
  if (typeof raw.tag === "string") out.tag = raw.tag;
  if (typeof raw.var === "string") out.var = raw.var;
  if (typeof raw.mod_id === "string") out.mod_id = raw.mod_id;
  if (typeof raw.face_id === "string") out.face_id = raw.face_id;
  if (typeof raw.clear === "boolean") out.clear = raw.clear;
  if (
    typeof raw.duration_turns === "number" &&
    Number.isInteger(raw.duration_turns) &&
    raw.duration_turns >= 1
  ) {
    out.duration_turns = raw.duration_turns;
  }
  if (typeof raw.phase === "string") out.phase = sanitizeText(raw.phase, 48);
  if (typeof raw.text === "string") out.text = sanitizeText(raw.text, 160);
  if (typeof raw.code === "string") out.code = sanitizeText(raw.code, 48);
  if (typeof raw.reason === "string") out.reason = sanitizeText(raw.reason, 96);

  return { ok: true, action: out };
}

function validateGameDef(raw: unknown): { ok: true; game: TabletopGameDef } | { ok: false; error: string; detail?: string } {
  if (!isPlainObject(raw)) {
    return { ok: false, error: "invalid_game", detail: "game must be an object" };
  }
  if (typeof raw.id !== "string" || !SAFE_ID_RE.test(raw.id)) {
    return { ok: false, error: "invalid_game", detail: "invalid game.id" };
  }
  const title = sanitizeText(raw.title ?? raw.id, 48) || raw.id;

  const minPlayers = raw.min_players === undefined ? 1 : Number(raw.min_players);
  const maxPlayers = raw.max_players === undefined ? 4 : Number(raw.max_players);
  if (
    !Number.isInteger(minPlayers) ||
    !Number.isInteger(maxPlayers) ||
    minPlayers < 1 ||
    maxPlayers > MAX_PLAYERS ||
    minPlayers > maxPlayers
  ) {
    return { ok: false, error: "invalid_game", detail: `invalid player bounds (${minPlayers}..${maxPlayers})` };
  }

  const defaultPlayMode =
    raw.default_play_mode === undefined
      ? "rules"
      : normalizeTabletopPlayMode(raw.default_play_mode);
  if (!defaultPlayMode) {
    return { ok: false, error: "invalid_game", detail: "invalid default_play_mode" };
  }

  // Stops
  const rawStops = raw.stops === undefined ? [] : raw.stops;
  if (!Array.isArray(rawStops) || rawStops.length > MAX_STOPS) {
    return { ok: false, error: "invalid_stops", detail: `stops must be array <= ${MAX_STOPS}` };
  }
  const stops: TabletopStopDef[] = [];
  const stopIdSet = new Set<string>();
  for (const s of rawStops) {
    if (!isPlainObject(s) || typeof s.id !== "string" || !SAFE_ID_RE.test(s.id)) {
      return { ok: false, error: "invalid_stops", detail: "invalid stop entry" };
    }
    if (stopIdSet.has(s.id)) {
      return { ok: false, error: "invalid_stops", detail: `duplicate stop id '${s.id}'` };
    }
    stopIdSet.add(s.id);
    const nextArr: string[] = [];
    if (s.next !== undefined) {
      if (!Array.isArray(s.next) || s.next.length > MAX_STOPS) {
        return { ok: false, error: "invalid_stops", detail: `invalid next list on stop '${s.id}'` };
      }
      for (const n of s.next) {
        if (typeof n !== "string" || !SAFE_ID_RE.test(n)) {
          return { ok: false, error: "invalid_stops", detail: `invalid next stop id on '${s.id}'` };
        }
        nextArr.push(n);
      }
    }
    const tags = parseTagArray(s.tags);
    if (!tags) {
      return { ok: false, error: "invalid_stops", detail: `invalid tags on stop '${s.id}'` };
    }
    stops.push({
      id: s.id,
      label: sanitizeText(s.label ?? s.id, 48) || s.id,
      x: typeof s.x === "number" && Number.isFinite(s.x) ? s.x : 0,
      y: typeof s.y === "number" && Number.isFinite(s.y) ? s.y : 0,
      z: typeof s.z === "number" && Number.isFinite(s.z) ? s.z : 0,
      next: nextArr,
      tags,
      capacity:
        typeof s.capacity === "number" && Number.isInteger(s.capacity) && s.capacity > 0
          ? s.capacity
          : MAX_INSTANCES,
    });
  }

  // Piece templates
  const rawPieces = raw.piece_templates === undefined ? [] : raw.piece_templates;
  if (!Array.isArray(rawPieces) || rawPieces.length > MAX_PIECE_TEMPLATES) {
    return {
      ok: false,
      error: "invalid_piece_templates",
      detail: `piece_templates must be array <= ${MAX_PIECE_TEMPLATES}`,
    };
  }
  const pieceTemplates: TabletopPieceTemplateDef[] = [];
  const pieceTplIds = new Set<string>();
  for (const p of rawPieces) {
    if (!isPlainObject(p) || typeof p.id !== "string" || !SAFE_ID_RE.test(p.id)) {
      return { ok: false, error: "invalid_piece_templates", detail: "invalid piece template" };
    }
    if (pieceTplIds.has(p.id)) {
      return { ok: false, error: "invalid_piece_templates", detail: `duplicate piece template '${p.id}'` };
    }
    pieceTplIds.add(p.id);
    const attrsRes = parsePrimitiveMap(p.attrs, 16);
    if (!attrsRes.ok) {
      return { ok: false, error: "invalid_piece_templates", detail: attrsRes.detail };
    }
    const tags = parseTagArray(p.tags);
    if (!tags) {
      return { ok: false, error: "invalid_piece_templates", detail: "invalid piece tags" };
    }
    const skills: TabletopPieceSkillDef[] = [];
    if (p.skills !== undefined) {
      if (!Array.isArray(p.skills) || p.skills.length > 8) {
        return { ok: false, error: "invalid_piece_templates", detail: "invalid piece skills" };
      }
      for (const sk of p.skills) {
        if (!isPlainObject(sk) || typeof sk.id !== "string" || !SAFE_ID_RE.test(sk.id)) {
          return { ok: false, error: "invalid_piece_templates", detail: "invalid skill entry" };
        }
        skills.push({
          id: sk.id,
          label: sanitizeText(sk.label ?? sk.id, 32) || sk.id,
          ...(typeof sk.cost_attr === "string" && SAFE_ID_RE.test(sk.cost_attr)
            ? { cost_attr: sk.cost_attr }
            : {}),
          ...(typeof sk.cost_amount === "number" && Number.isFinite(sk.cost_amount) && sk.cost_amount >= 0
            ? { cost_amount: sk.cost_amount }
            : {}),
          ...(sk.target_kind === "none" ||
          sk.target_kind === "self" ||
          sk.target_kind === "stop" ||
          sk.target_kind === "piece" ||
          sk.target_kind === "seat"
            ? { target_kind: sk.target_kind }
            : {}),
        });
      }
    }
    pieceTemplates.push({
      id: p.id,
      label: sanitizeText(p.label ?? p.id, 48) || p.id,
      ...(typeof p.sketch_id === "string" && SAFE_ID_RE.test(p.sketch_id)
        ? { sketch_id: p.sketch_id }
        : {}),
      attrs: attrsRes.map,
      skills,
      tags,
    });
  }

  // Card templates
  const rawCards = raw.card_templates === undefined ? [] : raw.card_templates;
  if (!Array.isArray(rawCards) || rawCards.length > MAX_CARD_TEMPLATES) {
    return {
      ok: false,
      error: "invalid_card_templates",
      detail: `card_templates must be array <= ${MAX_CARD_TEMPLATES}`,
    };
  }
  const cardTemplates: TabletopCardTemplateDef[] = [];
  const cardTplIds = new Set<string>();
  for (const c of rawCards) {
    if (!isPlainObject(c) || typeof c.id !== "string" || !SAFE_ID_RE.test(c.id)) {
      return { ok: false, error: "invalid_card_templates", detail: "invalid card template" };
    }
    if (cardTplIds.has(c.id)) {
      return { ok: false, error: "invalid_card_templates", detail: `duplicate card template '${c.id}'` };
    }
    cardTplIds.add(c.id);
    const attrsRes = parsePrimitiveMap(c.attrs, 16);
    if (!attrsRes.ok) {
      return { ok: false, error: "invalid_card_templates", detail: attrsRes.detail };
    }
    const tags = parseTagArray(c.tags);
    if (!tags) {
      return { ok: false, error: "invalid_card_templates", detail: "invalid card tags" };
    }
    cardTemplates.push({
      id: c.id,
      label: sanitizeText(c.label ?? c.id, 48) || c.id,
      tags,
      attrs: attrsRes.map,
      text: sanitizeText(c.text ?? "", 160),
    });
  }

  // Dice templates
  const rawDice = raw.dice_templates === undefined ? [] : raw.dice_templates;
  if (!Array.isArray(rawDice) || rawDice.length > MAX_DICE_TEMPLATES) {
    return {
      ok: false,
      error: "invalid_dice_templates",
      detail: `dice_templates must be array <= ${MAX_DICE_TEMPLATES}`,
    };
  }
  const diceTemplates: TabletopDieTemplateDef[] = [];
  const dieIds = new Set<string>();
  for (const d of rawDice) {
    if (!isPlainObject(d) || typeof d.id !== "string" || !SAFE_ID_RE.test(d.id)) {
      return { ok: false, error: "invalid_dice_templates", detail: "invalid die template" };
    }
    if (dieIds.has(d.id)) {
      return { ok: false, error: "invalid_dice_templates", detail: `duplicate die '${d.id}'` };
    }
    dieIds.add(d.id);
    if (!Array.isArray(d.faces) || d.faces.length === 0 || d.faces.length > MAX_DIE_FACES) {
      return {
        ok: false,
        error: "invalid_dice_templates",
        detail: `die '${d.id}' faces must be 1..${MAX_DIE_FACES}`,
      };
    }
    const faces: TabletopDieFaceDef[] = [];
    const faceIds = new Set<string>();
    let totalWeight = 0;
    for (const f of d.faces) {
      if (!isPlainObject(f) || typeof f.id !== "string" || !SAFE_ID_RE.test(f.id)) {
        return { ok: false, error: "invalid_dice_templates", detail: `invalid face on die '${d.id}'` };
      }
      if (faceIds.has(f.id)) {
        return { ok: false, error: "invalid_dice_templates", detail: `duplicate face '${f.id}'` };
      }
      faceIds.add(f.id);
      const val = typeof f.value === "number" && Number.isFinite(f.value) ? f.value : 0;
      const weight = typeof f.weight === "number" && Number.isFinite(f.weight) ? f.weight : 1;
      if (weight < 0) {
        return { ok: false, error: "invalid_dice_templates", detail: `negative base weight on face '${f.id}'` };
      }
      totalWeight += weight;
      const tags = parseTagArray(f.tags);
      if (!tags) {
        return { ok: false, error: "invalid_dice_templates", detail: `invalid tags on face '${f.id}'` };
      }
      faces.push({
        id: f.id,
        label: sanitizeText(f.label ?? f.id, 32) || f.id,
        value: val,
        weight,
        tags,
      });
    }
    if (totalWeight <= 0) {
      return {
        ok: false,
        error: "invalid_dice_zero_weight",
        detail: `die '${d.id}' total base weight must be > 0`,
      };
    }
    diceTemplates.push({
      id: d.id,
      label: sanitizeText(d.label ?? d.id, 48) || d.id,
      faces,
    });
  }

  // Initial pieces
  const rawInitPieces = raw.initial_pieces === undefined ? [] : raw.initial_pieces;
  if (!Array.isArray(rawInitPieces) || rawInitPieces.length > MAX_INSTANCES) {
    return { ok: false, error: "invalid_initial_pieces", detail: `initial_pieces must be <= ${MAX_INSTANCES}` };
  }
  const initialPieces: TabletopInitialPieceDef[] = [];
  for (const ip of rawInitPieces) {
    if (!isPlainObject(ip) || typeof ip.template_id !== "string" || !pieceTplIds.has(ip.template_id)) {
      return { ok: false, error: "invalid_initial_pieces", detail: "unknown piece template_id" };
    }
    const stopId = typeof ip.stop_id === "string" ? ip.stop_id : "";
    if (stopId !== "" && !stopIdSet.has(stopId)) {
      return { ok: false, error: "invalid_initial_pieces", detail: `unknown stop_id '${stopId}'` };
    }
    let ownerSeat: number | "shared" | "each_player" | undefined;
    if (ip.owner_seat === "shared" || ip.owner_seat === "each_player") {
      ownerSeat = ip.owner_seat;
    } else if (typeof ip.owner_seat === "number" && Number.isInteger(ip.owner_seat) && ip.owner_seat >= 0 && ip.owner_seat < MAX_PLAYERS) {
      ownerSeat = ip.owner_seat;
    }
    const attrsRes = parsePrimitiveMap(ip.attrs, 16);
    if (!attrsRes.ok) {
      return { ok: false, error: "invalid_initial_pieces", detail: attrsRes.detail };
    }
    initialPieces.push({
      ...(typeof ip.id === "string" && SAFE_ID_RE.test(ip.id) ? { id: ip.id } : {}),
      template_id: ip.template_id,
      ...(ownerSeat !== undefined ? { owner_seat: ownerSeat } : {}),
      stop_id: stopId,
      ...(Object.keys(attrsRes.map).length > 0 ? { attrs: attrsRes.map } : {}),
    });
  }

  // Initial decks
  const rawInitDecks = raw.initial_decks === undefined ? [] : raw.initial_decks;
  if (!Array.isArray(rawInitDecks) || rawInitDecks.length > 8) {
    return { ok: false, error: "invalid_decks", detail: "initial_decks must be array <= 8" };
  }
  const initialDecks: TabletopInitialDeckDef[] = [];
  let totalDeckCards = 0;
  for (const dk of rawInitDecks) {
    if (!isPlainObject(dk) || !Array.isArray(dk.cards)) {
      return { ok: false, error: "invalid_decks", detail: "invalid deck definition" };
    }
    const deckId = typeof dk.id === "string" && SAFE_ID_RE.test(dk.id) ? dk.id : "main";
    totalDeckCards += dk.cards.length;
    if (totalDeckCards > MAX_DECK_CARDS) {
      return { ok: false, error: "invalid_decks", detail: `total deck cards exceeds ${MAX_DECK_CARDS}` };
    }
    const cards: string[] = [];
    for (const cid of dk.cards) {
      if (typeof cid !== "string" || !cardTplIds.has(cid)) {
        return { ok: false, error: "invalid_decks", detail: `unknown card template '${String(cid)}'` };
      }
      cards.push(cid);
    }
    initialDecks.push({
      id: deckId,
      cards,
      shuffle: dk.shuffle !== false,
    });
  }

  // Initial vars
  const varsRes = parsePrimitiveMap(raw.initial_vars, MAX_VARS);
  if (!varsRes.ok) {
    return { ok: false, error: "invalid_vars", detail: varsRes.detail };
  }

  // Rules
  const rawRules = raw.rules === undefined ? [] : raw.rules;
  if (!Array.isArray(rawRules) || rawRules.length > MAX_RULES_PER_GAME) {
    return {
      ok: false,
      error: "invalid_rules",
      detail: `rules must be array <= ${MAX_RULES_PER_GAME}`,
    };
  }
  const rules: TabletopRuleDef[] = [];
  for (let i = 0; i < rawRules.length; i++) {
    const r = rawRules[i];
    if (!isPlainObject(r)) {
      return { ok: false, error: "invalid_rules", detail: `rule[${i}] must be object` };
    }
    const rId = typeof r.id === "string" && SAFE_ID_RE.test(r.id) ? r.id : `rule_${i}`;
    if (typeof r.on !== "string" || !ALL_EVENT_SET.has(r.on)) {
      return { ok: false, error: "invalid_rules", detail: `rule '${rId}' has unknown event '${String(r.on)}'` };
    }
    const whenRaw = r.when ?? r.conds ?? [];
    if (!Array.isArray(whenRaw)) {
      return { ok: false, error: "invalid_rules", detail: `rule '${rId}' when must be array` };
    }
    const condBudget = { remaining: MAX_CONDS_PER_RULE };
    const when: TabletopCondition[] = [];
    for (const c of whenRaw) {
      const cRes = validateConditionNode(c, condBudget);
      if (!cRes.ok) {
        return { ok: false, error: "invalid_rules", detail: `rule '${rId}': ${cRes.detail}` };
      }
      when.push(cRes.cond);
    }
    const doRaw = r.do ?? r.actions ?? [];
    if (!Array.isArray(doRaw) || doRaw.length > MAX_ACTIONS_PER_RULE) {
      return {
        ok: false,
        error: "invalid_rules",
        detail: `rule '${rId}' actions must be array <= ${MAX_ACTIONS_PER_RULE}`,
      };
    }
    const actions: TabletopRuleAction[] = [];
    for (const act of doRaw) {
      const aRes = validateRuleAction(act);
      if (!aRes.ok) {
        return { ok: false, error: "invalid_rules", detail: `rule '${rId}': ${aRes.detail}` };
      }
      actions.push(aRes.action);
    }
    let filter: TabletopRuleDef["filter"] | undefined;
    if (isPlainObject(r.filter)) {
      filter = {};
      if (typeof r.filter.skill_id === "string") filter.skill_id = r.filter.skill_id;
      if (typeof r.filter.die_id === "string") filter.die_id = r.filter.die_id;
      if (typeof r.filter.var === "string") filter.var = r.filter.var;
      if (typeof r.filter.stop_id === "string") filter.stop_id = r.filter.stop_id;
      if (typeof r.filter.card_tag === "string") filter.card_tag = r.filter.card_tag;
      if (typeof r.filter.emote === "string") filter.emote = r.filter.emote;
      if (typeof r.filter.action === "string") filter.action = r.filter.action;
    }
    rules.push({
      id: rId,
      on: r.on as TabletopEventType,
      when,
      do: actions,
      ...(filter ? { filter } : {}),
    });
  }

  const initialHandSize =
    typeof raw.initial_hand_size === "number" &&
    Number.isInteger(raw.initial_hand_size) &&
    raw.initial_hand_size >= 0 &&
    raw.initial_hand_size <= 20
      ? raw.initial_hand_size
      : 0;

  return {
    ok: true,
    game: {
      id: raw.id,
      title,
      min_players: minPlayers,
      max_players: maxPlayers,
      default_play_mode: defaultPlayMode,
      initial_phase: sanitizeText(raw.initial_phase ?? "main", 48) || "main",
      initial_hand_size: initialHandSize,
      initial_hand_deck_id:
        typeof raw.initial_hand_deck_id === "string" && SAFE_ID_RE.test(raw.initial_hand_deck_id)
          ? raw.initial_hand_deck_id
          : initialDecks[0]?.id ?? "main",
      reshuffle_discard_on_empty: raw.reshuffle_discard_on_empty === true,
      allow_free_stop_move: raw.allow_free_stop_move === true,
      allow_submit_answer: raw.allow_submit_answer !== false,
      turn_strict_answer: raw.turn_strict_answer === true,
      play_to_discard: raw.play_to_discard === true,
      stops,
      piece_templates: pieceTemplates,
      card_templates: cardTemplates,
      dice_templates: diceTemplates,
      initial_pieces: initialPieces,
      initial_decks: initialDecks,
      initial_vars: varsRes.map,
      rules,
    },
  };
}

export function validateTabletopBoxManifest(raw: unknown): ManifestValidationResult {
  if (!isPlainObject(raw)) {
    return { ok: false, error: "invalid_manifest", detail: "manifest must be a JSON object" };
  }

  const byteLen = new TextEncoder().encode(JSON.stringify(raw)).byteLength;
  if (byteLen > MAX_BLOB_BYTES) {
    return { ok: false, error: "manifest_too_large", detail: `exceeds ${MAX_BLOB_BYTES} bytes` };
  }

  if (raw.schema_version !== SCHEMA_VERSION) {
    return { ok: false, error: "unsupported_schema_version", detail: `expected ${SCHEMA_VERSION}` };
  }

  if (typeof raw.box_id !== "string" || !SAFE_ID_RE.test(raw.box_id)) {
    return { ok: false, error: "invalid_manifest", detail: "invalid box_id" };
  }

  const title = sanitizeText(raw.title, 48);
  if (title.length === 0) {
    return { ok: false, error: "invalid_manifest", detail: "title is required" };
  }

  const license = normalizeTabletopLicense(raw.license);
  if (!license) {
    return { ok: false, error: "invalid_license", detail: "license must be play_only|allow_copy|allow_remix" };
  }

  if (typeof raw.original_author_fp !== "string" || !FP_ID_RE.test(raw.original_author_fp)) {
    return { ok: false, error: "invalid_manifest", detail: "invalid original_author_fp" };
  }
  const originalAuthorName = sanitizeText(raw.original_author_name, 32);
  if (originalAuthorName.length === 0) {
    return { ok: false, error: "invalid_manifest", detail: "original_author_name is required" };
  }

  const attributionChain: TabletopAttributionEntry[] = [];
  if (raw.attribution_chain !== undefined) {
    if (!Array.isArray(raw.attribution_chain) || raw.attribution_chain.length > MAX_ATTRIBUTION_CHAIN) {
      return { ok: false, error: "invalid_manifest", detail: "invalid attribution_chain" };
    }
    for (const entry of raw.attribution_chain) {
      if (!isPlainObject(entry) || typeof entry.author_fp !== "string" || !FP_ID_RE.test(entry.author_fp)) {
        return { ok: false, error: "invalid_manifest", detail: "invalid attribution_chain author_fp" };
      }
      const authorName = sanitizeText(entry.author_name, 32) || "旅人";
      attributionChain.push({
        author_fp: entry.author_fp,
        author_name: authorName,
        ...(typeof entry.box_id === "string" && SAFE_ID_RE.test(entry.box_id)
          ? { box_id: entry.box_id }
          : {}),
        ...(typeof entry.box_version_hash === "string" && SHA256_HEX_RE.test(entry.box_version_hash)
          ? { box_version_hash: entry.box_version_hash }
          : {}),
      });
    }
  }
  if (attributionChain.length === 0) {
    attributionChain.push({
      author_fp: raw.original_author_fp,
      author_name: originalAuthorName,
      box_id: raw.box_id,
    });
  }

  let appearanceBpHash = "";
  if (raw.appearance_bp_hash !== undefined && raw.appearance_bp_hash !== "") {
    if (typeof raw.appearance_bp_hash !== "string" || !SHA256_HEX_RE.test(raw.appearance_bp_hash)) {
      return { ok: false, error: "invalid_manifest", detail: "invalid appearance_bp_hash" };
    }
    appearanceBpHash = raw.appearance_bp_hash;
  }

  const sketchHashes = parseBundleHashList(raw.sketch_bundle_hashes);
  const layoutHashes = parseBundleHashList(raw.layout_bundle_hashes);
  if (!sketchHashes || !layoutHashes) {
    return {
      ok: false,
      error: "invalid_bundle_hashes",
      detail: `bundle hashes must be <= ${MAX_BUNDLE_HASHES} SHA-256 strings`,
    };
  }

  if (!Array.isArray(raw.games) || raw.games.length === 0 || raw.games.length > MAX_GAMES_PER_BOX) {
    return {
      ok: false,
      error: "invalid_games",
      detail: `games must be 1..${MAX_GAMES_PER_BOX}`,
    };
  }

  const games: TabletopGameDef[] = [];
  const gameIds = new Set<string>();
  for (const g of raw.games) {
    const gRes = validateGameDef(g);
    if (!gRes.ok) {
      return gRes;
    }
    if (gameIds.has(gRes.game.id)) {
      return { ok: false, error: "invalid_games", detail: `duplicate game id '${gRes.game.id}'` };
    }
    gameIds.add(gRes.game.id);
    games.push(gRes.game);
  }

  const manifest: TabletopBoxManifest = {
    schema_version: 1,
    box_id: raw.box_id,
    ...(typeof raw.box_version_hash === "string" && SHA256_HEX_RE.test(raw.box_version_hash)
      ? { box_version_hash: raw.box_version_hash }
      : {}),
    title,
    license,
    original_author_fp: raw.original_author_fp,
    original_author_name: originalAuthorName,
    attribution_chain: attributionChain,
    appearance_bp_hash: appearanceBpHash,
    sketch_bundle_hashes: sketchHashes,
    layout_bundle_hashes: layoutHashes,
    games,
  };

  return { ok: true, manifest };
}

// ============================================================================
// Session Creation, Lifecycle & Projection
// ============================================================================

export interface CreateSessionInput {
  table_id: string;
  host_fp: string;
  host_name: string;
  zone: HarborZone;
  source_kind: TabletopSourceKind;
  furn_uid: string;
  box_version_hash: string;
  manifest_hash: string;
  sketch_bundle_hashes: string[];
  layout_bundle_hashes: string[];
  manifest: TabletopBoxManifest;
  game_id: string;
  play_mode: TabletopPlayMode;
  max_players?: number;
  now_ms: number;
  world?: TabletopWorldSnapshot;
}

export function createTabletopSession(input: CreateSessionInput): TabletopSessionState {
  const game = input.manifest.games.find((g) => g.id === input.game_id);
  if (!game) {
    throw new Error(`Game '${input.game_id}' not found in manifest`);
  }

  const clampedMax =
    input.max_players !== undefined && Number.isInteger(input.max_players)
      ? Math.max(game.min_players, Math.min(game.max_players, MAX_PLAYERS, input.max_players))
      : Math.min(game.max_players, MAX_PLAYERS);

  const stopTags: Record<string, string[]> = {};
  for (const s of game.stops) {
    stopTags[s.id] = [...s.tags];
  }

  return {
    table_id: input.table_id,
    host_fp: input.host_fp,
    host_name: input.host_name,
    zone: input.zone,
    source_kind: input.source_kind,
    furn_uid: input.furn_uid,
    box_id: input.manifest.box_id,
    box_version_hash: input.box_version_hash,
    manifest_hash: input.manifest_hash,
    sketch_bundle_hashes: [...input.sketch_bundle_hashes],
    layout_bundle_hashes: [...input.layout_bundle_hashes],
    title: input.manifest.title,
    license: input.manifest.license,
    original_author_fp: input.manifest.original_author_fp,
    original_author_name: input.manifest.original_author_name,
    attribution_chain: input.manifest.attribution_chain.map((e) => ({ ...e })),
    game: structuredClone(game),
    play_mode: input.play_mode,
    status: "lobby",
    rev: 1,
    round: 0,
    phase: game.initial_phase,
    turn_seat_idx: 0,
    max_players: clampedMax,
    winner_seat_id: null,
    winner_fp: "",
    win_reason: "",
    next_uid_seq: 1,
    next_log_seq: 1,
    seats: [
      {
        seat_id: 0,
        fp_id: input.host_fp,
        name: input.host_name,
        connected: true,
        in_grace: false,
        score: 0,
        hand: [],
        private_notices: [],
        skip_next_turn: false,
        last_control_gen: 0,
      },
    ],
    spectators: [],
    stop_tags: stopTags,
    pieces: [],
    decks: {},
    table_cards: [],
    dice_mods: [],
    last_dice: null,
    vars: { ...game.initial_vars },
    world: input.world ? { ...input.world } : computeHarborWorldSnapshot(input.now_ms),
    public_log: [],
    action_cache: [],
    updated_ms: input.now_ms,
  };
}

export function buildPublicSummary(session: TabletopSessionState): TabletopPublicSummary {
  const seats: TabletopSeatSummary[] = session.seats.map((s) => ({
    seat_id: s.seat_id,
    fp_id: s.fp_id,
    name: s.name,
    connected: s.connected,
    in_grace: s.in_grace,
  }));

  return {
    table_id: session.table_id,
    host_fp: session.host_fp,
    host_name: session.host_name,
    zone: session.zone,
    source_kind: session.source_kind,
    furn_uid: session.furn_uid,
    box_id: session.box_id,
    box_version_hash: session.box_version_hash,
    manifest_hash: session.manifest_hash,
    sketch_bundle_hashes: [...session.sketch_bundle_hashes],
    layout_bundle_hashes: [...session.layout_bundle_hashes],
    title: session.title,
    game_id: session.game.id,
    game_title: session.game.title,
    play_mode: session.play_mode,
    license: session.license,
    status: session.status,
    rev: session.rev,
    player_count: session.seats.length,
    max_players: session.max_players,
    min_players: session.play_mode === "free" ? 1 : session.game.min_players,
    spectator_count: session.spectators.length,
    seats,
    updated_ms: session.updated_ms,
  };
}

// ============================================================================
// Internal Event Context & Execution Budget Engine (Atomic Rollback)
// ============================================================================

class TabletopEngineError extends Error {
  readonly code: string;
  constructor(code: string, message?: string) {
    super(message ?? code);
    this.code = code;
  }
}

interface RuleEventContext {
  event_type: TabletopEventType;
  actor_seat_id: number | null;
  target_seat_id?: number | null;
  piece_id?: string;
  target_piece_id?: string;
  from_stop_id?: string;
  to_stop_id?: string;
  stop_id?: string;
  skill_id?: string;
  card_uid?: string;
  card_template_id?: string;
  card_tags?: string[];
  die_id?: string;
  face_id?: string;
  dice_value?: number;
  dice_tags?: string[];
  var_name?: string;
  answer?: string;
  emote?: string;
  action_name?: string;
}

interface ExecTracker {
  steps: number;
  dispatches: number;
  rng: TabletopRng;
  nowMs: number;
  eventQueue: RuleEventContext[];
}

function getCardTemplate(session: TabletopSessionState, templateId: string): TabletopCardTemplateDef | undefined {
  return session.game.card_templates.find((c) => c.id === templateId);
}

function getPieceTemplate(session: TabletopSessionState, templateId: string): TabletopPieceTemplateDef | undefined {
  return session.game.piece_templates.find((p) => p.id === templateId);
}

function getDieTemplate(session: TabletopSessionState, dieId: string): TabletopDieTemplateDef | undefined {
  return session.game.dice_templates.find((d) => d.id === dieId);
}

function getStopDef(session: TabletopSessionState, stopId: string): TabletopStopDef | undefined {
  return session.game.stops.find((s) => s.id === stopId);
}

function getSeatById(session: TabletopSessionState, seatId: number | null | undefined): TabletopSeatState | undefined {
  if (seatId === null || seatId === undefined) {
    return undefined;
  }
  return session.seats.find((s) => s.seat_id === seatId);
}

function getSeatByFp(session: TabletopSessionState, fpId: string): TabletopSeatState | undefined {
  return session.seats.find((s) => s.fp_id === fpId);
}

function getCurrentTurnSeat(session: TabletopSessionState): TabletopSeatState | undefined {
  if (session.seats.length === 0) {
    return undefined;
  }
  const idx = ((session.turn_seat_idx % session.seats.length) + session.seats.length) % session.seats.length;
  return session.seats[idx];
}

function allocUid(session: TabletopSessionState, prefix: string): string {
  const id = `${prefix}_${session.next_uid_seq}`;
  session.next_uid_seq += 1;
  return id;
}

function appendPublicLog(
  session: TabletopSessionState,
  entry: Omit<TabletopPublicLogEntry, "seq" | "rev">,
): void {
  session.public_log.push({
    seq: session.next_log_seq++,
    rev: session.rev,
    ...entry,
  });
  if (session.public_log.length > MAX_PUBLIC_LOG_ENTRIES) {
    session.public_log.splice(0, session.public_log.length - MAX_PUBLIC_LOG_ENTRIES);
  }
}

function appendPrivateNotice(
  session: TabletopSessionState,
  seat: TabletopSeatState,
  text: string,
  code?: string,
): void {
  seat.private_notices.push({
    seq: session.next_log_seq++,
    rev: session.rev,
    ...(code ? { code } : {}),
    text: sanitizeText(text, 160),
  });
  if (seat.private_notices.length > MAX_PRIVATE_NOTICES_PER_SEAT) {
    seat.private_notices.splice(0, seat.private_notices.length - MAX_PRIVATE_NOTICES_PER_SEAT);
  }
}

function compareValues(lhs: PrimitiveValue | undefined, cmp: CmpOp | undefined, rhs: PrimitiveValue | undefined): boolean {
  const op = cmp ?? "eq";
  switch (op) {
    case "eq":
    case "==":
      return lhs === rhs;
    case "neq":
    case "!=":
      return lhs !== rhs;
    case "gt":
    case ">":
      return typeof lhs === "number" && typeof rhs === "number" && lhs > rhs;
    case "gte":
    case ">=":
      return typeof lhs === "number" && typeof rhs === "number" && lhs >= rhs;
    case "lt":
    case "<":
      return typeof lhs === "number" && typeof rhs === "number" && lhs < rhs;
    case "lte":
    case "<=":
      return typeof lhs === "number" && typeof rhs === "number" && lhs <= rhs;
    default:
      return false;
  }
}

function resolveSeatIds(
  session: TabletopSessionState,
  selector: number | string | undefined,
  ev: RuleEventContext,
): number[] {
  if (selector === undefined || selector === "actor" || selector === "event_seat") {
    const id = ev.actor_seat_id ?? getCurrentTurnSeat(session)?.seat_id;
    return id !== undefined ? [id] : [];
  }
  if (selector === "turn") {
    const s = getCurrentTurnSeat(session);
    return s ? [s.seat_id] : [];
  }
  if (selector === "target_seat") {
    return ev.target_seat_id !== undefined && ev.target_seat_id !== null ? [ev.target_seat_id] : [];
  }
  if (selector === "owner") {
    if (ev.piece_id) {
      const p = session.pieces.find((x) => x.id === ev.piece_id);
      if (p && p.owner_seat_id !== null) return [p.owner_seat_id];
    }
    return ev.actor_seat_id !== null ? [ev.actor_seat_id] : [];
  }
  if (selector === "host") {
    const s = getSeatByFp(session, session.host_fp);
    return s ? [s.seat_id] : [];
  }
  if (selector === "all") {
    return session.seats.map((s) => s.seat_id);
  }
  if (typeof selector === "number") {
    return getSeatById(session, selector) ? [selector] : [];
  }
  const parsed = Number.parseInt(selector, 10);
  if (Number.isInteger(parsed) && String(parsed) === selector && getSeatById(session, parsed)) {
    return [parsed];
  }
  return [];
}

function resolvePiece(
  session: TabletopSessionState,
  selector: string | undefined,
  ev: RuleEventContext,
): TabletopPieceInstance | undefined {
  if (!selector || selector === "event_piece") {
    if (ev.piece_id) {
      return session.pieces.find((p) => p.id === ev.piece_id);
    }
    if (ev.actor_seat_id !== null) {
      return session.pieces.find((p) => p.owner_seat_id === ev.actor_seat_id);
    }
    return undefined;
  }
  if (selector === "target_piece") {
    return ev.target_piece_id ? session.pieces.find((p) => p.id === ev.target_piece_id) : undefined;
  }
  if (selector === "actor_first_piece") {
    const seatId = ev.actor_seat_id ?? getCurrentTurnSeat(session)?.seat_id ?? null;
    if (seatId !== null) {
      return session.pieces.find((p) => p.owner_seat_id === seatId);
    }
    return undefined;
  }
  return session.pieces.find((p) => p.id === selector);
}

function resolveStopId(
  session: TabletopSessionState,
  selector: string | undefined,
  ev: RuleEventContext,
  piece?: TabletopPieceInstance,
): string | undefined {
  if (!selector || selector === "event_stop") {
    return ev.to_stop_id ?? ev.stop_id ?? piece?.stop_id;
  }
  if (selector === "event_to_stop") {
    return ev.to_stop_id ?? ev.stop_id;
  }
  if (selector === "event_from_stop") {
    return ev.from_stop_id;
  }
  if (selector === "target_stop") {
    return ev.stop_id ?? ev.to_stop_id;
  }
  if (selector === "piece_stop") {
    return piece?.stop_id ?? (ev.piece_id ? session.pieces.find((p) => p.id === ev.piece_id)?.stop_id : undefined);
  }
  return getStopDef(session, selector) ? selector : undefined;
}

function advanceStopBySteps(session: TabletopSessionState, startStopId: string, steps: number): string {
  const stops = session.game.stops;
  if (stops.length === 0) {
    return startStopId;
  }
  let curId = startStopId;
  const count = Math.max(0, Math.min(MAX_STOPS, Math.trunc(steps)));
  for (let i = 0; i < count; i++) {
    const curDef = getStopDef(session, curId);
    if (curDef && curDef.next.length > 0 && curDef.next[0]) {
      curId = curDef.next[0];
    } else {
      const idx = stops.findIndex((s) => s.id === curId);
      if (idx >= 0 && idx + 1 < stops.length) {
        curId = stops[idx + 1]!.id;
      } else {
        break;
      }
    }
  }
  return curId;
}

function evaluateCondition(
  session: TabletopSessionState,
  cond: TabletopCondition,
  ev: RuleEventContext,
): boolean {
  switch (cond.op) {
    case "and":
      return (cond.conds ?? []).every((c) => evaluateCondition(session, c, ev));
    case "or":
      return (cond.conds ?? []).some((c) => evaluateCondition(session, c, ev));
    case "not":
      return cond.cond ? !evaluateCondition(session, cond.cond, ev) : false;
    case "turn_is": {
      const turnSeat = getCurrentTurnSeat(session);
      if (!turnSeat) return false;
      const targetIds = resolveSeatIds(session, cond.seat ?? "actor", ev);
      return targetIds.includes(turnSeat.seat_id);
    }
    case "phase_is":
      return session.phase === cond.phase;
    case "var_cmp": {
      if (!cond.var) return false;
      const cur = session.vars[cond.var];
      return compareValues(cur, cond.cmp, cond.value);
    }
    case "score_cmp": {
      const ids = resolveSeatIds(session, cond.seat, ev);
      if (ids.length === 0) return false;
      return ids.every((sid) => {
        const seat = getSeatById(session, sid);
        return seat ? compareValues(seat.score, cond.cmp, cond.value) : false;
      });
    }
    case "piece_attr_cmp": {
      const piece = resolvePiece(session, cond.piece, ev);
      if (!piece || !cond.attr) return false;
      return compareValues(piece.attrs[cond.attr], cond.cmp, cond.value);
    }
    case "piece_at": {
      const piece = resolvePiece(session, cond.piece, ev);
      if (!piece) return false;
      if (cond.stop_id && piece.stop_id !== cond.stop_id) return false;
      if (cond.tag) {
        const tags = session.stop_tags[piece.stop_id] ?? [];
        if (!tags.includes(cond.tag)) return false;
      }
      return true;
    }
    case "stop_has_tag": {
      const stopId = resolveStopId(session, cond.stop ?? cond.stop_id, ev);
      if (!stopId || !cond.tag) return false;
      const tags = session.stop_tags[stopId] ?? [];
      return tags.includes(cond.tag);
    }
    case "hand_count_cmp": {
      const ids = resolveSeatIds(session, cond.seat, ev);
      if (ids.length === 0) return false;
      return ids.every((sid) => {
        const seat = getSeatById(session, sid);
        return seat ? compareValues(seat.hand.length, cond.cmp, cond.value) : false;
      });
    }
    case "card_has_tag": {
      if (!cond.tag) return false;
      if (!cond.card || cond.card === "event_card") {
        return (ev.card_tags ?? []).includes(cond.tag);
      }
      const tpl = getCardTemplate(session, cond.card);
      return tpl ? tpl.tags.includes(cond.tag) : false;
    }
    case "dice_face_is": {
      const dieId = cond.die_id;
      const last = session.last_dice;
      const faceId = ev.face_id ?? last?.face_id;
      const diceVal = ev.dice_value ?? last?.value;
      const actualDie = ev.die_id ?? last?.die_id;
      if (dieId && actualDie !== dieId) return false;
      if (cond.face_id !== undefined && faceId !== cond.face_id) return false;
      if (cond.value !== undefined && !compareValues(diceVal, cond.cmp ?? "eq", cond.value)) {
        return false;
      }
      return faceId !== undefined;
    }
    case "dice_tag_has": {
      if (!cond.tag) return false;
      const last = session.last_dice;
      const actualDie = ev.die_id ?? last?.die_id;
      if (cond.die_id && actualDie !== cond.die_id) return false;
      const tags = ev.dice_tags ?? last?.tags ?? [];
      return tags.includes(cond.tag);
    }
    case "answer_equals": {
      if (ev.answer === undefined) return false;
      const expectedRaw =
        cond.var !== undefined ? session.vars[cond.var] : cond.value;
      if (typeof expectedRaw !== "string") return false;
      const a = ev.answer.trim();
      const b = expectedRaw.trim();
      if (cond.case_insensitive !== false) {
        return a.toLowerCase() === b.toLowerCase();
      }
      return a === b;
    }
    case "world_weather_is":
      return session.world.weather === cond.weather;
    case "world_time_is":
      return session.world.time_phase === (cond.time_phase ?? cond.phase);
    case "world_tide_is":
      return session.world.tide === cond.tide;
    case "world_wind_cmp":
      return compareValues(session.world.wind, cond.cmp, cond.value);
    case "player_count_cmp":
      return compareValues(session.seats.length, cond.cmp, cond.value);
    default:
      return false;
  }
}

function advanceTurnInternal(
  session: TabletopSessionState,
  tracker: ExecTracker,
  emitEvents: boolean,
): void {
  if (session.seats.length === 0) {
    return;
  }
  const prevSeat = getCurrentTurnSeat(session);
  if (emitEvents && prevSeat) {
    tracker.eventQueue.push({
      event_type: "turn_end",
      actor_seat_id: prevSeat.seat_id,
    });
  }

  // Decrement turn-limited dice modifiers
  for (let i = session.dice_mods.length - 1; i >= 0; i--) {
    const m = session.dice_mods[i]!;
    if (m.remaining_turns !== null) {
      m.remaining_turns -= 1;
      if (m.remaining_turns <= 0) {
        session.dice_mods.splice(i, 1);
      }
    }
  }

  const n = session.seats.length;
  let attempts = 0;
  let wrapped = false;
  while (attempts < n + 1) {
    const nextIdx = (session.turn_seat_idx + 1) % n;
    if (nextIdx <= session.turn_seat_idx) {
      wrapped = true;
    }
    session.turn_seat_idx = nextIdx;
    const candidate = session.seats[nextIdx]!;
    if (candidate.skip_next_turn && attempts < n) {
      candidate.skip_next_turn = false;
      appendPublicLog(session, {
        type: "turn_skipped",
        seat_id: candidate.seat_id,
      });
      attempts += 1;
      continue;
    }
    break;
  }

  if (wrapped) {
    session.round += 1;
  }

  const nextSeat = getCurrentTurnSeat(session);
  if (emitEvents && nextSeat) {
    tracker.eventQueue.push({
      event_type: "turn_start",
      actor_seat_id: nextSeat.seat_id,
    });
  }
}

function drawCardsToSeat(
  session: TabletopSessionState,
  seat: TabletopSeatState,
  deckId: string,
  count: number,
  tracker: ExecTracker,
  failIfEmpty: boolean,
): number {
  const deck = session.decks[deckId];
  if (!deck) {
    if (failIfEmpty) {
      throw new TabletopEngineError("deck_not_found");
    }
    return 0;
  }

  let drawn = 0;
  for (let i = 0; i < count; i++) {
    if (deck.draw_pile.length === 0) {
      if (session.game.reshuffle_discard_on_empty && deck.discard_pile.length > 0) {
        deck.draw_pile.push(...deck.discard_pile.splice(0, deck.discard_pile.length));
        for (const c of deck.draw_pile) {
          c.owner_seat_id = null;
          c.revealed = false;
          c.visible_to_seats = [];
          c.stop_id = "";
        }
        fisherYatesShuffle(deck.draw_pile, tracker.rng);
      } else {
        break;
      }
    }
    const card = deck.draw_pile.pop();
    if (!card) {
      break;
    }
    card.owner_seat_id = seat.seat_id;
    card.revealed = false;
    card.visible_to_seats = [seat.seat_id];
    card.stop_id = "";
    seat.hand.push(card);
    drawn += 1;
  }

  if (drawn === 0 && failIfEmpty) {
    throw new TabletopEngineError("deck_empty");
  }

  if (drawn > 0) {
    // Public log strictly omits drawn card template/content!
    appendPublicLog(session, {
      type: "card_draw",
      seat_id: seat.seat_id,
      data: { deck_id: deckId, count: drawn },
    });
  }

  return drawn;
}

function executeRuleAction(
  session: TabletopSessionState,
  action: TabletopRuleAction,
  ev: RuleEventContext,
  tracker: ExecTracker,
): void {
  tracker.steps += 1;
  if (tracker.steps > MAX_STEPS_PER_ACTION) {
    throw new TabletopEngineError("rule_budget_exceeded");
  }

  switch (action.op) {
    case "move_piece": {
      const piece = resolvePiece(session, action.piece, ev);
      if (!piece) return;
      const fromStop = piece.stop_id;
      let toStop: string | undefined;
      if (action.steps !== undefined) {
        const stepCount =
          action.steps === "last_dice_value"
            ? session.last_dice?.value ?? 0
            : action.steps;
        toStop = advanceStopBySteps(session, fromStop, stepCount);
      } else {
        toStop = resolveStopId(session, action.to_stop, ev, piece);
      }
      if (!toStop || toStop === fromStop) return;
      const destDef = getStopDef(session, toStop);
      if (!destDef) return;
      piece.stop_id = toStop;
      piece.x = destDef.x;
      piece.y = destDef.y;
      piece.z = destDef.z;
      appendPublicLog(session, {
        type: "piece_move",
        seat_id: ev.actor_seat_id,
        data: { piece_id: piece.id, from: fromStop, to: toStop },
      });
      if (fromStop) {
        tracker.eventQueue.push({
          event_type: "stop_leave",
          actor_seat_id: ev.actor_seat_id,
          piece_id: piece.id,
          stop_id: fromStop,
          from_stop_id: fromStop,
          to_stop_id: toStop,
        });
      }
      tracker.eventQueue.push({
        event_type: "stop_enter",
        actor_seat_id: ev.actor_seat_id,
        piece_id: piece.id,
        stop_id: toStop,
        from_stop_id: fromStop,
        to_stop_id: toStop,
      });
      tracker.eventQueue.push({
        event_type: "piece_move",
        actor_seat_id: ev.actor_seat_id,
        piece_id: piece.id,
        from_stop_id: fromStop,
        to_stop_id: toStop,
        stop_id: toStop,
      });
      return;
    }

    case "spawn_piece": {
      if (session.pieces.length >= MAX_INSTANCES) {
        throw new TabletopEngineError("instance_limit_reached");
      }
      if (!action.template_id) return;
      const tpl = getPieceTemplate(session, action.template_id);
      if (!tpl) return;
      const stopId = resolveStopId(session, action.stop, ev) ?? session.game.stops[0]?.id ?? "";
      const stopDef = stopId ? getStopDef(session, stopId) : undefined;
      const ownerIds =
        action.owner === "shared"
          ? []
          : resolveSeatIds(session, action.owner, ev);
      const ownerSeatId = ownerIds.length > 0 ? ownerIds[0]! : null;
      const pieceId =
        action.piece_id && SAFE_ID_RE.test(action.piece_id) && !session.pieces.some((p) => p.id === action.piece_id)
          ? action.piece_id
          : allocUid(session, "pc");
      session.pieces.push({
        id: pieceId,
        template_id: tpl.id,
        owner_seat_id: ownerSeatId,
        stop_id: stopId,
        x: stopDef?.x ?? 0,
        y: stopDef?.y ?? 0,
        z: stopDef?.z ?? 0,
        attrs: { ...tpl.attrs, ...(action.attrs ?? {}) },
      });
      appendPublicLog(session, {
        type: "piece_spawn",
        seat_id: ownerSeatId,
        data: { piece_id: pieceId, template_id: tpl.id, stop_id: stopId },
      });
      return;
    }

    case "remove_piece": {
      const piece = resolvePiece(session, action.piece, ev);
      if (!piece) return;
      const idx = session.pieces.findIndex((p) => p.id === piece.id);
      if (idx >= 0) {
        session.pieces.splice(idx, 1);
        appendPublicLog(session, {
          type: "piece_remove",
          seat_id: ev.actor_seat_id,
          data: { piece_id: piece.id },
        });
      }
      return;
    }

    case "set_piece_attr": {
      const piece = resolvePiece(session, action.piece, ev);
      if (!piece || !action.attr || action.value === undefined) return;
      piece.attrs[action.attr] = action.value;
      return;
    }

    case "add_piece_attr": {
      const piece = resolvePiece(session, action.piece, ev);
      if (!piece || !action.attr || typeof action.delta !== "number") return;
      const cur = typeof piece.attrs[action.attr] === "number" ? (piece.attrs[action.attr] as number) : 0;
      piece.attrs[action.attr] = cur + action.delta;
      return;
    }

    case "draw_card": {
      const seatIds = resolveSeatIds(session, action.seat, ev);
      const deckId = action.deck_id ?? session.game.initial_hand_deck_id;
      const count = action.count ?? 1;
      for (const sid of seatIds) {
        const seat = getSeatById(session, sid);
        if (!seat) continue;
        const drawn = drawCardsToSeat(session, seat, deckId, count, tracker, false);
        if (drawn > 0) {
          tracker.eventQueue.push({
            event_type: "card_draw",
            actor_seat_id: seat.seat_id,
          });
        }
      }
      return;
    }

    case "discard_card": {
      const deckId = action.deck_id ?? session.game.initial_hand_deck_id;
      const deck = session.decks[deckId] ?? Object.values(session.decks)[0];
      if (!deck) return;
      const targetUid = action.card_uid === "event_card" ? ev.card_uid : action.card_uid;
      if (targetUid) {
        const tIdx = session.table_cards.findIndex((c) => c.card_uid === targetUid);
        if (tIdx >= 0) {
          const [card] = session.table_cards.splice(tIdx, 1);
          if (card) {
            card.revealed = true;
            deck.discard_pile.push(card);
          }
          return;
        }
      }
      const seatIds = resolveSeatIds(session, action.seat, ev);
      for (const sid of seatIds) {
        const seat = getSeatById(session, sid);
        if (!seat || seat.hand.length === 0) continue;
        let cIdx = -1;
        if (targetUid) {
          cIdx = seat.hand.findIndex((c) => c.card_uid === targetUid);
        } else if (action.index !== undefined && action.index < seat.hand.length) {
          cIdx = action.index;
        } else {
          cIdx = seat.hand.length - 1;
        }
        if (cIdx >= 0) {
          const [card] = seat.hand.splice(cIdx, 1);
          if (card) {
            card.revealed = true;
            deck.discard_pile.push(card);
            appendPublicLog(session, {
              type: "card_discard",
              seat_id: seat.seat_id,
              data: { deck_id: deck.id },
            });
          }
        }
      }
      return;
    }

    case "reveal_card": {
      const targetUid = action.card_uid === "event_card" ? ev.card_uid : action.card_uid;
      let card: TabletopCardInstance | undefined;
      if (targetUid) {
        card = session.table_cards.find((c) => c.card_uid === targetUid);
        if (!card) {
          for (const seat of session.seats) {
            const foundIdx = seat.hand.findIndex((c) => c.card_uid === targetUid);
            if (foundIdx >= 0) {
              card = seat.hand[foundIdx];
              if (action.visibility !== "seat") {
                seat.hand.splice(foundIdx, 1);
                session.table_cards.push(card!);
              }
              break;
            }
          }
        }
      } else {
        const seatIds = resolveSeatIds(session, action.seat, ev);
        const seat = seatIds[0] !== undefined ? getSeatById(session, seatIds[0]) : undefined;
        if (seat && seat.hand.length > 0) {
          card = seat.hand[0];
          if (action.visibility !== "seat") {
            seat.hand.shift();
            session.table_cards.push(card!);
          }
        }
      }
      if (!card) return;
      if (action.visibility === "seat") {
        const viewers = resolveSeatIds(session, action.target_seat ?? action.seat, ev);
        for (const vid of viewers) {
          if (!card.visible_to_seats.includes(vid)) {
            card.visible_to_seats.push(vid);
          }
          const viewerSeat = getSeatById(session, vid);
          const tpl = getCardTemplate(session, card.template_id);
          if (viewerSeat && tpl) {
            appendPrivateNotice(session, viewerSeat, `查看暗牌：${tpl.label}`, "card_peek");
          }
        }
      } else {
        card.revealed = true;
        const tpl = getCardTemplate(session, card.template_id);
        appendPublicLog(session, {
          type: "card_reveal",
          seat_id: card.owner_seat_id,
          data: { card_uid: card.card_uid, template_id: card.template_id, label: tpl?.label ?? card.template_id },
        });
      }
      return;
    }

    case "shuffle_deck": {
      const deckId = action.deck_id ?? session.game.initial_hand_deck_id;
      const deck = session.decks[deckId];
      if (!deck) return;
      if (action.include_discard && deck.discard_pile.length > 0) {
        deck.draw_pile.push(...deck.discard_pile.splice(0, deck.discard_pile.length));
        for (const c of deck.draw_pile) {
          c.owner_seat_id = null;
          c.revealed = false;
          c.visible_to_seats = [];
          c.stop_id = "";
        }
      }
      fisherYatesShuffle(deck.draw_pile, tracker.rng);
      appendPublicLog(session, {
        type: "deck_shuffle",
        seat_id: ev.actor_seat_id,
        data: { deck_id: deckId, draw_count: deck.draw_pile.length },
      });
      return;
    }

    case "roll_dice": {
      const dieId = action.die_id ?? session.game.dice_templates[0]?.id;
      if (!dieId) return;
      const die = getDieTemplate(session, dieId);
      if (!die) throw new TabletopEngineError("die_not_found");
      const rollRes = sampleEffectiveDie(die, session.dice_mods, tracker.rng);
      if (!rollRes.ok) {
        throw new TabletopEngineError(rollRes.error);
      }
      const seatIds = resolveSeatIds(session, action.seat, ev);
      const seatId = seatIds[0] ?? ev.actor_seat_id;
      session.last_dice = {
        die_id: die.id,
        seat_id: seatId,
        face_id: rollRes.face.id,
        label: rollRes.face.label,
        value: rollRes.face.value,
        tags: [...rollRes.face.tags],
        rolled_at_rev: session.rev,
      };
      appendPublicLog(session, {
        type: "dice_roll",
        seat_id: seatId,
        data: { die_id: die.id, face_id: rollRes.face.id, value: rollRes.face.value },
      });
      tracker.eventQueue.push({
        event_type: "dice_roll",
        actor_seat_id: seatId,
        die_id: die.id,
        face_id: rollRes.face.id,
        dice_value: rollRes.face.value,
        dice_tags: [...rollRes.face.tags],
      });
      return;
    }

    case "add_stop_tag": {
      const stopId = resolveStopId(session, action.stop, ev);
      if (!stopId || !action.tag || !SAFE_TAG_RE.test(action.tag)) return;
      const tags = (session.stop_tags[stopId] ??= []);
      if (!tags.includes(action.tag) && tags.length < 16) {
        tags.push(action.tag);
      }
      return;
    }

    case "remove_stop_tag": {
      const stopId = resolveStopId(session, action.stop, ev);
      if (!stopId || !action.tag) return;
      const tags = session.stop_tags[stopId];
      if (!tags) return;
      const idx = tags.indexOf(action.tag);
      if (idx >= 0) tags.splice(idx, 1);
      return;
    }

    case "add_score": {
      if (typeof action.delta !== "number" || !Number.isFinite(action.delta)) return;
      const seatIds = resolveSeatIds(session, action.seat, ev);
      for (const sid of seatIds) {
        const seat = getSeatById(session, sid);
        if (!seat) continue;
        seat.score += action.delta;
        appendPublicLog(session, {
          type: "score_change",
          seat_id: seat.seat_id,
          data: { delta: action.delta, score: seat.score },
        });
        tracker.eventQueue.push({
          event_type: "score_change",
          actor_seat_id: seat.seat_id,
        });
      }
      return;
    }

    case "set_var": {
      if (!action.var || !SAFE_ID_RE.test(action.var) || action.value === undefined) return;
      if (!(action.var in session.vars) && Object.keys(session.vars).length >= MAX_VARS) {
        throw new TabletopEngineError("var_limit_reached");
      }
      session.vars[action.var] = action.value;
      tracker.eventQueue.push({
        event_type: "var_change",
        actor_seat_id: ev.actor_seat_id,
        var_name: action.var,
      });
      return;
    }

    case "add_var": {
      if (!action.var || !SAFE_ID_RE.test(action.var) || typeof action.delta !== "number") return;
      if (!(action.var in session.vars) && Object.keys(session.vars).length >= MAX_VARS) {
        throw new TabletopEngineError("var_limit_reached");
      }
      const cur = typeof session.vars[action.var] === "number" ? (session.vars[action.var] as number) : 0;
      session.vars[action.var] = cur + action.delta;
      tracker.eventQueue.push({
        event_type: "var_change",
        actor_seat_id: ev.actor_seat_id,
        var_name: action.var,
      });
      return;
    }

    case "set_dice_mod": {
      if (!action.die_id || !action.face_id) return;
      const modId = action.mod_id ?? `${action.die_id}:${action.face_id}`;
      const existingIdx = session.dice_mods.findIndex((m) => m.mod_id === modId);
      if (action.clear) {
        if (existingIdx >= 0) {
          session.dice_mods.splice(existingIdx, 1);
        } else {
          for (let i = session.dice_mods.length - 1; i >= 0; i--) {
            const m = session.dice_mods[i]!;
            if (m.die_id === action.die_id && m.face_id === action.face_id) {
              session.dice_mods.splice(i, 1);
            }
          }
        }
        return;
      }
      const delta = typeof action.delta === "number" && Number.isFinite(action.delta) ? action.delta : 0;
      const nextMod: TabletopDiceMod = {
        mod_id: modId,
        die_id: action.die_id,
        face_id: action.face_id,
        delta,
        remaining_turns: action.duration_turns ?? null,
      };
      if (existingIdx >= 0) {
        session.dice_mods[existingIdx] = nextMod;
      } else if (session.dice_mods.length < 64) {
        session.dice_mods.push(nextMod);
      }
      return;
    }

    case "next_turn": {
      advanceTurnInternal(session, tracker, true);
      return;
    }

    case "skip_next_turn": {
      const seatIds = resolveSeatIds(session, action.seat, ev);
      for (const sid of seatIds) {
        const seat = getSeatById(session, sid);
        if (seat) {
          seat.skip_next_turn = true;
        }
      }
      return;
    }

    case "set_phase": {
      if (action.phase) {
        session.phase = sanitizeText(action.phase, 48) || session.phase;
      }
      return;
    }

    case "emit_public_notice": {
      if (action.text) {
        appendPublicLog(session, {
          type: "public_notice",
          seat_id: ev.actor_seat_id,
          ...(action.code ? { code: action.code } : {}),
          text: action.text,
        });
      }
      return;
    }

    case "emit_private_notice": {
      if (!action.text) return;
      const seatIds = resolveSeatIds(session, action.seat, ev);
      for (const sid of seatIds) {
        const seat = getSeatById(session, sid);
        if (seat) {
          appendPrivateNotice(session, seat, action.text, action.code);
        }
      }
      return;
    }

    case "declare_winner": {
      const seatIds = resolveSeatIds(session, action.seat, ev);
      const winnerSeat = seatIds[0] !== undefined ? getSeatById(session, seatIds[0]) : undefined;
      session.status = "ended";
      session.winner_seat_id = winnerSeat?.seat_id ?? null;
      session.winner_fp = winnerSeat?.fp_id ?? "";
      session.win_reason = action.reason ?? "victory";
      appendPublicLog(session, {
        type: "winner_declared",
        seat_id: session.winner_seat_id,
        text: session.win_reason,
      });
      return;
    }
  }
}

function matchesRuleFilter(rule: TabletopRuleDef, ev: RuleEventContext): boolean {
  const f = rule.filter;
  if (!f) return true;
  if (f.skill_id !== undefined && ev.skill_id !== f.skill_id) return false;
  if (f.die_id !== undefined && ev.die_id !== f.die_id) return false;
  if (f.var !== undefined && ev.var_name !== f.var) return false;
  if (f.stop_id !== undefined && ev.stop_id !== f.stop_id && ev.to_stop_id !== f.stop_id) {
    return false;
  }
  if (f.card_tag !== undefined && !(ev.card_tags ?? []).includes(f.card_tag)) return false;
  if (f.emote !== undefined && ev.emote !== f.emote) return false;
  if (f.action !== undefined && ev.action_name !== f.action) return false;
  return true;
}

function isSessionEnded(session: TabletopSessionState): boolean {
  return session.status === "ended";
}

function drainRuleEvents(session: TabletopSessionState, tracker: ExecTracker): void {
  if (session.play_mode !== "rules") {
    tracker.eventQueue.length = 0;
    return;
  }

  while (tracker.eventQueue.length > 0) {
    const ev = tracker.eventQueue.shift()!;
    tracker.dispatches += 1;
    if (tracker.dispatches > MAX_STEPS_PER_ACTION * 4) {
      throw new TabletopEngineError("rule_budget_exceeded");
    }

    for (const rule of session.game.rules) {
      if (isSessionEnded(session)) {
        return;
      }
      if (rule.on !== ev.event_type) {
        continue;
      }
      if (!matchesRuleFilter(rule, ev)) {
        continue;
      }
      const allPass = (rule.when ?? []).every((c) => evaluateCondition(session, c, ev));
      if (!allPass) {
        continue;
      }
      for (const act of rule.do) {
        if (isSessionEnded(session)) {
          return;
        }
        executeRuleAction(session, act, ev, tracker);
      }
    }
  }
}

// ============================================================================
// Public Session Mutation APIs (Start / ApplyAction / ApplyWorldEvent)
// ============================================================================

export interface TabletopMutationOptions {
  rngFloats?: readonly number[];
  nowMs?: number;
}

export type TabletopStartResult =
  | { ok: true; rev: number }
  | { ok: false; error: string; detail?: string };

export function startTabletopSession(
  session: TabletopSessionState,
  opts?: TabletopMutationOptions,
): TabletopStartResult {
  if (session.status === "playing") {
    return { ok: false, error: "already_started" };
  }
  const minRequired = session.play_mode === "free" ? 1 : session.game.min_players;
  if (session.seats.length < minRequired) {
    return {
      ok: false,
      error: "not_enough_players",
      detail: `need at least ${minRequired} players`,
    };
  }

  const snapshot = structuredClone(session);
  const nowMs = opts?.nowMs ?? Date.now();
  const rng = createTabletopRng(opts?.rngFloats);

  try {
    session.status = "playing";
    session.round = 1;
    session.phase = session.game.initial_phase;
    session.turn_seat_idx = 0;
    session.winner_seat_id = null;
    session.winner_fp = "";
    session.win_reason = "";
    session.pieces = [];
    session.decks = {};
    session.table_cards = [];
    session.dice_mods = [];
    session.last_dice = null;
    session.vars = { ...session.game.initial_vars };
    session.public_log = [];
    session.action_cache = [];
    session.stop_tags = {};
    for (const s of session.game.stops) {
      session.stop_tags[s.id] = [...s.tags];
    }
    for (const seat of session.seats) {
      seat.score = 0;
      seat.hand = [];
      seat.private_notices = [];
      seat.skip_next_turn = false;
    }

    // Spawn initial pieces
    for (const initPiece of session.game.initial_pieces) {
      const tpl = getPieceTemplate(session, initPiece.template_id);
      if (!tpl) continue;
      const stopDef = initPiece.stop_id ? getStopDef(session, initPiece.stop_id) : undefined;
      if (initPiece.owner_seat === "each_player") {
        for (const seat of session.seats) {
          if (session.pieces.length >= MAX_INSTANCES) {
            throw new TabletopEngineError("instance_limit_reached");
          }
          const pid = initPiece.id ? `${initPiece.id}_s${seat.seat_id}` : allocUid(session, "pc");
          session.pieces.push({
            id: pid,
            template_id: tpl.id,
            owner_seat_id: seat.seat_id,
            stop_id: initPiece.stop_id,
            x: stopDef?.x ?? 0,
            y: stopDef?.y ?? 0,
            z: stopDef?.z ?? 0,
            attrs: { ...tpl.attrs, ...(initPiece.attrs ?? {}) },
          });
        }
      } else {
        if (session.pieces.length >= MAX_INSTANCES) {
          throw new TabletopEngineError("instance_limit_reached");
        }
        const ownerSeatId =
          typeof initPiece.owner_seat === "number" && getSeatById(session, initPiece.owner_seat)
            ? initPiece.owner_seat
            : null;
        const pid = initPiece.id ?? allocUid(session, "pc");
        session.pieces.push({
          id: pid,
          template_id: tpl.id,
          owner_seat_id: ownerSeatId,
          stop_id: initPiece.stop_id,
          x: stopDef?.x ?? 0,
          y: stopDef?.y ?? 0,
          z: stopDef?.z ?? 0,
          attrs: { ...tpl.attrs, ...(initPiece.attrs ?? {}) },
        });
      }
    }

    // Initialize & Fisher-Yates shuffle decks
    for (const initDeck of session.game.initial_decks) {
      const cards: TabletopCardInstance[] = initDeck.cards.map((tplId) => ({
        card_uid: allocUid(session, "c"),
        template_id: tplId,
        owner_seat_id: null,
        revealed: false,
        visible_to_seats: [],
        stop_id: "",
      }));
      if (initDeck.shuffle) {
        fisherYatesShuffle(cards, rng);
      }
      session.decks[initDeck.id] = {
        id: initDeck.id,
        draw_pile: cards,
        discard_pile: [],
      };
    }

    const tracker: ExecTracker = {
      steps: 0,
      dispatches: 0,
      rng,
      nowMs,
      eventQueue: [],
    };

    // Deal initial private hands
    if (session.game.initial_hand_size > 0 && session.decks[session.game.initial_hand_deck_id]) {
      for (const seat of session.seats) {
        drawCardsToSeat(
          session,
          seat,
          session.game.initial_hand_deck_id,
          session.game.initial_hand_size,
          tracker,
          false,
        );
      }
    }

    session.rev += 1;
    session.updated_ms = nowMs;

    appendPublicLog(session, {
      type: "game_start",
      seat_id: getCurrentTurnSeat(session)?.seat_id ?? null,
    });

    if (session.play_mode === "rules") {
      const firstSeat = getCurrentTurnSeat(session);
      tracker.eventQueue.push({
        event_type: "game_start",
        actor_seat_id: firstSeat?.seat_id ?? null,
      });
      if (firstSeat) {
        tracker.eventQueue.push({
          event_type: "turn_start",
          actor_seat_id: firstSeat.seat_id,
        });
      }
      drainRuleEvents(session, tracker);
    }

    return { ok: true, rev: session.rev };
  } catch (err) {
    Object.assign(session, snapshot);
    const code = err instanceof TabletopEngineError ? err.code : "start_failed";
    return { ok: false, error: code };
  }
}

export interface TabletopActionInput {
  op: string;
  req_id: string;
  expected_rev: number;
  control_gen?: number;
  piece_id?: string;
  template_id?: string;
  to_stop_id?: string;
  stop_id?: string;
  skill_id?: string;
  target_piece_id?: string;
  target_stop_id?: string;
  target_seat_id?: number;
  card_uid?: string;
  deck_id?: string;
  count?: number;
  die_id?: string;
  answer?: string;
  reveal?: boolean;
  include_discard?: boolean;
  tag?: string;
  attr?: string;
  var?: string;
  value?: PrimitiveValue;
  delta?: number;
  seat_id?: number;
  owner_seat_id?: number | null;
  x?: number;
  y?: number;
  z?: number;
  attrs?: Record<string, PrimitiveValue>;
}

export type TabletopActionResult =
  | {
      ok: true;
      rev: number;
      idempotent_replay?: boolean;
      result_summary?: Record<string, PrimitiveValue>;
    }
  | {
      ok: false;
      error: string;
      rev: number;
      message?: string;
    };

function recordActionCache(
  session: TabletopSessionState,
  entry: TabletopActionCacheEntry,
): void {
  session.action_cache.push(entry);
  if (session.action_cache.length > MAX_ACTION_CACHE_ENTRIES) {
    session.action_cache.splice(0, session.action_cache.length - MAX_ACTION_CACHE_ENTRIES);
  }
}

export function applyTabletopAction(
  session: TabletopSessionState,
  actorFp: string,
  input: TabletopActionInput,
  opts?: TabletopMutationOptions,
): TabletopActionResult {
  if (typeof input.req_id !== "string" || !SAFE_ID_RE.test(input.req_id)) {
    return { ok: false, error: "invalid_req_id", rev: session.rev };
  }
  if (
    typeof input.expected_rev !== "number" ||
    !Number.isInteger(input.expected_rev) ||
    input.expected_rev < 0
  ) {
    return { ok: false, error: "invalid_expected_rev", rev: session.rev };
  }
  if (typeof input.op !== "string" || input.op.length === 0) {
    return { ok: false, error: "invalid_op", rev: session.rev };
  }

  // 1. Idempotency cache check BEFORE expected_rev check so network retries succeed cleanly
  const cacheKey = `${actorFp}:${input.req_id}`;
  const cached = session.action_cache.find((e) => e.cache_key === cacheKey);
  if (cached) {
    return {
      ok: true,
      rev: cached.rev,
      idempotent_replay: true,
      ...(cached.result_summary ? { result_summary: { ...cached.result_summary } } : {}),
    };
  }

  // 2. Seat membership check
  const actorSeat = getSeatByFp(session, actorFp);
  if (!actorSeat) {
    return { ok: false, error: "not_seated", rev: session.rev };
  }

  // 3. Optimistic concurrency check
  if (input.expected_rev !== session.rev) {
    return { ok: false, error: "rev_mismatch", rev: session.rev };
  }

  // 4. Optional control_gen preemption check (player > agent > autonomy)
  if (input.control_gen !== undefined) {
    if (
      typeof input.control_gen !== "number" ||
      !Number.isInteger(input.control_gen) ||
      input.control_gen < 0
    ) {
      return { ok: false, error: "invalid_control_gen", rev: session.rev };
    }
    if (input.control_gen < actorSeat.last_control_gen) {
      return { ok: false, error: "stale_control_gen", rev: session.rev };
    }
  }

  // 5. Game status & mode op validation
  if (session.status !== "playing") {
    return {
      ok: false,
      error: session.status === "ended" ? "game_ended" : "game_not_started",
      rev: session.rev,
    };
  }

  if (session.play_mode === "rules" && !RULES_MODE_OP_SET.has(input.op)) {
    return { ok: false, error: "op_not_allowed_in_rules_mode", rev: session.rev };
  }
  if (session.play_mode === "free" && !FREE_MODE_OP_SET.has(input.op)) {
    return { ok: false, error: "op_not_allowed_in_free_mode", rev: session.rev };
  }

  // 6. Atomic snapshot before any mutation (Advisor Red Line #2)
  const snapshot = structuredClone(session);
  const nowMs = opts?.nowMs ?? Date.now();
  const rng = createTabletopRng(opts?.rngFloats);
  const tracker: ExecTracker = {
    steps: 0,
    dispatches: 0,
    rng,
    nowMs,
    eventQueue: [],
  };

  try {
    session.rev += 1;
    session.updated_ms = nowMs;
    const liveActor = getSeatByFp(session, actorFp)!;
    if (input.control_gen !== undefined && input.control_gen > liveActor.last_control_gen) {
      liveActor.last_control_gen = input.control_gen;
    }

    const resultSummary: Record<string, PrimitiveValue> = {};

    if (session.play_mode === "rules") {
      const turnSeat = getCurrentTurnSeat(session);
      const isMyTurn = turnSeat?.seat_id === liveActor.seat_id;

      switch (input.op as RulesModeOp) {
        case "move_piece": {
          if (!isMyTurn) throw new TabletopEngineError("not_your_turn");
          if (typeof input.piece_id !== "string" || typeof input.to_stop_id !== "string") {
            throw new TabletopEngineError("invalid_params");
          }
          const piece = session.pieces.find((p) => p.id === input.piece_id);
          if (!piece) throw new TabletopEngineError("piece_not_found");
          if (piece.owner_seat_id !== null && piece.owner_seat_id !== liveActor.seat_id) {
            throw new TabletopEngineError("not_piece_owner");
          }
          const destStop = getStopDef(session, input.to_stop_id);
          if (!destStop) throw new TabletopEngineError("stop_not_found");
          const fromStop = piece.stop_id;
          const fromDef = fromStop ? getStopDef(session, fromStop) : undefined;
          if (
            !session.game.allow_free_stop_move &&
            fromDef &&
            fromDef.next.length > 0 &&
            !fromDef.next.includes(destStop.id)
          ) {
            throw new TabletopEngineError("illegal_stop_move");
          }
          piece.stop_id = destStop.id;
          piece.x = destStop.x;
          piece.y = destStop.y;
          piece.z = destStop.z;
          resultSummary.piece_id = piece.id;
          resultSummary.to_stop_id = destStop.id;
          appendPublicLog(session, {
            type: "piece_move",
            seat_id: liveActor.seat_id,
            data: { piece_id: piece.id, from: fromStop, to: destStop.id },
          });
          if (fromStop) {
            tracker.eventQueue.push({
              event_type: "stop_leave",
              actor_seat_id: liveActor.seat_id,
              piece_id: piece.id,
              stop_id: fromStop,
              from_stop_id: fromStop,
              to_stop_id: destStop.id,
            });
          }
          tracker.eventQueue.push({
            event_type: "stop_enter",
            actor_seat_id: liveActor.seat_id,
            piece_id: piece.id,
            stop_id: destStop.id,
            from_stop_id: fromStop,
            to_stop_id: destStop.id,
          });
          tracker.eventQueue.push({
            event_type: "piece_move",
            actor_seat_id: liveActor.seat_id,
            piece_id: piece.id,
            from_stop_id: fromStop,
            to_stop_id: destStop.id,
            stop_id: destStop.id,
          });
          break;
        }

        case "use_skill": {
          if (!isMyTurn) throw new TabletopEngineError("not_your_turn");
          if (typeof input.piece_id !== "string" || typeof input.skill_id !== "string") {
            throw new TabletopEngineError("invalid_params");
          }
          const piece = session.pieces.find((p) => p.id === input.piece_id);
          if (!piece) throw new TabletopEngineError("piece_not_found");
          if (piece.owner_seat_id !== null && piece.owner_seat_id !== liveActor.seat_id) {
            throw new TabletopEngineError("not_piece_owner");
          }
          const tpl = getPieceTemplate(session, piece.template_id);
          const skill = tpl?.skills.find((s) => s.id === input.skill_id);
          if (!skill) throw new TabletopEngineError("skill_not_found");
          if (skill.cost_attr && skill.cost_amount && skill.cost_amount > 0) {
            const curVal = piece.attrs[skill.cost_attr];
            if (typeof curVal !== "number" || curVal < skill.cost_amount) {
              throw new TabletopEngineError("insufficient_skill_cost");
            }
            piece.attrs[skill.cost_attr] = curVal - skill.cost_amount;
          }
          resultSummary.piece_id = piece.id;
          resultSummary.skill_id = skill.id;
          appendPublicLog(session, {
            type: "piece_skill",
            seat_id: liveActor.seat_id,
            data: { piece_id: piece.id, skill_id: skill.id },
          });
          tracker.eventQueue.push({
            event_type: "piece_skill",
            actor_seat_id: liveActor.seat_id,
            piece_id: piece.id,
            skill_id: skill.id,
            target_piece_id: input.target_piece_id,
            stop_id: input.target_stop_id ?? piece.stop_id,
            target_seat_id: input.target_seat_id ?? null,
          });
          break;
        }

        case "play_card": {
          if (!isMyTurn) throw new TabletopEngineError("not_your_turn");
          if (typeof input.card_uid !== "string") {
            throw new TabletopEngineError("invalid_params");
          }
          const cardIdx = liveActor.hand.findIndex((c) => c.card_uid === input.card_uid);
          if (cardIdx < 0) {
            // Identical error whether nonexistent or held by another player -> zero side-channel!
            throw new TabletopEngineError("card_not_in_hand");
          }
          const [card] = liveActor.hand.splice(cardIdx, 1);
          const tpl = getCardTemplate(session, card!.template_id);
          const revealed = input.reveal !== false;
          card!.revealed = revealed;
          card!.owner_seat_id = liveActor.seat_id;
          card!.stop_id = typeof input.target_stop_id === "string" ? input.target_stop_id : "";

          if (session.game.play_to_discard && revealed) {
            const deckId = input.deck_id ?? session.game.initial_hand_deck_id;
            const deck = session.decks[deckId] ?? Object.values(session.decks)[0];
            if (deck) {
              deck.discard_pile.push(card!);
            } else {
              session.table_cards.push(card!);
            }
          } else {
            session.table_cards.push(card!);
          }

          resultSummary.card_uid = card!.card_uid;
          resultSummary.revealed = revealed;
          appendPublicLog(session, {
            type: "card_play",
            seat_id: liveActor.seat_id,
            data: revealed
              ? { card_uid: card!.card_uid, template_id: card!.template_id, label: tpl?.label ?? card!.template_id }
              : { card_uid: card!.card_uid, face_down: true },
          });
          tracker.eventQueue.push({
            event_type: "card_play",
            actor_seat_id: liveActor.seat_id,
            target_seat_id: input.target_seat_id ?? null,
            target_piece_id: input.target_piece_id,
            stop_id: card!.stop_id || undefined,
            card_uid: card!.card_uid,
            card_template_id: card!.template_id,
            card_tags: tpl ? [...tpl.tags] : [],
          });
          break;
        }

        case "draw_card": {
          if (!isMyTurn) throw new TabletopEngineError("not_your_turn");
          const deckId = input.deck_id ?? session.game.initial_hand_deck_id;
          const count =
            typeof input.count === "number" && Number.isInteger(input.count)
              ? Math.max(1, Math.min(5, input.count))
              : 1;
          const drawn = drawCardsToSeat(session, liveActor, deckId, count, tracker, true);
          resultSummary.drawn = drawn;
          resultSummary.deck_id = deckId;
          tracker.eventQueue.push({
            event_type: "card_draw",
            actor_seat_id: liveActor.seat_id,
          });
          break;
        }

        case "roll_dice": {
          if (!isMyTurn) throw new TabletopEngineError("not_your_turn");
          const dieId =
            typeof input.die_id === "string"
              ? input.die_id
              : session.game.dice_templates.length === 1
                ? session.game.dice_templates[0]!.id
                : "";
          const die = getDieTemplate(session, dieId);
          if (!die) throw new TabletopEngineError("die_not_found");
          const rollRes = sampleEffectiveDie(die, session.dice_mods, rng);
          if (!rollRes.ok) {
            throw new TabletopEngineError(rollRes.error);
          }
          session.last_dice = {
            die_id: die.id,
            seat_id: liveActor.seat_id,
            face_id: rollRes.face.id,
            label: rollRes.face.label,
            value: rollRes.face.value,
            tags: [...rollRes.face.tags],
            rolled_at_rev: session.rev,
          };
          resultSummary.die_id = die.id;
          resultSummary.face_id = rollRes.face.id;
          resultSummary.value = rollRes.face.value;
          appendPublicLog(session, {
            type: "dice_roll",
            seat_id: liveActor.seat_id,
            data: { die_id: die.id, face_id: rollRes.face.id, value: rollRes.face.value },
          });
          tracker.eventQueue.push({
            event_type: "dice_roll",
            actor_seat_id: liveActor.seat_id,
            die_id: die.id,
            face_id: rollRes.face.id,
            dice_value: rollRes.face.value,
            dice_tags: [...rollRes.face.tags],
          });
          break;
        }

        case "submit_answer": {
          if (!session.game.allow_submit_answer) {
            throw new TabletopEngineError("answer_not_allowed");
          }
          if (session.game.turn_strict_answer && !isMyTurn) {
            throw new TabletopEngineError("not_your_turn");
          }
          const cleanAnswer = sanitizeText(input.answer, 96);
          if (cleanAnswer.length === 0) {
            throw new TabletopEngineError("empty_answer");
          }
          resultSummary.submitted = true;
          appendPublicLog(session, {
            type: "table_answer_submitted",
            seat_id: liveActor.seat_id,
          });
          tracker.eventQueue.push({
            event_type: "table_answer_submitted",
            actor_seat_id: liveActor.seat_id,
            answer: cleanAnswer,
          });
          break;
        }

        case "end_turn": {
          if (!isMyTurn) throw new TabletopEngineError("not_your_turn");
          advanceTurnInternal(session, tracker, true);
          resultSummary.next_turn_seat_id = getCurrentTurnSeat(session)?.seat_id ?? 0;
          break;
        }
      }

      drainRuleEvents(session, tracker);
    } else {
      // Free mode (sandbox tabletop manipulation; zero rule cascade, strict seat privacy!)
      switch (input.op as FreeModeOp) {
        case "free_move_piece": {
          if (typeof input.piece_id !== "string") throw new TabletopEngineError("invalid_params");
          const piece = session.pieces.find((p) => p.id === input.piece_id);
          if (!piece) throw new TabletopEngineError("piece_not_found");
          if (typeof input.to_stop_id === "string" && input.to_stop_id !== "") {
            const destStop = getStopDef(session, input.to_stop_id);
            if (!destStop) throw new TabletopEngineError("stop_not_found");
            piece.stop_id = destStop.id;
            piece.x = typeof input.x === "number" && Number.isFinite(input.x) ? input.x : destStop.x;
            piece.y = typeof input.y === "number" && Number.isFinite(input.y) ? input.y : destStop.y;
            piece.z = typeof input.z === "number" && Number.isFinite(input.z) ? input.z : destStop.z;
          } else {
            if (typeof input.x === "number" && Number.isFinite(input.x)) piece.x = input.x;
            if (typeof input.y === "number" && Number.isFinite(input.y)) piece.y = input.y;
            if (typeof input.z === "number" && Number.isFinite(input.z)) piece.z = input.z;
          }
          resultSummary.piece_id = piece.id;
          resultSummary.stop_id = piece.stop_id;
          break;
        }

        case "free_spawn_piece": {
          if (session.pieces.length >= MAX_INSTANCES) {
            throw new TabletopEngineError("instance_limit_reached");
          }
          if (typeof input.template_id !== "string") throw new TabletopEngineError("invalid_params");
          const tpl = getPieceTemplate(session, input.template_id);
          if (!tpl) throw new TabletopEngineError("piece_template_not_found");
          const stopId = typeof input.stop_id === "string" ? input.stop_id : "";
          const stopDef = stopId ? getStopDef(session, stopId) : undefined;
          if (stopId && !stopDef) throw new TabletopEngineError("stop_not_found");
          const ownerSeatId =
            input.owner_seat_id === null
              ? null
              : typeof input.owner_seat_id === "number" && getSeatById(session, input.owner_seat_id)
                ? input.owner_seat_id
                : liveActor.seat_id;
          const attrsRes = parsePrimitiveMap(input.attrs, 16);
          if (!attrsRes.ok) throw new TabletopEngineError("invalid_params");
          const pid = allocUid(session, "pc");
          session.pieces.push({
            id: pid,
            template_id: tpl.id,
            owner_seat_id: ownerSeatId,
            stop_id: stopId,
            x: typeof input.x === "number" && Number.isFinite(input.x) ? input.x : stopDef?.x ?? 0,
            y: typeof input.y === "number" && Number.isFinite(input.y) ? input.y : stopDef?.y ?? 0,
            z: typeof input.z === "number" && Number.isFinite(input.z) ? input.z : stopDef?.z ?? 0,
            attrs: { ...tpl.attrs, ...attrsRes.map },
          });
          resultSummary.piece_id = pid;
          break;
        }

        case "free_remove_piece": {
          if (typeof input.piece_id !== "string") throw new TabletopEngineError("invalid_params");
          const idx = session.pieces.findIndex((p) => p.id === input.piece_id);
          if (idx < 0) throw new TabletopEngineError("piece_not_found");
          session.pieces.splice(idx, 1);
          resultSummary.piece_id = input.piece_id;
          break;
        }

        case "free_set_piece_attr": {
          if (typeof input.piece_id !== "string" || typeof input.attr !== "string" || !SAFE_ID_RE.test(input.attr)) {
            throw new TabletopEngineError("invalid_params");
          }
          const piece = session.pieces.find((p) => p.id === input.piece_id);
          if (!piece) throw new TabletopEngineError("piece_not_found");
          const pv = parsePrimitive(input.value);
          if (pv === null) throw new TabletopEngineError("invalid_params");
          piece.attrs[input.attr] = pv;
          resultSummary.piece_id = piece.id;
          break;
        }

        case "free_draw_card": {
          const deckId = input.deck_id ?? session.game.initial_hand_deck_id;
          const count =
            typeof input.count === "number" && Number.isInteger(input.count)
              ? Math.max(1, Math.min(5, input.count))
              : 1;
          const drawn = drawCardsToSeat(session, liveActor, deckId, count, tracker, true);
          resultSummary.drawn = drawn;
          break;
        }

        case "free_play_card": {
          if (typeof input.card_uid !== "string") throw new TabletopEngineError("invalid_params");
          const idx = liveActor.hand.findIndex((c) => c.card_uid === input.card_uid);
          if (idx < 0) throw new TabletopEngineError("card_not_in_hand");
          const [card] = liveActor.hand.splice(idx, 1);
          const revealed = input.reveal !== false;
          card!.revealed = revealed;
          card!.owner_seat_id = liveActor.seat_id;
          card!.stop_id = typeof input.target_stop_id === "string" ? input.target_stop_id : "";
          session.table_cards.push(card!);
          resultSummary.card_uid = card!.card_uid;
          resultSummary.revealed = revealed;
          const tpl = getCardTemplate(session, card!.template_id);
          appendPublicLog(session, {
            type: "card_play",
            seat_id: liveActor.seat_id,
            data: revealed
              ? { card_uid: card!.card_uid, template_id: card!.template_id, label: tpl?.label ?? card!.template_id }
              : { card_uid: card!.card_uid, face_down: true },
          });
          break;
        }

        case "free_discard_card": {
          if (typeof input.card_uid !== "string") throw new TabletopEngineError("invalid_params");
          const deckId = input.deck_id ?? session.game.initial_hand_deck_id;
          const deck = session.decks[deckId] ?? Object.values(session.decks)[0];
          if (!deck) throw new TabletopEngineError("deck_not_found");

          // Can discard from own hand OR from public/own table_cards (never from another player's hand!)
          const hIdx = liveActor.hand.findIndex((c) => c.card_uid === input.card_uid);
          let card: TabletopCardInstance | undefined;
          if (hIdx >= 0) {
            card = liveActor.hand.splice(hIdx, 1)[0];
          } else {
            const tIdx = session.table_cards.findIndex(
              (c) => c.card_uid === input.card_uid && (c.revealed || c.owner_seat_id === liveActor.seat_id),
            );
            if (tIdx >= 0) {
              card = session.table_cards.splice(tIdx, 1)[0];
            }
          }
          if (!card) throw new TabletopEngineError("card_not_in_hand");
          card.revealed = true;
          deck.discard_pile.push(card);
          resultSummary.card_uid = card.card_uid;
          break;
        }

        case "free_reveal_card": {
          if (typeof input.card_uid !== "string") throw new TabletopEngineError("invalid_params");
          // Owner can reveal a card from their own hand or their own face-down table card
          const hIdx = liveActor.hand.findIndex((c) => c.card_uid === input.card_uid);
          let card: TabletopCardInstance | undefined;
          if (hIdx >= 0) {
            card = liveActor.hand.splice(hIdx, 1)[0];
            card!.revealed = true;
            session.table_cards.push(card!);
          } else {
            const tCard = session.table_cards.find(
              (c) => c.card_uid === input.card_uid && c.owner_seat_id === liveActor.seat_id,
            );
            if (tCard) {
              tCard.revealed = true;
              card = tCard;
            }
          }
          if (!card) throw new TabletopEngineError("card_not_in_hand");
          const tpl = getCardTemplate(session, card.template_id);
          appendPublicLog(session, {
            type: "card_reveal",
            seat_id: liveActor.seat_id,
            data: { card_uid: card.card_uid, template_id: card.template_id, label: tpl?.label ?? card.template_id },
          });
          resultSummary.card_uid = card.card_uid;
          break;
        }

        case "free_shuffle_deck": {
          const deckId = input.deck_id ?? session.game.initial_hand_deck_id;
          const deck = session.decks[deckId];
          if (!deck) throw new TabletopEngineError("deck_not_found");
          if (input.include_discard && deck.discard_pile.length > 0) {
            deck.draw_pile.push(...deck.discard_pile.splice(0, deck.discard_pile.length));
            for (const c of deck.draw_pile) {
              c.owner_seat_id = null;
              c.revealed = false;
              c.visible_to_seats = [];
              c.stop_id = "";
            }
          }
          fisherYatesShuffle(deck.draw_pile, rng);
          resultSummary.deck_id = deckId;
          resultSummary.draw_count = deck.draw_pile.length;
          break;
        }

        case "free_roll_dice": {
          const dieId =
            typeof input.die_id === "string"
              ? input.die_id
              : session.game.dice_templates.length === 1
                ? session.game.dice_templates[0]!.id
                : "";
          const die = getDieTemplate(session, dieId);
          if (!die) throw new TabletopEngineError("die_not_found");
          const rollRes = sampleEffectiveDie(die, session.dice_mods, rng);
          if (!rollRes.ok) throw new TabletopEngineError(rollRes.error);
          session.last_dice = {
            die_id: die.id,
            seat_id: liveActor.seat_id,
            face_id: rollRes.face.id,
            label: rollRes.face.label,
            value: rollRes.face.value,
            tags: [...rollRes.face.tags],
            rolled_at_rev: session.rev,
          };
          resultSummary.die_id = die.id;
          resultSummary.face_id = rollRes.face.id;
          resultSummary.value = rollRes.face.value;
          appendPublicLog(session, {
            type: "dice_roll",
            seat_id: liveActor.seat_id,
            data: { die_id: die.id, face_id: rollRes.face.id, value: rollRes.face.value },
          });
          break;
        }

        case "free_toggle_stop_tag": {
          if (typeof input.stop_id !== "string" || typeof input.tag !== "string" || !SAFE_TAG_RE.test(input.tag)) {
            throw new TabletopEngineError("invalid_params");
          }
          if (!getStopDef(session, input.stop_id)) throw new TabletopEngineError("stop_not_found");
          const tags = (session.stop_tags[input.stop_id] ??= []);
          const idx = tags.indexOf(input.tag);
          if (idx >= 0) {
            tags.splice(idx, 1);
            resultSummary.enabled = false;
          } else {
            if (tags.length >= 16) throw new TabletopEngineError("stop_tag_limit");
            tags.push(input.tag);
            resultSummary.enabled = true;
          }
          break;
        }

        case "free_add_score": {
          if (typeof input.delta !== "number" || !Number.isFinite(input.delta)) {
            throw new TabletopEngineError("invalid_params");
          }
          const targetSeat =
            input.seat_id !== undefined ? getSeatById(session, input.seat_id) : liveActor;
          if (!targetSeat) throw new TabletopEngineError("seat_not_found");
          targetSeat.score += input.delta;
          resultSummary.seat_id = targetSeat.seat_id;
          resultSummary.score = targetSeat.score;
          break;
        }

        case "free_set_var": {
          if (typeof input.var !== "string" || !SAFE_ID_RE.test(input.var)) {
            throw new TabletopEngineError("invalid_params");
          }
          const pv = parsePrimitive(input.value);
          if (pv === null) throw new TabletopEngineError("invalid_params");
          if (!(input.var in session.vars) && Object.keys(session.vars).length >= MAX_VARS) {
            throw new TabletopEngineError("var_limit_reached");
          }
          session.vars[input.var] = pv;
          resultSummary.var = input.var;
          break;
        }

        case "free_next_turn": {
          advanceTurnInternal(session, tracker, false);
          resultSummary.next_turn_seat_id = getCurrentTurnSeat(session)?.seat_id ?? 0;
          break;
        }
      }
    }

    recordActionCache(session, {
      cache_key: cacheKey,
      req_id: input.req_id,
      actor_fp: actorFp,
      op: input.op,
      rev: session.rev,
      ...(Object.keys(resultSummary).length > 0 ? { result_summary: resultSummary } : {}),
    });

    return {
      ok: true,
      rev: session.rev,
      ...(Object.keys(resultSummary).length > 0 ? { result_summary: resultSummary } : {}),
    };
  } catch (err) {
    // Atomic rollback of ALL mutations on error or rule budget overflow!
    Object.assign(session, snapshot);
    const code = err instanceof TabletopEngineError ? err.code : "action_failed";
    return { ok: false, error: code, rev: session.rev };
  }
}

export type TabletopWorldEventResult =
  | { ok: true; changed: boolean; rev: number }
  | { ok: false; error: string; rev: number };

export function applyTabletopWorldEvent(
  session: TabletopSessionState,
  evtType: TabletopWorldEvent,
  payload: Record<string, unknown>,
  opts?: TabletopMutationOptions,
): TabletopWorldEventResult {
  if (!isWhitelistedWorldEvent(evtType)) {
    return { ok: false, error: "invalid_world_event", rev: session.rev };
  }
  if (session.status !== "playing") {
    return { ok: true, changed: false, rev: session.rev };
  }

  const snapshot = structuredClone(session);
  const nowMs = opts?.nowMs ?? Date.now();
  const rng = createTabletopRng(opts?.rngFloats);

  try {
    session.rev += 1;
    session.updated_ms = nowMs;
    let worldChanged = false;
    const ev: RuleEventContext = {
      event_type: evtType,
      actor_seat_id: null,
    };

    if (typeof payload.actor_fp === "string") {
      const seat = getSeatByFp(session, payload.actor_fp);
      if (seat) {
        ev.actor_seat_id = seat.seat_id;
      }
    }

    switch (evtType) {
      case "world_weather_changed": {
        const weather = sanitizeText(payload.weather, 32);
        if (weather && session.world.weather !== weather) {
          session.world.weather = weather;
          worldChanged = true;
        }
        break;
      }
      case "world_time_phase": {
        const tp = sanitizeText(payload.time_phase ?? payload.phase, 32);
        if (tp && session.world.time_phase !== tp) {
          session.world.time_phase = tp;
          worldChanged = true;
        }
        break;
      }
      case "world_tide_changed": {
        const tide = sanitizeText(payload.tide, 32);
        if (tide && session.world.tide !== tide) {
          session.world.tide = tide;
          worldChanged = true;
        }
        break;
      }
      case "world_wind_changed": {
        if (typeof payload.wind === "number" && Number.isFinite(payload.wind)) {
          const w = Math.max(0, Math.min(100, Math.round(payload.wind * 10) / 10));
          if (session.world.wind !== w) {
            session.world.wind = w;
            worldChanged = true;
          }
        }
        break;
      }
      case "world_actor_emote": {
        const emote = sanitizeText(payload.emote, 32);
        const actorFp = typeof payload.actor_fp === "string" ? payload.actor_fp : "";
        if (emote) {
          session.world.last_emote = { actor_fp: actorFp, emote, at_ms: nowMs };
          ev.emote = emote;
          worldChanged = true;
        }
        break;
      }
      case "world_actor_action": {
        const actionName = sanitizeText(payload.action, 48);
        const actorFp = typeof payload.actor_fp === "string" ? payload.actor_fp : "";
        if (actionName) {
          session.world.last_action = { actor_fp: actorFp, action: actionName, at_ms: nowMs };
          ev.action_name = actionName;
          worldChanged = true;
        }
        break;
      }
    }

    const tracker: ExecTracker = {
      steps: 0,
      dispatches: 0,
      rng,
      nowMs,
      eventQueue: [ev],
    };

    const hasListeningRule =
      session.play_mode === "rules" &&
      session.game.rules.some((r) => r.on === evtType);

    if (hasListeningRule) {
      drainRuleEvents(session, tracker);
    }

    if (!worldChanged && tracker.steps === 0) {
      Object.assign(session, snapshot);
      return { ok: true, changed: false, rev: session.rev };
    }

    return { ok: true, changed: true, rev: session.rev };
  } catch (err) {
    Object.assign(session, snapshot);
    const code = err instanceof TabletopEngineError ? err.code : "world_event_failed";
    return { ok: false, error: code, rev: session.rev };
  }
}

// ============================================================================
// Strict Per-Seat Privacy Projection: buildViewFor(viewerFp) (Advisor Red Line #3)
// ============================================================================

function toPublicCardView(
  session: TabletopSessionState,
  card: TabletopCardInstance,
): PublicCardView {
  const tpl = getCardTemplate(session, card.template_id);
  return {
    card_uid: card.card_uid,
    template_id: card.template_id,
    label: tpl?.label ?? card.template_id,
    tags: tpl ? [...tpl.tags] : [],
    attrs: tpl ? { ...tpl.attrs } : {},
    text: tpl?.text ?? "",
    owner_seat_id: card.owner_seat_id,
    revealed: card.revealed,
    stop_id: card.stop_id,
  };
}

function toPrivateCardView(
  session: TabletopSessionState,
  card: TabletopCardInstance,
): PrivateCardView {
  const tpl = getCardTemplate(session, card.template_id);
  return {
    card_uid: card.card_uid,
    template_id: card.template_id,
    label: tpl?.label ?? card.template_id,
    tags: tpl ? [...tpl.tags] : [],
    attrs: tpl ? { ...tpl.attrs } : {},
    text: tpl?.text ?? "",
  };
}

function buildLegalActionsForSeat(
  session: TabletopSessionState,
  seat: TabletopSeatState,
  diceOdds: Record<string, EffectiveDieDistribution>,
): TabletopLegalActionHint[] {
  if (session.status !== "playing") {
    return [];
  }

  const validDieIds = Object.values(diceOdds)
    .filter((d) => d.valid)
    .map((d) => d.die_id);

  const nonEmptyDeckIds = Object.values(session.decks)
    .filter(
      (d) =>
        d.draw_pile.length > 0 ||
        (session.game.reshuffle_discard_on_empty && d.discard_pile.length > 0),
    )
    .map((d) => d.id);

  const myCardUids = seat.hand.map((c) => c.card_uid);

  if (session.play_mode === "free") {
    const hints: TabletopLegalActionHint[] = [];
    const pieceIds = session.pieces.map((p) => p.id);
    if (pieceIds.length > 0) {
      hints.push({ op: "free_move_piece", piece_ids: pieceIds });
      hints.push({ op: "free_remove_piece", piece_ids: pieceIds });
      hints.push({ op: "free_set_piece_attr", piece_ids: pieceIds });
    }
    if (session.game.piece_templates.length > 0 && session.pieces.length < MAX_INSTANCES) {
      hints.push({ op: "free_spawn_piece" });
    }
    if (nonEmptyDeckIds.length > 0) {
      hints.push({ op: "free_draw_card", deck_ids: nonEmptyDeckIds });
    }
    if (Object.keys(session.decks).length > 0) {
      hints.push({ op: "free_shuffle_deck", deck_ids: Object.keys(session.decks) });
    }
    if (myCardUids.length > 0) {
      hints.push({ op: "free_play_card", card_uids: myCardUids });
      hints.push({ op: "free_discard_card", card_uids: myCardUids });
    }
    const revealableUids = [
      ...myCardUids,
      ...session.table_cards
        .filter((c) => !c.revealed && c.owner_seat_id === seat.seat_id)
        .map((c) => c.card_uid),
    ];
    if (revealableUids.length > 0) {
      hints.push({ op: "free_reveal_card", card_uids: revealableUids });
    }
    if (validDieIds.length > 0) {
      hints.push({ op: "free_roll_dice", die_ids: validDieIds });
    }
    if (session.game.stops.length > 0) {
      hints.push({ op: "free_toggle_stop_tag", stop_ids: session.game.stops.map((s) => s.id) });
    }
    hints.push({ op: "free_add_score" });
    hints.push({ op: "free_set_var" });
    hints.push({ op: "free_next_turn" });
    return hints;
  }

  // Rules mode: strictly filtered to actor's own seat, turn, hand & owned pieces!
  const hints: TabletopLegalActionHint[] = [];
  const turnSeat = getCurrentTurnSeat(session);
  const isMyTurn = turnSeat?.seat_id === seat.seat_id;

  if (isMyTurn) {
    const ownedPieces = session.pieces.filter(
      (p) => p.owner_seat_id === seat.seat_id || p.owner_seat_id === null,
    );
    if (ownedPieces.length > 0 && session.game.stops.length > 0) {
      hints.push({
        op: "move_piece",
        piece_ids: ownedPieces.map((p) => p.id),
      });
    }
    const skillIds: string[] = [];
    for (const p of ownedPieces) {
      const tpl = getPieceTemplate(session, p.template_id);
      if (!tpl) continue;
      for (const sk of tpl.skills) {
        const affordable =
          !sk.cost_attr ||
          !sk.cost_amount ||
          (typeof p.attrs[sk.cost_attr] === "number" && (p.attrs[sk.cost_attr] as number) >= sk.cost_amount);
        if (affordable && !skillIds.includes(sk.id)) {
          skillIds.push(sk.id);
        }
      }
    }
    if (skillIds.length > 0) {
      hints.push({
        op: "use_skill",
        piece_ids: ownedPieces.map((p) => p.id),
        skill_ids: skillIds,
      });
    }
    if (myCardUids.length > 0) {
      hints.push({ op: "play_card", card_uids: myCardUids });
    }
    if (nonEmptyDeckIds.length > 0) {
      hints.push({ op: "draw_card", deck_ids: nonEmptyDeckIds });
    }
    if (validDieIds.length > 0) {
      hints.push({ op: "roll_dice", die_ids: validDieIds });
    }
    hints.push({ op: "end_turn" });
  }

  if (session.game.allow_submit_answer && (!session.game.turn_strict_answer || isMyTurn)) {
    hints.push({ op: "submit_answer" });
  }

  return hints;
}

/**
 * Strictly seat-pruned view projection (Advisor Red Line #3).
 * Identical privacy isolation across free mode, rules mode, spectators, reconnect sync, and external Agents.
 * NEVER exposes deck card order, RNG state, other seats' hands, or other seats' private notices.
 */
export function buildViewFor(
  session: TabletopSessionState,
  viewerFp: string | null,
): TabletopView {
  const viewerSeat = viewerFp ? getSeatByFp(session, viewerFp) : undefined;
  const isSpectator =
    !viewerSeat && Boolean(viewerFp && session.spectators.some((s) => s.fp_id === viewerFp));
  const viewerRole: "player" | "spectator" | "observer" = viewerSeat
    ? "player"
    : isSpectator
      ? "spectator"
      : "observer";

  const diceOdds: Record<string, EffectiveDieDistribution> = {};
  for (const die of session.game.dice_templates) {
    diceOdds[die.id] = computeEffectiveDiceDistribution(die, session.dice_mods);
  }

  const decks: TabletopView["decks"] = {};
  for (const [deckId, deck] of Object.entries(session.decks)) {
    const topDiscard =
      deck.discard_pile.length > 0 ? deck.discard_pile[deck.discard_pile.length - 1] : undefined;
    decks[deckId] = {
      draw_count: deck.draw_pile.length,
      discard_count: deck.discard_pile.length,
      discard_top: topDiscard ? toPublicCardView(session, topDiscard) : null,
    };
  }

  const tableCards: Array<PublicCardView | HiddenTableCardView> = session.table_cards.map((card) => {
    const visibleToViewer =
      card.revealed ||
      (viewerSeat !== undefined &&
        (card.owner_seat_id === viewerSeat.seat_id ||
          card.visible_to_seats.includes(viewerSeat.seat_id)));
    if (visibleToViewer) {
      return toPublicCardView(session, card);
    }
    return {
      card_uid: card.card_uid,
      owner_seat_id: card.owner_seat_id,
      revealed: false,
      stop_id: card.stop_id,
    };
  });

  const turnSeat = session.status === "playing" ? getCurrentTurnSeat(session) : undefined;

  return {
    table_id: session.table_id,
    host_fp: session.host_fp,
    host_name: session.host_name,
    zone: session.zone,
    source_kind: session.source_kind,
    furn_uid: session.furn_uid,
    box_id: session.box_id,
    box_version_hash: session.box_version_hash,
    manifest_hash: session.manifest_hash,
    sketch_bundle_hashes: [...session.sketch_bundle_hashes],
    layout_bundle_hashes: [...session.layout_bundle_hashes],
    title: session.title,
    license: session.license,
    original_author_fp: session.original_author_fp,
    original_author_name: session.original_author_name,
    attribution_chain: session.attribution_chain.map((e) => ({ ...e })),
    game_id: session.game.id,
    game_title: session.game.title,
    play_mode: session.play_mode,
    status: session.status,
    rev: session.rev,
    round: session.round,
    phase: session.phase,
    turn_seat_id: turnSeat?.seat_id ?? null,
    winner_seat_id: session.winner_seat_id,
    winner_fp: session.winner_fp,
    win_reason: session.win_reason,
    max_players: session.max_players,
    min_players: session.play_mode === "free" ? 1 : session.game.min_players,
    viewer_role: viewerRole,
    my_seat_id: viewerSeat?.seat_id ?? null,
    seats: session.seats.map((s) => ({
      seat_id: s.seat_id,
      fp_id: s.fp_id,
      name: s.name,
      connected: s.connected,
      in_grace: s.in_grace,
      score: s.score,
      hand_count: s.hand.length,
      skip_next_turn: s.skip_next_turn,
    })),
    spectator_count: session.spectators.length,
    spectators: session.spectators.map((s) => ({ ...s })),
    stops: session.game.stops.map((s) => ({
      id: s.id,
      label: s.label,
      x: s.x,
      y: s.y,
      z: s.z,
      next: [...s.next],
      tags: [...(session.stop_tags[s.id] ?? [])],
      capacity: s.capacity,
    })),
    pieces: session.pieces.map((p) => ({
      id: p.id,
      template_id: p.template_id,
      owner_seat_id: p.owner_seat_id,
      stop_id: p.stop_id,
      x: p.x,
      y: p.y,
      z: p.z,
      attrs: { ...p.attrs },
    })),
    decks,
    table_cards: tableCards,
    dice_odds: diceOdds,
    last_dice: session.last_dice ? { ...session.last_dice, tags: [...session.last_dice.tags] } : null,
    vars: { ...session.vars },
    world: { ...session.world },
    public_log: session.public_log.map((e) => ({
      ...e,
      ...(e.data ? { data: { ...e.data } } : {}),
    })),
    my_hand: viewerSeat ? viewerSeat.hand.map((c) => toPrivateCardView(session, c)) : [],
    private_notices: viewerSeat ? viewerSeat.private_notices.map((n) => ({ ...n })) : [],
    legal_actions: viewerSeat ? buildLegalActionsForSeat(session, viewerSeat, diceOdds) : [],
    updated_ms: session.updated_ms,
  };
}

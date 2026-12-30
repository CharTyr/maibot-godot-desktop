import { sha256Hex } from "./crypto";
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
// Shared Tabletop Box Schema v1 Constants (100% aligned with Godot IsleTabletopSchema)
// ============================================================================

export const SCHEMA_VERSION = 1;
export const TABLETOP_SCHEMA_VERSION = SCHEMA_VERSION;
export const TABLETOP_MAX_BLOB_BYTES = MAX_BLOB_BYTES; // 24_576
export const MAX_BUNDLE_HASHES = MAX_TABLE_BUNDLE_HASHES; // 4
export const MAX_SKETCH_BUNDLES = MAX_TABLE_BUNDLE_HASHES; // 4
export const MAX_LAYOUT_BUNDLES = MAX_TABLE_BUNDLE_HASHES; // 4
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
export const MAX_ANCESTORS = 16;
export const MAX_JSON_DEPTH = 16;
export const MAX_JSON_NODES = 8192;
export const MAX_TEXT_LEN = 640;
export const MAX_SKETCH_RLE_LEN = 3600;
export const MAX_ACTION_CACHE_ENTRIES = 128;
export const MAX_PUBLIC_LOG_ENTRIES = 64;
export const MAX_PRIVATE_NOTICES_PER_SEAT = 32;

export const LICENSES = TABLETOP_LICENSES;
export const PLAY_MODES = TABLETOP_PLAY_MODES;
export const BOARD_KINDS = ["flat", "voxel_3d"] as const;
export const TARGET_KINDS = ["none", "stop", "piece", "player", "card"] as const;
export const SKILL_TRIGGERS = ["active", "passive"] as const;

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

const RUNTIME_HELPER_KEYS = [
  "box_version_hash",
  "permissions",
  "can_edit",
  "can_copy",
  "can_remix",
  "play_view_only",
  "edit_source_stripped",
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
const WORLD_EVENT_SET = new Set<string>(WORLD_EVENTS);
const ALL_EVENT_SET = new Set<string>([...TABLE_EVENTS, ...WORLD_EVENTS]);
const CONDITION_OP_SET = new Set<string>(CONDITION_OPS);
const ACTION_PRIMITIVE_SET = new Set<string>(ACTION_PRIMITIVES);
const BOARD_KIND_SET = new Set<string>(BOARD_KINDS);
const TARGET_KIND_SET = new Set<string>(TARGET_KINDS);
const SKILL_TRIGGER_SET = new Set<string>(SKILL_TRIGGERS);
const CMP_OP_SET = new Set<string>(["==", "!=", "<", "<=", ">", ">=", "eq", "neq", "lt", "lte", "gt", "gte"]);
const CMP_CONDITION_OPS = new Set<string>([
  "var_cmp",
  "score_cmp",
  "piece_attr_cmp",
  "hand_count_cmp",
  "world_wind_cmp",
  "player_count_cmp",
]);

const SAFE_ID_RE = /^[A-Za-z0-9_.:-]{1,64}$/;
const SAFE_TAG_RE = /^[A-Za-z0-9_.:-]{1,48}$/;

const FORBIDDEN_TERMS: readonly string[] = [
  String.fromCharCode(0x94c3, 0x94b1),
  String.fromCharCode(0x91cc, 0x6570),
  `${String.fromCharCode(0x91cc, 0x7a0b)}+`,
  String.fromCharCode(0x91cc, 0x7a0b, 0x5151, 0x6362),
];

export function isWhitelistedWorldEvent(raw: unknown): raw is TabletopWorldEvent {
  return typeof raw === "string" && WORLD_EVENT_SET.has(raw);
}

export function containsForbiddenWord(text: string): boolean {
  if (!text) return false;
  for (const term of FORBIDDEN_TERMS) {
    if (text.includes(term)) return true;
  }
  return false;
}

export function isPureBlackHex(raw: string): boolean {
  const s = raw.trim();
  if (!s.startsWith("#")) return false;
  const hex = s.slice(1).toLowerCase();
  const n = hex.length;
  if (n !== 3 && n !== 6 && n !== 8) return false;
  if (!/^[0-9a-f]+$/.test(hex)) return false;
  if (n === 3) return hex === "000";
  if (n === 6) return hex === "000000";
  const rgb = hex.slice(0, 6);
  const alpha = Number.parseInt(hex.slice(6, 8), 16);
  return rgb === "000000" && alpha > 0;
}

function isValidColorHex(raw: string): boolean {
  const s = raw.trim();
  if (!s.startsWith("#")) return false;
  const hex = s.slice(1);
  if (hex.length !== 6 && hex.length !== 8) return false;
  if (!/^[0-9a-fA-F]+$/.test(hex)) return false;
  return !isPureBlackHex(s);
}

export function canonicalJson(val: unknown): string {
  if (val === null || val === undefined) return "null";
  if (typeof val === "boolean" || typeof val === "number" || typeof val === "string") {
    return JSON.stringify(val);
  }
  if (Array.isArray(val)) {
    return `[${val.map((v) => canonicalJson(v)).join(",")}]`;
  }
  if (typeof val === "object") {
    const obj = val as Record<string, unknown>;
    const keys = Object.keys(obj).sort();
    const parts: string[] = [];
    for (const k of keys) {
      if (obj[k] === undefined) continue;
      parts.push(`${JSON.stringify(k)}:${canonicalJson(obj[k])}`);
    }
    return `{${parts.join(",")}}`;
  }
  return "null";
}

function utf8ByteLength(text: string): number {
  return new TextEncoder().encode(text).byteLength;
}

function stripRuntimeFields(box: Record<string, unknown>): Record<string, unknown> {
  const out = structuredClone(box);
  for (const k of RUNTIME_HELPER_KEYS) {
    delete out[k];
  }
  return out;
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
  box_hash?: string;
  title?: string;
  box_version?: number;
}

export interface TabletopLineageAncestor {
  author_fp: string;
  author_name: string;
  box_hash: string;
  title?: string;
  box_version?: number;
}

export interface TabletopLineage {
  original_author_fp: string;
  original_author_name: string;
  original_box_hash: string;
  current_author_fp: string;
  current_author_name: string;
  forked_from_hash: string;
  ancestors: TabletopLineageAncestor[];
}

export interface TabletopStopDef {
  id: string;
  label: string;
  name?: string;
  x: number;
  y: number;
  z: number;
  pos?: [number, number, number];
  level?: number;
  next: string[];
  neighbours?: string[];
  tags: string[];
  default_terrain_tags?: string[];
  capacity: number;
}

export interface TabletopTerrainDef {
  label?: string;
  move_cost?: number;
  blocked?: boolean;
  on_enter_effects?: TabletopRuleAction[];
}

export interface TabletopPieceSkillDef {
  id: string;
  label: string;
  name?: string;
  trigger?: "active" | "passive";
  cost?: Record<string, number>;
  cooldown?: number;
  cond?: TabletopCondition[];
  effects?: TabletopRuleAction[];
  cost_attr?: string;
  cost_amount?: number;
  target_kind?: "none" | "self" | "stop" | "piece" | "seat" | "player" | "card";
}

export interface TabletopPieceTemplateDef {
  id: string;
  label: string;
  name?: string;
  sketch_id?: string;
  color_hex?: string;
  icon?: string;
  attrs: Record<string, PrimitiveValue>;
  skills: TabletopPieceSkillDef[];
  tags: string[];
}

export interface TabletopCardTemplateDef {
  id: string;
  label: string;
  name?: string;
  front_text?: string;
  back_label?: string;
  color_hex?: string;
  tags: string[];
  attrs: Record<string, PrimitiveValue>;
  cost?: Record<string, number>;
  target_kind?: "none" | "stop" | "piece" | "player" | "card";
  cond?: TabletopCondition[];
  effects?: TabletopRuleAction[];
  text: string;
}

export interface TabletopDieFaceDef {
  id: string;
  label: string;
  icon?: string;
  value: number;
  weight: number;
  tags: string[];
  effects?: TabletopRuleAction[];
}

export interface TabletopDieTemplateDef {
  id: string;
  label: string;
  name?: string;
  color_hex?: string;
  faces: TabletopDieFaceDef[];
}

export interface TabletopInitialPieceDef {
  id?: string;
  template_id: string;
  owner_seat?: number | "shared" | "each_player";
  owner_slot?: number;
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
  key?: string;
  cmp?: CmpOp;
  value?: PrimitiveValue;
  piece?: string;
  attr?: string;
  stop_id?: string;
  stop?: string;
  level?: number;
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
  stop_id?: string;
  level?: number;
  has_tag?: string;
  owner?: number | string;
  owner_seat?: number | string;
  piece_id?: string;
  attrs?: Record<string, PrimitiveValue>;
  attrs_override?: Record<string, PrimitiveValue>;
  attr?: string;
  value?: PrimitiveValue;
  delta?: number;
  min?: number;
  max?: number;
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
  key?: string;
  mod_id?: string;
  face_id?: string;
  face_tag?: string;
  expires?: "roll" | "turn" | "match" | string;
  source?: string;
  clear?: boolean;
  duration_turns?: number;
  phase?: string;
  text?: string;
  code?: string;
  reason?: string;
}

export interface TabletopRuleDef {
  id: string;
  name?: string;
  on: TabletopEventType;
  priority?: number;
  once_per_turn?: boolean;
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

export interface TabletopWinRuleDef {
  id: string;
  name?: string;
  cond: TabletopCondition[];
  winner: string;
  reason?: string;
}

export interface TabletopGameDef {
  id: string;
  game_id?: string;
  title: string;
  name?: string;
  manual?: string;
  min_players: number;
  max_players: number;
  default_play_mode: TabletopPlayMode;
  phases?: string[];
  initial_phase: string;
  initial_hand_size: number;
  initial_hand_deck_id: string;
  starting_scores?: Record<string, number>;
  reshuffle_discard_on_empty: boolean;
  allow_free_stop_move: boolean;
  allow_submit_answer: boolean;
  turn_strict_answer: boolean;
  play_to_discard: boolean;
  is_godot_format?: boolean;
  terrain_defs?: Record<string, TabletopTerrainDef>;
  stops: TabletopStopDef[];
  piece_templates: TabletopPieceTemplateDef[];
  card_templates: TabletopCardTemplateDef[];
  dice_templates: TabletopDieTemplateDef[];
  initial_pieces: TabletopInitialPieceDef[];
  initial_decks: TabletopInitialDeckDef[];
  initial_vars: Record<string, PrimitiveValue>;
  rules: TabletopRuleDef[];
  win_rules?: TabletopWinRuleDef[];
}

export interface TabletopBoxManifest {
  schema_version: 1;
  box_id: string;
  box_version?: number;
  box_version_hash?: string;
  title: string;
  summary?: string;
  license: TabletopLicense;
  original_author_fp: string;
  original_author_name: string;
  lineage?: TabletopLineage;
  attribution_chain: TabletopAttributionEntry[];
  appearance_bp_hash: string;
  sketch_bundle_hashes: string[];
  layout_bundle_hashes: string[];
  board_kind?: "flat" | "voxel_3d";
  grid_w?: number;
  grid_h?: number;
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
  played_by?: string;
  target_kind?: string;
  target_id?: string;
  back_label?: string;
}

export interface TabletopDeckState {
  id: string;
  draw_pile: TabletopCardInstance[];
  discard_pile: TabletopCardInstance[];
}

export interface TabletopPieceInstance {
  id: string;
  uid?: string;
  template_id: string;
  name?: string;
  sketch_id?: string;
  color_hex?: string;
  icon?: string;
  owner_seat_id: number | null;
  owner_seat?: string;
  stop_id: string;
  x: number;
  y: number;
  z: number;
  attrs: Record<string, PrimitiveValue>;
  cooldowns?: Record<string, number>;
}

export interface TabletopDiceMod {
  mod_id: string;
  die_id: string;
  face_id: string;
  face_tag?: string;
  delta: number;
  expires?: "roll" | "turn" | "match" | string;
  source?: string;
  remaining_turns: number | null;
}

export interface TabletopSeatState {
  seat_id: number;
  seat_key?: string;
  fp_id: string;
  name: string;
  is_agent?: boolean;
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
  turn?: number;
  type: string;
  seat_id: number | null;
  code?: string;
  text?: string;
  data?: Record<string, PrimitiveValue>;
}

export interface TabletopPrivateNotice {
  seq: number;
  rev: number;
  turn?: number;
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
  die_name?: string;
  seat_id: number | null;
  face_id: string;
  label: string;
  icon?: string;
  value: number;
  tags: string[];
  roll_u?: number;
  effective_weight?: number;
  effective_prob?: number;
  rolled_at_rev: number;
}

export interface TabletopActionCacheEntry {
  cache_key: string;
  req_id: string;
  actor_fp: string;
  op: string;
  rev: number;
  result_summary?: Record<string, PrimitiveValue>;
  ended?: boolean;
  winner?: string;
  win_reason?: string;
  steps?: number;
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
  lineage?: TabletopLineage;
  attribution_chain: TabletopAttributionEntry[];
  game: TabletopGameDef;
  play_mode: TabletopPlayMode;
  status: TabletopTableStatus;
  rev: number;
  round: number;
  turn_number?: number;
  phase: string;
  turn_seat_idx: number;
  max_players: number;
  winner_seat_id: number | null;
  winner_seat_key?: string;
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
  card_zones_version?: 2;
  dice_mods: TabletopDiceMod[];
  last_dice: TabletopLastDiceRoll | null;
  last_answer?: { seat_id: string; text: string } | null;
  rules_fired_this_turn?: Record<string, boolean | number>;
  vars: Record<string, PrimitiveValue>;
  world: TabletopWorldSnapshot;
  public_log: TabletopPublicLogEntry[];
  action_cache: TabletopActionCacheEntry[];
  rng_state?: number;
  injected_rng?: number[];
  updated_ms: number;
}

export interface EffectiveDieFaceEntry {
  id: string;
  label: string;
  icon?: string;
  value: number;
  base_weight: number;
  effective_weight: number;
  prob: number;
  probability: number;
  probability_pct: number;
  tags: string[];
}

export interface EffectiveDieDistribution {
  ok: boolean;
  error?: string;
  die_id: string;
  label: string;
  name?: string;
  color_hex?: string;
  total_weight: number;
  valid: boolean;
  faces: EffectiveDieFaceEntry[];
}

export interface PublicCardView {
  card_uid: string;
  template_id: string;
  label: string;
  name?: string;
  tags: string[];
  attrs: Record<string, PrimitiveValue>;
  text: string;
  owner_seat_id: number | null;
  revealed: boolean;
  face_up?: boolean;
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
  name?: string;
  front_text?: string;
  back_label?: string;
  color_hex?: string;
  tags: string[];
  attrs: Record<string, PrimitiveValue>;
  cost?: Record<string, number>;
  target_kind?: string;
  text: string;
}

export interface TabletopLegalActionHint {
  op: TabletopActionOp;
  label?: string;
  piece_ids?: string[];
  piece_uid?: string;
  stop_ids?: string[];
  targets?: string[];
  skill_ids?: string[];
  skill_id?: string;
  card_uids?: string[];
  card_uid?: string;
  deck_ids?: string[];
  deck_id?: string;
  die_ids?: string[];
  die_id?: string;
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
  game_name: string;
  manual: string;
  play_mode: TabletopPlayMode;
  status: TabletopTableStatus;
  rev: number;
  state_rev: number;
  round: number;
  turn_number: number;
  phase: string;
  turn_seat_id: number | null;
  turn_seat: string;
  is_my_turn: boolean;
  ended: boolean;
  winner_seat_id: number | null;
  winner: string;
  winner_fp: string;
  win_reason: string;
  max_players: number;
  min_players: number;
  viewer_role: "player" | "spectator" | "observer";
  my_seat_id: number | null;
  my_seat_key: string;
  seats: Array<{
    seat_id: number;
    seat_key: string;
    fp_id: string;
    player_id: string;
    name: string;
    display_name: string;
    is_agent: boolean;
    connected: boolean;
    in_grace: boolean;
    control_gen: number;
    score: number;
    hand_count: number;
    skip_next_turn: boolean;
  }>;
  scores: Record<string, number>;
  spectator_count: number;
  spectators: TabletopSpectatorState[];
  stops: Array<{
    id: string;
    label: string;
    name: string;
    x: number;
    y: number;
    z: number;
    pos: [number, number, number];
    level: number;
    next: string[];
    neighbours: string[];
    tags: string[];
    terrain_tags: string[];
    capacity: number;
  }>;
  board_stops: Array<{
    id: string;
    label: string;
    name: string;
    x: number;
    y: number;
    z: number;
    pos: [number, number, number];
    level: number;
    next: string[];
    neighbours: string[];
    tags: string[];
    terrain_tags: string[];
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
  deck_counts: Record<string, number>;
  table_cards: Array<PublicCardView | HiddenTableCardView>;
  dice_odds: Record<string, EffectiveDieDistribution>;
  dice: Record<string, EffectiveDieDistribution>;
  last_dice: TabletopLastDiceRoll | null;
  last_roll: TabletopLastDiceRoll | null;
  vars: Record<string, PrimitiveValue>;
  world: TabletopWorldSnapshot;
  world_snapshot: TabletopWorldSnapshot;
  public_log: TabletopPublicLogEntry[];
  my_hand: PrivateCardView[];
  private_notices: TabletopPrivateNotice[];
  legal_actions: TabletopLegalActionHint[];
  updated_ms: number;
}

// ============================================================================
// Deterministic RNG (Injectable Queue + Godot-Parity xorshift32 / Crypto Default)
// ============================================================================

export interface TabletopRng {
  nextFloat(): number;
}

function clampRngFloat(raw: number): number {
  if (!Number.isFinite(raw) || raw <= 0) return 0;
  if (raw >= 0.99999994) return 0.99999994;
  return raw;
}

export function stepXorshift32(state: number): { nextState: number; value: number } {
  let x = state >>> 0;
  if (x === 0) x = 0x9e3779b9;
  x = (x ^ ((x << 13) >>> 0)) >>> 0;
  x = (x ^ (x >>> 17)) >>> 0;
  x = (x ^ ((x << 5) >>> 0)) >>> 0;
  return { nextState: x, value: x / 4_294_967_296 };
}

export function createTabletopRng(
  rngFloats?: readonly number[],
  sessionForXorshift?: TabletopSessionState,
): TabletopRng {
  let localCursor = 0;
  return {
    nextFloat(): number {
      if (rngFloats && localCursor < rngFloats.length) {
        return clampRngFloat(rngFloats[localCursor++]!);
      }
      if (sessionForXorshift?.injected_rng && sessionForXorshift.injected_rng.length > 0) {
        const v = sessionForXorshift.injected_rng.shift()!;
        return clampRngFloat(v);
      }
      if (sessionForXorshift && typeof sessionForXorshift.rng_state === "number") {
        const stepped = stepXorshift32(sessionForXorshift.rng_state);
        sessionForXorshift.rng_state = stepped.nextState;
        return stepped.value;
      }
      const buf = new Uint32Array(1);
      crypto.getRandomValues(buf);
      return (buf[0]! >>> 0) / 4_294_967_296;
    },
  };
}

export function injectTabletopRngFloats(session: TabletopSessionState, floats: readonly number[]): void {
  session.injected_rng = floats.map((f) => clampRngFloat(f));
}

export function appendTabletopRngFloats(session: TabletopSessionState, floats: readonly number[]): void {
  session.injected_rng ??= [];
  for (const f of floats) {
    session.injected_rng.push(clampRngFloat(f));
  }
}

export async function getCanonicalStateHash(session: TabletopSessionState): Promise<string> {
  return sha256Hex(new TextEncoder().encode(canonicalJson(session)));
}

/**
 * Fisher-Yates shuffle matching Godot IsleTabletopEngine._shuffle_deck_internal verbatim:
 *   for i = n - 1 down to 1:
 *     j = clamp(Math.floor(u * (i + 1)), 0, i)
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
    let eff = face.weight;
    for (const m of mods) {
      const mDie = (m.die_id ?? "").trim();
      if (mDie !== "" && mDie !== "*" && mDie !== die.id) {
        continue;
      }
      const mFaceId = (m.face_id ?? "").trim();
      const mFaceTag = (m.face_tag ?? "").trim();
      let matched = false;
      if (mFaceId !== "") {
        matched = mFaceId === "*" || mFaceId === face.id;
      } else if (mFaceTag !== "") {
        matched = face.tags.includes(mFaceTag);
      } else {
        matched = true;
      }
      if (matched && Number.isFinite(m.delta)) {
        eff += m.delta;
      }
    }
    const clamped = Math.max(0, eff);
    effectiveWeights.push(clamped);
    totalWeight += clamped;
  }

  const valid = Number.isFinite(totalWeight) && totalWeight > 0;
  if (!valid) {
    return {
      ok: false,
      error: "invalid_dice_zero_weight",
      die_id: die.id,
      label: die.label,
      name: die.name ?? die.label,
      color_hex: die.color_hex ?? "#E6CA8A",
      total_weight: 0,
      valid: false,
      faces: [],
    };
  }

  const faces: EffectiveDieFaceEntry[] = die.faces.map((face, idx) => {
    const eff = effectiveWeights[idx] ?? 0;
    const prob = eff / totalWeight;
    return {
      id: face.id,
      label: face.label,
      ...(face.icon ? { icon: face.icon } : {}),
      value: face.value,
      base_weight: face.weight,
      effective_weight: eff,
      prob,
      probability: prob,
      probability_pct: Math.round(prob * 10000) / 100,
      tags: [...face.tags],
    };
  });

  return {
    ok: true,
    die_id: die.id,
    label: die.label,
    name: die.name ?? die.label,
    color_hex: die.color_hex ?? "#E6CA8A",
    total_weight: totalWeight,
    valid: true,
    faces,
  };
}

export type DiceRollResult =
  | { ok: true; face: EffectiveDieFaceEntry; distribution: EffectiveDieDistribution; roll_u: number }
  | { ok: false; error: "invalid_dice_zero_weight" };

/**
 * Samples a die face using the exact same effective weights as displayed odds:
 *   target = u * total_weight; acc += effective_weight; first target < acc;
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

  const u = clampRngFloat(rng.nextFloat());
  const target = u * dist.total_weight;
  let acc = 0;
  let picked = lastPositive;
  for (const entry of dist.faces) {
    if (entry.effective_weight <= 0) {
      continue;
    }
    acc += entry.effective_weight;
    if (target < acc) {
      picked = entry;
      break;
    }
  }

  return { ok: true, face: picked, distribution: dist, roll_u: u };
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

export const DEFAULT_GODOT_WORLD_SNAPSHOT: TabletopWorldSnapshot = {
  weather: "clear",
  time_phase: "day",
  tide: "mid",
  wind: 0.0,
};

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
// Schema v1 Manifest Validation & Bundle Packing (100% Parity with Godot)
// ============================================================================

export type ManifestValidationResult =
  | { ok: true; manifest: TabletopBoxManifest; bytes?: number }
  | { ok: false; error: string; detail?: string };

export interface ValidateManifestOptions {
  checkByteBudget?: boolean;
}

function sanitizeText(raw: unknown, maxLen: number): string {
  if (typeof raw !== "string") {
    return "";
  }
  return raw.replace(/[\x00-\x1f\x7f]/g, " ").trim().slice(0, maxLen);
}

function isPlainObject(v: unknown): v is Record<string, unknown> {
  return Boolean(v) && typeof v === "object" && !Array.isArray(v);
}

function isIntLike(v: unknown): boolean {
  return typeof v === "number" && Number.isFinite(v) && Math.abs(v - Math.round(v)) < 1e-6;
}

function parsePrimitive(v: unknown): PrimitiveValue | null {
  if (typeof v === "boolean") {
    return v;
  }
  if (typeof v === "number") {
    return Number.isFinite(v) ? v : null;
  }
  if (typeof v === "string") {
    return sanitizeText(v, 160);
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

function parseCostMap(raw: unknown): { ok: true; map: Record<string, number> } | { ok: false; detail: string } {
  if (raw === undefined) {
    return { ok: true, map: {} };
  }
  if (!isPlainObject(raw)) {
    return { ok: false, detail: "cost must be object" };
  }
  const map: Record<string, number> = {};
  for (const [k, v] of Object.entries(raw)) {
    if (!SAFE_ID_RE.test(k) || typeof v !== "number" || !Number.isFinite(v) || v < 0) {
      return { ok: false, detail: `invalid cost entry '${k}'` };
    }
    map[k] = Math.trunc(v);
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
    if (typeof h !== "string" || !SHA256_HEX_RE.test(h.trim().toLowerCase())) {
      return null;
    }
    out.push(h.trim().toLowerCase());
  }
  return out;
}

function scanJsonSafety(
  v: unknown,
  depth: number,
  st: { ok: boolean; nodes: number; error: string },
  allowLongRleKey = "",
): void {
  if (!st.ok) return;
  if (depth > MAX_JSON_DEPTH) {
    st.ok = false;
    st.error = "json_depth_exceeded";
    return;
  }
  st.nodes += 1;
  if (st.nodes > MAX_JSON_NODES) {
    st.ok = false;
    st.error = "json_nodes_exceeded";
    return;
  }
  if (typeof v === "number") {
    if (!Number.isFinite(v)) {
      st.ok = false;
      st.error = "non_finite_number";
    }
    return;
  }
  if (typeof v === "string") {
    const lim = allowLongRleKey === "rle" ? MAX_SKETCH_RLE_LEN : MAX_TEXT_LEN;
    if (v.length > lim) {
      st.ok = false;
      st.error = "string_too_long";
      return;
    }
    if (containsForbiddenWord(v)) {
      st.ok = false;
      st.error = "forbidden_word";
      return;
    }
    if (isPureBlackHex(v)) {
      st.ok = false;
      st.error = "forbidden_pure_black";
    }
    return;
  }
  if (Array.isArray(v)) {
    for (const item of v) {
      scanJsonSafety(item, depth + 1, st, "");
      if (!st.ok) return;
    }
    return;
  }
  if (v && typeof v === "object") {
    for (const [k, val] of Object.entries(v as Record<string, unknown>)) {
      if (k.length > 96) {
        st.ok = false;
        st.error = "key_too_long";
        return;
      }
      if (containsForbiddenWord(k)) {
        st.ok = false;
        st.error = "forbidden_word";
        return;
      }
      scanJsonSafety(val, depth + 1, st, k);
      if (!st.ok) return;
    }
  }
}

function validateConditionNode(
  raw: unknown,
  budget: { remaining: number },
  depth = 0,
): { ok: true; cond: TabletopCondition } | { ok: false; error: string; detail: string } {
  if (depth > 4) {
    return { ok: false, error: "cond_depth_exceeded", detail: "condition nesting depth > 4" };
  }
  if (budget.remaining <= 0) {
    return { ok: false, error: "too_many_conds", detail: `condition count exceeds ${MAX_CONDS_PER_RULE}` };
  }
  budget.remaining -= 1;

  if (!isPlainObject(raw)) {
    return { ok: false, error: "invalid_cond_type", detail: "condition must be object" };
  }
  const opRaw = typeof raw.op === "string" ? raw.op.trim() : "";
  if (!CONDITION_OP_SET.has(opRaw)) {
    return { ok: false, error: "unknown_cond_op", detail: `invalid condition op '${opRaw}'` };
  }
  const op = opRaw as TabletopConditionOp;
  const out: TabletopCondition = { op };

  if (CMP_CONDITION_OPS.has(op)) {
    const cmpS = typeof raw.cmp === "string" ? raw.cmp.trim() : "==";
    if (!CMP_OP_SET.has(cmpS)) {
      return { ok: false, error: "invalid_cmp_op", detail: `invalid cmp '${cmpS}'` };
    }
    out.cmp = cmpS as CmpOp;
  } else if (typeof raw.cmp === "string") {
    if (!CMP_OP_SET.has(raw.cmp.trim())) {
      return { ok: false, error: "invalid_cmp_op", detail: `invalid cmp '${raw.cmp}'` };
    }
    out.cmp = raw.cmp.trim() as CmpOp;
  }

  if (op === "and" || op === "or") {
    if (!Array.isArray(raw.conds) || raw.conds.length === 0 || raw.conds.length > MAX_CONDS_PER_RULE) {
      return { ok: false, error: "invalid_compound_conds", detail: `${op} requires non-empty conds array` };
    }
    const parsedConds: TabletopCondition[] = [];
    for (const child of raw.conds) {
      const res = validateConditionNode(child, budget, depth + 1);
      if (!res.ok) {
        return res;
      }
      parsedConds.push(res.cond);
    }
    out.conds = parsedConds;
    return { ok: true, cond: out };
  }

  if (op === "not") {
    const res = validateConditionNode(raw.cond, budget, depth + 1);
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
      return { ok: false, error: "invalid_cond_type", detail: "invalid condition seat selector" };
    }
  }
  if (typeof raw.phase === "string") out.phase = sanitizeText(raw.phase, 48);
  if (typeof raw.var === "string") out.var = raw.var;
  if (typeof raw.key === "string") out.key = raw.key;
  if (raw.value !== undefined) {
    const pv = parsePrimitive(raw.value);
    if (pv === null) return { ok: false, error: "invalid_cond_type", detail: "invalid condition value" };
    out.value = pv;
  }
  if (typeof raw.piece === "string") out.piece = raw.piece;
  if (typeof raw.attr === "string") out.attr = raw.attr;
  if (typeof raw.stop_id === "string") out.stop_id = raw.stop_id;
  if (typeof raw.stop === "string") out.stop = raw.stop;
  if (typeof raw.level === "number" && isIntLike(raw.level)) out.level = Math.round(raw.level);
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

function validateConditionList(
  raw: unknown,
): { ok: true; conds: TabletopCondition[] } | { ok: false; error: string; detail: string } {
  if (raw === undefined || raw === null) {
    return { ok: true, conds: [] };
  }
  if (!Array.isArray(raw)) {
    return { ok: false, error: "invalid_cond_list", detail: "conditions must be array" };
  }
  if (raw.length > MAX_CONDS_PER_RULE) {
    return { ok: false, error: "too_many_conds", detail: `conditions exceed ${MAX_CONDS_PER_RULE}` };
  }
  const budget = { remaining: MAX_CONDS_PER_RULE };
  const conds: TabletopCondition[] = [];
  for (const c of raw) {
    const res = validateConditionNode(c, budget, 0);
    if (!res.ok) return res;
    conds.push(res.cond);
  }
  return { ok: true, conds };
}

function validateRuleAction(
  raw: unknown,
): { ok: true; action: TabletopRuleAction } | { ok: false; error: string; detail: string } {
  if (!isPlainObject(raw)) {
    return { ok: false, error: "invalid_action_type", detail: "action must be object" };
  }
  const opRaw = typeof raw.op === "string" ? raw.op.trim() : "";
  if (!ACTION_PRIMITIVE_SET.has(opRaw)) {
    return { ok: false, error: "unknown_action_op", detail: `invalid action primitive '${opRaw}'` };
  }
  const op = opRaw as TabletopActionPrimitiveOp;
  const out: TabletopRuleAction = { op };

  if (op === "set_dice_mod" && raw.delta !== undefined) {
    if (typeof raw.delta !== "number" || !Number.isFinite(raw.delta)) {
      return { ok: false, error: "invalid_dice_mod_delta", detail: "invalid set_dice_mod delta" };
    }
  }

  if (typeof raw.piece === "string") out.piece = raw.piece;
  if (typeof raw.to_stop === "string") out.to_stop = raw.to_stop;
  if (raw.steps === "last_dice_value" || (typeof raw.steps === "number" && Number.isInteger(raw.steps))) {
    out.steps = raw.steps;
  }
  if (typeof raw.template_id === "string") out.template_id = raw.template_id;
  if (typeof raw.stop === "string") out.stop = raw.stop;
  if (typeof raw.stop_id === "string") out.stop_id = raw.stop_id;
  if (typeof raw.level === "number" && isIntLike(raw.level)) out.level = Math.round(raw.level);
  if (typeof raw.has_tag === "string") out.has_tag = raw.has_tag;
  if (typeof raw.owner === "number" || typeof raw.owner === "string") out.owner = raw.owner;
  if (typeof raw.owner_seat === "number" || typeof raw.owner_seat === "string") out.owner_seat = raw.owner_seat;
  if (typeof raw.piece_id === "string") out.piece_id = raw.piece_id;
  if (raw.attrs !== undefined) {
    const attrsRes = parsePrimitiveMap(raw.attrs, 16);
    if (!attrsRes.ok) return { ok: false, error: "invalid_action_type", detail: attrsRes.detail };
    out.attrs = attrsRes.map;
  }
  if (raw.attrs_override !== undefined) {
    const attrsRes = parsePrimitiveMap(raw.attrs_override, 16);
    if (!attrsRes.ok) return { ok: false, error: "invalid_action_type", detail: attrsRes.detail };
    out.attrs_override = attrsRes.map;
  }
  if (typeof raw.attr === "string") out.attr = raw.attr;
  if (raw.value !== undefined) {
    const pv = parsePrimitive(raw.value);
    if (pv === null) return { ok: false, error: "invalid_action_type", detail: "invalid action value" };
    out.value = pv;
  }
  if (typeof raw.delta === "number" && Number.isFinite(raw.delta)) out.delta = raw.delta;
  if (typeof raw.min === "number" && Number.isFinite(raw.min)) out.min = raw.min;
  if (typeof raw.max === "number" && Number.isFinite(raw.max)) out.max = raw.max;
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
  if (typeof raw.key === "string") out.key = raw.key;
  if (typeof raw.mod_id === "string") out.mod_id = raw.mod_id;
  if (typeof raw.face_id === "string") out.face_id = raw.face_id;
  if (typeof raw.face_tag === "string") out.face_tag = raw.face_tag;
  if (typeof raw.expires === "string") out.expires = sanitizeText(raw.expires, 24);
  if (typeof raw.source === "string") out.source = sanitizeText(raw.source, 64);
  if (typeof raw.clear === "boolean") out.clear = raw.clear;
  if (
    typeof raw.duration_turns === "number" &&
    Number.isInteger(raw.duration_turns) &&
    raw.duration_turns >= 1
  ) {
    out.duration_turns = raw.duration_turns;
  }
  if (typeof raw.phase === "string") out.phase = sanitizeText(raw.phase, 48);
  if (typeof raw.text === "string") out.text = sanitizeText(raw.text, 240);
  if (typeof raw.code === "string") out.code = sanitizeText(raw.code, 48);
  if (typeof raw.reason === "string") out.reason = sanitizeText(raw.reason, 120);

  return { ok: true, action: out };
}

function validateActionList(
  raw: unknown,
): { ok: true; actions: TabletopRuleAction[] } | { ok: false; error: string; detail: string } {
  if (raw === undefined || raw === null) {
    return { ok: true, actions: [] };
  }
  if (!Array.isArray(raw)) {
    return { ok: false, error: "invalid_action_list", detail: "actions must be array" };
  }
  if (raw.length > MAX_ACTIONS_PER_RULE) {
    return { ok: false, error: "too_many_actions", detail: `actions exceed ${MAX_ACTIONS_PER_RULE}` };
  }
  const actions: TabletopRuleAction[] = [];
  for (const a of raw) {
    const res = validateRuleAction(a);
    if (!res.ok) return res;
    actions.push(res.action);
  }
  return { ok: true, actions };
}

function validateStopsArray(
  rawStops: unknown,
  requireNonEmpty: boolean,
  requireNeighboursValid: boolean,
): { ok: true; stops: TabletopStopDef[]; stopIds: Set<string> } | { ok: false; error: string; detail: string } {
  if (!Array.isArray(rawStops) || rawStops.length > MAX_STOPS || (requireNonEmpty && rawStops.length === 0)) {
    return { ok: false, error: "invalid_stops", detail: `stops must be array <= ${MAX_STOPS}` };
  }
  const stops: TabletopStopDef[] = [];
  const stopIds = new Set<string>();
  for (const s of rawStops) {
    if (!isPlainObject(s) || typeof s.id !== "string" || !SAFE_ID_RE.test(s.id.trim())) {
      return { ok: false, error: "invalid_stops", detail: "invalid stop entry" };
    }
    const sid = s.id.trim();
    if (stopIds.has(sid)) {
      return { ok: false, error: "duplicate_or_empty_stop_id", detail: `duplicate stop id '${sid}'` };
    }
    stopIds.add(sid);

    let x = 0;
    let y = 0;
    let z = 0;
    if (s.pos !== undefined) {
      if (
        !Array.isArray(s.pos) ||
        s.pos.length !== 3 ||
        s.pos.some((pv) => typeof pv !== "number" || !Number.isFinite(pv))
      ) {
        return { ok: false, error: "invalid_stop_pos", detail: `invalid pos on stop '${sid}'` };
      }
      x = s.pos[0] as number;
      y = s.pos[1] as number;
      z = s.pos[2] as number;
    } else {
      x = typeof s.x === "number" && Number.isFinite(s.x) ? s.x : 0;
      y = typeof s.y === "number" && Number.isFinite(s.y) ? s.y : 0;
      z = typeof s.z === "number" && Number.isFinite(s.z) ? s.z : 0;
    }

    const rawNext = s.neighbours ?? s.next;
    const nextArr: string[] = [];
    if (rawNext !== undefined) {
      if (!Array.isArray(rawNext) || rawNext.length > MAX_STOPS) {
        return { ok: false, error: "invalid_stop_neighbours", detail: `invalid neighbours on stop '${sid}'` };
      }
      for (const n of rawNext) {
        if (typeof n !== "string" || !SAFE_ID_RE.test(n.trim())) {
          return { ok: false, error: "invalid_stop_neighbours", detail: `invalid neighbour id on '${sid}'` };
        }
        nextArr.push(n.trim());
      }
    }

    const tags = parseTagArray(s.default_terrain_tags ?? s.tags);
    if (!tags) {
      return { ok: false, error: "invalid_stops", detail: `invalid tags on stop '${sid}'` };
    }

    const label = sanitizeText(s.name ?? s.label ?? sid, 48) || sid;
    const level = typeof s.level === "number" && isIntLike(s.level) ? Math.round(s.level) : 1;

    stops.push({
      id: sid,
      label,
      name: label,
      x,
      y,
      z,
      pos: [x, y, z],
      level,
      next: nextArr,
      neighbours: [...nextArr],
      tags,
      default_terrain_tags: [...tags],
      capacity:
        typeof s.capacity === "number" && Number.isInteger(s.capacity) && s.capacity > 0
          ? s.capacity
          : MAX_INSTANCES,
    });
  }

  if (requireNeighboursValid) {
    for (const s of stops) {
      for (const nb of s.next) {
        if (!stopIds.has(nb)) {
          return { ok: false, error: "unknown_stop_neighbour", detail: `unknown neighbour '${nb}'` };
        }
      }
    }
  }

  return { ok: true, stops, stopIds };
}

function validatePieceTemplates(
  rawPieces: unknown,
): { ok: true; list: TabletopPieceTemplateDef[]; ids: Set<string> } | { ok: false; error: string; detail: string } {
  if (rawPieces === undefined) {
    return { ok: true, list: [], ids: new Set() };
  }
  if (!Array.isArray(rawPieces) || rawPieces.length > MAX_PIECE_TEMPLATES) {
    return {
      ok: false,
      error: "invalid_piece_templates",
      detail: `piece_templates must be array <= ${MAX_PIECE_TEMPLATES}`,
    };
  }
  const list: TabletopPieceTemplateDef[] = [];
  const ids = new Set<string>();
  for (const p of rawPieces) {
    if (!isPlainObject(p) || typeof p.id !== "string" || !SAFE_ID_RE.test(p.id.trim())) {
      return { ok: false, error: "invalid_piece_templates", detail: "invalid piece template" };
    }
    const pid = p.id.trim();
    if (ids.has(pid)) {
      return { ok: false, error: "duplicate_or_empty_piece_id", detail: `duplicate piece template '${pid}'` };
    }
    ids.add(pid);

    const colorHex = typeof p.color_hex === "string" ? p.color_hex.trim() : "#E6CA8A";
    if (!isValidColorHex(colorHex)) {
      return { ok: false, error: "invalid_piece_color", detail: `invalid piece color '${colorHex}'` };
    }

    const attrsRes = parsePrimitiveMap(p.base_attrs ?? p.attrs, 16);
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
        return { ok: false, error: "invalid_piece_skills", detail: "invalid piece skills" };
      }
      for (const sk of p.skills) {
        if (!isPlainObject(sk) || typeof sk.id !== "string" || !SAFE_ID_RE.test(sk.id.trim())) {
          return { ok: false, error: "invalid_skill_entry", detail: "invalid skill entry" };
        }
        const skId = sk.id.trim();
        const triggerRaw = typeof sk.trigger === "string" ? sk.trigger.trim() : "active";
        if (!SKILL_TRIGGER_SET.has(triggerRaw)) {
          return { ok: false, error: "invalid_skill_trigger", detail: `invalid skill trigger '${triggerRaw}'` };
        }
        const costRes = parseCostMap(sk.cost);
        if (!costRes.ok) {
          return { ok: false, error: "invalid_skill_entry", detail: costRes.detail };
        }
        const condRes = validateConditionList(sk.cond);
        if (!condRes.ok) return condRes;
        const effRes = validateActionList(sk.effects);
        if (!effRes.ok) return effRes;

        const skLabel = sanitizeText(sk.name ?? sk.label ?? skId, 32) || skId;
        skills.push({
          id: skId,
          label: skLabel,
          name: skLabel,
          trigger: triggerRaw as "active" | "passive",
          ...(Object.keys(costRes.map).length > 0 ? { cost: costRes.map } : {}),
          ...(typeof sk.cooldown === "number" && isIntLike(sk.cooldown) && sk.cooldown >= 0
            ? { cooldown: Math.round(sk.cooldown) }
            : {}),
          ...(condRes.conds.length > 0 ? { cond: condRes.conds } : {}),
          ...(effRes.actions.length > 0 ? { effects: effRes.actions } : {}),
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
          sk.target_kind === "seat" ||
          sk.target_kind === "player" ||
          sk.target_kind === "card"
            ? { target_kind: sk.target_kind }
            : {}),
        });
      }
    }
    const label = sanitizeText(p.name ?? p.label ?? pid, 48) || pid;
    list.push({
      id: pid,
      label,
      name: label,
      ...(typeof p.sketch_id === "string" && p.sketch_id.trim() !== "" && SAFE_ID_RE.test(p.sketch_id.trim())
        ? { sketch_id: p.sketch_id.trim() }
        : {}),
      color_hex: colorHex,
      icon: typeof p.icon === "string" ? sanitizeText(p.icon, 32) || "piece" : "piece",
      attrs: attrsRes.map,
      skills,
      tags,
    });
  }
  return { ok: true, list, ids };
}

function validateCardTemplates(
  rawCards: unknown,
): { ok: true; list: TabletopCardTemplateDef[]; ids: Set<string> } | { ok: false; error: string; detail: string } {
  if (rawCards === undefined) {
    return { ok: true, list: [], ids: new Set() };
  }
  if (!Array.isArray(rawCards) || rawCards.length > MAX_CARD_TEMPLATES) {
    return {
      ok: false,
      error: "invalid_card_templates",
      detail: `card_templates must be array <= ${MAX_CARD_TEMPLATES}`,
    };
  }
  const list: TabletopCardTemplateDef[] = [];
  const ids = new Set<string>();
  for (const c of rawCards) {
    if (!isPlainObject(c) || typeof c.id !== "string" || !SAFE_ID_RE.test(c.id.trim())) {
      return { ok: false, error: "invalid_card_templates", detail: "invalid card template" };
    }
    const cid = c.id.trim();
    if (ids.has(cid)) {
      return { ok: false, error: "duplicate_or_empty_card_id", detail: `duplicate card template '${cid}'` };
    }
    ids.add(cid);

    const colorHex = typeof c.color_hex === "string" ? c.color_hex.trim() : "#EFE7D6";
    if (!isValidColorHex(colorHex)) {
      return { ok: false, error: "invalid_card_color", detail: `invalid card color '${colorHex}'` };
    }
    const targetKind = typeof c.target_kind === "string" ? c.target_kind.trim() : "none";
    if (!TARGET_KIND_SET.has(targetKind)) {
      return { ok: false, error: "invalid_card_target_kind", detail: `invalid target_kind '${targetKind}'` };
    }
    const attrsRes = parsePrimitiveMap(c.attrs, 16);
    if (!attrsRes.ok) {
      return { ok: false, error: "invalid_card_templates", detail: attrsRes.detail };
    }
    const costRes = parseCostMap(c.cost);
    if (!costRes.ok) {
      return { ok: false, error: "invalid_card_templates", detail: costRes.detail };
    }
    const tags = parseTagArray(c.tags);
    if (!tags) {
      return { ok: false, error: "invalid_card_templates", detail: "invalid card tags" };
    }
    const condRes = validateConditionList(c.cond);
    if (!condRes.ok) return condRes;
    const effRes = validateActionList(c.effects);
    if (!effRes.ok) return effRes;

    const label = sanitizeText(c.name ?? c.label ?? cid, 48) || cid;
    const text = sanitizeText(c.front_text ?? c.text ?? "", 240);
    list.push({
      id: cid,
      label,
      name: label,
      front_text: text,
      back_label: sanitizeText(c.back_label ?? "桌游牌", 48) || "桌游牌",
      color_hex: colorHex,
      tags,
      attrs: attrsRes.map,
      ...(Object.keys(costRes.map).length > 0 ? { cost: costRes.map } : {}),
      target_kind: targetKind as TabletopCardTemplateDef["target_kind"],
      ...(condRes.conds.length > 0 ? { cond: condRes.conds } : {}),
      ...(effRes.actions.length > 0 ? { effects: effRes.actions } : {}),
      text,
    });
  }
  return { ok: true, list, ids };
}

function validateDiceTemplates(
  rawDice: unknown,
): { ok: true; list: TabletopDieTemplateDef[]; ids: Set<string> } | { ok: false; error: string; detail: string } {
  if (rawDice === undefined) {
    return { ok: true, list: [], ids: new Set() };
  }
  if (!Array.isArray(rawDice) || rawDice.length > MAX_DICE_TEMPLATES) {
    return {
      ok: false,
      error: "invalid_dice_templates",
      detail: `dice_templates must be array <= ${MAX_DICE_TEMPLATES}`,
    };
  }
  const list: TabletopDieTemplateDef[] = [];
  const ids = new Set<string>();
  for (const d of rawDice) {
    if (!isPlainObject(d) || typeof d.id !== "string" || !SAFE_ID_RE.test(d.id.trim())) {
      return { ok: false, error: "invalid_dice_templates", detail: "invalid die template" };
    }
    const did = d.id.trim();
    if (ids.has(did)) {
      return { ok: false, error: "duplicate_or_empty_die_id", detail: `duplicate die '${did}'` };
    }
    ids.add(did);

    const colorHex = typeof d.color_hex === "string" ? d.color_hex.trim() : "#E6CA8A";
    if (!isValidColorHex(colorHex)) {
      return { ok: false, error: "invalid_die_color", detail: `invalid die color '${colorHex}'` };
    }
    if (!Array.isArray(d.faces) || d.faces.length === 0 || d.faces.length > MAX_DIE_FACES) {
      return {
        ok: false,
        error: "invalid_dice_faces",
        detail: `die '${did}' faces must be 1..${MAX_DIE_FACES}`,
      };
    }
    const faces: TabletopDieFaceDef[] = [];
    const faceIds = new Set<string>();
    let totalWeight = 0;
    for (const f of d.faces) {
      if (!isPlainObject(f) || typeof f.id !== "string" || !SAFE_ID_RE.test(f.id.trim())) {
        return { ok: false, error: "invalid_die_face", detail: `invalid face on die '${did}'` };
      }
      const fid = f.id.trim();
      if (faceIds.has(fid)) {
        return { ok: false, error: "duplicate_die_face_id", detail: `duplicate face '${fid}'` };
      }
      faceIds.add(fid);
      const val = typeof f.value === "number" && Number.isFinite(f.value) ? f.value : 0;
      const weight = f.weight === undefined ? 1 : f.weight;
      if (typeof weight !== "number" || !Number.isFinite(weight)) {
        return { ok: false, error: "invalid_die_face_weight", detail: `invalid weight on face '${fid}'` };
      }
      if (weight < 0) {
        return { ok: false, error: "negative_base_die_weight", detail: `negative weight on face '${fid}'` };
      }
      totalWeight += weight;
      const tags = parseTagArray(f.tags);
      if (!tags) {
        return { ok: false, error: "invalid_dice_templates", detail: `invalid tags on face '${fid}'` };
      }
      const effRes = validateActionList(f.effects);
      if (!effRes.ok) return effRes;
      faces.push({
        id: fid,
        label: sanitizeText(f.label ?? fid, 32) || fid,
        ...(typeof f.icon === "string" ? { icon: sanitizeText(f.icon, 32) } : {}),
        value: val,
        weight,
        tags,
        ...(effRes.actions.length > 0 ? { effects: effRes.actions } : {}),
      });
    }
    if (!Number.isFinite(totalWeight) || totalWeight <= 0) {
      return {
        ok: false,
        error: "invalid_dice_zero_weight",
        detail: `die '${did}' total base weight must be > 0`,
      };
    }
    const label = sanitizeText(d.name ?? d.label ?? did, 48) || did;
    list.push({
      id: did,
      label,
      name: label,
      color_hex: colorHex,
      faces,
    });
  }
  return { ok: true, list, ids };
}

interface SharedBoxContext {
  isGodotFormat: boolean;
  boardStops: TabletopStopDef[];
  boardStopIds: Set<string>;
  sharedPieces: TabletopPieceTemplateDef[];
  sharedPieceIds: Set<string>;
  sharedCards: TabletopCardTemplateDef[];
  sharedCardIds: Set<string>;
  sharedDice: TabletopDieTemplateDef[];
  sharedDiceIds: Set<string>;
}

function validateGameDef(
  raw: unknown,
  shared: SharedBoxContext,
): { ok: true; game: TabletopGameDef } | { ok: false; error: string; detail?: string } {
  if (!isPlainObject(raw)) {
    return { ok: false, error: "invalid_game", detail: "game must be an object" };
  }
  const rawGid = typeof raw.game_id === "string" ? raw.game_id.trim() : typeof raw.id === "string" ? raw.id.trim() : "";
  if (!rawGid || !SAFE_ID_RE.test(rawGid)) {
    return { ok: false, error: "duplicate_or_empty_game_id", detail: "invalid game.id / game_id" };
  }
  const title = sanitizeText(raw.name ?? raw.title ?? rawGid, 48) || rawGid;
  const manual = sanitizeText(raw.manual ?? "", 640);

  const minPlayers = raw.min_players === undefined ? 1 : Number(raw.min_players);
  const maxPlayers = raw.max_players === undefined ? 4 : Number(raw.max_players);
  if (
    !Number.isInteger(minPlayers) ||
    !Number.isInteger(maxPlayers) ||
    minPlayers < 1 ||
    maxPlayers > MAX_PLAYERS ||
    minPlayers > maxPlayers
  ) {
    return { ok: false, error: "invalid_player_bounds", detail: `invalid player bounds (${minPlayers}..${maxPlayers})` };
  }

  const defaultPlayMode =
    raw.default_play_mode === undefined
      ? "rules"
      : normalizeTabletopPlayMode(raw.default_play_mode);
  if (!defaultPlayMode) {
    return { ok: false, error: "invalid_game", detail: "invalid default_play_mode" };
  }

  // Stops: use game.stops if provided, else inherit board.stops
  let stops: TabletopStopDef[] = shared.boardStops.map((s) => structuredClone(s));
  let stopIdSet = new Set<string>(shared.boardStopIds);
  if (raw.stops !== undefined) {
    const sRes = validateStopsArray(raw.stops, false, false);
    if (!sRes.ok) return sRes;
    stops = sRes.stops;
    stopIdSet = sRes.stopIds;
  }

  // Templates: merge shared_kit with per-game templates if present
  const pieceTemplates: TabletopPieceTemplateDef[] = shared.sharedPieces.map((p) => structuredClone(p));
  const pieceTplIds = new Set<string>(shared.sharedPieceIds);
  if (raw.piece_templates !== undefined) {
    const pRes = validatePieceTemplates(raw.piece_templates);
    if (!pRes.ok) return pRes;
    for (const p of pRes.list) {
      if (!pieceTplIds.has(p.id)) {
        pieceTplIds.add(p.id);
        pieceTemplates.push(p);
      }
    }
  }

  const cardTemplates: TabletopCardTemplateDef[] = shared.sharedCards.map((c) => structuredClone(c));
  const cardTplIds = new Set<string>(shared.sharedCardIds);
  if (raw.card_templates !== undefined) {
    const cRes = validateCardTemplates(raw.card_templates);
    if (!cRes.ok) return cRes;
    for (const c of cRes.list) {
      if (!cardTplIds.has(c.id)) {
        cardTplIds.add(c.id);
        cardTemplates.push(c);
      }
    }
  }

  const diceTemplates: TabletopDieTemplateDef[] = shared.sharedDice.map((d) => structuredClone(d));
  const dieIds = new Set<string>(shared.sharedDiceIds);
  if (raw.dice_templates !== undefined) {
    const dRes = validateDiceTemplates(raw.dice_templates);
    if (!dRes.ok) return dRes;
    for (const d of dRes.list) {
      if (!dieIds.has(d.id)) {
        dieIds.add(d.id);
        diceTemplates.push(d);
      }
    }
  }

  // Terrain defs (Godot)
  const terrainDefs: Record<string, TabletopTerrainDef> = {};
  if (raw.terrain_defs !== undefined) {
    if (!isPlainObject(raw.terrain_defs)) {
      return { ok: false, error: "invalid_terrain_defs", detail: "terrain_defs must be object" };
    }
    for (const [tKey, tVal] of Object.entries(raw.terrain_defs)) {
      if (!isPlainObject(tVal)) {
        return { ok: false, error: "invalid_terrain_def_entry", detail: `invalid terrain '${tKey}'` };
      }
      const enterRes = validateActionList(tVal.on_enter_effects);
      if (!enterRes.ok) return enterRes;
      terrainDefs[tKey] = {
        ...(typeof tVal.label === "string" ? { label: sanitizeText(tVal.label, 48) } : {}),
        ...(typeof tVal.move_cost === "number" && isIntLike(tVal.move_cost)
          ? { move_cost: Math.round(tVal.move_cost) }
          : {}),
        ...(typeof tVal.blocked === "boolean" ? { blocked: tVal.blocked } : {}),
        ...(enterRes.actions.length > 0 ? { on_enter_effects: enterRes.actions } : {}),
      };
    }
  }

  // Initial setup (Godot `initial_setup` or legacy flat fields)
  const hasSetup = raw.initial_setup !== undefined;
  const isGodotGame = shared.isGodotFormat || hasSetup || raw.game_id !== undefined;
  let setupObj: Record<string, unknown> = {};
  if (hasSetup) {
    if (!isPlainObject(raw.initial_setup)) {
      return { ok: false, error: "invalid_initial_setup", detail: "initial_setup must be object" };
    }
    setupObj = raw.initial_setup;
  }

  // Initial pieces
  const rawInitPieces = hasSetup ? (setupObj.pieces ?? []) : (raw.initial_pieces ?? []);
  if (!Array.isArray(rawInitPieces) || rawInitPieces.length > MAX_INSTANCES) {
    return { ok: false, error: "invalid_initial_pieces", detail: `initial_pieces must be <= ${MAX_INSTANCES}` };
  }
  const initialPieces: TabletopInitialPieceDef[] = [];
  for (const ip of rawInitPieces) {
    if (!isPlainObject(ip) || typeof ip.template_id !== "string" || !pieceTplIds.has(ip.template_id)) {
      return { ok: false, error: "unknown_setup_piece_template", detail: "unknown piece template_id" };
    }
    const stopId = typeof ip.stop_id === "string" ? ip.stop_id : "";
    if (stopId !== "" && !stopIdSet.has(stopId)) {
      return { ok: false, error: "unknown_setup_piece_stop", detail: `unknown stop_id '${stopId}'` };
    }
    let ownerSeat: number | "shared" | "each_player" | undefined;
    let ownerSlot: number | undefined;
    if (typeof ip.owner_slot === "number" && Number.isInteger(ip.owner_slot) && ip.owner_slot >= 0 && ip.owner_slot < MAX_PLAYERS) {
      ownerSlot = ip.owner_slot;
    } else if (ip.owner_seat === "shared" || ip.owner_seat === "each_player") {
      ownerSeat = ip.owner_seat;
    } else if (
      typeof ip.owner_seat === "number" &&
      Number.isInteger(ip.owner_seat) &&
      ip.owner_seat >= 0 &&
      ip.owner_seat < MAX_PLAYERS
    ) {
      ownerSeat = ip.owner_seat;
    }
    const attrsRes = parsePrimitiveMap(ip.attrs_override ?? ip.attrs, 16);
    if (!attrsRes.ok) {
      return { ok: false, error: "invalid_initial_pieces", detail: attrsRes.detail };
    }
    initialPieces.push({
      ...(typeof ip.id === "string" && SAFE_ID_RE.test(ip.id) ? { id: ip.id } : {}),
      template_id: ip.template_id,
      ...(ownerSeat !== undefined ? { owner_seat: ownerSeat } : {}),
      ...(ownerSlot !== undefined ? { owner_slot: ownerSlot } : {}),
      stop_id: stopId,
      ...(Object.keys(attrsRes.map).length > 0 ? { attrs: attrsRes.map } : {}),
    });
  }

  // Initial decks (supports BOTH Godot `{ deck_id, shuffle, cards: [{ template_id, qty }] }` and legacy `{ id, shuffle, cards: string[] }`)
  const rawInitDecks = hasSetup ? (setupObj.decks ?? []) : (raw.initial_decks ?? []);
  if (!Array.isArray(rawInitDecks) || rawInitDecks.length > 8) {
    return { ok: false, error: "invalid_decks", detail: "initial_decks must be array <= 8" };
  }
  const initialDecks: TabletopInitialDeckDef[] = [];
  let totalDeckCards = 0;
  for (const dk of rawInitDecks) {
    if (!isPlainObject(dk) || !Array.isArray(dk.cards)) {
      return { ok: false, error: "invalid_decks", detail: "invalid deck definition" };
    }
    const rawDeckId = typeof dk.deck_id === "string" ? dk.deck_id.trim() : typeof dk.id === "string" ? dk.id.trim() : "main";
    if (!rawDeckId || !SAFE_ID_RE.test(rawDeckId)) {
      return { ok: false, error: "empty_deck_id", detail: "empty or invalid deck_id" };
    }
    const cards: string[] = [];
    for (const cEntry of dk.cards) {
      if (typeof cEntry === "string") {
        if (!cardTplIds.has(cEntry)) {
          return { ok: false, error: "invalid_deck_card_ref", detail: `unknown card template '${cEntry}'` };
        }
        totalDeckCards += 1;
        if (totalDeckCards > MAX_DECK_CARDS) {
          return { ok: false, error: "deck_cards_exceed_cap", detail: `total deck cards exceeds ${MAX_DECK_CARDS}` };
        }
        cards.push(cEntry);
      } else if (isPlainObject(cEntry)) {
        const tid = typeof cEntry.template_id === "string" ? cEntry.template_id : "";
        const qty = cEntry.qty === undefined ? 1 : Number(cEntry.qty);
        if (!cardTplIds.has(tid) || !Number.isInteger(qty) || qty < 1) {
          return { ok: false, error: "invalid_deck_card_ref", detail: `invalid deck card '${tid}' qty=${qty}` };
        }
        totalDeckCards += qty;
        if (totalDeckCards > MAX_DECK_CARDS) {
          return { ok: false, error: "deck_cards_exceed_cap", detail: `total deck cards exceeds ${MAX_DECK_CARDS}` };
        }
        for (let q = 0; q < qty; q++) {
          cards.push(tid);
        }
      } else {
        return { ok: false, error: "invalid_deck_card_spec", detail: "invalid deck card entry" };
      }
    }
    initialDecks.push({
      id: rawDeckId,
      cards,
      shuffle: dk.shuffle !== false,
    });
  }

  // Initial vars
  const varsRes = parsePrimitiveMap(hasSetup ? setupObj.vars : raw.initial_vars, MAX_VARS);
  if (!varsRes.ok) {
    return { ok: false, error: "too_many_vars", detail: varsRes.detail };
  }

  // Starting scores
  const startingScores: Record<string, number> = {};
  if (isPlainObject(setupObj.starting_scores)) {
    for (const [sk, sv] of Object.entries(setupObj.starting_scores)) {
      if (typeof sv === "number" && Number.isFinite(sv)) {
        startingScores[sk] = Math.trunc(sv);
      }
    }
  }

  // Phases
  const phasesRaw = hasSetup ? setupObj.phases : raw.phases;
  const phases: string[] = [];
  if (Array.isArray(phasesRaw)) {
    for (const ph of phasesRaw) {
      const s = sanitizeText(ph, 48);
      if (s) phases.push(s);
    }
  }
  const initialPhase =
    sanitizeText(
      (hasSetup ? setupObj.initial_phase : undefined) ?? raw.initial_phase ?? phases[0] ?? (isGodotGame ? "action" : "main"),
      48,
    ) || "main";

  // Rules (support BOTH Godot `event/cond/actions/priority/once_per_turn` and legacy `on/when/do/filter`)
  const rawRules = raw.rules === undefined ? [] : raw.rules;
  if (!Array.isArray(rawRules) || rawRules.length > MAX_RULES_PER_GAME) {
    return {
      ok: false,
      error: "invalid_rules_count",
      detail: `rules must be array <= ${MAX_RULES_PER_GAME}`,
    };
  }
  const indexedRules: Array<{ idx: number; rule: TabletopRuleDef }> = [];
  for (let i = 0; i < rawRules.length; i++) {
    const r = rawRules[i];
    if (!isPlainObject(r)) {
      return { ok: false, error: "invalid_rule_entry", detail: `rule[${i}] must be object` };
    }
    const rId = typeof r.id === "string" && SAFE_ID_RE.test(r.id.trim()) ? r.id.trim() : `rule_${i}`;
    const eventRaw = typeof r.event === "string" ? r.event.trim() : typeof r.on === "string" ? r.on.trim() : "";
    if (!ALL_EVENT_SET.has(eventRaw)) {
      return { ok: false, error: "unknown_rule_event", detail: `rule '${rId}' has unknown event '${eventRaw}'` };
    }
    const whenRes = validateConditionList(r.cond ?? r.when ?? r.conds);
    if (!whenRes.ok) {
      return { ok: false, error: whenRes.error, detail: `rule '${rId}': ${whenRes.detail}` };
    }
    const doRes = validateActionList(r.actions ?? r.do);
    if (!doRes.ok) {
      return { ok: false, error: doRes.error, detail: `rule '${rId}': ${doRes.detail}` };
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
    const priority = typeof r.priority === "number" && isIntLike(r.priority) ? Math.round(r.priority) : 0;
    indexedRules.push({
      idx: i,
      rule: {
        id: rId,
        ...(typeof r.name === "string" ? { name: sanitizeText(r.name, 48) } : {}),
        on: eventRaw as TabletopEventType,
        priority,
        ...(r.once_per_turn === true ? { once_per_turn: true } : {}),
        when: whenRes.conds,
        do: doRes.actions,
        ...(filter ? { filter } : {}),
      },
    });
  }
  // Sort rules deterministically matching Godot: priority desc, declaration index asc
  indexedRules.sort((a, b) => {
    const pa = a.rule.priority ?? 0;
    const pb = b.rule.priority ?? 0;
    if (pa !== pb) return pb - pa;
    return a.idx - b.idx;
  });
  const rules = indexedRules.map((x) => x.rule);

  // Win rules (Godot)
  const winRules: TabletopWinRuleDef[] = [];
  if (raw.win_rules !== undefined) {
    if (!Array.isArray(raw.win_rules) || raw.win_rules.length > MAX_RULES_PER_GAME) {
      return { ok: false, error: "invalid_win_rules", detail: "invalid win_rules" };
    }
    for (let i = 0; i < raw.win_rules.length; i++) {
      const w = raw.win_rules[i];
      if (!isPlainObject(w)) {
        return { ok: false, error: "invalid_win_rule_entry", detail: `win_rule[${i}] must be object` };
      }
      const wCond = validateConditionList(w.cond);
      if (!wCond.ok) return wCond;
      winRules.push({
        id: typeof w.id === "string" && w.id.trim() ? w.id.trim() : `win_${i}`,
        ...(typeof w.name === "string" ? { name: sanitizeText(w.name, 64) } : {}),
        cond: wCond.conds,
        winner: typeof w.winner === "string" ? w.winner.trim() : "$actor",
        ...(typeof w.reason === "string" ? { reason: sanitizeText(w.reason, 120) } : {}),
      });
    }
  }

  const rawHandSize = hasSetup ? setupObj.initial_hand_size : raw.initial_hand_size;
  const initialHandSize =
    typeof rawHandSize === "number" && Number.isInteger(rawHandSize) && rawHandSize >= 0 && rawHandSize <= 20
      ? rawHandSize
      : 0;

  const rawHandDeck = (hasSetup ? setupObj.deal_from_deck : undefined) ?? raw.initial_hand_deck_id;
  const initialHandDeckId =
    typeof rawHandDeck === "string" && SAFE_ID_RE.test(rawHandDeck.trim())
      ? rawHandDeck.trim()
      : initialDecks[0]?.id ?? "main";

  return {
    ok: true,
    game: {
      id: rawGid,
      game_id: rawGid,
      title,
      name: title,
      ...(manual ? { manual } : {}),
      min_players: minPlayers,
      max_players: maxPlayers,
      default_play_mode: defaultPlayMode,
      ...(phases.length > 0 ? { phases } : {}),
      initial_phase: initialPhase,
      initial_hand_size: initialHandSize,
      initial_hand_deck_id: initialHandDeckId,
      ...(Object.keys(startingScores).length > 0 ? { starting_scores: startingScores } : {}),
      reshuffle_discard_on_empty:
        raw.reshuffle_discard_on_empty !== undefined ? raw.reshuffle_discard_on_empty === true : isGodotGame,
      allow_free_stop_move: raw.allow_free_stop_move === true,
      allow_submit_answer: raw.allow_submit_answer !== false,
      turn_strict_answer: raw.turn_strict_answer === true,
      play_to_discard: raw.play_to_discard === true,
      is_godot_format: isGodotGame,
      ...(Object.keys(terrainDefs).length > 0 ? { terrain_defs: terrainDefs } : {}),
      stops,
      piece_templates: pieceTemplates,
      card_templates: cardTemplates,
      dice_templates: diceTemplates,
      initial_pieces: initialPieces,
      initial_decks: initialDecks,
      initial_vars: varsRes.map,
      rules,
      ...(winRules.length > 0 ? { win_rules: winRules } : {}),
    },
  };
}

export function validateTabletopBoxManifest(
  raw: unknown,
  opts?: ValidateManifestOptions,
): ManifestValidationResult {
  if (!isPlainObject(raw)) {
    return { ok: false, error: "invalid_manifest", detail: "manifest must be a JSON object" };
  }

  const clean = stripRuntimeFields(raw);
  const scanSt = { ok: true, nodes: 0, error: "" };
  scanJsonSafety(clean, 0, scanSt);
  if (!scanSt.ok) {
    return { ok: false, error: scanSt.error, detail: scanSt.error };
  }

  const checkBudget = opts?.checkByteBudget !== false;
  const rawBoard = isPlainObject(clean.board) ? clean.board : null;
  const hasInlineAssets = Boolean(rawBoard && ("inline_sketches" in rawBoard || "inline_instances" in rawBoard));
  const byteLen = utf8ByteLength(JSON.stringify(clean));
  if (checkBudget && !hasInlineAssets && byteLen > MAX_BLOB_BYTES) {
    return { ok: false, error: "manifest_too_large", detail: `exceeds ${MAX_BLOB_BYTES} bytes` };
  }

  if (!isIntLike(clean.schema_version) || Math.round(clean.schema_version as number) !== SCHEMA_VERSION) {
    return { ok: false, error: "unsupported_schema_version", detail: `expected ${SCHEMA_VERSION}` };
  }

  if (typeof clean.box_id !== "string" || !SAFE_ID_RE.test(clean.box_id.trim())) {
    return { ok: false, error: "invalid_box_id", detail: "invalid box_id" };
  }
  const boxId = clean.box_id.trim();

  const title = sanitizeText(clean.title, 48);
  if (title.length === 0) {
    return { ok: false, error: "invalid_title", detail: "title is required" };
  }

  const summary = typeof clean.summary === "string" ? clean.summary.trim() : "";
  if (summary.length > 240) {
    return { ok: false, error: "summary_too_long", detail: "summary exceeds 240 chars" };
  }

  let boxVersion = 1;
  if (clean.box_version !== undefined) {
    if (!isIntLike(clean.box_version) || Math.round(clean.box_version as number) < 1) {
      return { ok: false, error: "invalid_box_version", detail: "box_version must be integer >= 1" };
    }
    boxVersion = Math.round(clean.box_version as number);
  }

  const license = normalizeTabletopLicense(clean.license);
  if (!license) {
    return { ok: false, error: "invalid_license", detail: "license must be play_only|allow_copy|allow_remix" };
  }

  // Lineage (Godot canonical nested `lineage`) OR legacy top-level `original_author_fp` / `attribution_chain`
  let originalAuthorFp = "";
  let originalAuthorName = "";
  let lineage: TabletopLineage | undefined;
  const attributionChain: TabletopAttributionEntry[] = [];

  if (clean.lineage !== undefined) {
    if (!isPlainObject(clean.lineage)) {
      return { ok: false, error: "missing_lineage", detail: "lineage must be object" };
    }
    const lin = clean.lineage;
    const origFp = typeof lin.original_author_fp === "string" ? lin.original_author_fp.trim() : "";
    const origName = typeof lin.original_author_name === "string" ? lin.original_author_name.trim() : "";
    const curFp = typeof lin.current_author_fp === "string" ? lin.current_author_fp.trim() : "";
    const curName = typeof lin.current_author_name === "string" ? lin.current_author_name.trim() : "";
    if (!origFp || !origName || !curFp || !curName) {
      return { ok: false, error: "incomplete_lineage_author", detail: "lineage author fields required" };
    }
    const origHash = typeof lin.original_box_hash === "string" ? lin.original_box_hash.trim().toLowerCase() : "";
    if (origHash !== "" && !SHA256_HEX_RE.test(origHash)) {
      return { ok: false, error: "invalid_original_box_hash", detail: "invalid original_box_hash" };
    }
    const forkedHash = typeof lin.forked_from_hash === "string" ? lin.forked_from_hash.trim().toLowerCase() : "";
    if (forkedHash !== "" && !SHA256_HEX_RE.test(forkedHash)) {
      return { ok: false, error: "invalid_forked_from_hash", detail: "invalid forked_from_hash" };
    }
    const rawAnc = lin.ancestors === undefined ? [] : lin.ancestors;
    if (!Array.isArray(rawAnc)) {
      return { ok: false, error: "invalid_ancestors_type", detail: "ancestors must be array" };
    }
    if (rawAnc.length > MAX_ANCESTORS) {
      return { ok: false, error: "ancestors_exceed_cap", detail: `ancestors exceed ${MAX_ANCESTORS}` };
    }
    const ancestors: TabletopLineageAncestor[] = [];
    for (const av of rawAnc) {
      if (!isPlainObject(av)) {
        return { ok: false, error: "invalid_ancestor_entry", detail: "ancestor must be object" };
      }
      const afp = typeof av.author_fp === "string" ? av.author_fp.trim() : "";
      const ahash = typeof av.box_hash === "string" ? av.box_hash.trim().toLowerCase() : "";
      if (!afp || !SHA256_HEX_RE.test(ahash)) {
        return { ok: false, error: "invalid_ancestor_fields", detail: "invalid ancestor fields" };
      }
      const aname = sanitizeText(av.author_name ?? "旅人", 32) || "旅人";
      const entry: TabletopLineageAncestor = {
        author_fp: afp,
        author_name: aname,
        box_hash: ahash,
        ...(typeof av.title === "string" ? { title: sanitizeText(av.title, 48) } : {}),
        ...(typeof av.box_version === "number" && isIntLike(av.box_version)
          ? { box_version: Math.round(av.box_version) }
          : {}),
      };
      ancestors.push(entry);
      attributionChain.push({
        author_fp: afp,
        author_name: aname,
        box_hash: ahash,
        box_version_hash: ahash,
        ...(entry.title ? { title: entry.title } : {}),
        ...(entry.box_version ? { box_version: entry.box_version } : {}),
      });
    }
    originalAuthorFp = origFp;
    originalAuthorName = sanitizeText(origName, 32) || origName;
    lineage = {
      original_author_fp: origFp,
      original_author_name: originalAuthorName,
      original_box_hash: origHash,
      current_author_fp: curFp,
      current_author_name: sanitizeText(curName, 32) || curName,
      forked_from_hash: forkedHash,
      ancestors,
    };
    if (attributionChain.length === 0) {
      attributionChain.push({
        author_fp: origFp,
        author_name: originalAuthorName,
        box_id: boxId,
      });
    } else if (attributionChain[attributionChain.length - 1]?.author_fp !== curFp) {
      attributionChain.push({
        author_fp: curFp,
        author_name: lineage.current_author_name,
        box_id: boxId,
      });
    }
  } else {
    if (typeof clean.original_author_fp !== "string" || !FP_ID_RE.test(clean.original_author_fp)) {
      return { ok: false, error: "invalid_manifest", detail: "invalid original_author_fp" };
    }
    originalAuthorFp = clean.original_author_fp;
    originalAuthorName = sanitizeText(clean.original_author_name, 32);
    if (originalAuthorName.length === 0) {
      return { ok: false, error: "invalid_manifest", detail: "original_author_name is required" };
    }
    if (clean.attribution_chain !== undefined) {
      if (!Array.isArray(clean.attribution_chain) || clean.attribution_chain.length > MAX_ATTRIBUTION_CHAIN) {
        return { ok: false, error: "invalid_manifest", detail: "invalid attribution_chain" };
      }
      for (const entry of clean.attribution_chain) {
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
        author_fp: originalAuthorFp,
        author_name: originalAuthorName,
        box_id: boxId,
      });
    }
  }

  let appearanceBpHash = "";
  if (clean.appearance_bp_hash !== undefined && clean.appearance_bp_hash !== "") {
    const appH = typeof clean.appearance_bp_hash === "string" ? clean.appearance_bp_hash.trim() : "";
    if (!appH || appH.length > 64 || (!rawBoard && !SHA256_HEX_RE.test(appH))) {
      return { ok: false, error: "invalid_appearance_bp_hash", detail: "invalid appearance_bp_hash" };
    }
    appearanceBpHash = appH;
  }

  // Board & Shared Kit (Godot canonical format)
  let isGodotFormat = Boolean(clean.lineage !== undefined || rawBoard !== null || isPlainObject(clean.shared_kit));
  let boardKind: "flat" | "voxel_3d" | undefined;
  let gridW: number | undefined;
  let gridH: number | undefined;
  let boardStops: TabletopStopDef[] = [];
  let boardStopIds = new Set<string>();
  let sketchHashes: string[] | null = null;
  let layoutHashes: string[] | null = null;

  if (rawBoard) {
    isGodotFormat = true;
    const bkindRaw = typeof rawBoard.kind === "string" ? rawBoard.kind.trim() : "flat";
    if (!BOARD_KIND_SET.has(bkindRaw)) {
      return { ok: false, error: "invalid_board_kind", detail: `invalid board.kind '${bkindRaw}'` };
    }
    boardKind = bkindRaw as "flat" | "voxel_3d";
    const gw = Number(rawBoard.grid_w ?? 0);
    const gh = Number(rawBoard.grid_h ?? 0);
    if (!isIntLike(gw) || !isIntLike(gh) || gw < 1 || gw > 32 || gh < 1 || gh > 32) {
      return { ok: false, error: "invalid_board_grid_size", detail: `invalid board grid ${gw}x${gh}` };
    }
    gridW = Math.round(gw);
    gridH = Math.round(gh);

    const bsRes = validateStopsArray(rawBoard.stops, true, true);
    if (!bsRes.ok) return bsRes;
    boardStops = bsRes.stops;
    boardStopIds = bsRes.stopIds;

    sketchHashes = parseBundleHashList(rawBoard.sketch_bundle_hashes ?? clean.sketch_bundle_hashes);
    layoutHashes = parseBundleHashList(rawBoard.layout_bundle_hashes ?? clean.layout_bundle_hashes);

    if (rawBoard.inline_instances !== undefined) {
      if (!Array.isArray(rawBoard.inline_instances) || rawBoard.inline_instances.length > MAX_INSTANCES) {
        return { ok: false, error: "layout_instances_exceed_cap", detail: `instances exceed ${MAX_INSTANCES}` };
      }
    }
  } else {
    sketchHashes = parseBundleHashList(clean.sketch_bundle_hashes);
    layoutHashes = parseBundleHashList(clean.layout_bundle_hashes);
  }

  if (!sketchHashes || !layoutHashes) {
    return {
      ok: false,
      error: "invalid_bundle_hashes",
      detail: `bundle hashes must be <= ${MAX_BUNDLE_HASHES} SHA-256 strings`,
    };
  }

  let sharedPieces: TabletopPieceTemplateDef[] = [];
  let sharedPieceIds = new Set<string>();
  let sharedCards: TabletopCardTemplateDef[] = [];
  let sharedCardIds = new Set<string>();
  let sharedDice: TabletopDieTemplateDef[] = [];
  let sharedDiceIds = new Set<string>();

  if (clean.shared_kit !== undefined) {
    if (!isPlainObject(clean.shared_kit)) {
      return { ok: false, error: "missing_shared_kit", detail: "shared_kit must be object" };
    }
    const kit = clean.shared_kit;
    const ptRes = validatePieceTemplates(kit.piece_templates);
    if (!ptRes.ok) return ptRes;
    sharedPieces = ptRes.list;
    sharedPieceIds = ptRes.ids;

    const ctRes = validateCardTemplates(kit.card_templates);
    if (!ctRes.ok) return ctRes;
    sharedCards = ctRes.list;
    sharedCardIds = ctRes.ids;

    const dtRes = validateDiceTemplates(kit.dice_templates);
    if (!dtRes.ok) return dtRes;
    sharedDice = dtRes.list;
    sharedDiceIds = dtRes.ids;
  }

  if (!Array.isArray(clean.games) || clean.games.length === 0 || clean.games.length > MAX_GAMES_PER_BOX) {
    return {
      ok: false,
      error: "invalid_games_count",
      detail: `games must be 1..${MAX_GAMES_PER_BOX}`,
    };
  }

  const sharedCtx: SharedBoxContext = {
    isGodotFormat,
    boardStops,
    boardStopIds,
    sharedPieces,
    sharedPieceIds,
    sharedCards,
    sharedCardIds,
    sharedDice,
    sharedDiceIds,
  };

  const games: TabletopGameDef[] = [];
  const gameIds = new Set<string>();
  for (const g of clean.games) {
    const gRes = validateGameDef(g, sharedCtx);
    if (!gRes.ok) {
      return gRes;
    }
    if (gameIds.has(gRes.game.id)) {
      return { ok: false, error: "duplicate_or_empty_game_id", detail: `duplicate game id '${gRes.game.id}'` };
    }
    gameIds.add(gRes.game.id);
    games.push(gRes.game);
  }

  const manifest: TabletopBoxManifest = {
    schema_version: 1,
    box_id: boxId,
    box_version: boxVersion,
    ...(typeof raw.box_version_hash === "string" && SHA256_HEX_RE.test(raw.box_version_hash)
      ? { box_version_hash: raw.box_version_hash }
      : {}),
    title,
    ...(summary ? { summary } : {}),
    license,
    original_author_fp: originalAuthorFp,
    original_author_name: originalAuthorName,
    ...(lineage ? { lineage } : {}),
    attribution_chain: attributionChain,
    appearance_bp_hash: appearanceBpHash,
    sketch_bundle_hashes: sketchHashes,
    layout_bundle_hashes: layoutHashes,
    ...(boardKind ? { board_kind: boardKind } : {}),
    ...(gridW ? { grid_w: gridW } : {}),
    ...(gridH ? { grid_h: gridH } : {}),
    games,
  };

  return { ok: true, manifest, bytes: byteLen };
}

// ============================================================================
// Bundle Packing & Assembly (<= 24576 B/blob, <= 4 sketch / <= 4 layout, <= 256 inst)
// ============================================================================

export type PackBoxResult =
  | {
      ok: true;
      manifest: Record<string, unknown>;
      manifest_hash: string;
      manifest_bytes: number;
      sketch_bundles: Record<string, Record<string, unknown>>;
      layout_bundles: Record<string, Record<string, unknown>>;
      blobs: Record<string, Record<string, unknown>>;
      blob_texts: Record<string, string>;
      bundle_bytes: Record<string, number>;
      sketch_count: number;
      instance_count: number;
    }
  | { ok: false; error: string; detail?: string };

export async function packTabletopBoxToBundles(fullBox: Record<string, unknown>): Promise<PackBoxResult> {
  const work = stripRuntimeFields(fullBox);
  if (!isPlainObject(work.board)) {
    return { ok: false, error: "missing_board" };
  }
  const board = structuredClone(work.board);

  let inlineSketches: Record<string, unknown> = {};
  if (isPlainObject(board.inline_sketches)) {
    inlineSketches = structuredClone(board.inline_sketches);
  } else if (isPlainObject(work.sketches)) {
    inlineSketches = structuredClone(work.sketches);
  }
  delete work.sketches;

  let inlineInstances: unknown[] = [];
  if (Array.isArray(board.inline_instances)) {
    inlineInstances = structuredClone(board.inline_instances);
  } else if (Array.isArray(work.instances)) {
    inlineInstances = structuredClone(work.instances);
  }
  delete work.instances;

  if (inlineInstances.length > MAX_INSTANCES) {
    return { ok: false, error: "layout_instances_exceed_cap" };
  }

  const sketchKeys = Object.keys(inlineSketches).sort();
  for (const skId of sketchKeys) {
    const skVal = inlineSketches[skId];
    if (!isPlainObject(skVal)) {
      return { ok: false, error: "invalid_sketch_entry", detail: skId };
    }
    const rle = typeof skVal.rle === "string" ? skVal.rle.trim() : "";
    const dim = Number(skVal.dim ?? 0);
    if (!rle || rle.length > MAX_SKETCH_RLE_LEN || (dim !== 8 && dim !== 12)) {
      return { ok: false, error: "invalid_sketch_geometry", detail: skId };
    }
    const st = { ok: true, nodes: 0, error: "" };
    scanJsonSafety(skVal, 0, st);
    if (!st.ok) {
      return { ok: false, error: st.error, detail: skId };
    }
  }

  const sketchBundles: Record<string, Record<string, unknown>> = {};
  const sketchBundleHashes: string[] = [];
  const bundleBytes: Record<string, number> = {};
  const blobTexts: Record<string, string> = {};

  if (sketchKeys.length > 0) {
    let curSkMap: Record<string, unknown> = {};
    for (const skId of sketchKeys) {
      const candidate: Record<string, unknown> = { ...curSkMap, [skId]: inlineSketches[skId] };
      const candBundle = { schema_version: SCHEMA_VERSION, bundle_kind: "sketches", sketches: candidate };
      const candText = canonicalJson(candBundle);
      const sz = utf8ByteLength(candText);
      if (sz <= MAX_BLOB_BYTES) {
        curSkMap = candidate;
      } else {
        if (Object.keys(curSkMap).length === 0) {
          return { ok: false, error: "single_sketch_exceeds_blob_budget", detail: skId };
        }
        const flushB = { schema_version: SCHEMA_VERSION, bundle_kind: "sketches", sketches: curSkMap };
        const flushText = canonicalJson(flushB);
        const fh = await sha256Hex(new TextEncoder().encode(flushText));
        sketchBundles[fh] = flushB;
        sketchBundleHashes.push(fh);
        bundleBytes[fh] = utf8ByteLength(flushText);
        blobTexts[fh] = flushText;
        if (sketchBundleHashes.length >= MAX_SKETCH_BUNDLES) {
          return { ok: false, error: "sketch_bundles_exceed_cap" };
        }
        curSkMap = { [skId]: inlineSketches[skId] };
        const singleSz = utf8ByteLength(
          canonicalJson({ schema_version: SCHEMA_VERSION, bundle_kind: "sketches", sketches: curSkMap }),
        );
        if (singleSz > MAX_BLOB_BYTES) {
          return { ok: false, error: "single_sketch_exceeds_blob_budget", detail: skId };
        }
      }
    }
    if (Object.keys(curSkMap).length > 0) {
      if (sketchBundleHashes.length >= MAX_SKETCH_BUNDLES) {
        return { ok: false, error: "sketch_bundles_exceed_cap" };
      }
      const lastB = { schema_version: SCHEMA_VERSION, bundle_kind: "sketches", sketches: curSkMap };
      const lastText = canonicalJson(lastB);
      const lh = await sha256Hex(new TextEncoder().encode(lastText));
      sketchBundles[lh] = lastB;
      sketchBundleHashes.push(lh);
      bundleBytes[lh] = utf8ByteLength(lastText);
      blobTexts[lh] = lastText;
    }
  }

  for (const instV of inlineInstances) {
    if (!isPlainObject(instV)) {
      return { ok: false, error: "invalid_layout_instance" };
    }
    const refId = typeof instV.id === "string" ? instV.id.trim() : "";
    if (!refId || (sketchKeys.length > 0 && !(refId in inlineSketches))) {
      return { ok: false, error: "layout_instance_unknown_sketch", detail: refId };
    }
  }

  const layoutBundles: Record<string, Record<string, unknown>> = {};
  const layoutBundleHashes: string[] = [];

  if (inlineInstances.length > 0) {
    let curInsts: unknown[] = [];
    for (const instV of inlineInstances) {
      const candArr = [...curInsts, instV];
      const candLb = { schema_version: SCHEMA_VERSION, bundle_kind: "layout", instances: candArr };
      const szL = utf8ByteLength(canonicalJson(candLb));
      if (szL <= MAX_BLOB_BYTES) {
        curInsts = candArr;
      } else {
        if (curInsts.length === 0) {
          return { ok: false, error: "single_instance_exceeds_blob_budget" };
        }
        const flushLb = { schema_version: SCHEMA_VERSION, bundle_kind: "layout", instances: curInsts };
        const flushText = canonicalJson(flushLb);
        const flh = await sha256Hex(new TextEncoder().encode(flushText));
        layoutBundles[flh] = flushLb;
        layoutBundleHashes.push(flh);
        bundleBytes[flh] = utf8ByteLength(flushText);
        blobTexts[flh] = flushText;
        if (layoutBundleHashes.length >= MAX_LAYOUT_BUNDLES) {
          return { ok: false, error: "layout_bundles_exceed_cap" };
        }
        curInsts = [instV];
        const singleSz = utf8ByteLength(
          canonicalJson({ schema_version: SCHEMA_VERSION, bundle_kind: "layout", instances: curInsts }),
        );
        if (singleSz > MAX_BLOB_BYTES) {
          return { ok: false, error: "single_instance_exceeds_blob_budget" };
        }
      }
    }
    if (curInsts.length > 0) {
      if (layoutBundleHashes.length >= MAX_LAYOUT_BUNDLES) {
        return { ok: false, error: "layout_bundles_exceed_cap" };
      }
      const lastLb = { schema_version: SCHEMA_VERSION, bundle_kind: "layout", instances: curInsts };
      const lastText = canonicalJson(lastLb);
      const llh = await sha256Hex(new TextEncoder().encode(lastText));
      layoutBundles[llh] = lastLb;
      layoutBundleHashes.push(llh);
      bundleBytes[llh] = utf8ByteLength(lastText);
      blobTexts[llh] = lastText;
    }
  }

  delete board.inline_sketches;
  delete board.inline_instances;
  board.sketch_bundle_hashes = sketchBundleHashes.length > 0
    ? sketchBundleHashes
    : Array.isArray(board.sketch_bundle_hashes)
      ? board.sketch_bundle_hashes
      : [];
  board.layout_bundle_hashes = layoutBundleHashes.length > 0
    ? layoutBundleHashes
    : Array.isArray(board.layout_bundle_hashes)
      ? board.layout_bundle_hashes
      : [];
  work.board = board;

  const valRes = validateTabletopBoxManifest(work, { checkByteBudget: true });
  if (!valRes.ok) {
    return { ok: false, error: valRes.error, detail: valRes.detail };
  }

  const manifestText = canonicalJson(work);
  const manifestBytes = utf8ByteLength(manifestText);
  if (manifestBytes > MAX_BLOB_BYTES) {
    return { ok: false, error: "manifest_exceeds_blob_budget" };
  }
  const manifestHash = await sha256Hex(new TextEncoder().encode(manifestText));
  bundleBytes[manifestHash] = manifestBytes;
  blobTexts[manifestHash] = manifestText;

  const allBlobs: Record<string, Record<string, unknown>> = {
    [manifestHash]: structuredClone(work),
    ...structuredClone(sketchBundles),
    ...structuredClone(layoutBundles),
  };

  return {
    ok: true,
    manifest: work,
    manifest_hash: manifestHash,
    manifest_bytes: manifestBytes,
    sketch_bundles: sketchBundles,
    layout_bundles: layoutBundles,
    blobs: allBlobs,
    blob_texts: blobTexts,
    bundle_bytes: bundleBytes,
    sketch_count: sketchKeys.length,
    instance_count: inlineInstances.length,
  };
}

// ============================================================================
// Server-Side Trusted Parent Remix Lineage Verification
// ============================================================================

export type RemixParentValidationResult =
  | { ok: true; parent_hash: string; ancestor_depth: number }
  | { ok: false; error: string; detail?: string };

export function validateRemixAgainstParent(
  parentManifest: TabletopBoxManifest,
  childManifest: TabletopBoxManifest,
  parentHashOverride?: string,
): RemixParentValidationResult {
  if (!parentManifest || !childManifest) {
    return { ok: false, error: "invalid_remix_manifest", detail: "parent and child manifests are required" };
  }

  if (parentManifest.license !== "allow_remix") {
    return {
      ok: false,
      error: "parent_license_forbids_remix",
      detail: `parent license '${parentManifest.license}' does not allow remix`,
    };
  }
  if (childManifest.license !== "allow_remix") {
    return {
      ok: false,
      error: "remix_must_inherit_allow_remix",
      detail: `remix child must inherit license 'allow_remix', got '${childManifest.license}'`,
    };
  }

  const cLin = childManifest.lineage;
  if (!cLin) {
    return { ok: false, error: "missing_child_lineage", detail: "remix child must include lineage" };
  }

  const expectedParentHash = (
    parentHashOverride ??
    parentManifest.box_version_hash ??
    cLin.forked_from_hash ??
    ""
  )
    .trim()
    .toLowerCase();
  if (!SHA256_HEX_RE.test(expectedParentHash)) {
    return { ok: false, error: "invalid_parent_hash", detail: "parent hash must be 64-char sha256 hex" };
  }

  const childForkedFrom = (cLin.forked_from_hash ?? "").trim().toLowerCase();
  if (childForkedFrom !== expectedParentHash) {
    return {
      ok: false,
      error: "lineage_forked_from_hash_mismatch",
      detail: `forked_from_hash '${childForkedFrom}' does not match parent '${expectedParentHash}'`,
    };
  }

  const pLin = parentManifest.lineage;
  const expectedOrigFp = (pLin?.original_author_fp ?? parentManifest.original_author_fp ?? "").trim();
  const expectedOrigName = (pLin?.original_author_name ?? parentManifest.original_author_name ?? "").trim();
  const rawParentOrigHash = (pLin?.original_box_hash ?? "").trim().toLowerCase();
  const expectedOrigHash = rawParentOrigHash !== "" ? rawParentOrigHash : expectedParentHash;

  if ((cLin.original_author_fp ?? "").trim() !== expectedOrigFp) {
    return { ok: false, error: "lineage_original_author_fp_tampered" };
  }
  if ((cLin.original_author_name ?? "").trim() !== expectedOrigName) {
    return { ok: false, error: "lineage_original_author_name_tampered" };
  }
  if ((cLin.original_box_hash ?? "").trim().toLowerCase() !== expectedOrigHash) {
    return { ok: false, error: "lineage_original_box_hash_tampered" };
  }

  const pAnc = pLin?.ancestors ?? [];
  const cAnc = cLin.ancestors ?? [];
  if (pAnc.length >= MAX_ANCESTORS) {
    return { ok: false, error: "lineage_too_deep" };
  }
  if (cAnc.length !== pAnc.length + 1) {
    return {
      ok: false,
      error: "lineage_ancestors_tampered",
      detail: `expected ${pAnc.length + 1} ancestors, got ${cAnc.length}`,
    };
  }

  for (let i = 0; i < pAnc.length; i++) {
    const pa = pAnc[i]!;
    const ca = cAnc[i]!;
    if (
      ca.author_fp.trim() !== pa.author_fp.trim() ||
      ca.author_name.trim() !== pa.author_name.trim() ||
      ca.box_hash.trim().toLowerCase() !== pa.box_hash.trim().toLowerCase() ||
      (pa.title !== undefined && ca.title !== pa.title) ||
      (pa.box_version !== undefined && ca.box_version !== pa.box_version)
    ) {
      return { ok: false, error: "lineage_ancestors_tampered", detail: `ancestor mismatch at index ${i}` };
    }
  }

  const parentCurFp = (pLin?.current_author_fp ?? parentManifest.original_author_fp ?? "").trim();
  const parentCurName = (pLin?.current_author_name ?? parentManifest.original_author_name ?? "").trim();
  const lastAnc = cAnc[cAnc.length - 1]!;
  if (
    lastAnc.author_fp.trim() !== parentCurFp ||
    lastAnc.author_name.trim() !== parentCurName ||
    lastAnc.box_hash.trim().toLowerCase() !== expectedParentHash ||
    (lastAnc.title !== undefined && lastAnc.title !== parentManifest.title) ||
    (lastAnc.box_version !== undefined && lastAnc.box_version !== parentManifest.box_version)
  ) {
    return { ok: false, error: "lineage_ancestors_tampered", detail: "missing or mismatched immediate parent ancestor" };
  }

  return {
    ok: true,
    parent_hash: expectedParentHash,
    ancestor_depth: cAnc.length,
  };
}

// ============================================================================
// Session Creation, Lifecycle & Control Generation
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
  seats?: Array<{
    seat_id?: string | number;
    player_id?: string;
    fp_id?: string;
    display_name?: string;
    name?: string;
    is_agent?: boolean;
    control_gen?: number;
  }>;
}

export function createTabletopSession(input: CreateSessionInput): TabletopSessionState {
  const game = input.manifest.games.find((g) => g.id === input.game_id || g.game_id === input.game_id);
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

  const seats: TabletopSeatState[] =
    input.seats && input.seats.length > 0
      ? input.seats.map((s, idx) => {
          const seatKey =
            typeof s.seat_id === "string" && s.seat_id.trim() !== "" ? s.seat_id.trim() : `seat_${idx}`;
          const fpId = (s.fp_id ?? s.player_id ?? seatKey).trim();
          const name = (s.display_name ?? s.name ?? fpId).trim();
          return {
            seat_id: idx,
            seat_key: seatKey,
            fp_id: fpId,
            name,
            is_agent: Boolean(s.is_agent),
            connected: true,
            in_grace: false,
            score: 0,
            hand: [],
            private_notices: [],
            skip_next_turn: false,
            last_control_gen: Math.max(0, Math.trunc(s.control_gen ?? 0)),
          };
        })
      : [
          {
            seat_id: 0,
            seat_key: "seat_0",
            fp_id: input.host_fp,
            name: input.host_name,
            is_agent: false,
            connected: true,
            in_grace: false,
            score: 0,
            hand: [],
            private_notices: [],
            skip_next_turn: false,
            last_control_gen: 0,
          },
        ];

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
    ...(input.manifest.lineage ? { lineage: structuredClone(input.manifest.lineage) } : {}),
    attribution_chain: input.manifest.attribution_chain.map((e) => ({ ...e })),
    game: structuredClone(game),
    play_mode: input.play_mode,
    status: "lobby",
    rev: 1,
    round: 0,
    turn_number: 1,
    phase: game.initial_phase,
    turn_seat_idx: 0,
    max_players: clampedMax,
    winner_seat_id: null,
    winner_seat_key: "",
    winner_fp: "",
    win_reason: "",
    next_uid_seq: 1,
    next_log_seq: 1,
    seats,
    spectators: [],
    stop_tags: stopTags,
    pieces: [],
    decks: {},
    table_cards: [],
    card_zones_version: 2,
    dice_mods: [],
    last_dice: null,
    last_answer: null,
    rules_fired_this_turn: {},
    vars: { ...game.initial_vars },
    world: input.world ? { ...input.world } : computeHarborWorldSnapshot(input.now_ms),
    public_log: [],
    action_cache: [],
    updated_ms: input.now_ms,
  };
}

// Older persisted rules sessions also put every discarded play in table_cards.
// A card in a hand or pile cannot be live on the table. For repeated reveals keep
// the latest instance, including its current face and visibility.
export function restoreTabletopCardZones(session: TabletopSessionState): void {
  if (session.card_zones_version === 2) return;
  session.card_zones_version = 2;
  for (const entry of session.public_log) {
    if (entry.data) delete entry.data.card_uid;
  }
  if (session.play_mode !== "rules" || !session.game.is_godot_format || !session.table_cards.length) return;
  const occupied = new Set<string>();
  for (const seat of session.seats) {
    for (const card of seat.hand) occupied.add(card.card_uid);
  }
  for (const deck of Object.values(session.decks)) {
    for (const card of deck.draw_pile) occupied.add(card.card_uid);
    for (const card of deck.discard_pile) occupied.add(card.card_uid);
  }
  const live: TabletopCardInstance[] = [];
  for (let i = session.table_cards.length - 1; i >= 0; i--) {
    const card = session.table_cards[i]!;
    if (!occupied.has(card.card_uid)) {
      occupied.add(card.card_uid);
      live.push(card);
    }
  }
  session.table_cards = live.reverse();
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

export function setSeatControlGen(
  session: TabletopSessionState,
  seatOrFp: string | number,
  newGen: number,
): { ok: true; seat_id: string; control_gen: number } | { ok: false; error: string } {
  const seat = resolveSeatBySelector(session, seatOrFp);
  if (!seat) {
    return { ok: false, error: "unknown_seat" };
  }
  seat.last_control_gen = Math.max(0, Math.trunc(newGen));
  return { ok: true, seat_id: seatKeyOf(seat), control_gen: seat.last_control_gen };
}

export function bumpSeatControlGen(
  session: TabletopSessionState,
  seatOrFp: string | number,
): { ok: true; seat_id: string; control_gen: number } | { ok: false; error: string } {
  const seat = resolveSeatBySelector(session, seatOrFp);
  if (!seat) {
    return { ok: false, error: "unknown_seat" };
  }
  seat.last_control_gen = Math.max(0, seat.last_control_gen) + 1;
  return { ok: true, seat_id: seatKeyOf(seat), control_gen: seat.last_control_gen };
}

// ============================================================================
// Internal Event Context & Synchronous DFS Execution Budget Engine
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
  target_id?: string;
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
  rng: TabletopRng;
  nowMs: number;
}

function seatKeyOf(seat: TabletopSeatState): string {
  return seat.seat_key ?? `seat_${seat.seat_id}`;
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

function resolveSeatBySelector(
  session: TabletopSessionState,
  selector: string | number | null | undefined,
): TabletopSeatState | undefined {
  if (selector === null || selector === undefined) return undefined;
  if (typeof selector === "number") {
    return getSeatById(session, selector);
  }
  const clean = selector.trim();
  if (!clean) return undefined;
  const byKey = session.seats.find((s) => seatKeyOf(s) === clean);
  if (byKey) return byKey;
  const byFp = session.seats.find((s) => s.fp_id === clean);
  if (byFp) return byFp;
  if (/^\d+$/.test(clean)) {
    return getSeatById(session, Number.parseInt(clean, 10));
  }
  return undefined;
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

function defaultDeckId(session: TabletopSessionState): string {
  if (session.game.initial_hand_deck_id && session.decks[session.game.initial_hand_deck_id]) {
    return session.game.initial_hand_deck_id;
  }
  const keys = Object.keys(session.decks).sort();
  return keys[0] ?? "";
}

function defaultDieId(session: TabletopSessionState): string {
  if (session.game.dice_templates.length === 0) return "";
  const ids = session.game.dice_templates.map((d) => d.id).sort();
  return ids[0] ?? "";
}

function appendPublicLog(
  session: TabletopSessionState,
  entry: Omit<TabletopPublicLogEntry, "seq" | "rev">,
): void {
  session.public_log.push({
    seq: session.next_log_seq++,
    rev: session.rev,
    turn: session.turn_number ?? Math.max(1, session.round),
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
    turn: session.turn_number ?? Math.max(1, session.round),
    ...(code ? { code } : {}),
    text: sanitizeText(text, 240),
  });
  if (seat.private_notices.length > MAX_PRIVATE_NOTICES_PER_SEAT) {
    seat.private_notices.splice(0, seat.private_notices.length - MAX_PRIVATE_NOTICES_PER_SEAT);
  }
}

function consumeStep(tracker: ExecTracker): void {
  tracker.steps += 1;
  if (tracker.steps > MAX_STEPS_PER_ACTION) {
    throw new TabletopEngineError("rule_budget_exceeded");
  }
}

function compareValues(lhs: PrimitiveValue | undefined, cmp: CmpOp | undefined, rhs: PrimitiveValue | undefined): boolean {
  const op = cmp ?? "==";
  if (typeof lhs === "number" && typeof rhs === "number") {
    switch (op) {
      case "eq":
      case "==":
        return Math.abs(lhs - rhs) < 1e-6;
      case "neq":
      case "!=":
        return Math.abs(lhs - rhs) >= 1e-6;
      case "gt":
      case ">":
        return lhs > rhs;
      case "gte":
      case ">=":
        return lhs >= rhs - 1e-6;
      case "lt":
      case "<":
        return lhs < rhs;
      case "lte":
      case "<=":
        return lhs <= rhs + 1e-6;
      default:
        return false;
    }
  }
  const sa = lhs === undefined ? "" : String(lhs);
  const sb = rhs === undefined ? "" : String(rhs);
  switch (op) {
    case "eq":
    case "==":
      return sa === sb;
    case "neq":
    case "!=":
      return sa !== sb;
    case "gt":
    case ">":
      return sa > sb;
    case "gte":
    case ">=":
      return sa >= sb;
    case "lt":
    case "<":
      return sa < sb;
    case "lte":
    case "<=":
      return sa <= sb;
    default:
      return false;
  }
}

function resolveSeatIds(
  session: TabletopSessionState,
  selector: number | string | undefined,
  ev: RuleEventContext,
): number[] {
  if (selector === undefined || selector === "" || selector === "actor" || selector === "$actor" || selector === "event_seat") {
    const id = ev.actor_seat_id ?? getCurrentTurnSeat(session)?.seat_id;
    return id !== undefined ? [id] : [];
  }
  if (selector === "turn" || selector === "$turn") {
    const s = getCurrentTurnSeat(session);
    return s ? [s.seat_id] : [];
  }
  if (selector === "target_seat" || selector === "$target") {
    if (ev.target_seat_id !== undefined && ev.target_seat_id !== null) {
      return [ev.target_seat_id];
    }
    if (ev.target_id) {
      const s = resolveSeatBySelector(session, ev.target_id);
      if (s) return [s.seat_id];
    }
    return [];
  }
  if (selector === "$next") {
    if (session.seats.length === 0) return [];
    const idx = ((session.turn_seat_idx + 1) % session.seats.length + session.seats.length) % session.seats.length;
    const s = session.seats[idx];
    return s ? [s.seat_id] : [];
  }
  if (selector === "$highest_score") {
    let best: TabletopSeatState | undefined;
    for (const s of session.seats) {
      if (!best || s.score > best.score) best = s;
    }
    return best ? [best.seat_id] : [];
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
  const direct = resolveSeatBySelector(session, selector);
  return direct ? [direct.seat_id] : [];
}

function findFirstPieceForSeat(session: TabletopSessionState, seatId: number | null | undefined): TabletopPieceInstance | undefined {
  if (seatId === null || seatId === undefined) return undefined;
  return session.pieces.find((p) => p.owner_seat_id === seatId);
}

function resolvePiece(
  session: TabletopSessionState,
  selector: string | undefined,
  ev: RuleEventContext,
): TabletopPieceInstance | undefined {
  if (!selector || selector === "" || selector === "event_piece" || selector === "$piece") {
    if (ev.piece_id) {
      const p = session.pieces.find((x) => x.id === ev.piece_id);
      if (p) return p;
    }
    const actorId = ev.actor_seat_id ?? getCurrentTurnSeat(session)?.seat_id ?? null;
    return findFirstPieceForSeat(session, actorId);
  }
  if (selector === "target_piece" || selector === "$target") {
    const tid = ev.target_piece_id ?? ev.target_id;
    return tid ? session.pieces.find((p) => p.id === tid) : undefined;
  }
  if (selector === "actor_first_piece" || selector === "$actor_piece") {
    const seatId = ev.actor_seat_id ?? getCurrentTurnSeat(session)?.seat_id ?? null;
    return findFirstPieceForSeat(session, seatId);
  }
  return session.pieces.find((p) => p.id === selector);
}

function resolveStopId(
  session: TabletopSessionState,
  selector: string | undefined,
  ev: RuleEventContext,
  piece?: TabletopPieceInstance,
): string | undefined {
  if (!selector || selector === "" || selector === "event_stop" || selector === "$stop" || selector === "$to_stop") {
    const st = ev.to_stop_id ?? ev.stop_id;
    if (st) return st;
    const p = piece ?? resolvePiece(session, "$piece", ev);
    return p?.stop_id;
  }
  if (selector === "event_to_stop") {
    return ev.to_stop_id ?? ev.stop_id;
  }
  if (selector === "event_from_stop") {
    return ev.from_stop_id;
  }
  if (selector === "target_stop" || selector === "$target") {
    return ev.target_id ?? ev.stop_id ?? ev.to_stop_id;
  }
  if (selector === "piece_stop") {
    return piece?.stop_id ?? (ev.piece_id ? session.pieces.find((p) => p.id === ev.piece_id)?.stop_id : undefined);
  }
  return getStopDef(session, selector) ? selector : undefined;
}

function matchStopsForAction(
  session: TabletopSessionState,
  action: TabletopRuleAction,
  ev: RuleEventContext,
): string[] {
  const rawSt = (action.stop_id ?? action.stop ?? "$stop").trim();
  if (rawSt === "*") {
    const out: string[] = [];
    for (const s of session.game.stops) {
      if (action.level !== undefined && (s.level ?? 1) !== action.level) continue;
      if (action.has_tag && !(session.stop_tags[s.id] ?? []).includes(action.has_tag)) continue;
      out.push(s.id);
    }
    return out;
  }
  const resolved = resolveStopId(session, rawSt, ev);
  return resolved && getStopDef(session, resolved) ? [resolved] : [];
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
    if (curDef && curDef.next.length > 0) {
      // Matches Godot: nbs[nbs.length - 1] (and equals nbs[0] when single next stop)
      curId = curDef.next[curDef.next.length - 1]!;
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
      if (cond.seat !== undefined) {
        const turnSeat = getCurrentTurnSeat(session);
        if (!turnSeat) return false;
        const targetIds = resolveSeatIds(session, cond.seat, ev);
        return targetIds.includes(turnSeat.seat_id);
      }
      return compareValues(session.turn_number ?? Math.max(1, session.round), cond.cmp ?? "==", cond.value ?? 1);
    }
    case "phase_is":
      return session.phase === cond.phase;
    case "var_cmp": {
      const k = cond.key ?? cond.var;
      if (!k) return false;
      const cur = session.vars[k] ?? 0;
      return compareValues(cur, cond.cmp ?? "==", cond.value ?? 0);
    }
    case "score_cmp": {
      const ids = resolveSeatIds(session, cond.seat ?? "$actor", ev);
      if (ids.length === 0) return false;
      return ids.every((sid) => {
        const seat = getSeatById(session, sid);
        return seat ? compareValues(seat.score, cond.cmp ?? ">=", cond.value ?? 0) : false;
      });
    }
    case "piece_attr_cmp": {
      const piece = resolvePiece(session, cond.piece ?? "$piece", ev);
      if (!piece || !cond.attr) return false;
      const cur = piece.attrs[cond.attr] ?? 0;
      return compareValues(cur, cond.cmp ?? ">=", cond.value ?? 0);
    }
    case "piece_at": {
      const piece = resolvePiece(session, cond.piece ?? "$piece", ev);
      if (!piece) return false;
      if (cond.stop_id !== undefined) {
        const targetStop = resolveStopId(session, cond.stop_id, ev, piece);
        if (piece.stop_id !== targetStop) return false;
      }
      if (cond.level !== undefined) {
        const sd = getStopDef(session, piece.stop_id);
        if (!sd || (sd.level ?? 1) !== cond.level) return false;
      }
      if (cond.tag !== undefined) {
        const tags = session.stop_tags[piece.stop_id] ?? [];
        if (!tags.includes(cond.tag)) return false;
      }
      return true;
    }
    case "stop_has_tag": {
      const stopId = resolveStopId(session, cond.stop ?? cond.stop_id ?? "$stop", ev);
      if (!stopId || !cond.tag) return false;
      const tags = session.stop_tags[stopId] ?? [];
      return tags.includes(cond.tag);
    }
    case "hand_count_cmp": {
      const ids = resolveSeatIds(session, cond.seat ?? "$actor", ev);
      if (ids.length === 0) return false;
      return ids.every((sid) => {
        const seat = getSeatById(session, sid);
        return seat ? compareValues(seat.hand.length, cond.cmp ?? "==", cond.value ?? 0) : false;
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
      if (cond.value !== undefined && !compareValues(diceVal, cond.cmp ?? "==", cond.value)) {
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
      const ans = ev.answer ?? session.last_answer?.text;
      if (ans === undefined) return false;
      const expectedRaw = cond.var !== undefined ? session.vars[cond.var] : cond.value;
      if (expectedRaw === undefined) return false;
      const a = ans.trim();
      const b = String(expectedRaw).trim();
      if (cond.case_insensitive !== false) {
        return a.toLowerCase() === b.toLowerCase();
      }
      return a === b;
    }
    case "world_weather_is": {
      const exp = (cond.weather ?? (cond.value !== undefined ? String(cond.value) : "")).toLowerCase();
      return session.world.weather.toLowerCase() === exp;
    }
    case "world_time_is": {
      const exp = (cond.time_phase ?? cond.phase ?? (cond.value !== undefined ? String(cond.value) : "")).toLowerCase();
      return session.world.time_phase.toLowerCase() === exp;
    }
    case "world_tide_is": {
      const exp = (cond.tide ?? (cond.value !== undefined ? String(cond.value) : "")).toLowerCase();
      return session.world.tide.toLowerCase() === exp;
    }
    case "world_wind_cmp":
      return compareValues(session.world.wind, cond.cmp ?? ">=", cond.value ?? 0);
    case "player_count_cmp":
      return compareValues(session.seats.length, cond.cmp ?? ">=", cond.value ?? 1);
    default:
      return false;
  }
}

function evaluateConditionList(
  session: TabletopSessionState,
  conds: readonly TabletopCondition[] | undefined,
  ev: RuleEventContext,
): boolean {
  if (!conds || conds.length === 0) return true;
  return conds.every((c) => evaluateCondition(session, c, ev));
}

function isSessionEnded(session: TabletopSessionState): boolean {
  return session.status === "ended";
}

function checkWinRules(session: TabletopSessionState, ev: RuleEventContext): void {
  if (isSessionEnded(session) || session.play_mode !== "rules") return;
  const winRules = session.game.win_rules;
  if (!winRules || winRules.length === 0) return;
  for (const wr of winRules) {
    if (evaluateConditionList(session, wr.cond, ev)) {
      const wRef = wr.winner || "$actor";
      if (wRef === "draw") {
        session.status = "ended";
        session.winner_seat_id = null;
        session.winner_seat_key = "draw";
        session.winner_fp = "";
        session.win_reason = wr.reason ?? wr.name ?? "达成胜利条件";
      } else {
        const sids = resolveSeatIds(session, wRef, ev);
        const wSeat = sids[0] !== undefined ? getSeatById(session, sids[0]) : undefined;
        session.status = "ended";
        session.winner_seat_id = wSeat?.seat_id ?? null;
        session.winner_seat_key = wSeat ? seatKeyOf(wSeat) : "";
        session.winner_fp = wSeat?.fp_id ?? "";
        session.win_reason = wr.reason ?? wr.name ?? "达成胜利条件";
      }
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

function dispatchEventSync(
  session: TabletopSessionState,
  ev: RuleEventContext,
  tracker: ExecTracker,
): void {
  if (session.play_mode !== "rules") return;
  const firedMap = (session.rules_fired_this_turn ??= {});
  for (const rule of session.game.rules) {
    if (isSessionEnded(session)) return;
    if (rule.on !== ev.event_type) continue;
    if (!matchesRuleFilter(rule, ev)) continue;
    if (rule.once_per_turn && firedMap[rule.id]) continue;
    if (!evaluateConditionList(session, rule.when, ev)) continue;
    consumeStep(tracker);
    if (rule.once_per_turn) {
      firedMap[rule.id] = true;
    }
    runActionList(session, rule.do, ev, tracker);
  }
}

function runActionList(
  session: TabletopSessionState,
  actions: readonly TabletopRuleAction[] | undefined,
  ev: RuleEventContext,
  tracker: ExecTracker,
): void {
  if (!actions || actions.length === 0) return;
  for (const act of actions) {
    if (isSessionEnded(session)) return;
    executeRuleAction(session, act, ev, tracker);
  }
}

function expireSingleRollDiceMods(session: TabletopSessionState, dieId: string): void {
  session.dice_mods = session.dice_mods.filter((m) => {
    const mDie = (m.die_id ?? "").trim();
    const applies = mDie === "" || mDie === "*" || mDie === dieId;
    return !(applies && m.expires === "roll");
  });
}

function rollDieInternal(
  session: TabletopSessionState,
  dieId: string,
  actorSeat: TabletopSeatState | undefined,
  tracker: ExecTracker,
): { roll: TabletopLastDiceRoll; effects: TabletopRuleAction[] } {
  const resolvedDieId = dieId || defaultDieId(session);
  const die = getDieTemplate(session, resolvedDieId);
  if (!die) {
    throw new TabletopEngineError("unknown_die");
  }
  const rollRes = sampleEffectiveDie(die, session.dice_mods, tracker.rng);
  if (!rollRes.ok) {
    throw new TabletopEngineError(rollRes.error);
  }
  const faceDef = die.faces.find((f) => f.id === rollRes.face.id);
  const rollRec: TabletopLastDiceRoll = {
    die_id: die.id,
    die_name: die.name ?? die.label,
    seat_id: actorSeat?.seat_id ?? null,
    face_id: rollRes.face.id,
    label: rollRes.face.label,
    ...(rollRes.face.icon ? { icon: rollRes.face.icon } : {}),
    value: rollRes.face.value,
    tags: [...rollRes.face.tags],
    roll_u: rollRes.roll_u,
    effective_weight: rollRes.face.effective_weight,
    effective_prob: rollRes.face.probability,
    rolled_at_rev: session.rev,
  };
  session.last_dice = rollRec;
  // Expire single-roll modifiers targeting this die immediately (matches Godot _roll_die_internal)
  expireSingleRollDiceMods(session, die.id);

  appendPublicLog(session, {
    type: "dice_roll",
    seat_id: actorSeat?.seat_id ?? null,
    data: { die_id: die.id, face_id: rollRes.face.id, value: rollRes.face.value },
  });

  return {
    roll: rollRec,
    effects: faceDef?.effects ? structuredClone(faceDef.effects) : [],
  };
}

function advanceTurnInternal(
  session: TabletopSessionState,
  tracker: ExecTracker,
  dispatchRules: boolean,
  emitTurnEnd = false,
): void {
  if (session.seats.length === 0) return;
  const endingSeat = getCurrentTurnSeat(session);

  if (emitTurnEnd && dispatchRules && endingSeat) {
    dispatchEventSync(
      session,
      { event_type: "turn_end", actor_seat_id: endingSeat.seat_id },
      tracker,
    );
    if (isSessionEnded(session)) return;
  }

  // Decrement piece cooldowns on ending seat's pieces
  if (endingSeat) {
    for (const p of session.pieces) {
      if (p.owner_seat_id === endingSeat.seat_id && p.cooldowns) {
        for (const sk of Object.keys(p.cooldowns)) {
          const nv = (p.cooldowns[sk] ?? 0) - 1;
          if (nv <= 0) {
            delete p.cooldowns[sk];
          } else {
            p.cooldowns[sk] = nv;
          }
        }
      }
    }
  }

  // Expire turn-scoped & remaining_turns dice modifiers
  for (let i = session.dice_mods.length - 1; i >= 0; i--) {
    const m = session.dice_mods[i]!;
    if (m.expires === "turn") {
      session.dice_mods.splice(i, 1);
      continue;
    }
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
  session.turn_number = (session.turn_number ?? 1) + 1;
  session.rules_fired_this_turn = {};

  const nextSeat = getCurrentTurnSeat(session);
  if (dispatchRules && session.play_mode === "rules" && nextSeat) {
    dispatchEventSync(
      session,
      { event_type: "turn_start", actor_seat_id: nextSeat.seat_id },
      tracker,
    );
  }
}

function drawCardsToSeat(
  session: TabletopSessionState,
  seat: TabletopSeatState,
  deckId: string,
  count: number,
  tracker: ExecTracker,
  failIfEmpty: boolean,
  silentInitial = false,
): { drawn: number; lastCardUid: string; resolvedDeckId: string } {
  const resolvedDeckId = deckId || defaultDeckId(session);
  const deck = session.decks[resolvedDeckId];
  if (!deck) {
    if (failIfEmpty) {
      throw new TabletopEngineError("unknown_deck");
    }
    return { drawn: 0, lastCardUid: "", resolvedDeckId };
  }

  let drawn = 0;
  let lastCardUid = "";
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
    // Draw from FRONT (index 0) matching Godot arr[0] / arr.remove_at(0)!
    const card = deck.draw_pile.shift();
    if (!card) {
      break;
    }
    card.owner_seat_id = seat.seat_id;
    card.revealed = false;
    card.visible_to_seats = [seat.seat_id];
    card.stop_id = "";
    seat.hand.push(card);
    lastCardUid = card.card_uid;
    drawn += 1;
  }

  if (drawn === 0 && failIfEmpty) {
    throw new TabletopEngineError("deck_empty");
  }

  if (drawn > 0 && !silentInitial) {
    // Public log strictly omits drawn card template/content!
    appendPublicLog(session, {
      type: "card_draw",
      seat_id: seat.seat_id,
      data: { deck_id: resolvedDeckId, count: drawn },
    });
  }

  return { drawn, lastCardUid, resolvedDeckId };
}

function payCost(
  session: TabletopSessionState,
  cost: Record<string, number> | undefined,
  seat: TabletopSeatState,
  piece: TabletopPieceInstance | undefined,
): void {
  if (!cost) return;
  const entries = Object.entries(cost);
  if (entries.length === 0) return;

  // Check affordability first
  for (const [k, need] of entries) {
    if (need <= 0) continue;
    if (k === "score") {
      if (seat.score < need) throw new TabletopEngineError("insufficient_cost");
    } else if (k.startsWith("var:")) {
      const vk = k.slice(4);
      const cur = typeof session.vars[vk] === "number" ? (session.vars[vk] as number) : 0;
      if (cur < need) throw new TabletopEngineError("insufficient_cost");
    } else {
      const cur = piece && typeof piece.attrs[k] === "number" ? (piece.attrs[k] as number) : 0;
      if (cur < need) throw new TabletopEngineError("insufficient_cost");
    }
  }

  // Deduct
  for (const [k, need] of entries) {
    if (need <= 0) continue;
    if (k === "score") {
      seat.score -= need;
    } else if (k.startsWith("var:")) {
      const vk = k.slice(4);
      const cur = typeof session.vars[vk] === "number" ? (session.vars[vk] as number) : 0;
      session.vars[vk] = cur - need;
    } else if (piece) {
      const cur = typeof piece.attrs[k] === "number" ? (piece.attrs[k] as number) : 0;
      piece.attrs[k] = cur - need;
    }
  }
}

function validateCardTarget(
  session: TabletopSessionState,
  actor: TabletopSeatState,
  targetKind: string | undefined,
  rawTargetId: string,
): { resolvedTarget: string; targetSeatId?: number; targetPieceId?: string; targetStopId?: string } {
  const tk = targetKind ?? "none";
  switch (tk) {
    case "none":
    case "":
      return { resolvedTarget: "" };
    case "stop": {
      if (!getStopDef(session, rawTargetId)) {
        throw new TabletopEngineError("invalid_target_stop");
      }
      return { resolvedTarget: rawTargetId, targetStopId: rawTargetId };
    }
    case "piece": {
      if (!session.pieces.some((p) => p.id === rawTargetId)) {
        throw new TabletopEngineError("invalid_target_piece");
      }
      return { resolvedTarget: rawTargetId, targetPieceId: rawTargetId };
    }
    case "player": {
      const seat = resolveSeatBySelector(session, rawTargetId);
      if (!seat) {
        throw new TabletopEngineError("invalid_target_player");
      }
      return { resolvedTarget: seatKeyOf(seat), targetSeatId: seat.seat_id };
    }
    case "card": {
      const exists =
        actor.hand.some((c) => c.card_uid === rawTargetId) ||
        session.table_cards.some((c) => c.card_uid === rawTargetId) ||
        Object.values(session.decks).some((d) => d.discard_pile.some((c) => c.card_uid === rawTargetId));
      if (!exists) {
        throw new TabletopEngineError("invalid_target_card");
      }
      return { resolvedTarget: rawTargetId };
    }
    default:
      throw new TabletopEngineError("unknown_target_kind");
  }
}

function executeRuleAction(
  session: TabletopSessionState,
  action: TabletopRuleAction,
  ev: RuleEventContext,
  tracker: ExecTracker,
): void {
  consumeStep(tracker);

  switch (action.op) {
    case "move_piece": {
      const piece = resolvePiece(session, action.piece ?? "$piece", ev);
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
        toStop = resolveStopId(session, action.to_stop ?? "$target", ev, piece);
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
      if (!session.game.is_godot_format && fromStop) {
        dispatchEventSync(
          session,
          {
            event_type: "stop_leave",
            actor_seat_id: ev.actor_seat_id,
            piece_id: piece.id,
            stop_id: fromStop,
            from_stop_id: fromStop,
            to_stop_id: toStop,
          },
          tracker,
        );
      }
      dispatchEventSync(
        session,
        {
          ...ev,
          event_type: "stop_enter",
          actor_seat_id: ev.actor_seat_id,
          piece_id: piece.id,
          stop_id: toStop,
          from_stop_id: fromStop,
          to_stop_id: toStop,
        },
        tracker,
      );
      if (!session.game.is_godot_format) {
        dispatchEventSync(
          session,
          {
            event_type: "piece_move",
            actor_seat_id: ev.actor_seat_id,
            piece_id: piece.id,
            from_stop_id: fromStop,
            to_stop_id: toStop,
            stop_id: toStop,
          },
          tracker,
        );
      }
      return;
    }

    case "spawn_piece": {
      if (session.pieces.length >= MAX_INSTANCES) {
        throw new TabletopEngineError("instance_limit_reached");
      }
      if (!action.template_id) return;
      const tpl = getPieceTemplate(session, action.template_id);
      if (!tpl) return;
      const stopId = resolveStopId(session, action.stop_id ?? action.stop, ev) ?? session.game.stops[0]?.id ?? "";
      const stopDef = stopId ? getStopDef(session, stopId) : undefined;
      const ownerSel = action.owner_seat ?? action.owner;
      const ownerIds = ownerSel === "shared" ? [] : resolveSeatIds(session, ownerSel, ev);
      const ownerSeatId = ownerIds.length > 0 ? ownerIds[0]! : null;
      const ownerSeat = ownerSeatId !== null ? getSeatById(session, ownerSeatId) : undefined;
      const pieceId =
        action.piece_id && SAFE_ID_RE.test(action.piece_id) && !session.pieces.some((p) => p.id === action.piece_id)
          ? action.piece_id
          : allocUid(session, "p");
      session.pieces.push({
        id: pieceId,
        uid: pieceId,
        template_id: tpl.id,
        name: tpl.name ?? tpl.label,
        sketch_id: tpl.sketch_id ?? "",
        color_hex: tpl.color_hex ?? "#E6CA8A",
        icon: tpl.icon ?? "piece",
        owner_seat_id: ownerSeatId,
        owner_seat: ownerSeat ? seatKeyOf(ownerSeat) : "",
        stop_id: stopId,
        x: stopDef?.x ?? 0,
        y: stopDef?.y ?? 0,
        z: stopDef?.z ?? 0,
        attrs: { ...tpl.attrs, ...(action.attrs_override ?? action.attrs ?? {}) },
        cooldowns: {},
      });
      appendPublicLog(session, {
        type: "piece_spawn",
        seat_id: ownerSeatId,
        data: { piece_id: pieceId, template_id: tpl.id, stop_id: stopId },
      });
      return;
    }

    case "remove_piece": {
      const piece = resolvePiece(session, action.piece ?? "$piece", ev);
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
      const piece = resolvePiece(session, action.piece ?? "$piece", ev);
      if (!piece || !action.attr || action.value === undefined) return;
      piece.attrs[action.attr] = action.value;
      return;
    }

    case "add_piece_attr": {
      const piece = resolvePiece(session, action.piece ?? "$piece", ev);
      if (!piece || !action.attr || typeof action.delta !== "number") return;
      let cur = (typeof piece.attrs[action.attr] === "number" ? (piece.attrs[action.attr] as number) : 0) + action.delta;
      if (action.min !== undefined) cur = Math.max(action.min, cur);
      if (action.max !== undefined) cur = Math.min(action.max, cur);
      piece.attrs[action.attr] = Math.abs(cur - Math.round(cur)) < 1e-6 ? Math.round(cur) : cur;
      return;
    }

    case "draw_card": {
      const seatIds = resolveSeatIds(session, action.seat ?? "$actor", ev);
      const deckId = action.deck_id ?? "";
      const count = Math.max(1, Math.min(MAX_DECK_CARDS, Math.trunc(action.count ?? 1)));
      for (const sid of seatIds) {
        const seat = getSeatById(session, sid);
        if (!seat) continue;
        const { drawn } = drawCardsToSeat(session, seat, deckId, count, tracker, false);
        if (drawn > 0 && !session.game.is_godot_format) {
          dispatchEventSync(
            session,
            { event_type: "card_draw", actor_seat_id: seat.seat_id },
            tracker,
          );
        }
      }
      return;
    }

    case "discard_card": {
      const deckId = action.deck_id ?? defaultDeckId(session);
      const deck = session.decks[deckId] ?? Object.values(session.decks)[0];
      const targetUid =
        action.card_uid === "event_card" || action.card_uid === "$card" ? ev.card_uid : action.card_uid;
      if (targetUid) {
        const tIdx = session.table_cards.findIndex((c) => c.card_uid === targetUid);
        if (tIdx >= 0) {
          const [card] = session.table_cards.splice(tIdx, 1);
          if (card && deck) {
            card.revealed = true;
            deck.discard_pile.push(card);
          }
          return;
        }
      }
      const seatIds = resolveSeatIds(session, action.seat ?? "$target", ev);
      const count = Math.max(1, Math.min(MAX_DECK_CARDS, Math.trunc(action.count ?? 1)));
      for (const sid of seatIds) {
        const seat = getSeatById(session, sid);
        if (!seat || seat.hand.length === 0) continue;
        if (targetUid) {
          const cIdx = seat.hand.findIndex((c) => c.card_uid === targetUid);
          if (cIdx >= 0) {
            const [card] = seat.hand.splice(cIdx, 1);
            if (card) {
              card.owner_seat_id = null;
              card.revealed = true;
              deck?.discard_pile.push(card);
            }
          }
        } else {
          for (let i = 0; i < count; i++) {
            if (seat.hand.length === 0) break;
            const cIdx =
              action.index !== undefined && action.index < seat.hand.length ? action.index : seat.hand.length - 1;
            const [card] = seat.hand.splice(cIdx, 1);
            if (card) {
              card.owner_seat_id = null;
              card.revealed = true;
              deck?.discard_pile.push(card);
              appendPublicLog(session, {
                type: "card_discard",
                seat_id: seat.seat_id,
                data: { deck_id: deck?.id ?? "" },
              });
            }
          }
        }
      }
      return;
    }

    case "reveal_card": {
      const targetUid =
        action.card_uid === "event_card" || action.card_uid === "$card" ? ev.card_uid : action.card_uid;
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
        const seatIds = resolveSeatIds(session, action.seat ?? "$target", ev);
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
          data: { template_id: card.template_id, label: tpl?.label ?? card.template_id },
        });
      }
      return;
    }

    case "shuffle_deck": {
      const deckId = action.deck_id || defaultDeckId(session);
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
      const seatIds = resolveSeatIds(session, action.seat ?? "$actor", ev);
      const actorSeat =
        seatIds[0] !== undefined
          ? getSeatById(session, seatIds[0])
          : ev.actor_seat_id !== null
            ? getSeatById(session, ev.actor_seat_id)
            : undefined;
      const rr = rollDieInternal(session, action.die_id ?? "", actorSeat, tracker);
      const firedRollRule = (session.rules_fired_this_turn ??= {});
      firedRollRule._player_rolls = true;
      const rCtx: RuleEventContext = {
        ...ev,
        event_type: "dice_roll",
        actor_seat_id: actorSeat?.seat_id ?? ev.actor_seat_id,
        die_id: rr.roll.die_id,
        face_id: rr.roll.face_id,
        dice_value: rr.roll.value,
        dice_tags: [...rr.roll.tags],
      };
      if (rr.effects.length > 0) {
        runActionList(session, rr.effects, rCtx, tracker);
      }
      dispatchEventSync(session, rCtx, tracker);
      return;
    }

    case "add_stop_tag": {
      if (!action.tag || !SAFE_TAG_RE.test(action.tag)) return;
      for (const stopId of matchStopsForAction(session, action, ev)) {
        const tags = (session.stop_tags[stopId] ??= []);
        if (!tags.includes(action.tag) && tags.length < 16) {
          tags.push(action.tag);
        }
      }
      return;
    }

    case "remove_stop_tag": {
      if (!action.tag) return;
      for (const stopId of matchStopsForAction(session, action, ev)) {
        const tags = session.stop_tags[stopId];
        if (!tags) continue;
        const idx = tags.indexOf(action.tag);
        if (idx >= 0) tags.splice(idx, 1);
      }
      return;
    }

    case "add_score": {
      if (typeof action.delta !== "number" || !Number.isFinite(action.delta)) return;
      const safeDelta = Math.max(-1_000_000, Math.min(1_000_000, Math.trunc(action.delta)));
      const seatIds = resolveSeatIds(session, action.seat ?? "$actor", ev);
      for (const sid of seatIds) {
        const seat = getSeatById(session, sid);
        if (!seat) continue;
        seat.score += safeDelta;
        appendPublicLog(session, {
          type: "score_change",
          seat_id: seat.seat_id,
          data: { delta: safeDelta, score: seat.score },
        });
        dispatchEventSync(
          session,
          { ...ev, event_type: "score_change", actor_seat_id: seat.seat_id },
          tracker,
        );
      }
      return;
    }

    case "set_var": {
      const k = (action.key ?? action.var ?? "").trim();
      if (!k || !SAFE_ID_RE.test(k) || action.value === undefined) return;
      if (typeof action.value === "number" && !Number.isFinite(action.value)) return;
      if (!(k in session.vars) && Object.keys(session.vars).length >= MAX_VARS) {
        throw new TabletopEngineError("too_many_vars");
      }
      session.vars[k] = action.value;
      dispatchEventSync(
        session,
        { ...ev, event_type: "var_change", actor_seat_id: ev.actor_seat_id, var_name: k },
        tracker,
      );
      return;
    }

    case "add_var": {
      const k = (action.key ?? action.var ?? "").trim();
      if (!k || !SAFE_ID_RE.test(k) || typeof action.delta !== "number" || !Number.isFinite(action.delta)) return;
      if (!(k in session.vars) && Object.keys(session.vars).length >= MAX_VARS) {
        throw new TabletopEngineError("too_many_vars");
      }
      const cur = typeof session.vars[k] === "number" && Number.isFinite(session.vars[k] as number) ? (session.vars[k] as number) : 0;
      const nv = cur + action.delta;
      if (!Number.isFinite(nv)) return;
      session.vars[k] = Math.abs(nv - Math.round(nv)) < 1e-6 ? Math.round(nv) : nv;
      dispatchEventSync(
        session,
        { ...ev, event_type: "var_change", actor_seat_id: ev.actor_seat_id, var_name: k },
        tracker,
      );
      return;
    }

    case "set_dice_mod": {
      const dieId = (action.die_id ?? "").trim();
      const faceId = (action.face_id ?? "").trim();
      const faceTag = (action.face_tag ?? "").trim();
      if (!dieId && !faceId && !faceTag && !action.mod_id) return;

      if (action.clear) {
        const modId = action.mod_id ?? `${dieId}:${faceId}`;
        const existingIdx = session.dice_mods.findIndex((m) => m.mod_id === modId);
        if (existingIdx >= 0) {
          session.dice_mods.splice(existingIdx, 1);
        } else {
          session.dice_mods = session.dice_mods.filter((m) => !(m.die_id === dieId && m.face_id === faceId));
        }
        return;
      }

      const delta = typeof action.delta === "number" && Number.isFinite(action.delta) ? action.delta : 0;
      if (action.mod_id) {
        const existingIdx = session.dice_mods.findIndex((m) => m.mod_id === action.mod_id);
        const nextMod: TabletopDiceMod = {
          mod_id: action.mod_id,
          die_id: dieId,
          face_id: faceId,
          ...(faceTag ? { face_tag: faceTag } : {}),
          delta,
          ...(action.expires ? { expires: action.expires } : {}),
          ...(action.source ? { source: action.source } : {}),
          remaining_turns: action.duration_turns ?? null,
        };
        if (existingIdx >= 0) {
          session.dice_mods[existingIdx] = nextMod;
        } else if (session.dice_mods.length < 64) {
          session.dice_mods.push(nextMod);
        }
        return;
      }

      if (session.dice_mods.length < 64) {
        session.dice_mods.push({
          mod_id: allocUid(session, "dm"),
          die_id: dieId,
          face_id: faceId,
          ...(faceTag ? { face_tag: faceTag } : {}),
          delta,
          expires: action.expires ?? (action.duration_turns ? "match" : "roll"),
          source: action.source ?? "rule",
          remaining_turns: action.duration_turns ?? null,
        });
      }
      return;
    }

    case "next_turn": {
      advanceTurnInternal(session, tracker, true, !session.game.is_godot_format);
      return;
    }

    case "skip_next_turn": {
      const seatIds = resolveSeatIds(session, action.seat ?? "$next", ev);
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
      const seatIds = resolveSeatIds(session, action.seat ?? "$actor", ev);
      for (const sid of seatIds) {
        const seat = getSeatById(session, sid);
        if (seat) {
          appendPrivateNotice(session, seat, action.text, action.code);
        }
      }
      return;
    }

    case "declare_winner": {
      const wRef = action.seat ?? "$actor";
      if (wRef === "draw") {
        session.status = "ended";
        session.winner_seat_id = null;
        session.winner_seat_key = "draw";
        session.winner_fp = "";
      } else {
        const seatIds = resolveSeatIds(session, wRef, ev);
        const winnerSeat = seatIds[0] !== undefined ? getSeatById(session, seatIds[0]) : undefined;
        session.status = "ended";
        session.winner_seat_id = winnerSeat?.seat_id ?? null;
        session.winner_seat_key = winnerSeat ? seatKeyOf(winnerSeat) : "";
        session.winner_fp = winnerSeat?.fp_id ?? "";
      }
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

// ============================================================================
// Public Session Mutation APIs (Start / ApplyAction / ApplyWorldEvent)
// ============================================================================

export interface TabletopMutationOptions {
  rngFloats?: readonly number[];
  rngSeed?: number;
  initialRev?: number;
  resetWorldToDefault?: boolean;
  nowMs?: number;
}

export type TabletopStartResult =
  | { ok: true; rev: number; state_rev: number }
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

  if (opts?.rngSeed !== undefined) {
    let seedU32 = (opts.rngSeed !== 0 ? opts.rngSeed : 20260501) >>> 0;
    if (seedU32 === 0) seedU32 = 0x9e3779b9;
    session.rng_state = seedU32;
    session.injected_rng = [];
  }
  const rng = createTabletopRng(opts?.rngFloats, session);

  try {
    session.status = "playing";
    session.round = 1;
    session.turn_number = 1;
    session.phase = session.game.initial_phase;
    session.turn_seat_idx = 0;
    session.winner_seat_id = null;
    session.winner_seat_key = "";
    session.winner_fp = "";
    session.win_reason = "";
    session.next_uid_seq = 1;
    session.pieces = [];
    session.decks = {};
    session.table_cards = [];
    session.dice_mods = [];
    session.last_dice = null;
    session.last_answer = null;
    session.rules_fired_this_turn = {};
    session.vars = { ...session.game.initial_vars };
    session.public_log = [];
    session.action_cache = [];
    if (opts?.resetWorldToDefault) {
      session.world = { ...DEFAULT_GODOT_WORLD_SNAPSHOT };
    }
    session.stop_tags = {};
    for (const s of session.game.stops) {
      session.stop_tags[s.id] = [...s.tags];
    }
    for (let si = 0; si < session.seats.length; si++) {
      const seat = session.seats[si]!;
      const skey = seatKeyOf(seat);
      const ss = session.game.starting_scores;
      let startScore = 0;
      if (ss) {
        if (skey in ss) startScore = ss[skey]!;
        else if (String(si) in ss) startScore = ss[String(si)]!;
        else if ("default" in ss) startScore = ss.default!;
      }
      seat.score = startScore;
      seat.hand = [];
      seat.private_notices = [];
      seat.skip_next_turn = false;
    }

    // Spawn initial pieces
    for (const initPiece of session.game.initial_pieces) {
      const tpl = getPieceTemplate(session, initPiece.template_id);
      if (!tpl) continue;
      const stopDef = initPiece.stop_id ? getStopDef(session, initPiece.stop_id) : undefined;
      if (initPiece.owner_slot !== undefined) {
        if (initPiece.owner_slot < 0 || initPiece.owner_slot >= session.seats.length) {
          continue;
        }
        if (session.pieces.length >= MAX_INSTANCES) {
          throw new TabletopEngineError("instance_limit_reached");
        }
        const ownerSeat = session.seats[initPiece.owner_slot]!;
        const pid = initPiece.id ?? allocUid(session, "p");
        session.pieces.push({
          id: pid,
          uid: pid,
          template_id: tpl.id,
          name: tpl.name ?? tpl.label,
          sketch_id: tpl.sketch_id ?? "",
          color_hex: tpl.color_hex ?? "#E6CA8A",
          icon: tpl.icon ?? "piece",
          owner_seat_id: ownerSeat.seat_id,
          owner_seat: seatKeyOf(ownerSeat),
          stop_id: initPiece.stop_id,
          x: stopDef?.x ?? 0,
          y: stopDef?.y ?? 0,
          z: stopDef?.z ?? 0,
          attrs: { ...tpl.attrs, ...(initPiece.attrs ?? {}) },
          cooldowns: {},
        });
      } else if (initPiece.owner_seat === "each_player") {
        for (const seat of session.seats) {
          if (session.pieces.length >= MAX_INSTANCES) {
            throw new TabletopEngineError("instance_limit_reached");
          }
          const pid = initPiece.id ? `${initPiece.id}_s${seat.seat_id}` : allocUid(session, "p");
          session.pieces.push({
            id: pid,
            uid: pid,
            template_id: tpl.id,
            name: tpl.name ?? tpl.label,
            sketch_id: tpl.sketch_id ?? "",
            color_hex: tpl.color_hex ?? "#E6CA8A",
            icon: tpl.icon ?? "piece",
            owner_seat_id: seat.seat_id,
            owner_seat: seatKeyOf(seat),
            stop_id: initPiece.stop_id,
            x: stopDef?.x ?? 0,
            y: stopDef?.y ?? 0,
            z: stopDef?.z ?? 0,
            attrs: { ...tpl.attrs, ...(initPiece.attrs ?? {}) },
            cooldowns: {},
          });
        }
      } else {
        if (session.pieces.length >= MAX_INSTANCES) {
          throw new TabletopEngineError("instance_limit_reached");
        }
        const ownerSeat =
          typeof initPiece.owner_seat === "number" ? getSeatById(session, initPiece.owner_seat) : undefined;
        const pid = initPiece.id ?? allocUid(session, "p");
        session.pieces.push({
          id: pid,
          uid: pid,
          template_id: tpl.id,
          name: tpl.name ?? tpl.label,
          sketch_id: tpl.sketch_id ?? "",
          color_hex: tpl.color_hex ?? "#E6CA8A",
          icon: tpl.icon ?? "piece",
          owner_seat_id: ownerSeat?.seat_id ?? null,
          owner_seat: ownerSeat ? seatKeyOf(ownerSeat) : "",
          stop_id: initPiece.stop_id,
          x: stopDef?.x ?? 0,
          y: stopDef?.y ?? 0,
          z: stopDef?.z ?? 0,
          attrs: { ...tpl.attrs, ...(initPiece.attrs ?? {}) },
          cooldowns: {},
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
      if (initDeck.shuffle && cards.length > 1) {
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
      rng,
      nowMs,
    };

    // Deal initial private hands (strictly private, silent initial deal)
    if (session.game.initial_hand_size > 0 && session.decks[session.game.initial_hand_deck_id]) {
      for (const seat of session.seats) {
        drawCardsToSeat(
          session,
          seat,
          session.game.initial_hand_deck_id,
          session.game.initial_hand_size,
          tracker,
          false,
          true,
        );
      }
    }

    if (opts?.initialRev !== undefined) {
      session.rev = opts.initialRev;
    } else {
      session.rev += 1;
    }
    session.updated_ms = nowMs;

    appendPublicLog(session, {
      type: "game_start",
      seat_id: getCurrentTurnSeat(session)?.seat_id ?? null,
    });

    if (session.play_mode === "rules") {
      const firstSeat = getCurrentTurnSeat(session);
      dispatchEventSync(
        session,
        { event_type: "game_start", actor_seat_id: firstSeat?.seat_id ?? null },
        tracker,
      );
      if (firstSeat && !isSessionEnded(session)) {
        dispatchEventSync(
          session,
          { event_type: "turn_start", actor_seat_id: firstSeat.seat_id },
          tracker,
        );
      }
      checkWinRules(session, { event_type: "turn_start", actor_seat_id: firstSeat?.seat_id ?? null });
    }

    return { ok: true, rev: session.rev, state_rev: session.rev };
  } catch (err) {
    Object.assign(session, snapshot);
    const code = err instanceof TabletopEngineError ? err.code : "start_failed";
    return { ok: false, error: code };
  }
}

export interface TabletopActionInput {
  op: string;
  req_id?: string;
  expected_rev?: number;
  control_gen?: number;
  piece_id?: string;
  piece_uid?: string;
  template_id?: string;
  to_stop_id?: string;
  to_stop?: string;
  stop_id?: string;
  skill_id?: string;
  target_id?: string;
  target_piece_id?: string;
  target_stop_id?: string;
  target_seat_id?: number;
  target_seat?: string | number;
  card_uid?: string;
  deck_id?: string;
  count?: number;
  die_id?: string;
  answer?: string;
  text?: string;
  reveal?: boolean;
  face_up?: boolean;
  include_discard?: boolean;
  tag?: string;
  attr?: string;
  var?: string;
  key?: string;
  value?: PrimitiveValue;
  delta?: number;
  seat_id?: number | string;
  owner_seat_id?: number | null;
  owner_seat?: string | number;
  x?: number;
  y?: number;
  z?: number;
  attrs?: Record<string, PrimitiveValue>;
  attrs_override?: Record<string, PrimitiveValue>;
}

export type TabletopActionResult =
  | {
      ok: true;
      rev: number;
      state_rev: number;
      replayed: boolean;
      idempotent_replay: boolean;
      ended: boolean;
      winner: string;
      win_reason: string;
      steps?: number;
      result_summary?: Record<string, PrimitiveValue>;
    }
  | {
      ok: false;
      error: string;
      rev: number;
      state_rev: number;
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
  actorFpOrSeat: string,
  input: TabletopActionInput,
  opts?: TabletopMutationOptions,
): TabletopActionResult {
  const reqId = typeof input.req_id === "string" ? input.req_id.trim() : "";
  if (input.req_id !== undefined && (!reqId || !SAFE_ID_RE.test(reqId))) {
    return { ok: false, error: "invalid_req_id", rev: session.rev, state_rev: session.rev };
  }
  if (
    input.expected_rev !== undefined &&
    (typeof input.expected_rev !== "number" || !Number.isInteger(input.expected_rev) || input.expected_rev < 0)
  ) {
    return { ok: false, error: "invalid_expected_rev", rev: session.rev, state_rev: session.rev };
  }
  if (typeof input.op !== "string" || input.op.length === 0) {
    return { ok: false, error: "invalid_op", rev: session.rev, state_rev: session.rev };
  }

  // Resolve actor seat by fp_id OR seat_key ("seat_0")
  const actorSeat = resolveSeatBySelector(session, actorFpOrSeat || input.seat_id);

  // 1. Idempotency cache check BEFORE expected_rev & control_gen so network retries succeed cleanly
  const cacheActorKey = actorSeat ? actorSeat.fp_id : actorFpOrSeat;
  const cacheKey = reqId ? `${cacheActorKey}:${reqId}` : "";
  if (cacheKey) {
    const cached = session.action_cache.find((e) => e.cache_key === cacheKey);
    if (cached) {
      return {
        ok: true,
        rev: cached.rev,
        state_rev: cached.rev,
        replayed: true,
        idempotent_replay: true,
        ended: cached.ended ?? isSessionEnded(session),
        winner: cached.winner ?? (session.winner_seat_key || ""),
        win_reason: cached.win_reason ?? session.win_reason,
        ...(cached.steps !== undefined ? { steps: cached.steps } : {}),
        ...(cached.result_summary ? { result_summary: { ...cached.result_summary } } : {}),
      };
    }
  }

  // 2. Seat membership check
  if (!actorSeat) {
    return { ok: false, error: "not_seated", rev: session.rev, state_rev: session.rev };
  }

  // 3. Optimistic concurrency check (matches Godot error code `rev_conflict`)
  if (input.expected_rev !== undefined && input.expected_rev !== session.rev) {
    return { ok: false, error: "rev_conflict", rev: session.rev, state_rev: session.rev };
  }

  // 4. Optional control_gen preemption check (matches Godot error code `preempted_by_player`)
  if (input.control_gen !== undefined) {
    if (
      typeof input.control_gen !== "number" ||
      !Number.isInteger(input.control_gen) ||
      input.control_gen < 0 ||
      input.control_gen > 1_000_000
    ) {
      return { ok: false, error: "invalid_control_gen", rev: session.rev, state_rev: session.rev };
    }
    if (input.control_gen < actorSeat.last_control_gen) {
      return { ok: false, error: "preempted_by_player", rev: session.rev, state_rev: session.rev };
    }
  }

  // 5. Game status & mode op validation
  if (session.status !== "playing") {
    return {
      ok: false,
      error: session.status === "ended" ? "match_ended" : "game_not_started",
      rev: session.rev,
      state_rev: session.rev,
    };
  }

  if (session.play_mode === "rules" && !RULES_MODE_OP_SET.has(input.op)) {
    return { ok: false, error: "op_not_allowed_in_rules_mode", rev: session.rev, state_rev: session.rev };
  }
  if (session.play_mode === "free" && !FREE_MODE_OP_SET.has(input.op)) {
    return { ok: false, error: "op_not_allowed_in_free_mode", rev: session.rev, state_rev: session.rev };
  }

  // 6. Atomic snapshot before any mutation (covers state, rng_state, injected_rng!)
  const snapshot = structuredClone(session);
  const nowMs = opts?.nowMs ?? Date.now();
  const rng = createTabletopRng(opts?.rngFloats, session);
  const tracker: ExecTracker = {
    steps: 0,
    rng,
    nowMs,
  };

  try {
    consumeStep(tracker);
    const liveActor = getSeatById(session, actorSeat.seat_id)!;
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
          const pieceId = (input.piece_uid ?? input.piece_id ?? "").trim();
          const toStopId = (input.to_stop ?? input.to_stop_id ?? "").trim();
          if (!pieceId || !toStopId) {
            throw new TabletopEngineError("invalid_params");
          }
          const piece = session.pieces.find((p) => p.id === pieceId);
          if (!piece) throw new TabletopEngineError("unknown_piece");
          if (piece.owner_seat_id !== null && piece.owner_seat_id !== liveActor.seat_id) {
            throw new TabletopEngineError("not_piece_owner");
          }
          const destStop = getStopDef(session, toStopId);
          if (!destStop) throw new TabletopEngineError("unknown_stop");
          const fromStop = piece.stop_id;
          const fromDef = fromStop ? getStopDef(session, fromStop) : undefined;
          if (
            !session.game.allow_free_stop_move &&
            fromDef &&
            (session.game.is_godot_format || fromDef.next.length > 0) &&
            !fromDef.next.includes(destStop.id)
          ) {
            throw new TabletopEngineError("stop_not_adjacent");
          }

          // Check terrain_defs: blocked, move_cost, on_enter_effects (Godot parity!)
          let moveCost = 1;
          const enterEffects: TabletopRuleAction[] = [];
          const terrainDefs = session.game.terrain_defs;
          if (terrainDefs) {
            for (const tag of session.stop_tags[destStop.id] ?? []) {
              const td = terrainDefs[tag];
              if (!td) continue;
              if (td.blocked) {
                throw new TabletopEngineError("terrain_blocked");
              }
              if (td.move_cost !== undefined) {
                moveCost = Math.max(moveCost, td.move_cost);
              }
              if (td.on_enter_effects && td.on_enter_effects.length > 0) {
                enterEffects.push(...td.on_enter_effects);
              }
            }
          }

          // Stamina check & deduction if piece tracks stamina
          if (typeof piece.attrs.stamina === "number") {
            if (piece.attrs.stamina < moveCost) {
              throw new TabletopEngineError("insufficient_stamina");
            }
            piece.attrs.stamina -= moveCost;
          }

          piece.stop_id = destStop.id;
          piece.x = destStop.x;
          piece.y = destStop.y;
          piece.z = destStop.z;
          resultSummary.piece_id = piece.id;
          resultSummary.piece_uid = piece.id;
          resultSummary.to_stop_id = destStop.id;
          appendPublicLog(session, {
            type: "piece_move",
            seat_id: liveActor.seat_id,
            data: { piece_id: piece.id, from: fromStop, to: destStop.id },
          });

          const moveCtx: RuleEventContext = {
            event_type: "piece_move",
            actor_seat_id: liveActor.seat_id,
            piece_id: piece.id,
            from_stop_id: fromStop,
            to_stop_id: destStop.id,
            stop_id: destStop.id,
          };

          if (fromStop) {
            dispatchEventSync(
              session,
              {
                event_type: "stop_leave",
                actor_seat_id: liveActor.seat_id,
                piece_id: piece.id,
                stop_id: fromStop,
                from_stop_id: fromStop,
                to_stop_id: destStop.id,
              },
              tracker,
            );
          }
          dispatchEventSync(session, moveCtx, tracker);
          if (enterEffects.length > 0) {
            runActionList(session, enterEffects, moveCtx, tracker);
          }
          dispatchEventSync(
            session,
            { ...moveCtx, event_type: "stop_enter" },
            tracker,
          );
          checkWinRules(session, moveCtx);
          break;
        }

        case "use_skill": {
          if (!isMyTurn) throw new TabletopEngineError("not_your_turn");
          const pieceId = (input.piece_uid ?? input.piece_id ?? "").trim();
          const skillId = (input.skill_id ?? "").trim();
          const rawTargetId = (input.target_id ?? input.target_piece_id ?? input.target_stop_id ?? "").trim();
          if (!pieceId || !skillId) {
            throw new TabletopEngineError("invalid_params");
          }
          const piece = session.pieces.find((p) => p.id === pieceId);
          if (!piece) throw new TabletopEngineError("unknown_piece");
          if (piece.owner_seat_id !== null && piece.owner_seat_id !== liveActor.seat_id) {
            throw new TabletopEngineError("not_piece_owner");
          }
          const tpl = getPieceTemplate(session, piece.template_id);
          const skill = tpl?.skills.find((s) => s.id === skillId);
          if (!skill) throw new TabletopEngineError("unknown_skill");
          if ((skill.trigger ?? "active") !== "active") {
            throw new TabletopEngineError("skill_not_active");
          }
          const cooldowns = (piece.cooldowns ??= {});
          if ((cooldowns[skill.id] ?? 0) > 0) {
            throw new TabletopEngineError("skill_on_cooldown");
          }

          const skillCtx: RuleEventContext = {
            event_type: "piece_skill",
            actor_seat_id: liveActor.seat_id,
            piece_id: piece.id,
            skill_id: skill.id,
            target_id: rawTargetId || undefined,
            target_piece_id: input.target_piece_id,
            stop_id: input.target_stop_id ?? piece.stop_id,
            target_seat_id: input.target_seat_id ?? null,
          };

          if (!evaluateConditionList(session, skill.cond, skillCtx)) {
            throw new TabletopEngineError("skill_condition_not_met");
          }

          // Pay cost: Godot dict `skill.cost` OR legacy `cost_attr` / `cost_amount`
          if (skill.cost && Object.keys(skill.cost).length > 0) {
            payCost(session, skill.cost, liveActor, piece);
          } else if (skill.cost_attr && skill.cost_amount && skill.cost_amount > 0) {
            const curVal = piece.attrs[skill.cost_attr];
            if (typeof curVal !== "number" || curVal < skill.cost_amount) {
              throw new TabletopEngineError("insufficient_skill_cost");
            }
            piece.attrs[skill.cost_attr] = curVal - skill.cost_amount;
          }

          if (skill.cooldown && skill.cooldown > 0) {
            cooldowns[skill.id] = skill.cooldown;
          }

          resultSummary.piece_id = piece.id;
          resultSummary.piece_uid = piece.id;
          resultSummary.skill_id = skill.id;
          appendPublicLog(session, {
            type: "piece_skill",
            seat_id: liveActor.seat_id,
            data: { piece_id: piece.id, skill_id: skill.id },
          });

          if (skill.effects && skill.effects.length > 0) {
            runActionList(session, skill.effects, skillCtx, tracker);
          }
          dispatchEventSync(session, skillCtx, tracker);
          checkWinRules(session, skillCtx);
          break;
        }

        case "play_card": {
          if (!isMyTurn) throw new TabletopEngineError("not_your_turn");
          const hasWinRules = (session.game.win_rules?.length ?? 0) > 0;
          const firedTurnCards = (session.rules_fired_this_turn ??= {});
          const cardPlaysDone = typeof firedTurnCards._card_plays === "number" ? firedTurnCards._card_plays : 0;
          const turnNum = session.turn_number ?? Math.max(1, session.round);
          const cardCap = hasWinRules && turnNum === 1 && Boolean(firedTurnCards._free_rolled) ? 1 : 2;
          if (hasWinRules && cardPlaysDone >= cardCap) {
            throw new TabletopEngineError("card_play_limit_reached");
          }
          if (typeof input.card_uid !== "string" || !input.card_uid.trim()) {
            throw new TabletopEngineError("invalid_params");
          }
          const cardUid = input.card_uid.trim();
          const cardIdx = liveActor.hand.findIndex((c) => c.card_uid === cardUid);
          if (cardIdx < 0) {
            // Identical error whether nonexistent or held by another player -> zero side-channel!
            throw new TabletopEngineError("card_not_in_hand");
          }
          const card = liveActor.hand[cardIdx]!;
          const tpl = getCardTemplate(session, card.template_id);
          const rawTarget =
            input.target_id !== undefined
              ? String(input.target_id).trim()
              : input.target_stop_id !== undefined
                ? input.target_stop_id.trim()
                : input.target_piece_id !== undefined
                  ? input.target_piece_id.trim()
                  : input.target_seat_id !== undefined
                    ? String(input.target_seat_id)
                    : "";

          const validatedTarget = validateCardTarget(session, liveActor, tpl?.target_kind, rawTarget);
          if (
            tpl?.target_kind === "player" &&
            validatedTarget.targetSeatId === liveActor.seat_id &&
            session.seats.length > 1 &&
            (tpl.effects ?? []).some((ef) => ef.op === "discard_card" && (ef.seat ?? "$target") === "$target")
          ) {
            throw new TabletopEngineError("cannot_target_self");
          }
          const actorPiece = findFirstPieceForSeat(session, liveActor.seat_id);

          const cardCtx: RuleEventContext = {
            event_type: "card_play",
            actor_seat_id: liveActor.seat_id,
            target_id: validatedTarget.resolvedTarget || undefined,
            target_seat_id: validatedTarget.targetSeatId ?? input.target_seat_id ?? null,
            target_piece_id: validatedTarget.targetPieceId ?? input.target_piece_id,
            stop_id: validatedTarget.targetStopId ?? (input.target_stop_id || undefined),
            piece_id: actorPiece?.id,
            card_uid: card.card_uid,
            card_template_id: card.template_id,
            card_tags: tpl ? [...tpl.tags] : [],
          };

          if (tpl?.cond && !evaluateConditionList(session, tpl.cond, cardCtx)) {
            throw new TabletopEngineError("card_condition_not_met");
          }
          if (tpl?.cost) {
            payCost(session, tpl.cost, liveActor, actorPiece);
          }

          // Commit removal from hand
          liveActor.hand.splice(cardIdx, 1);
          if (hasWinRules) {
            (firedTurnCards as Record<string, unknown>)._card_plays = cardPlaysDone + 1;
          }
          const revealed = input.face_up !== undefined ? input.face_up : input.reveal !== false;
          card.revealed = revealed;
          card.owner_seat_id = liveActor.seat_id;
          card.stop_id = validatedTarget.targetStopId ?? (typeof input.target_stop_id === "string" ? input.target_stop_id : "");
          card.played_by = seatKeyOf(liveActor);
          card.target_kind = tpl?.target_kind ?? "none";
          card.target_id = validatedTarget.resolvedTarget;

          if (session.game.is_godot_format && revealed) {
            // The bounded log owns play history. Only live cards belong on the table.
            const dkId = input.deck_id ?? defaultDeckId(session);
            const deck = session.decks[dkId] ?? Object.values(session.decks)[0];
            if (!deck) throw new TabletopEngineError("unknown_deck");
            card.owner_seat_id = null;
            deck.discard_pile.push(card);
          } else if (session.game.play_to_discard && revealed) {
            const dkId = input.deck_id ?? session.game.initial_hand_deck_id;
            const deck = session.decks[dkId] ?? Object.values(session.decks)[0];
            if (deck) {
              deck.discard_pile.push(card);
            } else {
              session.table_cards.push(card);
            }
          } else {
            session.table_cards.push(card);
          }

          resultSummary.card_uid = card.card_uid;
          resultSummary.revealed = revealed;
          appendPublicLog(session, {
            type: "card_play",
            seat_id: liveActor.seat_id,
            text: revealed
              ? `${liveActor.name} 打出了《${tpl?.label ?? card.template_id}》`
              : `${liveActor.name} 暗扣了一张牌到桌面`,
            data: revealed
              ? { template_id: card.template_id, label: tpl?.label ?? card.template_id }
              : { face_down: true },
          });

          if (tpl?.effects && tpl.effects.length > 0) {
            runActionList(session, tpl.effects, cardCtx, tracker);
          }
          dispatchEventSync(session, cardCtx, tracker);
          checkWinRules(session, cardCtx);
          break;
        }

        case "draw_card": {
          if (!isMyTurn) throw new TabletopEngineError("not_your_turn");
          if (liveActor.hand.length >= 10) throw new TabletopEngineError("hand_limit_reached");
          const hasWinRulesD = (session.game.win_rules?.length ?? 0) > 0;
          const firedTurnDraws = (session.rules_fired_this_turn ??= {});
          const drawsDone = typeof firedTurnDraws._draws === "number" ? firedTurnDraws._draws : 0;
          if (hasWinRulesD && drawsDone >= 2) throw new TabletopEngineError("draw_limit_reached");
          const deckId = input.deck_id ?? "";
          const count =
            typeof input.count === "number" && Number.isInteger(input.count)
              ? Math.max(1, Math.min(5, input.count))
              : 1;
          const allowedCount = Math.min(count, 10 - liveActor.hand.length);
          const { drawn, lastCardUid, resolvedDeckId } = drawCardsToSeat(
            session,
            liveActor,
            deckId,
            allowedCount,
            tracker,
            true,
          );
          if (hasWinRulesD && drawn > 0) {
            firedTurnDraws._draws = drawsDone + 1;
          }
          resultSummary.drawn = drawn;
          resultSummary.deck_id = resolvedDeckId;
          if (lastCardUid) resultSummary.drawn_card_uid = lastCardUid;
          const drawCtx: RuleEventContext = {
            event_type: "card_draw",
            actor_seat_id: liveActor.seat_id,
            card_uid: lastCardUid || undefined,
          };
          dispatchEventSync(session, drawCtx, tracker);
          checkWinRules(session, drawCtx);
          break;
        }

        case "roll_dice": {
          if (!isMyTurn) throw new TabletopEngineError("not_your_turn");
          const firedTurn = (session.rules_fired_this_turn ??= {});
          if (firedTurn._player_rolls) throw new TabletopEngineError("already_rolled_this_turn");
          const rr = rollDieInternal(session, input.die_id ?? "", liveActor, tracker);
          firedTurn._player_rolls = true;
          firedTurn._free_rolled = true;
          resultSummary.die_id = rr.roll.die_id;
          resultSummary.face_id = rr.roll.face_id;
          resultSummary.value = rr.roll.value;
          const actorPiece = findFirstPieceForSeat(session, liveActor.seat_id);
          const rollCtx: RuleEventContext = {
            event_type: "dice_roll",
            actor_seat_id: liveActor.seat_id,
            piece_id: actorPiece?.id,
            die_id: rr.roll.die_id,
            face_id: rr.roll.face_id,
            dice_value: rr.roll.value,
            dice_tags: [...rr.roll.tags],
          };
          if (rr.effects.length > 0) {
            runActionList(session, rr.effects, rollCtx, tracker);
          }
          dispatchEventSync(session, rollCtx, tracker);
          checkWinRules(session, rollCtx);
          break;
        }

        case "submit_answer": {
          if (!session.game.allow_submit_answer) {
            throw new TabletopEngineError("answer_not_allowed");
          }
          if (session.game.turn_strict_answer && !isMyTurn) {
            throw new TabletopEngineError("not_your_turn");
          }
          const rawAnswer = input.text ?? input.answer ?? "";
          const cleanAnswer = sanitizeText(rawAnswer, 160);
          if (cleanAnswer.length === 0) {
            throw new TabletopEngineError("invalid_answer_text");
          }
          if (containsForbiddenWord(cleanAnswer)) {
            throw new TabletopEngineError("forbidden_word");
          }
          session.last_answer = { seat_id: seatKeyOf(liveActor), text: cleanAnswer };
          resultSummary.submitted = true;
          appendPublicLog(session, {
            type: "table_answer_submitted",
            seat_id: liveActor.seat_id,
          });
          const ansCtx: RuleEventContext = {
            event_type: "table_answer_submitted",
            actor_seat_id: liveActor.seat_id,
            piece_id: findFirstPieceForSeat(session, liveActor.seat_id)?.id,
            answer: cleanAnswer,
          };
          dispatchEventSync(session, ansCtx, tracker);
          checkWinRules(session, ansCtx);
          break;
        }

        case "end_turn": {
          if (!isMyTurn) throw new TabletopEngineError("not_your_turn");
          dispatchEventSync(
            session,
            { event_type: "turn_end", actor_seat_id: liveActor.seat_id },
            tracker,
          );
          if (!isSessionEnded(session)) {
            advanceTurnInternal(session, tracker, true, false);
            const cur = getCurrentTurnSeat(session);
            checkWinRules(session, { event_type: "turn_start", actor_seat_id: cur?.seat_id ?? null });
          }
          resultSummary.next_turn_seat_id = getCurrentTurnSeat(session)?.seat_id ?? 0;
          break;
        }
      }
    } else {
      // Free mode (sandbox tabletop manipulation; zero rule cascade, strict seat privacy!)
      switch (input.op as FreeModeOp) {
        case "free_move_piece": {
          const pieceId = (input.piece_uid ?? input.piece_id ?? "").trim();
          const toStopId = (input.to_stop ?? input.to_stop_id ?? "").trim();
          if (!pieceId) throw new TabletopEngineError("invalid_params");
          const piece = session.pieces.find((p) => p.id === pieceId);
          if (!piece) throw new TabletopEngineError("unknown_piece");
          if (toStopId !== "") {
            const destStop = getStopDef(session, toStopId);
            if (!destStop) throw new TabletopEngineError("unknown_stop");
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
          resultSummary.piece_uid = piece.id;
          resultSummary.stop_id = piece.stop_id;
          break;
        }

        case "free_spawn_piece": {
          if (session.pieces.length >= MAX_INSTANCES) {
            throw new TabletopEngineError("instance_limit_reached");
          }
          if (typeof input.template_id !== "string") throw new TabletopEngineError("invalid_params");
          const tpl = getPieceTemplate(session, input.template_id);
          if (!tpl) throw new TabletopEngineError("unknown_piece_template");
          const stopId = typeof input.stop_id === "string" ? input.stop_id : "";
          const stopDef = stopId ? getStopDef(session, stopId) : undefined;
          if (stopId && !stopDef) throw new TabletopEngineError("unknown_stop");
          let ownerSeatId: number | null = liveActor.seat_id;
          if (input.owner_seat_id === null) {
            ownerSeatId = null;
          } else if (typeof input.owner_seat_id === "number" && getSeatById(session, input.owner_seat_id)) {
            ownerSeatId = input.owner_seat_id;
          } else if (input.owner_seat !== undefined) {
            const resolvedOwner = resolveSeatBySelector(session, input.owner_seat);
            if (resolvedOwner) ownerSeatId = resolvedOwner.seat_id;
          }
          const ownerSeat = ownerSeatId !== null ? getSeatById(session, ownerSeatId) : undefined;
          const attrsRes = parsePrimitiveMap(input.attrs_override ?? input.attrs, 16);
          if (!attrsRes.ok) throw new TabletopEngineError("invalid_params");
          const pid = allocUid(session, "p");
          session.pieces.push({
            id: pid,
            uid: pid,
            template_id: tpl.id,
            name: tpl.name ?? tpl.label,
            sketch_id: tpl.sketch_id ?? "",
            color_hex: tpl.color_hex ?? "#E6CA8A",
            icon: tpl.icon ?? "piece",
            owner_seat_id: ownerSeatId,
            owner_seat: ownerSeat ? seatKeyOf(ownerSeat) : "",
            stop_id: stopId,
            x: typeof input.x === "number" && Number.isFinite(input.x) ? input.x : stopDef?.x ?? 0,
            y: typeof input.y === "number" && Number.isFinite(input.y) ? input.y : stopDef?.y ?? 0,
            z: typeof input.z === "number" && Number.isFinite(input.z) ? input.z : stopDef?.z ?? 0,
            attrs: { ...tpl.attrs, ...attrsRes.map },
            cooldowns: {},
          });
          resultSummary.piece_id = pid;
          resultSummary.piece_uid = pid;
          break;
        }

        case "free_remove_piece": {
          const pieceId = (input.piece_uid ?? input.piece_id ?? "").trim();
          if (!pieceId) throw new TabletopEngineError("invalid_params");
          const idx = session.pieces.findIndex((p) => p.id === pieceId);
          if (idx < 0) throw new TabletopEngineError("unknown_piece");
          session.pieces.splice(idx, 1);
          resultSummary.piece_id = pieceId;
          break;
        }

        case "free_set_piece_attr": {
          const pieceId = (input.piece_uid ?? input.piece_id ?? "").trim();
          if (!pieceId || typeof input.attr !== "string" || !SAFE_ID_RE.test(input.attr)) {
            throw new TabletopEngineError("invalid_params");
          }
          const piece = session.pieces.find((p) => p.id === pieceId);
          if (!piece) throw new TabletopEngineError("unknown_piece");
          const pv = parsePrimitive(input.value);
          if (pv === null) throw new TabletopEngineError("invalid_params");
          piece.attrs[input.attr] = pv;
          resultSummary.piece_id = piece.id;
          break;
        }

        case "free_draw_card": {
          const deckId = input.deck_id ?? "";
          const targetSeat =
            input.target_seat !== undefined
              ? resolveSeatBySelector(session, input.target_seat) ?? liveActor
              : liveActor;
          const count =
            typeof input.count === "number" && Number.isInteger(input.count)
              ? Math.max(1, Math.min(5, input.count))
              : 1;
          const { drawn, lastCardUid } = drawCardsToSeat(session, targetSeat, deckId, count, tracker, true);
          resultSummary.drawn = drawn;
          if (lastCardUid) resultSummary.drawn_card_uid = lastCardUid;
          break;
        }

        case "free_play_card": {
          if (typeof input.card_uid !== "string") throw new TabletopEngineError("invalid_params");
          const idx = liveActor.hand.findIndex((c) => c.card_uid === input.card_uid);
          if (idx < 0) throw new TabletopEngineError("card_not_in_hand");
          const [card] = liveActor.hand.splice(idx, 1);
          const revealed = input.face_up !== undefined ? input.face_up : input.reveal !== false;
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
              ? { template_id: card!.template_id, label: tpl?.label ?? card!.template_id }
              : { face_down: true },
          });
          break;
        }

        case "free_discard_card": {
          if (typeof input.card_uid !== "string") throw new TabletopEngineError("invalid_params");
          const deckId = input.deck_id ?? defaultDeckId(session);
          const deck = session.decks[deckId] ?? Object.values(session.decks)[0];
          if (!deck) throw new TabletopEngineError("unknown_deck");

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
          const hIdx = liveActor.hand.findIndex((c) => c.card_uid === input.card_uid);
          let card: TabletopCardInstance | undefined;
          if (hIdx >= 0) {
            card = liveActor.hand.splice(hIdx, 1)[0];
            card!.revealed = true;
            session.table_cards.push(card!);
          } else {
            const tCard = session.table_cards.find(
              (c) => c.card_uid === input.card_uid && (c.revealed || c.owner_seat_id === liveActor.seat_id),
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
            data: { template_id: card.template_id, label: tpl?.label ?? card.template_id },
          });
          resultSummary.card_uid = card.card_uid;
          break;
        }

        case "free_shuffle_deck": {
          const deckId = input.deck_id || defaultDeckId(session);
          const deck = session.decks[deckId];
          if (!deck) throw new TabletopEngineError("unknown_deck");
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
          const rr = rollDieInternal(session, input.die_id ?? "", liveActor, tracker);
          resultSummary.die_id = rr.roll.die_id;
          resultSummary.face_id = rr.roll.face_id;
          resultSummary.value = rr.roll.value;
          break;
        }

        case "free_toggle_stop_tag": {
          if (typeof input.stop_id !== "string" || typeof input.tag !== "string" || !SAFE_TAG_RE.test(input.tag)) {
            throw new TabletopEngineError("invalid_params");
          }
          if (!getStopDef(session, input.stop_id)) throw new TabletopEngineError("unknown_stop");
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
          const safeDelta = Math.max(-1_000_000, Math.min(1_000_000, Math.trunc(input.delta)));
          const targetSeat =
            input.target_seat !== undefined
              ? resolveSeatBySelector(session, input.target_seat) ?? liveActor
              : input.seat_id !== undefined
                ? resolveSeatBySelector(session, input.seat_id) ?? liveActor
                : liveActor;
          targetSeat.score += safeDelta;
          resultSummary.seat_id = targetSeat.seat_id;
          resultSummary.score = targetSeat.score;
          break;
        }

        case "free_set_var": {
          const varKey = (input.key ?? input.var ?? "").trim();
          if (!varKey || !SAFE_ID_RE.test(varKey)) {
            throw new TabletopEngineError("invalid_params");
          }
          const pv = parsePrimitive(input.value);
          if (pv === null) throw new TabletopEngineError("invalid_params");
          if (!(varKey in session.vars) && Object.keys(session.vars).length >= MAX_VARS) {
            throw new TabletopEngineError("too_many_vars");
          }
          session.vars[varKey] = pv;
          resultSummary.var = varKey;
          break;
        }

        case "free_next_turn": {
          advanceTurnInternal(session, tracker, false, false);
          resultSummary.next_turn_seat_id = getCurrentTurnSeat(session)?.seat_id ?? 0;
          break;
        }
      }
    }

    session.rev += 1;
    session.updated_ms = nowMs;
    if (session.last_dice && session.last_dice.rolled_at_rev === session.rev - 1) {
      session.last_dice.rolled_at_rev = session.rev;
    }

    const ended = isSessionEnded(session);
    const winner = session.winner_seat_key || "";

    if (cacheKey) {
      recordActionCache(session, {
        cache_key: cacheKey,
        req_id: reqId,
        actor_fp: liveActor.fp_id,
        op: input.op,
        rev: session.rev,
        ended,
        winner,
        win_reason: session.win_reason,
        steps: tracker.steps,
        ...(Object.keys(resultSummary).length > 0 ? { result_summary: resultSummary } : {}),
      });
    }

    return {
      ok: true,
      rev: session.rev,
      state_rev: session.rev,
      replayed: false,
      idempotent_replay: false,
      ended,
      winner,
      win_reason: session.win_reason,
      steps: tracker.steps,
      ...(Object.keys(resultSummary).length > 0 ? { result_summary: resultSummary } : {}),
    };
  } catch (err) {
    // Atomic rollback of ALL mutations (including rng_state and injected_rng!)
    Object.assign(session, snapshot);
    const code = err instanceof TabletopEngineError ? err.code : "action_failed";
    return { ok: false, error: code, rev: session.rev, state_rev: session.rev };
  }
}

export type TabletopWorldEventResult =
  | { ok: true; changed: boolean; rev: number; state_rev: number; ended: boolean; winner: string }
  | { ok: false; error: string; rev: number; state_rev: number };

export function applyTabletopWorldEvent(
  session: TabletopSessionState,
  evtType: TabletopWorldEvent,
  payload: Record<string, unknown>,
  opts?: TabletopMutationOptions,
): TabletopWorldEventResult {
  if (!isWhitelistedWorldEvent(evtType)) {
    return { ok: false, error: "unknown_world_event", rev: session.rev, state_rev: session.rev };
  }
  if (session.status !== "playing") {
    return {
      ok: true,
      changed: false,
      rev: session.rev,
      state_rev: session.rev,
      ended: isSessionEnded(session),
      winner: session.winner_seat_key || "",
    };
  }

  const snapshot = structuredClone(session);
  const nowMs = opts?.nowMs ?? Date.now();
  const rng = createTabletopRng(opts?.rngFloats, session);

  try {
    let worldChanged = false;
    const turnSeat = getCurrentTurnSeat(session);
    const ev: RuleEventContext = {
      event_type: evtType,
      actor_seat_id: turnSeat?.seat_id ?? null,
    };

    if (typeof payload.actor_fp === "string") {
      const seat = getSeatByFp(session, payload.actor_fp);
      if (seat) {
        ev.actor_seat_id = seat.seat_id;
      }
    }

    switch (evtType) {
      case "world_weather_changed": {
        const weather = sanitizeText(payload.weather ?? payload.value, 32).toLowerCase();
        if (weather && session.world.weather.toLowerCase() !== weather) {
          session.world.weather = weather;
          worldChanged = true;
        }
        break;
      }
      case "world_time_phase": {
        const tp = sanitizeText(payload.time_phase ?? payload.phase ?? payload.value, 32).toLowerCase();
        if (tp && session.world.time_phase.toLowerCase() !== tp) {
          session.world.time_phase = tp;
          worldChanged = true;
        }
        break;
      }
      case "world_tide_changed": {
        const tide = sanitizeText(payload.tide ?? payload.value, 32).toLowerCase();
        if (tide && session.world.tide.toLowerCase() !== tide) {
          session.world.tide = tide;
          worldChanged = true;
        }
        break;
      }
      case "world_wind_changed": {
        const rawW = payload.wind ?? payload.value;
        if (typeof rawW === "number" && Number.isFinite(rawW)) {
          const w = Math.max(0, Math.min(100, Math.round(rawW * 10) / 10));
          if (session.world.wind !== w) {
            session.world.wind = w;
            worldChanged = true;
          }
        }
        break;
      }
      case "world_actor_emote": {
        const emote = sanitizeText(payload.emote ?? payload.value, 32).toLowerCase();
        const actorFp = typeof payload.actor_fp === "string" ? payload.actor_fp : "";
        if (emote) {
          session.world.last_emote = { actor_fp: actorFp, emote, at_ms: nowMs };
          ev.emote = emote;
          worldChanged = true;
        }
        break;
      }
      case "world_actor_action": {
        const actionName = sanitizeText(payload.action ?? payload.value, 48).toLowerCase();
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
      rng,
      nowMs,
    };

    const hasListeningRule =
      session.play_mode === "rules" &&
      session.game.rules.some((r) => r.on === evtType);

    if (hasListeningRule) {
      dispatchEventSync(session, ev, tracker);
      checkWinRules(session, ev);
    }

    if (!worldChanged && tracker.steps === 0) {
      Object.assign(session, snapshot);
      return {
        ok: true,
        changed: false,
        rev: session.rev,
        state_rev: session.rev,
        ended: isSessionEnded(session),
        winner: session.winner_seat_key || "",
      };
    }

    session.rev += 1;
    session.updated_ms = nowMs;

    return {
      ok: true,
      changed: true,
      rev: session.rev,
      state_rev: session.rev,
      ended: isSessionEnded(session),
      winner: session.winner_seat_key || "",
    };
  } catch (err) {
    Object.assign(session, snapshot);
    const code = err instanceof TabletopEngineError ? err.code : "world_event_failed";
    return { ok: false, error: code, rev: session.rev, state_rev: session.rev };
  }
}

// ============================================================================
// Strict Per-Seat Privacy Projection: buildViewFor(viewerId) (Advisor Red Line #3)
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
    name: tpl?.name ?? tpl?.label ?? card.template_id,
    tags: tpl ? [...tpl.tags] : [],
    attrs: tpl ? { ...tpl.attrs } : {},
    text: tpl?.text ?? "",
    owner_seat_id: card.owner_seat_id,
    revealed: card.revealed,
    face_up: card.revealed,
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
    name: tpl?.name ?? tpl?.label ?? card.template_id,
    front_text: tpl?.front_text ?? tpl?.text ?? "",
    back_label: tpl?.back_label ?? "桌游牌",
    color_hex: tpl?.color_hex ?? "#EFE7D6",
    tags: tpl ? [...tpl.tags] : [],
    attrs: tpl ? { ...tpl.attrs } : {},
    ...(tpl?.cost ? { cost: { ...tpl.cost } } : {}),
    target_kind: tpl?.target_kind ?? "none",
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

  // Rules mode: strictly filtered to actor's own seat, turn, hand, terrain, stamina, cooldown & valid dice!
  const hints: TabletopLegalActionHint[] = [];
  const turnSeat = getCurrentTurnSeat(session);
  const isMyTurn = turnSeat?.seat_id === seat.seat_id;

  const hasAnswerRule = session.game.rules.some((r) => r.on === "table_answer_submitted");
  if ((session.game.is_godot_format ? hasAnswerRule : session.game.allow_submit_answer) && (!session.game.turn_strict_answer || isMyTurn)) {
    hints.push({ op: "submit_answer" });
  }

  if (isMyTurn) {
    const ownedPieces = session.pieces.filter(
      (p) => p.owner_seat_id === seat.seat_id || p.owner_seat_id === null,
    );
    const terrainDefs = session.game.terrain_defs;
    const movablePieceIds: string[] = [];
    const validStopTargets: string[] = [];
    for (const p of ownedPieces) {
      const fromDef = p.stop_id ? getStopDef(session, p.stop_id) : undefined;
      const candidateStops =
        !session.game.allow_free_stop_move && fromDef && fromDef.next.length > 0
          ? fromDef.next
          : session.game.stops.map((s) => s.id);
      const validDests: string[] = [];
      for (const nb of candidateStops) {
        let blocked = false;
        let cost = 1;
        if (terrainDefs) {
          for (const t of session.stop_tags[nb] ?? []) {
            const td = terrainDefs[t];
            if (!td) continue;
            if (td.blocked) {
              blocked = true;
              break;
            }
            if (td.move_cost !== undefined) cost = Math.max(cost, td.move_cost);
          }
        }
        if (blocked) continue;
        if (typeof p.attrs.stamina === "number" && p.attrs.stamina < cost) continue;
        validDests.push(nb);
        if (!validStopTargets.includes(nb)) validStopTargets.push(nb);
      }
      if (validDests.length > 0) {
        movablePieceIds.push(p.id);
      }
    }
    if (movablePieceIds.length > 0) {
      hints.push({
        op: "move_piece",
        piece_ids: movablePieceIds,
        stop_ids: validStopTargets,
        targets: validStopTargets,
      });
    }

    for (const p of ownedPieces) {
      const tpl = getPieceTemplate(session, p.template_id);
      if (!tpl) continue;
      for (const sk of tpl.skills) {
        if ((sk.trigger ?? "active") !== "active") continue;
        if ((p.cooldowns?.[sk.id] ?? 0) > 0) continue;
        let affordable = true;
        if (sk.cost && Object.keys(sk.cost).length > 0) {
          for (const [ck, need] of Object.entries(sk.cost)) {
            if (need <= 0) continue;
            if (ck === "score") {
              if (seat.score < need) affordable = false;
            } else if (ck.startsWith("var:")) {
              const cur = typeof session.vars[ck.slice(4)] === "number" ? (session.vars[ck.slice(4)] as number) : 0;
              if (cur < need) affordable = false;
            } else {
              const cur = typeof p.attrs[ck] === "number" ? (p.attrs[ck] as number) : 0;
              if (cur < need) affordable = false;
            }
          }
        } else if (sk.cost_attr && sk.cost_amount) {
          affordable = typeof p.attrs[sk.cost_attr] === "number" && (p.attrs[sk.cost_attr] as number) >= sk.cost_amount;
        }
        if (!affordable) continue;
        const sCtx: RuleEventContext = {
          event_type: "piece_skill",
          actor_seat_id: seat.seat_id,
          piece_id: p.id,
          stop_id: p.stop_id,
        };
        if (!evaluateConditionList(session, sk.cond, sCtx)) continue;
        hints.push({
          op: "use_skill",
          piece_uid: p.id,
          skill_id: sk.id,
          label: `技能：${sk.name || sk.id}`,
        });
      }
    }
    const hasWinRulesLa = (session.game.win_rules?.length ?? 0) > 0;
    const turnNumLa = session.turn_number ?? Math.max(1, session.round);
    const cardPlaysLa = typeof session.rules_fired_this_turn?._card_plays === "number" ? session.rules_fired_this_turn._card_plays : 0;
    const cardCapLa = hasWinRulesLa && turnNumLa === 1 && Boolean(session.rules_fired_this_turn?._free_rolled) ? 1 : 2;
    if (myCardUids.length > 0 && (!hasWinRulesLa || cardPlaysLa < cardCapLa)) {
      hints.push({ op: "play_card", card_uids: myCardUids });
    }
    const drawsLa = typeof session.rules_fired_this_turn?._draws === "number" ? session.rules_fired_this_turn._draws : 0;
    if (nonEmptyDeckIds.length > 0 && seat.hand.length < 10 && (!hasWinRulesLa || drawsLa < 2)) {
      hints.push({ op: "draw_card", deck_ids: nonEmptyDeckIds });
    }
    if (validDieIds.length > 0 && !session.rules_fired_this_turn?._player_rolls) {
      hints.push({ op: "roll_dice", die_ids: validDieIds });
    }
    hints.push({ op: "end_turn" });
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
  viewerFpOrSeat: string | null,
): TabletopView {
  const viewerSeat = viewerFpOrSeat ? resolveSeatBySelector(session, viewerFpOrSeat) : undefined;
  const isSpectator =
    !viewerSeat && Boolean(viewerFpOrSeat && session.spectators.some((s) => s.fp_id === viewerFpOrSeat));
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
  const deckCounts: Record<string, number> = {};
  for (const [deckId, deck] of Object.entries(session.decks)) {
    const topDiscard =
      deck.discard_pile.length > 0 ? deck.discard_pile[deck.discard_pile.length - 1] : undefined;
    decks[deckId] = {
      draw_count: deck.draw_pile.length,
      discard_count: deck.discard_pile.length,
      discard_top: topDiscard ? toPublicCardView(session, topDiscard) : null,
    };
    deckCounts[deckId] = deck.draw_pile.length;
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
  const turnSeatKey = turnSeat ? seatKeyOf(turnSeat) : "";
  const scores: Record<string, number> = {};
  for (const s of session.seats) {
    scores[seatKeyOf(s)] = s.score;
  }

  const stopsView = session.game.stops.map((s) => {
    const curTags = [...(session.stop_tags[s.id] ?? [])];
    return {
      id: s.id,
      label: s.label,
      name: s.name ?? s.label,
      x: s.x,
      y: s.y,
      z: s.z,
      pos: [s.x, s.y, s.z] as [number, number, number],
      level: s.level ?? 1,
      next: [...s.next],
      neighbours: [...s.next],
      tags: curTags,
      terrain_tags: [...curTags],
      capacity: s.capacity,
    };
  });

  const lastRoll = session.last_dice
    ? { ...session.last_dice, tags: [...session.last_dice.tags] }
    : null;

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
    game_name: session.game.name ?? session.game.title,
    manual: session.game.manual ?? "",
    play_mode: session.play_mode,
    status: session.status,
    rev: session.rev,
    state_rev: session.rev,
    round: session.round,
    turn_number: session.turn_number ?? Math.max(1, session.round),
    phase: session.phase,
    turn_seat_id: turnSeat?.seat_id ?? null,
    turn_seat: turnSeatKey,
    is_my_turn: Boolean(viewerSeat && turnSeat && viewerSeat.seat_id === turnSeat.seat_id),
    ended: isSessionEnded(session),
    winner_seat_id: session.winner_seat_id,
    winner: session.winner_seat_key || "",
    winner_fp: session.winner_fp,
    win_reason: session.win_reason,
    max_players: session.max_players,
    min_players: session.play_mode === "free" ? 1 : session.game.min_players,
    viewer_role: viewerRole,
    my_seat_id: viewerSeat?.seat_id ?? null,
    my_seat_key: viewerSeat ? seatKeyOf(viewerSeat) : "",
    seats: session.seats.map((s) => ({
      seat_id: s.seat_id,
      seat_key: seatKeyOf(s),
      fp_id: s.fp_id,
      player_id: s.fp_id,
      name: s.name,
      display_name: s.name,
      is_agent: Boolean(s.is_agent),
      connected: s.connected,
      in_grace: s.in_grace,
      control_gen: s.last_control_gen,
      score: s.score,
      hand_count: s.hand.length,
      skip_next_turn: s.skip_next_turn,
    })),
    scores,
    spectator_count: session.spectators.length,
    spectators: session.spectators.map((s) => ({ ...s })),
    stops: stopsView,
    board_stops: stopsView.map((s) => ({
      ...s,
      pos: [...s.pos] as [number, number, number],
      next: [...s.next],
      neighbours: [...s.neighbours],
      tags: [...s.tags],
      terrain_tags: [...s.terrain_tags],
    })),
    pieces: session.pieces.map((p) => {
      const ownerSeat = p.owner_seat_id !== null ? getSeatById(session, p.owner_seat_id) : undefined;
      return {
        id: p.id,
        uid: p.id,
        template_id: p.template_id,
        name: p.name ?? p.template_id,
        sketch_id: p.sketch_id ?? "",
        color_hex: p.color_hex ?? "#E6CA8A",
        icon: p.icon ?? "piece",
        owner_seat_id: p.owner_seat_id,
        owner_seat: ownerSeat ? seatKeyOf(ownerSeat) : (p.owner_seat ?? ""),
        stop_id: p.stop_id,
        x: p.x,
        y: p.y,
        z: p.z,
        attrs: { ...p.attrs },
        cooldowns: p.cooldowns ? { ...p.cooldowns } : {},
      };
    }),
    decks,
    deck_counts: deckCounts,
    table_cards: tableCards,
    dice_odds: diceOdds,
    dice: diceOdds,
    last_dice: lastRoll,
    last_roll: lastRoll,
    vars: { ...session.vars },
    world: { ...session.world },
    world_snapshot: { ...session.world },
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

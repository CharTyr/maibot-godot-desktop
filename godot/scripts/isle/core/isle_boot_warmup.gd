extends Node
## Bottom-up leaf-first GDScript compilation prewarmer for MaiValley Isle boot.
## Prewarms the 7 startup-core architecture hubs sequentially before loading IsleKernel so
## GDScriptParser avoids nested recursive AST arena spikes while keeping deferred subsystems
## (interior stage, resident gateway, desktop pet mode) off the cold/warm boot critical path.

const LEAF_POST_ORDER: Array[String] = [
	"res://scripts/isle/facilities/isle_onboarding.gd",
	"res://scripts/isle/world/isle_world_props.gd",
	"res://scripts/isle/social/isle_villagers.gd",
	"res://scripts/isle/world/isle_item_model_forge.gd",
	"res://scripts/isle/player/isle_player_controller.gd",
	"res://scripts/isle/agents/isle_hero_life.gd",
	"res://scripts/isle/ui/isle_ui_root.gd",
]

# On single-threaded Web, give input a turn between the heavier dependencies.
# The model forge is also a dependency of world props, so load it first.
const WEB_FRAME_ORDER: Array[String] = [
	"res://scripts/isle/world/isle_item_model_forge.gd",
	"res://scripts/isle/world/isle_terrain_chunks.gd",
	"res://scripts/isle/agents/isle_ugc_registry.gd",
	"res://scripts/isle/agents/isle_villager_autonomy.gd",
	"res://scripts/isle/facilities/isle_home.gd",
	"res://scripts/isle/activities/isle_rocks_and_dig.gd",
	"res://scripts/isle/social/isle_home_visit.gd",
] + LEAF_POST_ORDER

var _pinned: Array = []


static func prewarm_leaf_first() -> Array:
	if ResourceLoader.has_cached("res://scripts/isle/core/isle_kernel.gd"):
		return []
	var out: Array = []
	for sp in LEAF_POST_ORDER:
		if not ResourceLoader.has_cached(sp):
			out.append(load(sp))
	return out


func _init() -> void:
	var e_args := OS.get_cmdline_args()
	for ea in e_args:
		if ea == "--check-only" or ea == "-s" or ea == "--script" or ea.begins_with("--script="):
			return
	_pinned = prewarm_leaf_first()


func _ready() -> void:
	call_deferred("_release_pins")


func _release_pins() -> void:
	_pinned.clear()

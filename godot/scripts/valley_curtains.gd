extends Node3D
## The fixed side ties stay on the frame. Two pleated panels draw inward behind them.

static var _panel_mesh_cache: Dictionary = {}

var closed := false
var _draw := 0.0
var _motion: Tween


func _init(catalog: ValleyCatalog, meta: Dictionary, overrides: Dictionary, remap: Dictionary) -> void:
	name = "Curtains"
	var builtin: bool = String(meta.get("id", "")) == "in_window_curtains_large"
	var p: Dictionary = {}
	if not builtin:
		var decl_sc: Variant = load("res://scripts/ugc_declarative_v2.gd")
		if decl_sc != null:
			p = decl_sc.resolve_effective_params(meta, overrides)
		if not bool(p.get("has_curtains", true)):
			hide()
			return
	# Local dimensions match the scaled Blender frame and the procedural window respectively.
	var half := 1.50 if builtin else clampf(float(p.get("width_m", 2.2)), 1.25, 4.2) * 0.5
	var height := 2.80 if builtin else clampf(float(p.get("height_m", 1.92)), 1.3, 2.6)
	var cloth := String(p.get("curtain_ramp", "fabric_cream"))
	var trim := "fabric_coral" if builtin else "fabric_ochre"
	var folds := maxi(3, roundi(half / 0.28))
	var pitch := half / folds
	var material := catalog.get_surface_material("palette", "warm", remap)
	for side in [-1.0, 1.0]:
		var mesh_key := "%d|%.2f|%.2f|%s|%s" % [int(side), half, height, cloth, trim]
		var panel_mesh: ArrayMesh = _panel_mesh_cache.get(mesh_key, null) as ArrayMesh
		if panel_mesh == null:
			var ctx := UgcProceduralAssetBuilder.BuildCtx.new(catalog)
			var start := 0.0 if side < 0 else -half
			# Each pleat is one continuous strip. Its bottom hem and valance sag between gathers.
			var prev := _column(start, height, 0.0)
			for i in range(folds):
				for t in [0.17, 0.5, 0.83, 1.0]:
					var column := _column(start + (i + t) * pitch, height, t)
					var fold_tint := "stone_warm" if t == 0.17 else cloth
					for row in range(column.size() - 1):
						var normal := (column[row] - prev[row]).cross(Vector3.UP).normalized()
						var uv := ctx.uv_for(trim if row == 1 or row == 3 else fold_tint)
						ctx.emit_quad("palette", prev[row], prev[row + 1], column[row + 1], column[row], normal, uv)
					prev = column
			ctx.sts.palette.index()
			panel_mesh = ctx.sts.palette.commit()
			if _panel_mesh_cache.size() >= 64:
				_panel_mesh_cache.clear()
			_panel_mesh_cache[mesh_key] = panel_mesh
		var panel := MeshInstance3D.new()
		panel.mesh = panel_mesh
		panel.set_surface_override_material(0, material)
		panel.position = Vector3(side * half, 0.035 if builtin else 0.0, 0.435 if builtin else 0.252)
		add_child(panel)
	hide()


static func _column(x: float, height: float, t: float) -> PackedVector3Array:
	var fullness := sin(t * PI)
	var top := height * 0.5
	var hem := -top + (1.0 - fullness) * 0.06
	var braid := top - 0.13 - fullness * 0.09
	var z := -0.02 + fullness * 0.067
	var points := PackedVector3Array()
	for y in [hem, hem + 0.08, hem + 0.14, braid, braid + 0.06, top]:
		points.append(Vector3(x, y, z))
	return points


func set_closed(value: bool, animate: bool) -> void:
	if is_instance_valid(_motion):
		_motion.kill()
	closed = value
	var target := 1.0 if closed else 0.0
	if not animate or not is_inside_tree() or is_equal_approx(_draw, target):
		_set_draw(target)
		return
	_motion = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_motion.tween_method(_set_draw, _draw, target, 0.22 * absf(target - _draw))


func _set_draw(amount: float) -> void:
	_draw = amount
	visible = amount > 0.001
	for panel in get_children():
		panel.scale.x = maxf(amount, 0.001)

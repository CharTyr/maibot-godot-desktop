extends RefCounted

# Positions and sizes are locked to exact integer pixels in the orthographic SubViewport
# so 12px Fusion Pixel glyphs and 1px #422A2D borders never land on fractional texel boundaries.
static func place(actors: Array, camera: Camera3D) -> void:
	var size := camera.get_viewport().get_visible_rect().size
	var ppm := size.y / camera.size if camera.keep_aspect == Camera3D.KEEP_HEIGHT else size.x / camera.size
	var int_scale := maxf(1.0, roundf(ppm / 16.0))
	var gap := maxf(3.0, ceilf(ppm * 0.18))
	var right := camera.global_basis.x
	var cam_up := camera.global_basis.y
	var forward := camera.global_basis.z.slide(Vector3.UP).normalized()
	var pending: Array[Dictionary] = []
	for actor in actors:
		var w_px := float(actor.active_bubble_info.get("width_px", roundi(actor.bubble_mi.mesh.size.x * 16.0)))
		var h_px := float(actor.active_bubble_info.get("height_px", roundi(actor.bubble_mi.mesh.size.y * 16.0)))
		var want_sz := Vector2(w_px, h_px) * (int_scale / ppm)
		var qm := actor.bubble_mi.mesh as QuadMesh
		if qm != null and not qm.size.is_equal_approx(want_sz):
			qm.size = want_sz
			qm.center_offset = Vector3(0.0, want_sz.y * 0.5, 0.0)
		var extent := Vector2(w_px * int_scale, h_px * int_scale)
		var base: Vector3 = actor.global_position + Vector3.UP * actor._bubble_base_y + forward * 0.25
		var anchor := camera.unproject_position(base)
		if anchor.x < 0 or anchor.x > size.x or anchor.y < 0 or anchor.y > size.y:
			actor.bubble_mi.position = base - actor.global_position
			actor.bubble_mat.set_shader_parameter("tail_offset_px", 0.0)
			continue
		pending.append({"actor": actor, "base": base, "anchor": anchor, "extent": extent, "w_px": w_px,
			"x": clampf(anchor.x, extent.x * 0.5 + gap, size.x - extent.x * 0.5 - gap)})
	pending.sort_custom(func(a, b):
		if a.anchor.x == b.anchor.x:
			return a.actor.char_id < b.actor.char_id
		return a.anchor.x < b.anchor.x)
	# Leave room above adjacent heads and raised umbrellas, even across rows.
	for item in pending:
		item.bottom = roundf(item.anchor.y)
		for neighbor in pending:
			if absf(item.anchor.x - neighbor.anchor.x) < item.extent.x * 0.5 + ppm and absf(item.anchor.y - neighbor.anchor.y) < item.extent.y + gap:
				item.bottom = minf(item.bottom, roundf(neighbor.anchor.y))
	var occupied: Array[Rect2] = []
	while not pending.is_empty():
		var left: Dictionary = pending.pop_front()
		var row := [left]
		if not pending.is_empty():
			var other: Dictionary = pending.pop_back()
			var required: float = (left.extent.x + other.extent.x) * 0.5 + gap + 1.0
			if other.x - left.x < required and absf(left.anchor.y - other.anchor.y) < left.extent.y + gap:
				var min_x: float = left.extent.x * 0.5 + gap
				var max_x: float = size.x - other.extent.x * 0.5 - gap - required
				if min_x <= max_x:
					var split := clampf((left.x + other.x - required) * 0.5, min_x, max_x)
					# At a viewport edge, stack rather than point at the wrong resident.
					if split + required - other.anchor.x <= other.extent.x * 0.5 and left.anchor.x - split <= left.extent.x * 0.5:
						left.x = split
						other.x = split + required
			row.append(other)
		for item in row:
			var actor = item.actor
			var anchor: Vector2 = item.anchor
			var extent: Vector2 = item.extent
			var x := roundf(item.x)
			var floor_y := roundf(maxf(item.bottom, extent.y + gap))
			# Search upward first. Near the top edge, try adjacent free space.
			var rect := Rect2(Vector2(roundf(x - extent.x * 0.5), floor_y - extent.y), extent)
			var best := rect
			var best_cost := INF
			var xs: Array[float] = [rect.position.x]
			for prior in occupied:
				xs.append(roundf(prior.position.x - extent.x - gap - 1.0))
				xs.append(roundf(prior.end.x + gap + 1.0))
			for test_x in xs:
				if test_x < gap - 1 or test_x + extent.x > size.x - gap + 1:
					continue
				var trial := Rect2(Vector2(roundf(test_x), roundf(rect.position.y)), extent)
				for j in range(occupied.size() + 1):
					var moved := false
					for prior in occupied:
						if trial.intersects(prior.grow(gap)):
							trial.position.y = roundf(prior.position.y - gap - extent.y - 1.0)
							moved = true
					if not moved:
						break
				if trial.position.y < gap:
					continue
				var cost := absf(trial.position.x - rect.position.x) * 3.0 + absf(trial.position.y - rect.position.y)
				if cost < best_cost:
					best = trial
					best_cost = cost
			var left_px := clampf(roundf(best.position.x), 1.0, maxf(1.0, floorf(size.x - extent.x - 1.0)))
			var top_px := clampf(roundf(best.position.y), 1.0, maxf(1.0, floorf(size.y - extent.y - 1.0)))
			var bot_px := top_px + extent.y
			var center_x_px := left_px + extent.x * 0.5
			var dx_px := center_x_px - anchor.x
			var dy_up_px := anchor.y - bot_px
			actor.bubble_mi.global_position = item.base + right * (dx_px / ppm) + cam_up * (dy_up_px / ppm)
			var half_width: float = float(item.w_px) * 0.5
			var tail := clampf(roundf(-dx_px / int_scale), 4.0 - half_width, half_width - 4.0)
			actor.bubble_mat.set_shader_parameter("tail_offset_px", tail)
			best = Rect2(Vector2(left_px, top_px), extent)
			occupied.append(best)

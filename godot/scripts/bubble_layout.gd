extends RefCounted

# Positions and sizes are locked to exact integer pixels in the orthographic SubViewport
# so 12px Fusion Pixel glyphs and 1px #422A2D borders never land on fractional texel boundaries.
static func _intersects_any(trial: Rect2, occupied: Array[Rect2], pad: float) -> bool:
	for prior in occupied:
		if trial.intersects(prior.grow(pad)):
			return true
	return false


static func _push_clear_vertical(
	cx: float,
	start_y: float,
	extent: Vector2,
	occupied: Array[Rect2],
	pad: float,
	push_up: bool
) -> Rect2:
	var trial := Rect2(Vector2(cx, start_y), extent)
	if occupied.is_empty():
		return trial
	var hits: Array[Rect2] = []
	var trial_right: float = cx + extent.x
	for prior in occupied:
		if cx < prior.end.x + pad and trial_right > prior.position.x - pad:
			hits.append(prior)
	if hits.is_empty():
		return trial
	if hits.size() > 1:
		if push_up:
			hits.sort_custom(func(a: Rect2, b: Rect2) -> bool: return a.position.y > b.position.y)
		else:
			hits.sort_custom(func(a: Rect2, b: Rect2) -> bool: return a.end.y < b.end.y)
	for prior in hits:
		if trial.position.y + extent.y > prior.position.y - pad and trial.position.y < prior.end.y + pad:
			if push_up:
				trial.position.y = roundf(prior.position.y - pad - extent.y - 1.0)
			else:
				trial.position.y = roundf(prior.end.y + pad + 1.0)
	return trial


static func place(actors: Array, camera: Camera3D) -> void:
	if camera == null or actors.is_empty():
		return
	var vp := camera.get_viewport()
	if vp == null:
		return
	var size: Vector2 = vp.get_visible_rect().size
	if size.x <= 1.0 or size.y <= 1.0 or camera.size <= 0.0001:
		return
	var ppm: float = size.y / camera.size if camera.keep_aspect == Camera3D.KEEP_HEIGHT else size.x / camera.size
	var int_scale: float = maxf(1.0, roundf(ppm / 16.0))
	var gap: float = maxf(3.0, ceilf(ppm * 0.18))
	var safe_bounds := Rect2(
		Vector2(gap, gap),
		Vector2(maxf(1.0, size.x - gap * 2.0), maxf(1.0, size.y - gap * 2.0))
	)
	var right: Vector3 = camera.global_basis.x
	var cam_up: Vector3 = camera.global_basis.y
	var forward: Vector3 = camera.global_basis.z.slide(Vector3.UP).normalized()
	var pending: Array[Dictionary] = []
	for actor in actors:
		if actor == null or not is_instance_valid(actor) or actor.bubble_mi == null or actor.bubble_mi.mesh == null or actor.bubble_mat == null:
			continue
		if bool(actor.get("hud_bubble_delegate")):
			continue
		var w_px: float = float(actor.active_bubble_info.get("width_px", roundi(actor.bubble_mi.mesh.size.x * 16.0)))
		var h_px: float = float(actor.active_bubble_info.get("height_px", roundi(actor.bubble_mi.mesh.size.y * 16.0)))
		var want_sz: Vector2 = Vector2(w_px, h_px) * (int_scale / ppm)
		var qm := actor.bubble_mi.mesh as QuadMesh
		if qm != null and not qm.size.is_equal_approx(want_sz):
			qm.size = want_sz
			qm.center_offset = Vector3(0.0, want_sz.y * 0.5, 0.0)
		var extent := Vector2(w_px * int_scale, h_px * int_scale)
		var base: Vector3 = actor.global_position + Vector3.UP * actor._bubble_base_y + forward * 0.25
		if camera.is_position_behind(base):
			actor.bubble_mi.position = base - actor.global_position
			actor.bubble_mat.set_shader_parameter("tail_offset_px", 0.0)
			continue
		var anchor: Vector2 = camera.unproject_position(base)
		if anchor.x < 0.0 or anchor.x > size.x or anchor.y < 0.0 or anchor.y > size.y:
			actor.bubble_mi.position = base - actor.global_position
			actor.bubble_mat.set_shader_parameter("tail_offset_px", 0.0)
			continue
		var clamped_cx: float = clampf(anchor.x, safe_bounds.position.x + extent.x * 0.5, maxf(safe_bounds.position.x + extent.x * 0.5, safe_bounds.end.x - extent.x * 0.5))
		pending.append({
			"actor": actor,
			"base": base,
			"anchor": anchor,
			"extent": extent,
			"w_px": w_px,
			"x": clamped_cx
		})

	pending.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ax: float = (a["anchor"] as Vector2).x
		var bx: float = (b["anchor"] as Vector2).x
		if is_equal_approx(ax, bx):
			return String(a["actor"].char_id) < String(b["actor"].char_id)
		return ax < bx
	)

	# Leave room above adjacent heads and raised umbrellas, even across rows.
	for item in pending:
		var anc_i: Vector2 = item["anchor"]
		var ext_i: Vector2 = item["extent"]
		var bot_y: float = roundf(anc_i.y)
		for neighbor in pending:
			var anc_n: Vector2 = neighbor["anchor"]
			if absf(anc_i.x - anc_n.x) < ext_i.x * 0.5 + ppm and absf(anc_i.y - anc_n.y) < ext_i.y + gap:
				bot_y = minf(bot_y, roundf(anc_n.y))
		item["bottom"] = bot_y

	var occupied: Array[Rect2] = []
	while not pending.is_empty():
		var left: Dictionary = pending.pop_front()
		var row: Array[Dictionary] = [left]
		# Merge/split only spatially overlapping or adjacent sorted cluster neighbors (never arbitrary far-side actors).
		if not pending.is_empty():
			var cand_neighbor: Dictionary = pending[0]
			var ext_l: Vector2 = left["extent"]
			var ext_r: Vector2 = cand_neighbor["extent"]
			var anc_l: Vector2 = left["anchor"]
			var anc_r: Vector2 = cand_neighbor["anchor"]
			var required: float = (ext_l.x + ext_r.x) * 0.5 + gap + 1.0
			if absf(float(cand_neighbor["x"]) - float(left["x"])) < required and absf(anc_l.y - anc_r.y) < maxf(ext_l.y, ext_r.y) + gap:
				var other: Dictionary = pending.pop_front()
				var min_x: float = safe_bounds.position.x + ext_l.x * 0.5
				var max_x: float = safe_bounds.end.x - ext_r.x * 0.5 - required
				if min_x <= max_x:
					var split: float = clampf((float(left["x"]) + float(other["x"]) - required) * 0.5, min_x, max_x)
					if split + required - anc_r.x <= ext_r.x * 0.5 and anc_l.x - split <= ext_l.x * 0.5:
						left["x"] = split
						other["x"] = split + required
				row.append(other)

		for item in row:
			var actor = item["actor"]
			var anchor: Vector2 = item["anchor"]
			var extent: Vector2 = item["extent"]
			var x: float = roundf(float(item["x"]))
			var min_left_x: float = roundf(safe_bounds.position.x)
			var max_left_x: float = maxf(min_left_x, floorf(safe_bounds.end.x - extent.x))
			var min_top_y: float = roundf(safe_bounds.position.y)
			var max_top_y: float = maxf(min_top_y, floorf(safe_bounds.end.y - extent.y))

			var ideal_x: float = clampf(roundf(x - extent.x * 0.5), min_left_x, max_left_x)
			var ideal_above_y: float = roundf(float(item["bottom"]) - extent.y)
			var best := Rect2(Vector2(ideal_x, clampf(ideal_above_y, min_top_y, max_top_y)), extent)
			var best_cost: float = INF

			var xs: Array[float] = [
				ideal_x,
				clampf(roundf(anchor.x - extent.x * 0.5), min_left_x, max_left_x),
				clampf(roundf(anchor.x - extent.x - ppm * 0.70), min_left_x, max_left_x),
				clampf(roundf(anchor.x + ppm * 0.70), min_left_x, max_left_x)
			]
			for prior in occupied:
				xs.append(roundf(prior.position.x - extent.x - gap - 1.0))
				xs.append(roundf(prior.end.x + gap + 1.0))

			# 1. Search upward above head first when within top safe margin.
			if ideal_above_y >= min_top_y:
				var start_up_y: float = clampf(ideal_above_y, min_top_y, max_top_y)
				var ideal_trial := Rect2(Vector2(ideal_x, start_up_y), extent)
				if ideal_trial.end.y <= safe_bounds.end.y + 0.5 and not _intersects_any(ideal_trial, occupied, gap):
					best = ideal_trial
					best_cost = 0.0
				else:
					for test_x in xs:
						if test_x < min_left_x - 0.5 or test_x > max_left_x + 0.5:
							continue
						var cx_u: float = clampf(roundf(test_x), min_left_x, max_left_x)
						var trial := _push_clear_vertical(cx_u, start_up_y, extent, occupied, gap, true)
						if trial.position.y < min_top_y or trial.end.y > safe_bounds.end.y + 0.5:
							continue
						if _intersects_any(trial, occupied, 1.0):
							continue
						var cost: float = absf(trial.position.x - ideal_x) * 3.0 + absf(trial.position.y - start_up_y)
						if cost < best_cost:
							best = trial
							best_cost = cost

			# 2. Top-edge fallback: if raising above head exceeds safe_bounds.position.y, try side / below-chin within safe_bounds.
			if ideal_above_y < min_top_y or best_cost == INF:
				var head_guard := Rect2(Vector2(anchor.x - ppm * 0.55, anchor.y), Vector2(ppm * 1.10, ppm * 1.50))
				var fallback_ys: Array[float] = [
					clampf(roundf(anchor.y - extent.y * 0.25), min_top_y, max_top_y),
					clampf(roundf(anchor.y + ppm * 1.55), min_top_y, max_top_y),
					min_top_y
				]
				var fallback_xs: Array[float] = xs.duplicate()
				fallback_xs.append(min_left_x)
				fallback_xs.append(max_left_x)
				for base_fy in fallback_ys:
					for test_fx in fallback_xs:
						var cx_f: float = clampf(roundf(test_fx), min_left_x, max_left_x)
						var trial_f := _push_clear_vertical(cx_f, clampf(roundf(base_fy), min_top_y, max_top_y), extent, occupied, gap, false)
						if trial_f.position.y < min_top_y or trial_f.position.y > max_top_y:
							continue
						if _intersects_any(trial_f, occupied, 1.0):
							continue
						var cost_f: float = 24.0 + absf(trial_f.position.x - ideal_x) * 2.2 + absf(trial_f.position.y - anchor.y) * 1.2
						if trial_f.intersects(head_guard):
							cost_f += 320.0
						if cost_f < best_cost:
							best = trial_f
							best_cost = cost_f

			# 3. Last-resort deterministic grid scan inside safe_bounds to guarantee 0 intersections.
			if best_cost == INF:
				var step_gx: float = maxf(6.0, roundf(extent.x * 0.35))
				var gx: float = min_left_x
				while gx <= max_left_x + 0.1:
					var cx_g: float = clampf(roundf(gx), min_left_x, max_left_x)
					var trial_g := _push_clear_vertical(cx_g, min_top_y, extent, occupied, 1.5, false)
					if trial_g.position.y <= max_top_y and not _intersects_any(trial_g, occupied, 0.5):
						var cost_g: float = absf(trial_g.position.x - ideal_x) * 2.0 + absf(trial_g.position.y - clampf(ideal_above_y, min_top_y, max_top_y))
						if cost_g < best_cost:
							best = trial_g
							best_cost = cost_g
					gx += step_gx

			var left_px: float = clampf(roundf(best.position.x), 1.0, maxf(1.0, floorf(size.x - extent.x - 1.0)))
			var top_px: float = clampf(roundf(best.position.y), 1.0, maxf(1.0, floorf(size.y - extent.y - 1.0)))
			var bot_px: float = top_px + extent.y
			var center_x_px: float = left_px + extent.x * 0.5
			var dx_px: float = center_x_px - anchor.x
			var dy_up_px: float = anchor.y - bot_px
			actor.bubble_mi.global_position = (item["base"] as Vector3) + right * (dx_px / ppm) + cam_up * (dy_up_px / ppm)
			var half_width: float = float(item["w_px"]) * 0.5
			var tail: float = clampf(roundf(-dx_px / int_scale), 4.0 - half_width, half_width - 4.0)
			actor.bubble_mat.set_shader_parameter("tail_offset_px", tail)
			best = Rect2(Vector2(left_px, top_px), extent)
			occupied.append(best)

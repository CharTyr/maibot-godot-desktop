// Keep the projection and 2x2 cutaway pattern identical in the geometry and ink passes.
uniform bool xray_active = false;
uniform vec3 xray_focus_world = vec3(0.0, 0.0, 0.0);
uniform int xray_extra_count = 0;
uniform vec3 xray_focus_world_1 = vec3(0.0, 0.0, 0.0);
uniform vec3 xray_focus_world_2 = vec3(0.0, 0.0, 0.0);
uniform vec3 xray_focus_world_3 = vec3(0.0, 0.0, 0.0);
uniform vec3 xray_cam_fwd = vec3(0.0, -0.47, -0.88);
uniform float xray_radius_m = 2.15;
uniform float xray_floor_y = 0.0;
uniform bool xray_front_cutaway = false;
uniform float xray_front_z = 999.0;

int eval_xray_focus_rank(vec3 world_p, vec3 focus_p, vec3 cam_f) {
	vec3 rel = world_p - focus_p;
	float depth_ahead = -dot(rel, cam_f);
	if (depth_ahead <= 0.44) {
		return 0;
	}
	vec3 ortho_v = rel + cam_f * depth_ahead;
	float radial_m = length(vec3(ortho_v.x, ortho_v.y * 0.82, ortho_v.z));
	if (radial_m < xray_radius_m * 0.46 && depth_ahead > 0.58) {
		return 4;
	} else if (radial_m < xray_radius_m * 0.72 && depth_ahead > 0.52) {
		return 3;
	} else if (radial_m < xray_radius_m * 0.94) {
		return 2;
	} else if (radial_m < xray_radius_m * 1.06) {
		return 1;
	}
	return 0;
}

int mv_xray_rank(vec3 world_p, vec3 view_fwd) {
	if (world_p.y <= xray_floor_y + 0.24) {
		return 0;
	}
	float fwd_len = length(xray_cam_fwd);
	vec3 cam_f = (fwd_len > 0.001) ? (xray_cam_fwd / fwd_len) : vec3(0.0, -0.47, -0.88);
	if (dot(normalize(view_fwd), cam_f) <= 0.995) {
		return 0;
	}
	int rank = 0;
	if (xray_active) {
		rank = eval_xray_focus_rank(world_p, xray_focus_world, cam_f);
		if (xray_extra_count >= 1) {
			rank = max(rank, eval_xray_focus_rank(world_p, xray_focus_world_1, cam_f));
		}
		if (xray_extra_count >= 2) {
			rank = max(rank, eval_xray_focus_rank(world_p, xray_focus_world_2, cam_f));
		}
		if (xray_extra_count >= 3) {
			rank = max(rank, eval_xray_focus_rank(world_p, xray_focus_world_3, cam_f));
		}
	}
	if (xray_front_cutaway && world_p.z > xray_front_z && world_p.y > xray_floor_y + 0.52) {
		rank = max(rank, 2);
	}
	return rank;
}

bool mv_xray_discard(int rank, ivec2 pixel) {
	ivec2 phase = pixel & ivec2(1);
	if (rank == 1) {
		return phase.x == 1 && phase.y == 1;
	}
	if (rank == 2) {
		return phase.x != phase.y;
	}
	if (rank == 3) {
		return phase.x != 0 || phase.y != 0;
	}
	return rank == 4;
}

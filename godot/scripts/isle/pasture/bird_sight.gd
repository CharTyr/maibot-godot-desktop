extends RefCounted
## Ray tests in mesh space for the handful of props touching the sight line.
## TriangleMesh builds a BVH once per shared mesh, outside the frame loop.
const TM=preload("res://scripts/isle/world/isle_tile_map.gd")
var cache={}

func hits(root,origin,end):
	if not is_instance_valid(root) or not root.is_visible_in_tree(): return false
	if root is MeshInstance3D and root.mesh!=null and absf(root.global_basis.determinant())>.00000001:
		var inv=root.global_transform.affine_inverse()
		var a=inv*origin
		var b=inv*end
		if root.get_aabb().intersects_segment(a,b)!=null:
			var id=root.mesh.get_instance_id()
			if not cache.has(id):
				if cache.size()>=128: cache.clear()
				cache[id]=root.mesh.generate_triangle_mesh()
			var surface=cache[id]
			if surface!=null and not surface.intersect_segment(a,b).is_empty(): return true
	for child in root.get_children():
		if child is Node3D and not child.has_meta("species") and hits(child,origin,end): return true
	return false

func blocked(k,pt,toward,ignore):
	var tm=k._active_outdoor_map()
	var seen={}
	var start=pt+toward*.04
	var end=pt+toward*15.
	var last=Vector2i(-1,-1)
	for i in range(1,36):
		var probe=pt+toward*i*.43
		var c=TM.world_to_cell(probe.x,probe.z)
		if not tm.in_bounds(c.x,c.y): break
		if probe.y<tm.cell_surface_y(c.x,c.y)-.08: return true
		if c==last: continue
		last=c
		for dx in range(-1,2):
			for dz in range(-1,2):
				var near=c+Vector2i(dx,dz)
				if not tm.in_bounds(near.x,near.y): continue
				var p=tm.get_any_placement_at(near.x,near.y)
				if p.is_empty() or p.id==ignore or seen.has(p.id): continue
				var node=k.world_props._prop_nodes.get(p.id)
				if is_instance_valid(node):
					seen[p.id]=true
					if hits(node,start,end): return true
				elif p.kind in ["player_house","villager_house","cafe_cabin","building"] and near==c and probe.y<tm.cell_surface_y(c.x,c.y)+4.3: return true
	return false

func exact(n,cam,pixel):
	var origin=cam.project_ray_origin(pixel)
	return hits(n,origin,origin+cam.project_ray_normal(pixel)*cam.far)

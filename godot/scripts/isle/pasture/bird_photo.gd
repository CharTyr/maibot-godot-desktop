extends RefCounted
## Framing lives in unbordered, normalized photo coordinates. Project only at
## shutter time and leave the original PNG and identification points untouched.

static func include_parts(node:Node3D, cam:Camera3D, bounds:Rect2) -> Rect2:
	if node is MeshInstance3D and node.mesh!=null:
		var box=node.get_aabb()
		for i in 8:
			bounds=bounds.expand(cam.unproject_position(node.to_global(box.get_endpoint(i)))-Vector2.ONE)
	for child in node.get_children():
		if child is Node3D and child.visible and not child.has_meta("species"):
			bounds=include_parts(child,cam,bounds)
	return bounds

static func measure(node:Node3D, cam:Camera3D, uv:Vector2, size:Vector2) -> Array:
	var box=include_parts(node,cam,Rect2(uv*size,Vector2.ZERO)).intersection(Rect2(Vector2.ZERO,size))
	var center=box.get_center()/size
	var extent=box.size/size
	return [center.x,center.y,extent.x,extent.y]

static func subject(marks:Array, opts:Dictionary) -> Dictionary:
	var chosen={}
	var best=INF
	for m in marks:
		if opts.has("bird_uid"):
			if m.uid==opts.bird_uid and m.get("member",0)==opts.get("bird_member",0): return m
			continue
		var distance=Vector2((m.x-.5)*m.get("aspect",1.55),m.y-.5).length_squared()
		if distance<best:
			best=distance
			chosen=m
	return chosen

static func crop(size:Vector2i, mark:Dictionary, aspect:float=1.56) -> Rect2i:
	var center=Vector2(mark.x,mark.y)*Vector2(size)
	var width=mark.get("radius",.02)*size.x*5.4
	var frame=mark.get("frame",[])
	if frame is Array and frame.size()==4 and frame.all(func(x): return typeof(x) in [TYPE_FLOAT,TYPE_INT] and x>=0. and x<=1.):
		center=Vector2(frame[0],frame[1])*Vector2(size)
		width=maxf(frame[2]*size.x,frame[3]*size.y*aspect)*1.48
	width=minf(maxf(20.,width),minf(size.x,size.y*aspect))
	var extent=Vector2i(maxi(1,roundi(width)),maxi(1,roundi(width/aspect)))
	var corner=Vector2i((center-Vector2(extent)*.5).round()).clamp(Vector2i.ZERO,size-extent)
	return Rect2i(corner,extent)

# Adjust how much background is visible instead of stretching individual
# pixels. Keep the crop inside the original, including at the frame edges.
static func print_crop(size:Vector2i, mark:Dictionary, paper:Vector2i) -> Rect2i:
	var ideal=crop(size,mark,float(paper.x)/paper.y)
	var fit=minf(float(paper.x)/ideal.size.x,float(paper.y)/ideal.size.y)
	var pitch=maxi(1,floori(fit+.35))
	var extent=(paper/pitch).min(size)
	var corner=(ideal.get_center()-extent/2).clamp(Vector2i.ZERO,size-extent)
	return Rect2i(corner,extent)

# Limit excessive enlargement while retaining the HUD's chunky pixel style.
const PRINT_PITCH := 3

static func detail_size(box:Rect2i, paper:Vector2i) -> Vector2i:
	var pitch := mini(paper.x / box.size.x, paper.y / box.size.y)
	return paper / PRINT_PITCH if pitch > PRINT_PITCH else Vector2i.ZERO

static func detail_crop(size:Vector2i, box:Rect2i, resolution:Vector2i) -> Rect2:
	if resolution == Vector2i.ZERO: return Rect2()
	var samples := Vector2(resolution)
	var extent := samples * maxf(box.size.x / samples.x, box.size.y / samples.y)
	if extent.x > size.x or extent.y > size.y: return Rect2()
	var center := Vector2(box.position) + Vector2(box.size) * .5
	return Rect2((center - extent * .5).clamp(Vector2.ZERO, Vector2(size) - extent), extent)

static func detail_view(source:Camera3D, box:Rect2, resolution:Vector2i) -> SubViewport:
	# Share the scene, lighting, post-process and animation frame. Never zoom
	# the player's camera or change the resolution of the album original.
	var native := source.get_viewport() as SubViewport
	var view := SubViewport.new()
	view.size = resolution
	view.world_3d = source.get_world_3d()
	view.use_debanding = false
	view.render_target_update_mode = SubViewport.UPDATE_ONCE
	native.add_child(view)
	var cam := Camera3D.new()
	var unit := source.size / native.size.y
	cam.set_orthogonal(box.size.y * unit, source.near, source.far)
	cam.cull_mask = source.cull_mask
	cam.environment = source.environment
	cam.attributes = source.attributes
	var delta := box.get_center() + Vector2.ONE - Vector2(native.size) * .5
	cam.transform = source.get_camera_transform().translated_local(Vector3(delta.x, -delta.y, 0) * unit)
	view.add_child(cam)
	return view

# The paper rotates at display resolution. Project the upright pixel grid
# onto its corners in logical UI units so the same mapping works for clicks.
class TiltedPrint:
	var source:Image
	var rotated:Image
	var texture:ImageTexture
	var inverse:Transform2D
	var origin:Vector2
	var pitch:float
	var last_angle:=INF

	func _init(image:Image):
		source=image
		# Pad for the largest ejection angle (7.5 degrees), in source pixels.
		var pad=Vector2i((Vector2(image.get_height(),image.get_width())*.067).ceil())+Vector2i.ONE
		var size=image.get_size()+2*pad
		rotated=Image.create_empty(size.x,size.y,false,image.get_format())

	func sample_at(point:Vector2) -> Vector2i:
		var pixel=(inverse*point).floor()
		return Vector2i(pixel).clamp(Vector2i.ZERO,source.get_size()-Vector2i.ONE)

	func rotate_to(angle:float):
		if is_equal_approx(last_angle,angle): return
		last_angle=angle
		inverse=Transform2D(-angle,Vector2.ZERO)
		inverse.origin=Vector2(source.get_size())*.5-inverse.basis_xform(Vector2(rotated.get_size())*.5)
		for y in rotated.get_height():
			for x in rotated.get_width():
				var pixel=sample_at(Vector2(x+.5,y+.5))
				rotated.set_pixel(x,y,source.get_pixelv(pixel))
		if texture==null: texture=ImageTexture.create_from_image(rotated)
		else: texture.update(rotated)

	func draw_on(canvas:CanvasItem,rect:Rect2,paper:Transform2D,tint:Color,display_scale:float):
		rotate_to(paper.get_rotation())
		pitch=rect.size.x/source.get_width()
		var size=Vector2(rotated.get_size())*pitch
		origin=(paper*rect.get_center()-size*.5).round()
		var corners=PackedVector2Array()
		var uv=PackedVector2Array()
		for local in [rect.position,Vector2(rect.end.x,rect.position.y),rect.end,Vector2(rect.position.x,rect.end.y)]:
			corners.append(local*display_scale)
			uv.append((paper*local-origin)/size)
		canvas.draw_colored_polygon(corners,tint,uv,texture)

	func source_uv(point:Vector2) -> Vector2:
		var cell=((point-origin)/pitch).floor()+Vector2(.5,.5)
		return (Vector2(sample_at(cell))+Vector2(.5,.5))/Vector2(source.get_size())

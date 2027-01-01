extends RefCounted
## Photo-based profiles in local thousandths. The plumage boundaries share the
## underlying surface, so they cannot lift off or cut through it on a head turn.
const INK = "outline"
const SLATE = "stone_slate"
const STEEL = "iron_dark"
const WHITE = "fabric_cream"
const DRIFT = "wood_drift"
const OLIVE = "roof_moss_green"
const MOSS = "grass_bounce"
const NAVY = "fabric_navy"
var s
var head_at: Vector3
var grip: Vector3

# A catalog-scoped material keeps the five lighting steps and all of the
# island's weather and indoor lighting updates without recoloring other art.
const FEATHER_RAMPS = {
	"wood_cedar": ["b97947","99552e","83452e","6b3728","492b26"],
	"stone_field": ["bbb8b5","a59e9e","8c8585","706b71","55505f"],
	"stone_warm": ["bbab99","a69180","8f7d72","6c5e5c","534b51"],
	"wall_blush": ["eed4c5","d8b3a5","bc968e","997778","76585f"],
	"skin_tan": ["e2baa2","c39886","ae857a","916b63","6b4c4b"],
	"roof_slate_blue": ["688ec7","4c74b1","355e99","274771","263751"],
	"sky_water": ["a7cde7","80accf","5b89b2","4f6996","3a5171"],
	"fabric_teal": ["57c2ce","299ead","227794","1d5770","193e51"],
	"foliage_pine": ["347962","24675b","1a504d","183d41","182c34"],
	"foliage_meadow": ["296d60","245456","193d40","182e35","161e2e"],
	"roof_honey_thatch": ["ffe68d","eaca57","c9ab43","a58732","795931"],
	INK: ["384058","282d40","202437","1b1c2d","16172a"],
	STEEL: ["596576","434f64","30394c","262d41","202335"],
	NAVY: ["507797","365979","28435f","25334e","19283b"],
	DRIFT: ["b4ae8c","998e72","81755d","6a6253","524b42"],
	OLIVE: ["c5bb69","a79b4c","8b8041","706333","514532"],
	MOSS: ["97894d","796e3e","645937","554530","403627"],
	"roof_berry_red": ["fa6350","d53630","ab201e","801922","671926"],
	"wall_sky": ["d5dbe3","bdc5d2","acb1c4","8d95a8","777f92"],
}

func bind_plumage():
	if s.cat == null or s.cat.palette_tex == null or DisplayServer.get_name() == "headless": return
	var mat = s.cat.get_surface_material("palette", "plumage", {})
	if mat.get_shader_parameter("palette_tex") == s.cat.palette_tex:
		var image: Image = s.cat.palette_tex.get_image()
		if image == null: return
		if image.is_compressed() and image.decompress() != OK: return
		for ramp in FEATHER_RAMPS:
			for step in 5:
				image.set_pixel(step, s.cat.get_ramp_row(ramp), Color(FEATHER_RAMPS[ramp][step]))
		mat.set_shader_parameter("palette_tex", ImageTexture.create_from_image(image))
	for part in s.actor.find_children("*", "MeshInstance3D", true, false):
		part.set_surface_override_material(0, mat)

# Each section is [axis, upper edge, lower edge, half-width, lateral offset,
# ...colour boundaries in degrees from the upper edge]. For upright sections
# the axis runs up the body and the first edge is the back (negative Z).
func _point(row, angle, side):
	var h = (row[1] - row[2]) * .5
	return Vector3(row[4] + side * row[3] * sin(angle),
		row[2] + h * (1.0 + cos(angle)), row[0]) * .001

func _loft(rows, colors, upright = false, mirror = 1):
	var frame = Basis(Vector3.RIGHT, -PI * .5) if upright else Basis.IDENTITY
	frame = frame.scaled(Vector3(mirror, 1, 1))
	var steps = maxi(4, ceili(12.0 / colors.size()))
	for side in [-1, 1]:
		var last = []
		var normals = []
		for i in rows.size():
			var row = rows[i]
			var points = []
			var ns = []
			var start = 0.0
			for k in colors.size():
				var end = deg_to_rad(row[5 + k]) if k + 1 < colors.size() else PI
				for j in range(0 if k == 0 else 1, steps + 1):
					var angle = lerpf(start, end, float(j) / steps)
					var p = _point(row, angle, side)
					var axial = _point(rows[mini(rows.size()-1, i+1)], angle, side) - _point(rows[maxi(0, i-1)], angle, side)
					var tangent = Vector3(side * maxf(row[3], 1) * cos(angle),
						-maxf(1, (row[1]-row[2]) * .5) * sin(angle), 0)
					points.append(frame * p)
					ns.append(frame * (side * axial.cross(tangent)).normalized())
					var b = points.size()-1
					var a = b-1
					if i > 0 and b > 0:
						s.ctx.emit_quad("palette", last[a], last[b], points[b], points[a],
							normals[a], normals[b], ns[b], ns[a], colors[k])
				start = end
			last = points
			normals = ns

func _eye(x, y, z, radius, angle, ring, pupil = 1.0):
	for side in [-1, 1]:
		s.o(x*side, y, z, radius*1.4, radius*1.41, radius*.42, ring, 0, side*angle)
	var normal = Vector2(sin(deg_to_rad(angle)), cos(deg_to_rad(angle)))
	s.eyes(x + radius*.27*normal.x, y, z + radius*.27*normal.y, radius*pupil, angle)

func _legs(width, hip, heel, ankle, radius, reach, color):
	for side in [-1, 1]:
		var x = side*width
		var step = side*.029
		var z = ankle+step
		s.t([[x,hip,0],[x,heel.x,heel.y+step],[x,.026,z]],
			[radius*1.6,radius*1.1,radius],color,1)
		var leg = s.part("Foot"+str(side))
		leg.set_meta("hip",Vector3(0,hip,0))
		for toe in [-1,0,1]:
			var d = reach*(1.0-.24*abs(toe))
			s.t([[x,.026,z],[x+toe*d*.23,.019,z+d*.46],[x+toe*d*.58,.009,z+d]],
				[radius,radius*.71,.005],color,2)
		s.t([[x,.024,z],[x,.013,z-reach*.47]],[radius*.8,.005],color,1)
		var toes = s.part("Toes")
		toes.reparent(leg,false)
		toes.set_meta("joint",Vector3(x,.026,z))

# Flattened, overlapping vanes, with the longest pair along the centre line.
func _train(root, pitch, lengths, spacing, colors):
	for k in lengths.size():
		var d = lengths[k]
		var x = (k+.5)*spacing
		var y = -k*9
		var w = spacing*.74
		for side in [-1,1]:
			_loft([
				[-d,y,y,0,side*x],
				[-d*.97,y+13,y-16,w*.89,side*x],
				[-d*.78,y+13,y-23,w,side*x],
				[-d*.38,y+18,y-18,w*1.15,side*x*.88],
				[0,y+19,y-21,w*1.15,side*x*.6],
				[74,y,y,0,side*x*.32]
			],[colors[k]])
	s.part("Tail",root,0,pitch)

func _wing(side, pivot, pitch):
	s.part("Wing"+str(side),pivot,0,pitch).set_meta("unfold",true)

# Separate lower mandible rotates about the gape. Rows give reach, ridge,
# cutting edge, chin, half width. The two halves meet on the same profile.
func bill(rows, top, lower):
	var upper = []
	var jaw = []
	var root = rows[0]
	for a in rows:
		upper.append([a[0],a[1],a[2]-2,a[4],0])
		jaw.append([a[0]-root[0],a[2]-root[2]+3,a[3]-root[2],a[4]*.94,0])
	_loft(upper,[top])
	var skull = s.part("Head",head_at)
	_loft(jaw,[lower])
	var hinge = s.part("Jaw",Vector3(0,root[2],root[0])*.001)
	hinge.reparent(skull,false)
	var end = rows[-1]
	grip = head_at+Vector3(0,end[2]-6,end[0]*.92)*.001

func heron(builder):
	s = builder
	# High hocks, a long diagonal mantle and the white neck folded over the crop.
	_loft([
		[257,181,181,0,0,55],[308,295,48,120,0,46],
		[386,352,-80,182,0,47],[500,340,-201,221,0,56],
		[617,286,-284,232,0,63],[746,202,-342,212,0,60],
		[858,95,-376,182,0,50],[930,5,-364,150,0,48],
		[1002,-186,-186,0,0,48]
	],[INK,WHITE],true)
	for side in [-1,1]:
		s.o(.084*side,.402,.013,.054,.117,.064,WHITE,-14)
	s.part("Body")
	_legs(.084,.388,Vector2(.254,-.019),.009,.021,.222,"fabric_ochre")
	_train(Vector3(0,.405,-.225),-46,[277,259,239],39,[SLATE,SLATE,STEEL])
	for side in [-1,1]:
		# Sweep the primaries down along the flanks. Pitch is removed in flight.
		_loft([
			[-782,-19,-19,0,-100,0,0],[-742,32,-66,34,-90,0,0],
			[-604,101,-108,61,-37,0,55],[-410,157,-155,91,8,53,96],
			[-217,171,-177,100,23,61,119],[-62,147,-148,83,17,52,136],
			[54,85,-98,58,-9,12,145],[106,-8,-8,0,-34,0,160]
		],[INK,"wall_sky",SLATE],false,side)
		_wing(side, Vector3(side*.155,.734,.139),-46)
	_loft([
		[-224,-24,-24,0,0,90],[-180,36,-97,96,0,87],
		[-98,88,-131,157,0,83],[-14,108,-125,174,0,78],
		[71,102,-101,158,0,85],[123,84,-82,133,0,73],
		[150,66,-72,110,0,52],[172,52,-63,93,0,0],
		[201,27,-47,66,0,0],[214,-13,-13,0,0,0]
	],[INK,WHITE])
	for side in [-1,1]:
		s.t([[side*.119,-.007,.132],[side*.096,-.013,.172],[side*.054,-.024,.219]],
			[.019,.018,.008],INK)
		s.t([[side*.026,.03,-.151],[side*.037,-.027,-.267],
			[side*.057,-.128,-.418],[side*.068,-.296,-.575]],
			[.017,.019,.016,.004],WHITE,4)
	# Slightly downturned tip and a pale lower mandible.
	_eye(.132,.012,.117,.030,57,"roof_berry_red",.74)
	head_at=Vector3(0,.979,.239)
	bill([[112,-23,-24,-25,1],[157,28,-29,-68,90],[218,18,-37,-79,68],
		[343,-15,-61,-93,39],[430,-53,-89,-105,21],[499,-110,-111,-112,1]],INK,STEEL)

func bulbul(builder):
	s = builder
	_loft([
		[145,192,192,0,0,106],[171,247,54,83,0,98],
		[206,260,-65,119,0,94],[280,216,-173,151,0,94],
		[364,151,-254,160,0,110],[446,81,-295,152,0,134],
		[521,-6,-308,125,0,151],[579,-55,-300,115,0,113],
		[641,-151,-151,0,0,93]
	],[DRIFT,WHITE],true)
	s.part("Body")
	_legs(.061,.247,Vector2(.093,-.071),.036,.017,.122,INK)
	_train(Vector3(0,.221,-.189),-19,[559,528,485],25,[MOSS,OLIVE,DRIFT])
	for side in [-1,1]:
		_loft([
			[-532,-12,-12,0,-72,0,0],[-465,32,-39,23,-48,0,30],
			[-342,88,-72,42,-3,0,124],[-215,109,-104,60,16,46,137],
			[-132,108,-112,62,20,83,154],[-46,92,-92,53,13,137,172],
			[21,49,-54,38,-2,180,180],[52,0,0,0,-36,180,180]
		],[DRIFT,OLIVE,MOSS],false,side)
		s.o(.067*side,-.025,-.234,.012,.011,.096,MOSS,4,side*11)
		_wing(side,Vector3(side*.103,.462,.135),-29)
	# Crown, white nape, eyeline, white ear, moustache and throat.
	_loft([
		[-159,-23,-23,0,0,0,109,145,145,180],
		[-138,49,-82,72,0,15,115,154,154,180],
		[-97,104,-113,111,0,36,111,125,138,175],
		[-45,135,-131,135,0,42,99,109,135,150],
		[13,134,-131,137,0,60,91,102,130,144],
		[55,119,-117,126,0,69,90,103,112,133],
		[94,94,-108,106,0,80,80,101,101,117],
		[126,62,-89,76,0,84,84,90,90,110],
		[151,10,-58,42,0,84,84,90,90,102],
		[162,-15,-15,0,0,84,84,90,90,102]
	],[INK,WHITE,INK,WHITE,INK,WHITE])
	_eye(.111,.006,.074,.026,58,"stone_field")
	head_at=Vector3(0,.622,.197)
	bill([[81,-11,-12,-13,1],[126,24,-13,-38,48],[173,32,3,-21,35],
		[231,31,15,1,19],[269,10,9,8,1]],STEEL,INK)

func magpie(builder):
	s = builder
	# The black bib comes down over the breast, with the pale flank tucked
	# between the bib and the dark undertail coverts.
	_loft([
		[212,3,3,0,0,68,111],[228,104,-75,69,0,69,155],
		[267,174,-166,119,0,60,166],[328,293,-247,153,0,64,150],
		[397,369,-307,168,0,67,135],[481,315,-355,174,0,69,116],
		[553,190,-389,162,0,83,104],[613,79,-410,136,0,83,83],
		[681,-113,-430,123,0,83,83],[755,-281,-281,0,0,83,83]
	],[INK,WHITE,INK],true)
	for side in [-1,1]:
		s.o(.077*side,.243,-.056,.059,.076,.079,INK,27)
	s.part("Body")
	_legs(.075,.282,Vector2(.177,-.069),.089,.021,.147,STEEL)
	_train(Vector3(0,.389,-.263),-8,[947,891,777,612],32,[STEEL,INK,STEEL,INK])
	for side in [-1,1]:
		# Broad high white scapular wedge above the blue-black secondaries.
		_loft([
			[-672,-6,-6,0,-91,0,0,0],[-579,27,-27,20,-59,0,0,54],
			[-433,75,-59,39,-15,0,0,110],[-316,103,-78,56,17,38,38,124],
			[-233,122,-88,65,23,15,65,117],[-146,130,-99,72,30,19,85,96],
			[-56,109,-98,67,22,20,81,81],[17,82,-74,53,8,29,57,57],
			[61,0,0,0,-22,40,40,40]
		],[INK,WHITE,NAVY,INK],false,side)
		_wing(side,Vector3(.116*side,.523,.192),-11)
	_loft([
		[-202,-52,-52,0,0],[-155,24,-109,84,0],
		[-91,83,-142,123,0],[-21,112,-135,139,0],
		[45,109,-116,135,0],[107,84,-94,107,0],
		[148,39,-55,69,0],[172,-9,-9,0,0]
	],[INK])
	_eye(.128,.018,.061,.026,68,STEEL)
	head_at=Vector3(0,.685,.333)
	bill([[81,-10,-11,-12,1],[124,37,-18,-51,67],[196,29,-18,-47,47],
		[245,14,-17,-36,29],[286,-15,-16,-17,1]],STEEL,INK)

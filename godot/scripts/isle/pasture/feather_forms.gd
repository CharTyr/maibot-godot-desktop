extends "field_profiles.gd"
## Longitudinal wing contours and face markings shared by the land and water birds.
## Coordinates in thousandths of one local unit, +Z toward the bill.
const BARK = "wood_dark"
const UMBER = "wood_cedar"
const SAND = "stone_warm"
const ASH = "stone_field"
const ROSE = "wall_blush"
const APRICOT = "roof_terracotta"
const RED = "roof_berry_red"
const GOLD = "fabric_ochre"
const BLUE = "roof_slate_blue"
const AZURE = "sky_water"
const JADE = "fabric_teal"
const PINE = "foliage_pine"
const CREAM = "wall_cream"
const PINK = "fabric_coral"
const HONEY = "roof_honey_thatch"

var id: String

# Upright contour: height, rear, front, half width, color boundaries from nape.
func torso(rows, colors):
	var sections = []
	for a in rows:
		sections.append([a[0],-a[1],-a[2],a[3],0]+a.slice(4))
	_loft(sections, colors, true)

func head(y, z, rows, colors):
	head_at = Vector3(0,y,z)*.001
	var sections = []
	for a in rows:
		sections.append(a.slice(0,4)+[0]+a.slice(4))
	_loft(sections, colors)

func patch(x,y,z,w,h,d,color,tilt=0,angle=0):
	for side in [-1,1]:
		s.o(side*x*.001,y*.001,z*.001,w*.001,h*.001,d*.001,color,tilt,angle*side)

func eye(x,y,z,r,angle,color,pupil=.92):
	_eye(x*.001,y*.001,z*.001,r*.001,angle,color,pupil)

func perch(width, hip, heel, back, ankle, radius, reach, color):
	_legs(width*.001,hip*.001,Vector2(heel,back)*.001,ankle*.001,radius*.001,reach*.001,color)

func tail(y,z,pitch,lengths,spacing,colors):
	_train(Vector3(0,y,z)*.001,pitch,lengths,spacing,colors)

func fork(y,z,pitch,d,gap,color):
	for side in [-1,1]:
		for i in 4:
			var length = d*[.39,.49,.67,1.0][i]
			var x = gap*[.10,.32,.58,1.0][i]*side
			var w = 38 if i<3 else 25
			_loft([[-length,3,3,0,x],[-length*.82,13,-9,w*.53,x*.87],
				[-length*.45,19,-17,w,x*.58],[-length*.22,22,-21,w,x*.37],
				[16,20,-18,w*.89,(12+i*17)*side],[87,0,0,0,side*23]],[color])
	s.part("Tail",Vector3(0,y,z)*.001,0,pitch)

# Shoulder, bend of wing, longest primary. Inboard sweep follows the rump.
# Sections from tip to wrist: % length, upper edge, lower edge, lateral radius,
# offset relative to the shoulder and boundaries between the three feather tracts.
func wings(x,y,z,pitch,length,height,width,colors,shape="round"):
	var rows
	match shape:
		"sickle":
			rows = [[100,-6,-6,0,-86,0,0],[88,17,-25,19,-69,0,0],
				[67,52,-56,37,-33,0,41],[45,86,-81,64,-6,19,84],
				[26,101,-97,94,12,64,132],[7,87,-90,99,15,116,169],
				[-5,53,-53,71,-16,159,180],[-11,0,0,0,-44,180,180]]
		"broad":
			rows = [[100,-6,-6,0,-59,0,0],[91,42,-46,31,-44,0,20],
				[73,72,-83,56,-24,21,49],[50,98,-95,82,1,55,96],
				[23,102,-101,99,18,111,146],[0,81,-87,93,12,135,166],
				[-15,52,-48,61,-15,173,180],[-22,6,6,0,-58,180,180]]
		_:
			rows = [[100,-16,-16,0,-82,0,0],[89,22,-39,21,-55,0,0],
				[72,57,-61,42,-26,0,41],[51,89,-86,71,1,29,102],
				[30,104,-97,94,16,83,140],[11,95,-96,100,18,128,166],
				[-6,58,-64,73,-8,162,180],[-14,3,3,0,-37,180,180]]
	var profile = []
	for a in rows:
		profile.append([-a[0]*length*.01,a[1]*height*.01,a[2]*height*.01,
			a[3]*width*.01,a[4]*x*.01,a[5],a[6]])
	for side in [-1,1]:
		_loft(profile,colors,false,side)
		_marks(side,profile)
		_wing(side,Vector3(x*side,y,z)*.001,pitch)

# Place a curved inlay on the wing, sampling the same sections as the mesh.
func _mark(side,rows,u,v,w,h,color,slope=0.,depth=0.):
	var target = -u*absf(rows[0][0])
	var line = 1
	while line<rows.size()-1 and rows[line][0]<target: line+=1
	var a = rows[line-1]
	var b = rows[line]
	var f = inverse_lerp(a[0],b[0],target)
	var r = []
	for i in 5: r.append(lerpf(a[i],b[i],f))
	var p = _point(r,acos(v),side)
	var yaw = atan2(b[4]+b[3]-a[4]-a[3],b[0]-a[0])
	s.o(p.x+side*(depth-.004),p.y,p.z,.010,h*.001,w*.001,color,slope,side*rad_to_deg(yaw),side*v*22)

func _marks(side,rows):
	match id:
		"turtle","spotted":
			for i in 3:
				for j in 4-i:
					var u = .048+j*.135+i*.076
					var v = .46-i*.45
					_mark(side,rows,u,v,37,30,UMBER if id=="turtle" else SAND,26)
					_mark(side,rows,u-.018,v+.044,27,21,BARK if id=="turtle" else DRIFT,26,.005)
		"pecker":
			for i in 3:
				for j in 4-i:
					_mark(side,rows,.38+j*.133+i*.086,.42-i*.43,24,15,WHITE,17)
			_mark(side,rows,.15,.19,102,60,WHITE,18)
		"owl":
			for i in 3:
				for j in 3:
					_mark(side,rows,.09+i*.19+j*.061,.52-j*.51,23,14,CREAM,-20)
		"sparrow","tit":
			for i in (2 if id=="sparrow" else 1):
				_mark(side,rows,.28+i*.17,.04,15,65,WHITE,26)
			for j in 3: _mark(side,rows,.569,.36-j*.36,73,7,SAND if id=="sparrow" else SLATE,7)
		"wild":
			_mark(side,rows,.533,-.19,125,57,WHITE,-4)
			_mark(side,rows,.533,-.19,113,41,"fabric_navy",-4,.006)
		"gull":
			for j in 3: _mark(side,rows,.73+j*.078,-.18+j*.18,14,12,WHITE)
		"crow","bluebird","king","azure","red","robin","puffin":
			for i in 3:
				_mark(side,rows,.51+i*.044,.36-i*.34,76,9,
					{"bluebird":BLUE,"king":JADE,"azure":AZURE,"robin":DRIFT,"red":DRIFT}.get(id,STEEL),6)

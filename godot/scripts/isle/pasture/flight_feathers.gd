extends "field_profiles.gd"
## Wing length, chord, shape, coverts, primary tips, secondary band.
## -Z runs out along the span, X points toward the leading edge on the right.
const CREAM = "wall_cream"
const PAIRS = {
	"night":[1060,384,"fan",SLATE,SLATE,"wall_sky"],
	"spotted":[791,292,"oval","stone_warm",STEEL,DRIFT],
	"turtle":[834,322,"oval","wood_cedar",STEEL,"wood_dark"],
	"magpie":[942,310,"fan",INK,INK,WHITE],
	"azure":[873,298,"oval","sky_water",NAVY,"roof_slate_blue"],
	"sparrow":[606,242,"oval","wood_cedar","wood_dark","wall_cream"],
	"light":[641,238,"oval",DRIFT,MOSS,OLIVE],
	"red":[649,231,"oval","wood_dark","wood_dark",DRIFT],
	"crow":[1056,401,"fan",INK,INK,STEEL],
	"robin":[619,253,"oval",DRIFT,"wood_dark",MOSS],
	"bluebird":[697,257,"oval","roof_slate_blue",NAVY,"sky_water"],
	"swallow":[862,191,"point",NAVY,INK,NAVY],
	"pecker":[733,283,"oval",INK,INK,WHITE],
	"tit":[611,218,"oval",SLATE,INK,WHITE],
	"owl":[920,405,"oval","wood_dark","wood_cedar","stone_warm"],
	"king":[602,266,"oval","fabric_teal",NAVY,"sky_water"],
	"egret":[1065,353,"fan",WHITE,"wall_sky",WHITE],
	"wild":[952,359,"oval","stone_field",STEEL,"roof_slate_blue"],
	"swan":[1287,461,"fan",WHITE,"wall_sky",WHITE],
	"gull":[1220,315,"point","wall_sky",INK,WHITE],
	"puffin":[651,229,"oval",INK,INK,STEEL],
	"pelican":[1450,518,"fan",WHITE,INK,CREAM],
	"tern":[976,204,"point","wall_sky",STEEL,WHITE]
}

func build(builder,id):
	s=builder
	var spec=PAIRS[id]
	var length=spec[0]
	var chord=spec[1]
	var pointed=spec[2]=="point"
	var broad=spec[2]=="fan"
	for side in [-1,1]:
		var origin=s.actor.get_node("Wing"+str(side)).position
		# The leading edge curves forward from the shoulder to the carpal joint.
		_loft([[-length*.535,0,0,0,25,87],[-length*.46,32,-29,chord*.38,23,95],
			[-length*.31,46,-36,chord*.5,-25,112],[-length*.14,57,-48,chord*.48,-51,99],
			[0,64,-59,chord*.38,-45,120],[88,0,0,0,-21,122]],[spec[3],spec[5]],false,side)
		for j in 6:
			var start=length*(.03+j*.068)
			var x=chord*(-.33+j*.017)
			_loft([[-start-139,0,0,0,x-59],[-start-103,12,-15,55,x-57],
				[-start-27,20,-17,84,x],[-start+47,0,0,0,x+33]],[spec[5]],false,side)
		var arm=s.part("Arm"+str(side),origin)
		arm.hide()
		# The outer flight feathers overlap at the wrist, split into fingers at
		# the tips of broad wings and converge to a single blade on narrow wings.
		var count=7 if broad else 6
		for i in count:
			var f=float(i)/(count-1)
			var d=length*(.58-(.42*f if pointed else .32*f*f))
			var x=chord*(.36-.95*f)
			if pointed: x-=chord*.76*(1.-f)
			var width=chord*(.132 if broad else .176)
			var lift=18.-27.*f
			_loft([[-d,lift,lift,0,x,0],[-d*.88,lift+8,lift-10,width*(.48 if broad else .71),x*.90,0],
				[-d*.59,lift+13,lift-13,width,x*.65,12],[-d*.31,lift+17,lift-16,width*1.2,x*.51,98],
				[0,lift+23,lift-20,width*1.1,chord*(.22-.49*f),139],
				[83,0,0,0,0,172]],[spec[5] if i>2 else spec[3],spec[4]],false,side)
		_loft([[-length*.333,13,13,0,chord*(0 if pointed else .19)],
			[-length*.214,41,6,chord*.181,33],[-length*.089,45,-10,chord*.28,13],
			[0,47,-15,chord*.31,2],[83,0,0,0,0]],[spec[3]],false,side)
		var wrist=s.part("Wrist",Vector3(0,0,-length*.000437))
		wrist.reparent(arm,false)

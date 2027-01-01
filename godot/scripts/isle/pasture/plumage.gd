extends RefCounted
## Every bird uses a sectioned silhouette, a fixed local origin at the feet
## (or waterline) and the same named joints in the field, journal and carvings.
const Field = preload("field_profiles.gd")
const Woodland = preload("woodland_profiles.gd")
const Water = preload("water_profiles.gd")
const WATER_BIRDS = ["wild","swan","gull","egret","tern","pelican","puffin"]
const SCALE = {
	"night":1.70,"spotted":1.24,"turtle":1.25,"magpie":1.33,"azure":1.24,
	"sparrow":1.02,"light":1.16,"red":1.12,"crow":1.51,"robin":1.04,
	"bluebird":1.10,"swallow":1.04,"pecker":1.19,"tit":.97,"owl":1.27,
	"king":1.08,"egret":1.79,"wild":1.53,"swan":1.94,"gull":1.44,
	"puffin":1.26,"pelican":1.89,"tern":1.21
}

func sculpt(s,id,juvenile=false):
	var actor=s.actor
	actor.set_meta("species",id)
	actor.scale=Vector3.ONE*SCALE[id]
	var profile
	match id:
		"night":
			profile=Field.new()
			profile.heron(s)
		"light":
			profile=Field.new()
			profile.bulbul(s)
		"magpie":
			profile=Field.new()
			profile.magpie(s)
		_:
			profile=Water.new() if id in WATER_BIRDS else Woodland.new()
			profile.build(s,"duckling" if juvenile and id=="wild" else id)
	var bounds=actor.get_node("Body").get_aabb()
	for part in actor.get_children():
		bounds=bounds.merge(part.transform*part.get_aabb())
		for detail in part.get_children():
			bounds=bounds.merge((part.transform*detail.transform)*detail.get_aabb())
	actor.set_meta("profile",bounds)
	preload("flight_feathers.gd").new().build(s,id)
	profile.bind_plumage()
	if id in ["magpie","azure","swallow"]:
		s.t([[-.21,0,0],[.03,0,0],[.206,.046,.041]],[.013,.022,.01],"wood_dark")
	elif id in ["night","puffin","king","pelican","egret"]:
		s.o(0,0,0,.129,.036,.036,"sky_water")
		s.o(-.126,0,0,.056,.017,.051,"fabric_teal")
	else:
		s.o(0,0,0,.043,.038,.035,"roof_berry_red" if id in ["red","light"] else "fabric_ochre")
	s.part("Catch",profile.grip).hide()
	if id=="pelican":
		s.t([[0,.086,0],[0,0,0],[0,-.046,0],[0,-.085,0]],[.004,.052,.062,.019],"sky_water")
		s.o(0,-.019,.051,.021,.028,.012,"wall_cream")
		s.part("Sweat").hide()

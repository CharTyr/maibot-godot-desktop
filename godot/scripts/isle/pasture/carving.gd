extends Node3D

func _process(_delta):
	var t=Time.get_ticks_msec()*.002
	var n=get_child(0)
	n.rotation.y=sin(t)*.55
	if n.has_meta("profile"): preload("bird_motion.gd").pose(n,t*.5,"停栖")

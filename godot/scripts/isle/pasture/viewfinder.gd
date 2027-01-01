extends Control

var life=.55

func _process(dt):
	life-=dt
	if life<=0:
		queue_free()
		return
	queue_redraw()

func _draw():
	var extent=roundf(12.+8.*pow(life/.55,4))
	for x in [-1,1]:
		for y in [-1,1]:
			var p=Vector2(x,y)*extent
			var sides=PackedVector2Array([p-Vector2(5*x,0),p,p-Vector2(0,5*y)])
			draw_polyline(sides,Color(.12,.23,.15,.78),3.)
			draw_polyline(sides,Color(1.,.97,.8),1.)

extends RefCounted
## Short, non-musical spatial calls. Bake each species once and vary playback
## slightly for individual voices. The listener and SFX bus handle attenuation.
static var clips={}
const VOICES={
	"hen":[.14,3,390.,.38],"duck":[.26,2,210.,.61],"cow":[1.12,1,108.,.26],
	"sheep":[.78,1,312.,.22],"whistle":[.31,2,1470.,.31],"bell":[.44,2,760.,.15],
	"night":[.21,2,520.,.47],"crow":[.39,2,388.,.36],"owl":[.51,2,467.,.22],
	"spotted":[.29,3,476.,.17],"turtle":[.33,3,413.,.13],"magpie":[.13,4,837.,.33],
	"azure":[.21,3,964.,.24],"pecker":[.057,7,736.,.53],"gull":[.41,2,996.,.49],
	"wild":[.23,3,277.,.54],"swan":[.38,1,326.,.22],"pelican":[.22,2,191.,.23],
	"egret":[.24,2,456.,.47],"puffin":[.29,2,374.,.24],"tern":[.21,3,1400.,.59]
}

static func clip(kind):
	if clips.has(kind): return clips[kind]
	var index=absi(hash(kind))
	var voice=VOICES.get(kind,[.09+.017*(index%6),2+index%4,1550.+index%1300,.19+.07*(index%5)])
	var rate=22050
	var span=int(rate*voice[0])
	var data=PackedByteArray()
	data.resize(2*span*voice[1])
	var phase=0.
	var rng=RandomNumberGenerator.new()
	rng.seed=index
	for i in span*voice[1]:
		var u=float(i%span)/span
		var env=sin(PI*minf(1.,u*1.24))
		var bend=sin(u*TAU*.9)*voice[3]
		if kind=="cow": bend=.17*sin(u*PI*1.55)+.026*sin(39.*u)
		if kind in ["sheep","duck","wild","crow"]: bend=.052*sin(u*39.)+.19-.37*u
		if kind=="bell": bend=0.
		phase+=TAU*voice[2]*(1.+bend-.042*(i/span))/rate
		var wave=.55*sin(phase)+.26*sin(2.*phase)+.13*sin(3.*phase)
		if kind in ["whistle","owl","spotted","turtle"]: wave=.83*sin(phase)
		if kind=="bell":
			env=exp(-5.*u)
			wave=.48*sin(phase)+.31*sin(phase*2.73)+.15*sin(phase*4.23)
		if kind in ["hen","duck","wild","crow","sheep","night","pecker"]:
			wave=.7*wave+.24*sin(4.*phase)+.18*rng.randf_range(-1.,1.)
			if kind=="pecker": env=exp(-8.*u)
		data.encode_s16(i*2,int(wave*env*10900.))
	var stream=AudioStreamWAV.new()
	stream.mix_rate=rate
	stream.format=AudioStreamWAV.FORMAT_16_BITS
	stream.data=data
	clips[kind]=stream
	return stream

static func play(parent,kind,pitch=1.):
	if not is_instance_valid(parent) or not parent.is_inside_tree() or parent.has_node("Call"): return
	var audio=AudioStreamPlayer3D.new()
	audio.name="Call"
	audio.stream=clip(kind)
	audio.pitch_scale=pitch
	audio.unit_size=9.
	audio.max_distance=25.
	audio.volume_db=-5.
	if AudioServer.get_bus_index("SFX")>=0: audio.bus="SFX"
	parent.add_child(audio)
	audio.finished.connect(audio.queue_free)
	audio.play()

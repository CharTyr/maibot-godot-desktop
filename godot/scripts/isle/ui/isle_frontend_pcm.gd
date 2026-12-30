extends RefCounted
## Small offline voice builder shared by the monitor, title keys and cartridge deck.
## All times are seconds. Only the finished mono streams are cached.

const RATE := 44100
var samples := PackedFloat32Array()


func _init(duration: float) -> void:
	samples.resize(roundi(duration * RATE))


# Shell flex, a short inharmonic rim resonance and the rough edge of the strike.
# The pitch drops as the loaded key bottoms out. A second offset strike gives a latch.
func strike(at: float, hz: float, gain: float, decay: float = 0.010, grit: float = 0.55) -> void:
	var start := roundi(at * RATE)
	var seed := (start + roundi(hz * 17.0)) | 1
	var phase := 0.0
	for i in range(start, mini(samples.size(), start + roundi(7.0 * decay * RATE))):
		var t := float(i - start) / RATE
		var env := exp(-t / decay)
		phase += TAU / RATE * hz * (1.0 + 0.34 * env * env)
		seed = (seed * 1103515245 + 12345) & 0x7fffffff
		var dust := float(seed) / 1073741824.0 - 1.0
		var edge := (0.38 * sin(phase * 2.68) + grit * dust) * env * env
		samples[i] += gain * (1.0 - exp(-t * 3600.0)) * env * (sin(phase) + edge)


# A short bright mallet attack melts into the sustained electric-piano fundamental.
func tine(at: float, hz: float, gain: float, decay: float, attack: float = 0.004) -> void:
	var start := roundi(at * RATE)
	for i in range(start, mini(samples.size(), start + roundi(7.0 * decay * RATE))):
		var t := float(i - start) / RATE
		var ph := TAU * hz * t
		var env := (1.0 - exp(-t / attack)) * exp(-t / decay)
		var body := sin(ph + 0.34 * exp(-t * 19.0) * sin(ph))
		samples[i] += gain * env * (body + 0.17 * sin(3.016 * ph) * exp(-t * 46.0))


# Smooth pitch glide with no phase reset. The two whistles have asymmetric arcs,
# slight vibrato and different attacks, leaving a short breath between them.
func glide(at: float, duration: float, from_hz: float, to_hz: float, gain: float, arc: float = 0.0) -> void:
	var start := roundi(at * RATE)
	var count := roundi(duration * RATE)
	var phase := 0.0
	for j in range(mini(count, samples.size() - start)):
		var u := float(j) / count
		var arch := sin(PI * u)
		var wobble := 0.09 * sin(TAU * (2.7 * u + 0.4 * u * u))
		var hz := lerpf(from_hz, to_hz, u) + arc * arch * (1.0 + wobble)
		phase += TAU * hz / RATE
		samples[start + j] += gain * arch * arch * (1.2 - 0.45 * u) * sin(phase + 0.075 * sin(phase))


func robin(at: float, gain: float, stretch: float = 1.0) -> void:
	glide(at, 0.057 * stretch, 1270.0, 1790.0, gain * 0.79, 295.0)
	glide(at + 0.076 * stretch, 0.084 * stretch, 1620.0, 1150.0, gain, 332.0)


func finish(peak: float, attack_ms: float, release_ms: float, cutoff_hz: float) -> AudioStreamWAV:
	# Second-order Butterworth low pass. Weight the DC estimate by the same cosine
	# window used below so removing the offset keeps both endpoints exactly zero.
	var k := tan(PI * cutoff_hz / RATE)
	var norm := 1.0 / (1.0 + sqrt(2.0) * k + k * k)
	var b0 := k * k * norm
	var a1 := 2.0 * (k * k - 1.0) * norm
	var a2 := (1.0 - sqrt(2.0) * k + k * k) * norm
	var z1 := 0.0
	var z2 := 0.0
	var n := samples.size()
	var attack := maxi(1, roundi(attack_ms * RATE / 1000.0))
	var release := maxi(1, roundi(release_ms * RATE / 1000.0))
	var weights := PackedFloat32Array()
	weights.resize(n)
	var mean := 0.0
	var weight := 0.0
	for i in range(n):
		var x := samples[i] * b0
		var y := x + z1
		if not is_finite(y):
			push_error("Non-finite frontend sample at %d" % i)
			return null
		z1 = 2.0 * x - a1 * y + z2
		z2 = x - a2 * y
		samples[i] = y
		var u := minf(float(i) / attack, float(n - 1 - i) / release)
		weights[i] = 1.0 if u >= 1.0 else 0.5 - 0.5 * cos(PI * u)
		mean += y * weights[i]
		weight += weights[i]
	mean /= weight
	var max_abs := 0.00001
	for i in range(n):
		samples[i] = (samples[i] - mean) * weights[i]
		max_abs = maxf(max_abs, absf(samples[i]))
	var scale := minf(peak, 0.87) * 32767.0 / max_abs
	var pcm := PackedByteArray()
	pcm.resize(n * 2)
	for i in range(n):
		pcm.encode_s16(i * 2, roundi(samples[i] * scale))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.stereo = false
	wav.loop_mode = AudioStreamWAV.LOOP_DISABLED
	wav.data = pcm
	return wav

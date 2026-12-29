extends RefCounted
## Room kit: small noises, made here so that nothing has to be downloaded. Each is made once.

const RATE := 22050
static var _made := {}

static func make(what: String) -> AudioStreamWAV:
	if _made.has(what): return _made[what]
	var long: float = {"ding": 1.4, "clunk": 0.35, "splash": 0.5, "puff": 0.28, "bite": 0.22, "sip": 0.45, "swish": 0.4, "thud": 0.3, "win": 0.9, "whirr": 0.5}.get(what, 0.3)
	var n := int(RATE * long); var bytes := PackedByteArray(); bytes.resize(n * 2); var rng := RandomNumberGenerator.new(); rng.seed = hash(what); var low := 0.0; var low2 := 0.0
	for i in n:
		var t := float(i) / RATE; var noise := rng.randf_range(-1.0, 1.0); var v := 0.0
		match what:
			"ding": v = (sin(TAU * 2093.0 * t) + 0.5 * sin(TAU * 4186.0 * t) * exp(-t * 4.0) + 0.25 * sin(TAU * 6280.0 * t) * exp(-t * 9.0)) * 0.4 * exp(-t * 3.4)
			"clunk": low += (noise - low) * 0.35; v = low * exp(-t * 30.0) + 0.8 * sin(TAU * 130.0 * t) * exp(-t * 18.0) + (low * exp(-(t - 0.14) * 40.0) if t > 0.14 else 0.0)
			"splash": low += (noise - low) * (0.5 - 0.8 * minf(t, 0.5)); v = low * exp(-t * 9.0) * minf(t * 60.0, 1.0)
			"puff": low += (noise - low) * 0.18; v = low * 2.2 * sin(PI * t / long)
			"bite": low += (noise - low) * 0.6; v = low * (exp(-fmod(t, 0.07) * 70.0)) * 0.9 * (1.0 - t / long)
			"sip": low += (noise - low) * 0.12; v = low * 2.0 * (0.6 + 0.4 * sin(TAU * 26.0 * t)) * sin(PI * t / long)
			"swish": low += (noise - low) * 0.3; low2 += (low - low2) * 0.5; v = (low - low2) * 4.0 * sin(PI * t / long)
			"thud": v = sin(TAU * (95.0 - 90.0 * t) * t) * exp(-t * 16.0)
			"win": var f: float = [523.0, 659.0, 784.0, 1047.0][mini(int(t / 0.13), 3)]; v = (1.0 if fmod(t * f, 1.0) < 0.5 else -1.0) * 0.22 * (1.0 - t / long)
			"whirr": v = 0.25 * sin(TAU * 70.0 * t) * (0.6 + 0.4 * sin(TAU * 18.0 * t)) * sin(PI * t / long)
		bytes.encode_s16(i * 2, int(clampf(v, -1.0, 1.0) * 15000.0))
	var w := AudioStreamWAV.new(); w.format = AudioStreamWAV.FORMAT_16_BITS; w.mix_rate = RATE; w.data = bytes; _made[what] = w; return w

extends SceneTree
## Walks a visitor over a pair of escalators without a screen and measures it. Run in a project that uses the kit:
##   godot --headless --path room --script <here>
## Exit code 1 if something is wrong.

class Stub extends Node3D:
	const Build := preload("res://kit/build.gd")
	var js: Variant = null; var mode := "look"; var busy := false; var walker: CharacterBody3D; var held := {}
	func can_move() -> bool: return true
	func stand() -> void: pass

var host: Stub
var ride: Node3D
var failed := 0

func _init() -> void: _run.call_deferred()
func say(ok: bool, what: String, more := "") -> void: failed += 0 if ok else 1; print("ok   " if ok else "FAIL ", what, "  ", more)
func _ticks(n: int) -> void: for i in n: await physics_frame

## Speed along the slope between a quarter and three quarters of the way, with these keys held.
func _speed(lane: float, bits: int, yaw: float, from_top := false) -> float:
	var w: CharacterBody3D = host.walker; w.place(Vector3(0.75 * lane, 1.2 if not from_top else 3.6, -3.35 if not from_top else -8.05), yaw); await _ticks(12); w.test_keys = bits; await _ticks(20)
	var a := w.global_position; await _ticks(30); var b := w.global_position; w.test_keys = 0; return (Vector2(b.z, b.y) - Vector2(a.z, a.y)).length() / 0.5 * (1.0 if b.y > a.y else -1.0)

func _run() -> void:
	host = Stub.new(); root.add_child(host); var w: CharacterBody3D = load("res://kit/walker.gd").new(); w.host = host; host.walker = w; host.add_child(w)
	host.Build.solid(host, Vector3(0, -0.25, 0), Vector3(40, 0.5, 60)); host.Build.solid(host, Vector3(0, 4.35, -21.4), Vector3(20, 0.5, 20)); ride = load("res://kit/ride.gd").new(); host.add_child(ride); ride.setup(host); await _ticks(5)
	var up_still: float = await _speed(1, 0, 0.0); var up_walk: float = await _speed(1, 1, 0.0); var up_against: float = await _speed(1, 2, 0.0, true); var up_run: float = await _speed(1, 1 | 16, 0.0)
	var down_still: float = await _speed(-1, 0, PI, true); var down_walk: float = await _speed(-1, 1, PI, true); var down_against: float = await _speed(-1, 2, PI)
	print("     up: standing %.2f, walking up %.2f, running %.2f, walking down against it %.2f m/s" % [up_still, up_walk, up_run, up_against]); print("     down: standing %.2f, walking down %.2f, walking up against it %.2f m/s" % [down_still, down_walk, down_against])
	say(absf(up_still - 1.0) < 0.1 and absf(down_still + 1.0) < 0.1, "standing still, the stairs carry you at their own speed")
	var plain := up_walk - up_still; say(plain > 2.8 and plain < 4.2 and up_run > up_walk + 1.0, "walking up a rising one adds up"); say(absf((down_still - down_walk) - plain) < 0.5, "and so does walking down a sinking one")
	say(absf((up_still - up_against) - plain) < 0.5 and absf((down_against - down_still) - plain) < 0.5, "against it you are slower by as much")
	for lane in 2: for r: float in [0.0, 0.1, 0.2, 0.3, 0.399]: ride.run = r; for i in 28: var z: float = -ride._step(i, lane).origin.z; if (z < 0.2 or z > 11.2) or (z < 0.21 - 0.001): failed += 1; print("FAIL a step sticks out from under its plate at ", z)
	await _round(); await _low()
	quit(1 if failed else 0)

## A floor whose movement differs from place to place: a turntable, half a radian a second, 2 cm higher than its shape.
func _round() -> void:
	var w: CharacterBody3D = host.walker; var mid := Vector3(30, 0, 0); host.Build.solid(host, Vector3(30, -0.25, 0), Vector3(10, 0.5, 10)); var disc: Node3D = host.Build.post(host, mid, 3.5, 0.4)
	disc.set_meta("carry", func(p: Vector3, dt: float) -> Array: return [mid + (p - mid).rotated(Vector3.UP, 0.5 * dt), 0.5]); disc.set_meta("height", func(_p: Vector3) -> float: return 0.42)
	w.place(Vector3(32, 0.45, 0), 0.0); await _ticks(90); var a := w.global_position - mid; var yaw: float = w.yaw; await _ticks(60); var b := w.global_position - mid
	say(absf(Vector2(a.x, a.z).angle_to(Vector2(b.x, b.z)) + 0.5) < 0.03 and absf(Vector2(b.x, b.z).length() - 2.0) < 0.03, "a floor that turns takes you round with it", "%.2f m from the middle" % Vector2(b.x, b.z).length()); say(absf(w.yaw - yaw - 0.5) < 0.03, "and turns you as fast"); say(absf(w.global_position.y - 0.42) < 0.01, "on its own height", "%.3f" % w.global_position.y)
	w.test_keys = 1; await _ticks(20); w.test_keys = 0; await _ticks(30); say(w.is_on_floor() and w.ridden, "walking on it you stay on it")

## Crouching: under a table one can't get under standing, and nobody stands up into it.
func _low() -> void:
	var w: CharacterBody3D = host.walker; host.Build.solid(host, Vector3(10, 1.3, 10), Vector3(3, 0.1, 3))
	w.place(Vector3(10, 0.05, 13), 0.0); await _ticks(10); w.test_keys = 1; await _ticks(90); say(w.global_position.z > 11.6, "standing, a low board stops you", "%.2f" % w.global_position.z)
	w.test_keys = 1 | 32; await _ticks(90); say(w.global_position.z < 11.2 and w.crouched, "crouching, you get under it", "%.2f" % w.global_position.z); say(absf(w.cam.global_position.y - w.global_position.y - 0.98) < 0.05, "with your eyes low", "%.2f" % (w.cam.global_position.y - w.global_position.y))
	w.test_keys = 0; await _ticks(30); say(w.crouched and w.cam.global_position.y < 1.2 and w.global_position.y < 0.1, "letting go there keeps you down")
	w.test_keys = 1; await _ticks(150); say(not w.crouched and w.global_position.z < 8.6 and w.global_position.y < 0.1, "and you stand up by yourself on the other side", "%.2f" % w.global_position.z); await _ticks(20); say(absf(w.cam.global_position.y - w.global_position.y - 1.62) < 0.05, "at your full height"); w.test_keys = 0

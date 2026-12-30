extends CharacterBody3D
## Room kit: the person walking. Jumps, stands on slopes, and rides anything that moves.
## A floor that carries (an escalator) has the metadata "carry", a velocity in its own space.

const EYE := 1.62
const HIGH := 1.77                  # the eyes need 14 cm above them, or a jump under a low lintel looks through it (see cam.near)
const WALK := 3.6
const RUN := 6.2
const JUMP := 4.6
const GRAVITY := 12.5

var host: Node3D
var cam: Camera3D
var yaw := 0.0
var pitch := 0.0
var spawn := Vector3(0, 0.1, 0)
var seat: Variant = null              # where the eyes are while sitting; the body waits where it stood
var _eye := EYE                      # smoothed, so steps and landings don't jolt
var _drag := -1
var _want_jump := 0.0
var _last_floor := 0.0

func _ready() -> void:
	var c := CollisionShape3D.new(); var s := CapsuleShape3D.new(); s.radius = 0.3; s.height = HIGH; c.shape = s; c.position.y = HIGH * 0.5; add_child(c)
	floor_max_angle = deg_to_rad(46); floor_snap_length = 0.35; platform_on_leave = PLATFORM_ON_LEAVE_ADD_VELOCITY
	cam = Camera3D.new(); cam.fov = 68; cam.near = 0.08; cam.far = 110; cam.top_level = true; add_child(cam); cam.make_current()

func seated() -> bool: return seat is Vector3
func still() -> void: velocity.x = 0; velocity.z = 0
func settle() -> void: _eye = EYE; _follow(0.0)
func jump() -> void: _want_jump = 0.12

func place(p: Vector3, y: float) -> void: seat = null; global_position = p; spawn = p; yaw = y; pitch = 0.0; velocity = Vector3.ZERO; reset_physics_interpolation(); settle()

func _unhandled_input(ev: InputEvent) -> void:
	if not host.can_move(): return
	if ev is InputEventMouseMotion and host.mode == "look": _turn(ev.relative * 0.0023 * (float(host.js.speed) if host.js else 1.0))
	elif ev is InputEventScreenTouch: _drag = ev.index if ev.pressed and _drag < 0 else -1 if not ev.pressed and ev.index == _drag else _drag
	elif ev is InputEventScreenDrag and ev.index == _drag: _turn(ev.relative * 0.0042)
	elif ev is InputEventKey and ev.pressed and not ev.echo and ev.physical_keycode == KEY_SPACE: jump()

func _turn(d: Vector2) -> void: yaw -= d.x; pitch = clampf(pitch - d.y, -1.4, 1.4)

func _physics_process(dt: float) -> void:
	dt = minf(dt, 0.05); var move := Vector2.ZERO
	if host.can_move():
		if Input.is_physical_key_pressed(KEY_W): move.y -= 1.0
		if Input.is_physical_key_pressed(KEY_S): move.y += 1.0
		if Input.is_physical_key_pressed(KEY_D): move.x += 1.0
		if Input.is_physical_key_pressed(KEY_A): move.x -= 1.0
		move.y += Input.get_axis("ui_up", "ui_down"); yaw += Input.get_axis("ui_right", "ui_left") * 1.9 * dt
		if host.js and bool(host.js.touch): move += Vector2(float(host.js.stickX), float(host.js.stickY))
	if seated():
		if move.length() > 0.3 or _want_jump > 0.0: _want_jump = 0.0; host.stand()
		move = Vector2.ZERO
	var v := Vector3(move.x, 0, move.y).limit_length().rotated(Vector3.UP, yaw) * (RUN if Input.is_physical_key_pressed(KEY_SHIFT) else WALK)
	var k := 1.0 - exp(-dt * (14.0 if is_on_floor() else 4.0)); velocity.x = lerpf(velocity.x, v.x, k); velocity.z = lerpf(velocity.z, v.z, k)
	_last_floor = 0.1 if is_on_floor() else _last_floor - dt; _want_jump -= dt
	if _want_jump > 0.0 and _last_floor > 0.0 and host.can_move(): velocity.y = JUMP; _want_jump = 0.0; _last_floor = 0.0
	elif not is_on_floor(): velocity.y -= GRAVITY * dt
	elif velocity.y < 0.0: velocity.y = 0.0
	var carry := _carry(); var before := global_position.y
	velocity += carry; move_and_slide(); velocity.x -= carry.x; velocity.z -= carry.z
	if is_on_floor() and velocity.y > 0.0 and carry != Vector3.ZERO: velocity.y = 0.0
	if global_position.y < -6.0: place(spawn, yaw)
	if is_on_floor() and velocity.y <= 0.0: _eye += clampf(before - global_position.y, -0.3, 0.3) if absf(before - global_position.y) > 0.06 else 0.0

func _carry() -> Vector3:
	if not is_on_floor(): return Vector3.ZERO
	for i in get_slide_collision_count():
		var c := get_slide_collision(i); var o := c.get_collider() as Node3D
		if o and o.has_meta("carry") and c.get_normal().y > 0.5: return o.global_basis.orthonormalized() * (o.get_meta("carry") as Vector3)
	return Vector3.ZERO

func _process(dt: float) -> void:
	if not host.busy: _follow(dt)

func _follow(dt: float) -> void:
	_eye = lerpf(_eye, EYE, 1.0 - exp(-dt * 12.0)) if dt > 0.0 else EYE
	cam.global_transform = Transform3D(Basis.from_euler(Vector3(pitch, yaw, 0)), seat if seated() else global_position + Vector3(0, _eye, 0))

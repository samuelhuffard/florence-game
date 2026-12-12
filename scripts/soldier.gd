class_name Soldier
extends CharacterBody3D
## A German soldier. Street soldiers patrol the city on the nav grid; rooftop sentries walk a
## loop on their roof. They spot you with line of sight inside a view cone (instantly when close,
## after a moment when far), hear gunshots, chase, take cover-less potshots with realistic spread,
## flinch when hit and ragdoll when killed, dropping lire and ammo.

enum S { PATROL, ALERT, COMBAT, DEAD }

const WALK := 1.7
const RUN := 4.3
const VIEW_RANGE := 60.0
const ROOF_VIEW_RANGE := 75.0
const FOV_COS := 0.42          # ~65 degrees either side

var model: HumanModel
var director: Node
var grid: NavGrid
var health := 100.0
var state := S.PATROL
var weapon := "kar98"
var rank := "Soldat"
var roof_points: Array = []     # non-empty: a rooftop sentry
var rng := RandomNumberGenerator.new()

var _path := PackedVector3Array()
var _pi := 0
var _rp := 0
var _wait := 0.0
var _alert_pos := Vector3.ZERO
var _last_seen := Vector3.ZERO
var _since_seen := 99.0
var _spot := 0.0
var _can_see := false
var _perceive_t := 0.0
var _cool := 1.0
var _burst := 0
var _stuck_t := 0.0
var _stuck_ref := Vector3.ZERO
var _look_t := 0.0
var _strafe := 1.0


static func create(at: Vector3, d: Node, g: NavGrid, seed_val: int, roof: Array = []) -> Soldier:
	var s := Soldier.new()
	s.rng.seed = seed_val
	s.director = d
	s.grid = g
	s.roof_points = roof
	s.position = at
	s._build()
	return s


func _build() -> void:
	collision_layer = 1 | 4
	collision_mask = 1
	add_to_group("soldier_dot")
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.35
	cap.height = 1.8
	cs.shape = cap
	cs.position.y = 0.9
	add_child(cs)
	var r := rng.randf()
	var outfit := {"kind": "soldier", "face": rng.randi() % 8, "hat": "helmet",
		"top": Color(0.36, 0.38, 0.33).darkened(rng.randf() * 0.12), "bottom": Color(0.34, 0.36, 0.31)}
	if r < 0.1:
		rank = "Feldwebel"
		weapon = "mp40"
		outfit["kind"] = "officer"
		outfit["hat"] = "cap"
		outfit["top"] = Color(0.33, 0.35, 0.31)
		outfit["bottom"] = Color(0.28, 0.28, 0.27)
		health = 130.0
	elif r < 0.45:
		weapon = "mp40"
		rank = "Gefreiter"
	else:
		weapon = "kar98"
	outfit["gun"] = weapon
	model = HumanModel.create(outfit)
	add_child(model)
	floor_snap_length = 0.4
	rotation.y = rng.randf() * TAU


func _physics_process(delta: float) -> void:
	if state == S.DEAD:
		return
	if not is_on_floor():
		velocity.y -= 9.8 * delta
	else:
		velocity.y = -0.1
	var player: Node3D = director.get("player") if director else null
	var far := player == null or player.global_position.distance_to(global_position) > 140.0
	model.visible = not far
	_perceive_t -= delta
	if _perceive_t <= 0.0:
		_perceive_t = 0.2 if not far else 1.0
		_perceive(player)
	_cool -= delta
	match state:
		S.PATROL:
			_patrol(delta)
		S.ALERT:
			_alert(delta)
		S.COMBAT:
			_combat(delta, player)
	move_and_slide()
	var hv := Vector2(velocity.x, velocity.z)
	model.move_speed = hv.length()
	model.aiming = state == S.COMBAT and hv.length() < 2.0
	# unstick: if we meant to move and haven't, take the next waypoint / a new route
	_stuck_t += delta
	if _stuck_t > 2.0:
		if global_position.distance_to(_stuck_ref) < 0.4 and hv.length() > 0.3:
			_pi += 1
			_rp = (_rp + 1) % maxi(1, roof_points.size())
			if _pi >= _path.size():
				_path = PackedVector3Array()
		_stuck_t = 0.0
		_stuck_ref = global_position
	if global_position.y < -10.0:
		queue_free()


# ------------------------------------------------------------------ senses

func _perceive(player: Node3D) -> void:
	_can_see = false
	if player == null or bool(player.get("dead")):
		if state == S.COMBAT:
			state = S.PATROL
		return
	var eye := global_position + Vector3(0, 1.6, 0)
	var chest := player.global_position + Vector3(0, 1.3, 0)
	var to := chest - eye
	var d := to.length()
	var rng_max := ROOF_VIEW_RANGE if not roof_points.is_empty() else VIEW_RANGE
	if d > rng_max:
		_lose_sight()
		return
	var fwd := -global_transform.basis.z
	var in_cone := fwd.dot(to.normalized()) > FOV_COS or d < 6.0 or state == S.COMBAT
	if not in_cone:
		_lose_sight()
		return
	var q := PhysicsRayQueryParameters3D.create(eye, chest, 1)
	q.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty() and hit["collider"] != player:
		_lose_sight()
		return
	_can_see = true
	# spotting takes a moment unless you're close or already fighting
	_spot += 0.2 * (3.0 if d < 15.0 else 1.0)
	if _spot >= 0.7 or state == S.COMBAT:
		_last_seen = player.global_position
		_since_seen = 0.0
		if state != S.COMBAT:
			state = S.COMBAT
			_cool = rng.randf_range(0.5, 1.1)    # reaction time
			director.call("alert_near", global_position, player.global_position, 30.0)


func _lose_sight() -> void:
	_spot = maxf(0.0, _spot - 0.1)
	if state == S.COMBAT:
		_since_seen += 0.2
		if _since_seen > 3.5:
			hear(_last_seen)


## A noise (gunshot, a comrade shouting) at `pos`: go and look.
func hear(pos: Vector3) -> void:
	if state == S.DEAD or state == S.COMBAT and _since_seen < 3.5:
		return
	state = S.ALERT
	_alert_pos = pos
	_look_t = 0.0
	_path = PackedVector3Array()


# ------------------------------------------------------------------ movement

func _face(dir: Vector3, delta: float, rate: float = 6.0) -> void:
	if Vector2(dir.x, dir.z).length() < 0.01:
		return
	var yaw := atan2(-dir.x, -dir.z)
	rotation.y = lerp_angle(rotation.y, yaw, clampf(rate * delta, 0.0, 1.0))


func _move_to(p: Vector3, speed: float, delta: float) -> bool:
	var to := Vector3(p.x - global_position.x, 0, p.z - global_position.z)
	if to.length() < 0.6:
		velocity.x = 0.0
		velocity.z = 0.0
		return true
	var dir := to.normalized()
	velocity.x = dir.x * speed
	velocity.z = dir.z * speed
	_face(dir, delta)
	return false


func _follow(speed: float, delta: float) -> bool:
	if _pi >= _path.size():
		velocity.x = 0.0
		velocity.z = 0.0
		return true
	if _move_to(_path[_pi], speed, delta):
		_pi += 1
	return _pi >= _path.size()


func _patrol(delta: float) -> void:
	if not roof_points.is_empty():
		var tgt: Vector3 = roof_points[_rp % roof_points.size()]
		if _wait > 0.0:
			_wait -= delta
			velocity.x = 0.0
			velocity.z = 0.0
			return
		if _move_to(tgt, WALK * 0.8, delta):
			_rp = (_rp + 1) % roof_points.size()
			_wait = rng.randf_range(1.0, 4.0)
		return
	if _wait > 0.0:
		_wait -= delta
		velocity.x = 0.0
		velocity.z = 0.0
		return
	if _path.is_empty() or _pi >= _path.size():
		_new_route()
		_wait = rng.randf_range(0.5, 3.0)
		return
	if _follow(WALK, delta):
		_wait = rng.randf_range(1.5, 5.0)


func _new_route() -> void:
	for attempt in 6:
		var c := grid.random_cell(rng)
		var dest := grid.center(c)
		var dd := dest.distance_to(global_position)
		if dd < 20.0 or dd > 90.0:
			continue
		var p := grid.path(global_position, dest)
		if p.size() > 1:
			_path = p
			_pi = 0
			return
	_path = PackedVector3Array()


func _alert(delta: float) -> void:
	if not roof_points.is_empty():
		# sentries stay up top and turn toward the noise
		velocity.x = 0.0
		velocity.z = 0.0
		_face(_alert_pos - global_position, delta, 3.0)
		_look_t += delta
		if _look_t > 8.0:
			state = S.PATROL
		return
	if _path.is_empty():
		_path = grid.path(global_position, _alert_pos)
		_pi = 0
		if _path.is_empty():
			state = S.PATROL
			return
	if _follow(RUN * 0.75, delta):
		_look_t += delta
		rotation.y += delta * 0.8
		if _look_t > 6.0:
			state = S.PATROL
			_path = PackedVector3Array()


func _combat(delta: float, player: Node3D) -> void:
	if player == null:
		state = S.PATROL
		return
	var to := player.global_position - global_position
	_face(to, delta, 8.0)
	model.aim_pitch = atan2(to.y + 0.3, Vector2(to.x, to.z).length())
	if _can_see:
		# side-step a little while shooting
		var side := global_transform.basis.x * _strafe
		var d := to.length()
		if roof_points.is_empty() and d > 8.0:
			velocity.x = side.x * 0.8
			velocity.z = side.z * 0.8
			if rng.randf() < 0.01:
				_strafe = -_strafe
		else:
			velocity.x = 0.0
			velocity.z = 0.0
		if _cool <= 0.0:
			_shoot(player)
	else:
		# go to where we last saw them
		if roof_points.is_empty():
			if _path.is_empty() or _path.size() > 0 and _path[_path.size() - 1].distance_to(_last_seen) > 6.0:
				_path = grid.path(global_position, _last_seen)
				_pi = 0
			_follow(RUN, delta)
		else:
			velocity.x = 0.0
			velocity.z = 0.0


func _shoot(player: Node3D) -> void:
	var d: Dictionary = Weapons.DATA[weapon]
	var auto: bool = d["auto"]
	if auto:
		if _burst <= 0:
			_burst = rng.randi_range(3, 6)
		_burst -= 1
		_cool = float(d["rate"]) if _burst > 0 else rng.randf_range(0.7, 1.4)
	else:
		_cool = float(d["rate"]) + rng.randf_range(0.2, 1.0)
	var muzzle := global_position + Vector3(0, 1.45, 0) - global_transform.basis.z * 0.7
	if model.gun:
		var m: Node3D = model.gun.get_node_or_null("muzzle")
		if m:
			muzzle = m.global_position
	var chest := player.global_position + Vector3(0, 1.25, 0)
	var dist := muzzle.distance_to(chest)
	var base := 0.5 if not auto else 0.22
	var pv: Vector3 = player.get("velocity")
	var moving := Vector2(pv.x, pv.z).length() > 4.0
	var p := base * clampf(1.2 - dist / 80.0, 0.12, 1.0) * (0.6 if moving else 1.0)
	var end := chest
	if rng.randf() < p:
		player.call("take_damage", float(d["damage"]) * rng.randf_range(0.85, 1.15), chest, (chest - muzzle).normalized(), self)
	else:
		var miss := chest + Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.8, 1.0), rng.randf_range(-1, 1)).normalized() * rng.randf_range(0.6, 1.8)
		var dir := (miss - muzzle).normalized()
		var q := PhysicsRayQueryParameters3D.create(muzzle, muzzle + dir * float(d["range"]), 1)
		q.exclude = [get_rid()]
		var hit := get_world_3d().direct_space_state.intersect_ray(q)
		end = muzzle + dir * 60.0
		if not hit.is_empty():
			end = hit["position"]
			FX.burst(self, end, hit["normal"], "dust")
	FX.tracer(self, muzzle, end)
	FX.muzzle_flash(self, muzzle, (end - muzzle).normalized())
	FX.sound(self, muzzle, "smg" if auto else "rifle", -2.0)
	model.shoot_kick()


# ------------------------------------------------------------------ damage

## Returns true if this hit killed the soldier.
func take_damage(amount: float, point: Vector3, dir: Vector3, source: Node) -> bool:
	if state == S.DEAD:
		return false
	var headshot := point.y - global_position.y > 1.47
	if headshot:
		amount *= 2.5
	health -= amount
	FX.burst(self, point, -dir, "blood")
	model.flinch(dir)
	if source != null and source.is_in_group("player"):
		_last_seen = source.global_position
		_since_seen = 0.0
		_spot = 1.0
		if state != S.COMBAT:
			state = S.COMBAT
			_cool = rng.randf_range(0.3, 0.8)
	if health <= 0.0:
		_die(dir, point, amount, headshot, source)
		return true
	return false


func _die(dir: Vector3, point: Vector3, amount: float, headshot: bool, source: Node) -> void:
	state = S.DEAD
	collision_layer = 0
	collision_mask = 0
	var impulse := dir.normalized() * (6.0 + amount * 0.12) + Vector3.UP * 2.0
	model.die(impulse, point)
	FX.gore_death(self, point, dir, headshot, global_position.y)
	# loot
	var world := get_tree().current_scene if get_tree().current_scene else get_tree().root
	world.add_child(Coin.create(global_position + Vector3(0, 0.5, 0), rng.randi_range(8, 22)))
	if rng.randf() < 0.55:
		world.add_child(AmmoPickup.create(global_position + Vector3(0.6, 0.3, 0.3), "ammo_rifle" if weapon == "kar98" else "ammo_pistol"))
	# the soldier's weapon lies where he fell: walk up and press E to take it
	var drop := weapon
	if rank == "Feldwebel" and rng.randf() < 0.6:
		drop = "luger"
	if rng.randf() < 0.75:
		world.add_child(WeaponPickup.create(global_position + Vector3(-0.5, 0.12, 0.2), drop))
	if director:
		director.call("on_killed", self, headshot, source)
	queue_free()

class_name PlayerCombat
extends Node
## The player's weapons: hotbar, shooting, aiming down sights, reloading, the knife, Molotovs,
## and the first-person view model (arms + gun) with sway, bob and recoil.
##
##   1-5 / mouse wheel   pick a weapon        LMB   fire / stab / throw
##   RMB                 aim down sights       R     reload

const HIP_POS := Vector3(0.2, -0.25, -0.5)

var player: CharacterBody3D
var current := "knife"
var mags := {}
var ads := false
var spread_now := 1.0          # degrees, drives the HUD crosshair
var last_shot_time := -10.0
var reloading := false
var hits := 0
var kills := 0

var viewmodel: Node3D
var _vm_gun: Node3D
var _vm_arms: Array = []
var _cool := 0.0
var _reload_t := 0.0
var _trigger_prev := false
var _kick := 0.0
var _swing := 0.0
var _bob := 0.0
var _sway := Vector2.ZERO
var _ads_k := 0.0
var _time := 0.0


func setup(p: CharacterBody3D) -> void:
	player = p
	viewmodel = Node3D.new()
	viewmodel.name = "ViewModel"
	(p.get("camera") as Camera3D).add_child(viewmodel)
	select(_best_weapon())


func _best_weapon() -> String:
	var best := "knife"
	var best_dmg := 0.0
	for id in hotbar():
		var d: Dictionary = Weapons.DATA[id]
		if d.get("throw", false) or d.get("melee", false):
			continue
		var score := float(d["damage"]) * float(d.get("pellets", 1)) / maxf(float(d["rate"]), 0.08)
		if score > best_dmg:
			best_dmg = score
			best = id
	return best


## Owned weapons in hotbar order.
func hotbar() -> Array:
	var out: Array = []
	for id in Weapons.DATA:
		if Game.count(id) > 0:
			out.append(id)
	out.sort_custom(func(a, b) -> bool:
		var sa: int = Weapons.DATA[a]["slot"]
		var sb: int = Weapons.DATA[b]["slot"]
		return sa < sb if sa != sb else String(a) < String(b))
	return out


func select(id: String) -> void:
	if not Weapons.DATA.has(id):
		return
	current = id
	reloading = false
	_cool = 0.25
	if not mags.has(id):
		mags[id] = 0
		_top_up(id)
	_build_viewmodel()
	var body = player.get("body")
	if body != null:
		(body as HumanModel).set_gun("" if id == "knife" and false else id)


func select_slot(slot: int) -> void:
	# pressing a slot key again steps through the weapons in that slot
	var in_slot: Array = []
	for id in hotbar():
		if int(Weapons.DATA[id]["slot"]) == slot:
			in_slot.append(id)
	if in_slot.is_empty():
		return
	var i := in_slot.find(current)
	select(in_slot[(i + 1) % in_slot.size()] if i >= 0 else in_slot[0])


func cycle(dir: int) -> void:
	var hb := hotbar()
	if hb.is_empty():
		return
	var i := hb.find(current)
	select(hb[(i + dir + hb.size()) % hb.size()])


## Fill an empty magazine from loose ammo (used when first picking a gun up).
func _top_up(id: String) -> void:
	var d: Dictionary = Weapons.DATA[id]
	var cap: int = d["mag"]
	if cap <= 0:
		return
	var kind: String = d["ammo"]
	var take := mini(cap - int(mags[id]), int(Game.ammo.get(kind, 0)))
	mags[id] = int(mags[id]) + take
	Game.ammo[kind] = int(Game.ammo.get(kind, 0)) - take


func ammo_text() -> String:
	var d: Dictionary = Weapons.DATA[current]
	if d.get("melee", false):
		return ""
	if d.get("throw", false):
		return "%d" % Game.count(current)
	return "%d  /  %d" % [int(mags.get(current, 0)), int(Game.ammo.get(String(d["ammo"]), 0))]


func _btn(action: String, button: MouseButton) -> bool:
	var sim: Dictionary = player.get("sim")
	if not sim.is_empty():
		return bool(sim.get(action, false))
	var hud = player.get("hud")
	if hud != null and hud.panel_open:
		return false
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return false
	return Input.is_mouse_button_pressed(button)


func _physics_process(delta: float) -> void:
	_time += delta
	if player == null or bool(player.get("dead")):
		return
	# hotbar can lose the current weapon (thrown last molotov)
	if Game.count(current) <= 0:
		select(_best_weapon())
	_cool = maxf(0.0, _cool - delta)
	var state: int = player.get("state")
	var busy := state != 0     # climbing, mantling, on a ladder
	var d: Dictionary = Weapons.DATA[current]
	ads = _btn("ads", MOUSE_BUTTON_RIGHT) and not busy and not d.get("melee", false) and not d.get("throw", false) and not reloading
	_ads_k = move_toward(_ads_k, 1.0 if ads else 0.0, delta * 6.0)

	if reloading:
		_reload_t -= delta
		if _reload_t <= 0.0:
			reloading = false
			var cap: int = d["mag"]
			var kind: String = d["ammo"]
			var n := mini(cap - int(mags[current]), int(Game.ammo.get(kind, 0)))
			mags[current] = int(mags[current]) + n
			Game.ammo[kind] = int(Game.ammo.get(kind, 0)) - n
			Game.changed.emit()

	var trigger := _btn("fire", MOUSE_BUTTON_LEFT) and not busy
	var sim: Dictionary = player.get("sim")
	if (not sim.is_empty() and bool(sim.get("reload", false))) or (sim.is_empty() and Input.is_physical_key_pressed(KEY_R) and not _hud_open()):
		start_reload()
	if trigger and _cool <= 0.0 and not reloading:
		if bool(d["auto"]) or not _trigger_prev:
			_fire(d)
	_trigger_prev = trigger

	# crosshair spread: base, + movement, + recent shots, - aiming
	var speed := Vector2(player.velocity.x, player.velocity.z).length()
	var base: float = maxf(0.6, float(d["spread"]))
	var target := base * (1.0 + speed * 0.12) * (0.35 if ads else 1.0)
	if not player.is_on_floor():
		target *= 1.8
	spread_now = lerpf(spread_now, target, clampf(delta * 10.0, 0.0, 1.0))
	_animate_viewmodel(delta, speed)


func _hud_open() -> bool:
	var hud = player.get("hud")
	return hud != null and hud.panel_open


func start_reload() -> void:
	var d: Dictionary = Weapons.DATA[current]
	var cap: int = d["mag"]
	if cap <= 0 or reloading or int(mags.get(current, 0)) >= cap:
		return
	if int(Game.ammo.get(String(d["ammo"]), 0)) <= 0:
		return
	reloading = true
	_reload_t = float(d["reload"])
	FX.sound(player, player.global_position, "reload", -6.0)


func _cam() -> Camera3D:
	return player.call("active_camera")


func _muzzle() -> Vector3:
	var tp: bool = player.get("third_person")
	if tp:
		var body = player.get("body")
		if body != null and (body as HumanModel).gun != null:
			var m: Node3D = (body as HumanModel).gun.get_node_or_null("muzzle")
			if m:
				return m.global_position
	if _vm_gun:
		var m: Node3D = _vm_gun.get_node_or_null("muzzle")
		if m:
			return m.global_position
	return _cam().global_position


func _fire(d: Dictionary) -> void:
	if d.get("melee", false):
		_melee(d)
		return
	if d.get("throw", false):
		_throw()
		return
	if int(mags.get(current, 0)) <= 0:
		FX.sound(player, player.global_position, "click", -8.0)
		_cool = 0.25
		start_reload()
		return
	mags[current] = int(mags[current]) - 1
	_cool = float(d["rate"])
	last_shot_time = _time
	var cam := _cam()
	var from := cam.global_position
	var fwd := -cam.global_transform.basis.z
	var s := deg_to_rad(spread_now)
	fwd = fwd.rotated(cam.global_transform.basis.x, randf_range(-s, s)).rotated(cam.global_transform.basis.y, randf_range(-s, s))
	var to := from + fwd * float(d["range"])
	var muzzle := _muzzle()
	var pellets: int = int(d.get("pellets", 1))
	for pi in pellets:
		var dir := fwd
		if pi > 0 or pellets > 1:
			# a shotgun blast fans out around the aim line
			var sp := deg_to_rad(float(d["spread"]) * 0.9)
			dir = fwd.rotated(cam.global_transform.basis.x, randf_range(-sp, sp)).rotated(cam.global_transform.basis.y, randf_range(-sp, sp))
		var pto := from + dir * float(d["range"])
		var q := PhysicsRayQueryParameters3D.create(from, pto, 1 | 4)
		q.exclude = [player.get_rid()]
		var hit := player.get_world_3d().direct_space_state.intersect_ray(q)
		var end := pto
		if not hit.is_empty():
			end = hit["position"]
			var col: Object = hit["collider"]
			if col != null and col.has_method("take_damage"):
				var killed: bool = col.call("take_damage", float(d["damage"]), end, dir, player)
				hits += 1
				var hud = player.get("hud")
				if hud:
					hud.hitmarker(killed)
				if killed:
					kills += 1
			else:
				FX.burst(player, end, hit["normal"], "dust")
		FX.tracer(player, muzzle, end)
	FX.muzzle_flash(player, muzzle, fwd)
	var snd := "rifle" if (int(d["slot"]) == 3 or pellets > 1) else ("smg" if bool(d["auto"]) else "pistol")
	FX.sound(player, player.global_position, snd)
	EnemyDirector.noise(player, player.global_position, 70.0)
	player.call("add_recoil", float(d["recoil"]))
	_kick = 1.0
	var body = player.get("body")
	if body != null:
		(body as HumanModel).shoot_kick()


func _melee(d: Dictionary) -> void:
	_cool = float(d["rate"])
	_swing = 1.0
	var cam := _cam()
	var from := cam.global_position
	var to := from - cam.global_transform.basis.z * float(d["range"])
	var q := PhysicsRayQueryParameters3D.create(from, to, 1 | 4)
	q.exclude = [player.get_rid()]
	var hit := player.get_world_3d().direct_space_state.intersect_ray(q)
	FX.sound(player, player.global_position, "knife", -4.0)
	if not hit.is_empty():
		var col: Object = hit["collider"]
		if col != null and col.has_method("take_damage"):
			var killed: bool = col.call("take_damage", float(d["damage"]), hit["position"], -cam.global_transform.basis.z, player)
			var hud = player.get("hud")
			if hud:
				hud.hitmarker(killed)
			if killed:
				kills += 1


func _throw() -> void:
	if not Game.take("molotov"):
		return
	_cool = 1.0
	_swing = 1.0
	var cam := _cam()
	var dir := -cam.global_transform.basis.z
	Molotov.throw(player, cam.global_position + dir * 0.6, dir * 15.0 + Vector3.UP * 3.0)


# ------------------------------------------------------------------ view model

func _build_viewmodel() -> void:
	for c in viewmodel.get_children():
		c.queue_free()
	_vm_arms.clear()
	_vm_gun = Weapons.build_model(current)
	viewmodel.add_child(_vm_gun)
	for c in _vm_gun.get_children():
		if c is MeshInstance3D:
			(c as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# forearms in the partisan's brown jacket, hands reaching for the grips
	var sleeve := StandardMaterial3D.new()
	sleeve.albedo_color = Color(0.32, 0.22, 0.14)
	sleeve.roughness = 0.95
	var skin := StandardMaterial3D.new()
	skin.albedo_color = Color(0.86, 0.68, 0.56)
	skin.roughness = 0.7
	for marker in ["grip", "fore"]:
		var m: Node3D = _vm_gun.get_node_or_null(marker)
		if m == null:
			continue
		var arm := Node3D.new()
		viewmodel.add_child(arm)
		var fore := MeshInstance3D.new()
		var cm := CapsuleMesh.new()
		cm.radius = 0.034
		cm.height = 0.36
		fore.mesh = cm
		fore.material_override = sleeve
		fore.rotation.x = PI * 0.5
		fore.position = Vector3(0, 0, 0.2)
		fore.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		arm.add_child(fore)
		var hand := MeshInstance3D.new()
		var hb := BoxMesh.new()
		hb.size = Vector3(0.07, 0.05, 0.1)
		hand.mesh = hb
		hand.material_override = skin
		hand.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		arm.add_child(hand)
		_vm_arms.append([arm, m, marker])
	_animate_viewmodel(0.0, 0.0)


func add_sway(rel: Vector2) -> void:
	_sway += rel * 0.0006


func _animate_viewmodel(delta: float, speed: float) -> void:
	if _vm_gun == null:
		return
	_kick = move_toward(_kick, 0.0, delta * 9.0)
	_swing = move_toward(_swing, 0.0, delta * 3.5)
	_sway = _sway.lerp(Vector2.ZERO, clampf(delta * 8.0, 0.0, 1.0))
	_bob += delta * speed * 1.4
	var bob_amt := clampf(speed / 5.0, 0.0, 1.5) * (1.0 - _ads_k * 0.85)
	var d: Dictionary = Weapons.DATA[current]
	var ads_pos := Vector3(0.0, -0.075, -0.3) if not d.get("pistol", false) else Vector3(0.0, -0.06, -0.36)
	var pos := HIP_POS.lerp(ads_pos, _ads_k)
	pos += Vector3(sin(_bob) * 0.012, absf(cos(_bob)) * 0.012, 0) * bob_amt
	pos += Vector3(-_sway.x, _sway.y, 0) * (1.0 - _ads_k * 0.7)
	pos.z += _kick * 0.06
	if reloading:
		pos.y -= 0.1
	_vm_gun.position = pos
	_vm_gun.rotation = Vector3(_kick * 0.08 - (0.25 if reloading else 0.0) - _swing * 0.9, _swing * 0.6, 0.55 if reloading else 0.0)
	# place the forearms so the hands sit on the grips
	for entry in _vm_arms:
		var arm: Node3D = entry[0]
		var marker: Node3D = entry[1]
		var hand_pos: Vector3 = viewmodel.to_local(marker.global_position)
		var is_grip: bool = entry[2] == "grip"
		var elbow := hand_pos + (Vector3(0.12, -0.18, 0.3) if is_grip else Vector3(-0.15, -0.2, 0.28))
		arm.position = hand_pos
		var dir := (elbow - hand_pos).normalized()
		arm.basis = Basis.looking_at(-dir, Vector3.UP)

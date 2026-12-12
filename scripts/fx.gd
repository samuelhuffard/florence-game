class_name FX
extends RefCounted
## Combat effects: tracers, muzzle flashes, impact puffs, blood, and synthesized sounds.
## Sounds are generated in code at first use (noise bursts and thumps), so no audio files.

static var _sounds := {}
static var _mats := {}


static func _world(n: Node) -> Node:
	var t := n.get_tree()
	return t.current_scene if t.current_scene else t.root


static func _emissive(c: Color, energy: float) -> StandardMaterial3D:
	var key := "%s_%.1f" % [c.to_html(), energy]
	if not _mats.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = c
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = energy
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_mats[key] = m
	return _mats[key]


static func tracer(n: Node, from: Vector3, to: Vector3) -> void:
	var d := to - from
	var length := d.length()
	if length < 0.5:
		return
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.012, 0.012, minf(length, 6.0))
	mi.mesh = bm
	mi.material_override = _emissive(Color(1.0, 0.85, 0.45, 0.9), 4.0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_world(n).add_child(mi)
	var start := from + d.normalized() * minf(1.5, length * 0.3)
	mi.global_position = start
	mi.look_at(start + d, Vector3.UP if absf(d.normalized().y) < 0.98 else Vector3.RIGHT)
	var tw := mi.create_tween()
	var end_pos := to - d.normalized() * minf(length, 6.0) * 0.5
	tw.tween_property(mi, "global_position", end_pos, clampf(length / 400.0, 0.02, 0.25))
	tw.tween_callback(mi.queue_free)


static func muzzle_flash(n: Node, at: Vector3, dir: Vector3) -> void:
	var root := Node3D.new()
	_world(n).add_child(root)
	root.global_position = at
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.07
	sm.height = 0.14
	mi.mesh = sm
	mi.scale = Vector3(1, 1, 2.2)
	mi.material_override = _emissive(Color(1.0, 0.75, 0.3, 0.95), 6.0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)
	if dir.length() > 0.01:
		root.look_at(at + dir, Vector3.UP if absf(dir.normalized().y) < 0.98 else Vector3.RIGHT)
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.75, 0.4)
	light.light_energy = 3.0
	light.omni_range = 5.0
	root.add_child(light)
	var t := root.get_tree().create_timer(0.05)
	t.timeout.connect(root.queue_free)


## kind: "dust" | "blood" | "spark" | "fire"
static func burst(n: Node, at: Vector3, normal: Vector3, kind: String = "dust") -> void:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.emitting = true
	p.explosiveness = 0.95
	p.amount = 10
	p.lifetime = 0.5
	var bm := BoxMesh.new()
	bm.size = Vector3(0.04, 0.04, 0.04)
	p.mesh = bm
	p.direction = normal if normal.length() > 0.01 else Vector3.UP
	p.spread = 35.0
	p.initial_velocity_min = 1.0
	p.initial_velocity_max = 3.2
	p.gravity = Vector3(0, -6, 0)
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.4
	var mat := StandardMaterial3D.new()
	match kind:
		"blood":
			mat.albedo_color = Color(0.45, 0.02, 0.02)
			p.amount = 16
		"spark":
			mat = _emissive(Color(1.0, 0.8, 0.4), 5.0)
			p.lifetime = 0.25
		"fire":
			mat = _emissive(Color(1.0, 0.45, 0.1), 3.0)
			p.gravity = Vector3(0, 2.5, 0)
			p.lifetime = 0.9
			p.amount = 24
		_:
			mat.albedo_color = Color(0.55, 0.5, 0.44)
	p.material_override = mat
	_world(n).add_child(p)
	p.global_position = at
	var t := p.get_tree().create_timer(1.6)
	t.timeout.connect(p.queue_free)


## Mature gore: a heavy spray, and a pool that spreads on the ground and stays for a while.
static func gore_death(n: Node, at: Vector3, dir: Vector3, headshot: bool, floor_y: float) -> void:
	burst(n, at, -dir, "blood")
	burst(n, at + Vector3(0, 0.1, 0), Vector3.UP, "blood")
	if headshot:
		burst(n, at, Vector3.UP + dir * 0.5, "blood")
		burst(n, at, dir, "blood")
	blood_pool(n, Vector3(at.x, floor_y, at.z), 1.0 if headshot else 0.8)


static func blood_pool(n: Node, at: Vector3, size: float) -> void:
	var w := _world(n)
	var old := w.get_tree().get_nodes_in_group("blood_pool")
	if old.size() > 70:
		for i in 10:
			(old[i] as Node).queue_free()
	var mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(1.4, 1.4)
	mi.mesh = pm
	if not _mats.has("pool"):
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.32, 0.01, 0.01, 0.9)
		m.roughness = 0.25
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		_mats["pool"] = m
	mi.material_override = _mats["pool"]
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.add_to_group("blood_pool")
	w.add_child(mi)
	mi.global_position = at + Vector3(0, 0.025, 0)
	mi.rotation.y = randf() * TAU
	mi.scale = Vector3(0.15, 1, 0.15)
	var target := size * randf_range(0.9, 1.4)
	var tw := mi.create_tween()
	tw.tween_property(mi, "scale", Vector3(target, 1, target * randf_range(0.7, 1.0)), 6.0).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


# ------------------------------------------------------------------ sound

static func _make_sound(kind: String) -> AudioStreamWAV:
	var rate := 22050
	var dur := 0.4
	match kind:
		"rifle":
			dur = 0.9
		"pistol":
			dur = 0.45
		"smg":
			dur = 0.3
		"hit":
			dur = 0.15
		"click":
			dur = 0.05
		"reload":
			dur = 0.5
		"hurt":
			dur = 0.25
		"knife":
			dur = 0.2
		"fire":
			dur = 1.2
	var n := int(rate * dur)
	var data := PackedByteArray()
	data.resize(n * 2)
	var lp := 0.0
	var lp2 := 0.0
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(kind)
	for i in n:
		var t := float(i) / rate
		var noise := rng.randf_range(-1.0, 1.0)
		var v := 0.0
		match kind:
			"rifle", "pistol", "smg":
				var decay := 22.0 if kind == "smg" else (9.0 if kind == "rifle" else 14.0)
				var env := exp(-t * decay)
				lp = lp + (noise - lp) * (0.55 if kind != "rifle" else 0.4)
				var crack := lp * env
				var thump := sin(TAU * (70.0 - t * 40.0) * t) * exp(-t * 18.0)
				lp2 = lp2 + (noise - lp2) * 0.05
				var tail := lp2 * exp(-t * 4.0) * (0.6 if kind == "rifle" else 0.3)
				v = crack * 0.9 + thump * 0.8 + tail
			"hit":
				v = sin(TAU * 110.0 * t) * exp(-t * 30.0) + noise * 0.3 * exp(-t * 50.0)
			"click":
				v = noise * exp(-t * 200.0)
			"reload":
				for c in [0.0, 0.18, 0.32]:
					if t > c:
						v += rng.randf_range(-1, 1) * exp(-(t - c) * 120.0)
			"hurt":
				v = sin(TAU * (180.0 - t * 200.0) * t) * exp(-t * 10.0) * 0.6 + noise * 0.15 * exp(-t * 20.0)
			"knife":
				lp = lp + (noise - lp) * 0.25
				v = lp * sin(PI * t / dur) * 0.8
			"fire":
				lp = lp + (noise - lp) * 0.08
				v = lp * 0.7 * (1.0 - t / dur)
		data.encode_s16(i * 2, int(clampf(v, -1.0, 1.0) * 30000.0))
	var s := AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_16_BITS
	s.mix_rate = rate
	s.stereo = false
	s.data = data
	return s


static func sound(n: Node, at: Vector3, kind: String, volume_db: float = 0.0) -> void:
	if DisplayServer.get_name() == "headless":
		return
	if not _sounds.has(kind):
		_sounds[kind] = _make_sound(kind)
	var p := AudioStreamPlayer3D.new()
	p.stream = _sounds[kind]
	p.volume_db = volume_db
	p.unit_size = 12.0
	p.max_distance = 220.0
	p.pitch_scale = randf_range(0.93, 1.07)
	_world(n).add_child(p)
	p.global_position = at
	p.play()
	p.finished.connect(p.queue_free)

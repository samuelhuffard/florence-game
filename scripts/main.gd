extends Node3D
## Entry point: sky and light, the Florence map, and the player.
## Debug: run with `-- --overview` to look at the whole map from above instead.

const PLAYER_SCRIPT := preload("res://scripts/player.gd")
const MAP_SCRIPT := preload("res://scripts/florence_map.gd")


func _ready() -> void:
	_build_environment()
	var city := Node3D.new()
	city.name = "Florence"
	city.set_script(MAP_SCRIPT)
	add_child(city)
	_city = city
	if not "--lineup" in OS.get_cmdline_user_args() and not "--no-enemies" in OS.get_cmdline_user_args():
		var director := EnemyDirector.new()
		director.name = "Director"
		director.city = city
		add_child(director)

	_stats_mode = "--stats" in OS.get_cmdline_user_args()
	var debug_cam := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--cam="):
			debug_cam = arg.trim_prefix("--cam=")
	if "--lineup" in OS.get_cmdline_user_args():
		_lineup()
		return
	if "--overview" in OS.get_cmdline_user_args():
		_overview_camera()
	elif debug_cam != "":
		_debug_camera(debug_cam)
	else:
		_spawn_player()


var _stat_frames := 0
var _stat_time := 0.0
var _stats_mode := false


## Debug: `-- --stats` prints average FPS, draw calls and triangle count after 4 seconds, then quits.
func _process(delta: float) -> void:
	_shot_tick()
	if not _stats_mode:
		return
	_stat_time += delta
	_stat_frames += 1
	if _stat_time > 1.5 and _stat_frames > 20 and _stat_time < 99999.0:
		pass
	if _stat_time >= 4.0:
		var rs := RenderingServer
		print("STATS fps=%.1f  draw_calls=%d  primitives=%d  objects=%d" % [
			_stat_frames / _stat_time,
			rs.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
			rs.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME),
			rs.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME)])
		get_tree().quit()


func _build_environment() -> void:
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color(0.35, 0.50, 0.75)
	sky_material.sky_horizon_color = Color(0.85, 0.78, 0.68)
	sky_material.ground_horizon_color = Color(0.80, 0.74, 0.66)
	var sky := Sky.new()
	sky.sky_material = sky_material
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.66, 0.62, 0.58)
	env.ambient_light_energy = 0.75
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_white = 6.0
	env.ssao_enabled = true
	env.ssao_radius = 1.6
	env.ssao_intensity = 2.2
	env.ssao_power = 1.6
	env.glow_enabled = true
	env.glow_intensity = 0.35
	env.glow_bloom = 0.04
	env.adjustment_enabled = true
	env.adjustment_saturation = 0.95
	env.adjustment_contrast = 1.08
	env.fog_enabled = true
	env.fog_light_color = Color(0.82, 0.77, 0.70)
	env.fog_density = 0.0022
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40.0, -60.0, 0.0)
	sun.light_color = Color(1.0, 0.93, 0.80)
	sun.shadow_enabled = true
	sun.light_energy = 1.2
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_max_distance = 220.0
	sun.shadow_blur = 1.5
	add_child(sun)


var _city: Node3D


## You start inside the safe house, facing its briefing board.
func _spawn_player() -> void:
	var player := CharacterBody3D.new()
	player.set_script(PLAYER_SCRIPT)
	player.position = _city.get("spawn_pos")
	player.rotation_degrees.y = _city.get("spawn_yaw")
	# debug: --pos=x,y,z,yaw  --give  --weapon=id  --tp  --pitch=deg
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--pos="):
			var v := a.trim_prefix("--pos=").split_floats(",")
			player.position = Vector3(v[0], v[1], v[2])
			player.rotation_degrees.y = v[3] if v.size() > 3 else 0.0
		if a == "--give":
			for id in ["beretta", "carcano", "sten", "lupara", "thompson", "garand", "luger"]:
				Game.add_item(id)
			Game.add_item("molotov", 3)
			Game.add_item("ammo_pistol", 6)
			Game.add_item("ammo_rifle", 4)
			Game.add_item("elmetto")
	add_child(player)
	if "--map" in OS.get_cmdline_user_args():
		player.hud.call_deferred("toggle_map")
	if not "--no-missions" in OS.get_cmdline_user_args():
		var mm := MissionManager.new()
		mm.name = "Missions"
		mm.city = _city
		mm.director = get_node_or_null("Director")
		mm.player = player
		for a in OS.get_cmdline_user_args():
			if a.begins_with("--mission="):
				mm.first = int(a.trim_prefix("--mission="))
		add_child(mm)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--weapon="):
			player.combat.select(a.trim_prefix("--weapon="))
		if a == "--tp":
			player.toggle_view()
		if a.begins_with("--pitch="):
			player.head.rotation_degrees.x = float(a.trim_prefix("--pitch="))
		if a == "--autofire":
			player.sim = {"fire": true}
		if a == "--duel":
			_duel.call_deferred(player)


func _overview_camera() -> void:
	_set_fog(false)
	var cam := Camera3D.new()
	cam.far = 1000.0
	add_child(cam)
	cam.position = Vector3(-40, 190, 190)
	cam.look_at(Vector3(0, 0, 0))
	cam.current = true


## Debug: `--cam=x,y,z,tx,ty,tz` puts a camera at (x,y,z) looking at (tx,ty,tz).
func _debug_camera(spec: String) -> void:
	var v := spec.split_floats(",")
	var cam := Camera3D.new()
	cam.far = 1000.0
	add_child(cam)
	cam.position = Vector3(v[0], v[1], v[2])
	cam.look_at(Vector3(v[3], v[4], v[5]), Vector3.UP if absf(v[0] - v[3]) + absf(v[2] - v[5]) > 1.0 else Vector3(0, 0, -1))
	cam.current = true
	if v[1] > 150.0:
		_set_fog(false)


func _set_fog(on: bool) -> void:
	for child in get_children():
		if child is WorldEnvironment:
			child.environment.fog_enabled = on


## Debug: `-- --lineup [--lineup-close]` shows the character models in the piazza.
func _lineup() -> void:
	var outfits := [
		{"kind": "soldier", "face": 1, "hat": "helmet", "gun": "kar98", "top": Color(0.36, 0.38, 0.33)},
		{"kind": "soldier", "face": 3, "hat": "helmet", "gun": "mp40", "top": Color(0.36, 0.38, 0.33)},
		{"kind": "officer", "face": 6, "hat": "cap", "gun": "mp40", "top": Color(0.33, 0.35, 0.31), "bottom": Color(0.3, 0.3, 0.3)},
		{"kind": "partisan", "face": 0, "hat": "beret", "gun": "sten", "top": Color(0.35, 0.25, 0.16), "bottom": Color(0.25, 0.24, 0.22), "scarf": Color(0.7, 0.1, 0.08)},
		{"kind": "civilian", "face": 2, "hat": "fedora", "gun": "", "top": Color(0.25, 0.25, 0.3), "bottom": Color(0.2, 0.2, 0.22)},
		{"kind": "civilian", "face": 4, "hat": "none", "gun": "", "top": Color(0.6, 0.55, 0.45), "bottom": Color(0.3, 0.25, 0.2)},
	]
	var close := "--lineup-close" in OS.get_cmdline_user_args()
	var base := Vector3(-86, 0, 22)
	for i in outfits.size():
		var h := HumanModel.create(outfits[i])
		add_child(h)
		h.position = base + Vector3(0, 0, -5.0 + i * 1.6)
		h.rotation.y = -PI * 0.5   # face +X, toward the camera
		h.move_speed = [0.0, 1.5, 0.0, 4.5, 1.3, 0.0][i]
		h.aiming = i == 0 or i == 2
	var cam := Camera3D.new()
	add_child(cam)
	if close:
		var idx := 0
		for a in OS.get_cmdline_user_args():
			if a.begins_with("--who="):
				idx = int(a.trim_prefix("--who="))
		var z := -5.0 + idx * 1.6
		cam.position = base + Vector3(2.2, 1.3, z + 1.2)
		cam.look_at(base + Vector3(0, 1.15, z))
		cam.fov = 40
	else:
		cam.position = base + Vector3(5.5, 1.5, -1.0)
		cam.look_at(base + Vector3(0, 1.0, -1.0))
	cam.current = true


## Debug: put a soldier 13 m in front of the player, already fighting.
func _duel(player: Node3D) -> void:
	var director: Node = get_node_or_null("Director")
	if director == null:
		return
	while not director.ready_done:
		await get_tree().physics_frame
	var fwd := -player.global_transform.basis.z
	var s := Soldier.create(player.global_position + fwd * 13.0 + Vector3(0, 0.1, 0), director, director.grid, 7)
	add_child(s)
	director.soldiers.append(s)
	s.rotation.y = player.rotation.y + PI
	s.state = Soldier.S.COMBAT
	s._spot = 1.0
	Game.health = 100000.0


var _shot_frames := 0


## Debug: `-- --shot=/path/out.png [--shot-wait=90]` saves the first view after some frames, then quits.
func _shot_tick() -> void:
	var path := ""
	var wait := 90
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="):
			path = a.trim_prefix("--shot=")
		if a.begins_with("--shot-wait="):
			wait = int(a.trim_prefix("--shot-wait="))
	if path == "":
		return
	_shot_frames += 1
	if _shot_frames == wait:
		get_viewport().get_texture().get_image().save_png(path)
		print("saved ", path)
		get_tree().quit()

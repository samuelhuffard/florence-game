class_name MissionManager
extends Node
## Runs the story missions. A mission is a list of steps; each step has a text objective, an optional map
## marker, and a way to finish: reach a place, kill N Germans, find something, or press E on a thing.
##
##   1  Liberate the Duomo        2  Cross the Ponte Vecchio
##
## The HUD shows the current objective, a compass/minimap pointer and a 3D beacon at the target.

signal step_changed
signal finished(mission_id: String)

var city: Node
var director: Node
var player: Node3D

var mission_idx := -1
var step_idx := -1
var kills_in_step := 0
var need := 0
var complete_all := false
var first := 0
var active_squad: Array = []

var _missions: Array = []
var _beacon: Node3D
var _flag: Interactable
var _wait := 0.0
var _after: Callable = Callable()
var _fired := {}


func _ready() -> void:
	add_to_group("missions")
	_missions = _defs()
	await get_tree().create_timer(2.5).timeout
	start(first)


# ------------------------------------------------------------------ definitions

func _defs() -> Array:
	var rz := CityLayout.river_z(CityLayout.PV_X)
	var hw := CityLayout.river_hw(CityLayout.PV_X)
	var px := CityLayout.PV_X
	var north_end := Vector3(px, 0.0, rz - hw - 6.0)
	var south_end := Vector3(px, 0.0, rz + hw + 6.0)
	var mid := Vector3(px, 0.0, rz)
	return [
		{
			"id": "night", "title": "MISSION 1:  NIGHTLY INFILTRATION INTO FLORENCE", "reward": 250, "night": true,
			"brief": "Chas Boden, call sign GHOSTHOUND. Florence, 1944, night. Draw supplies from the safe house and slip through the sentries to the Duomo. Quietly, if you can.",
			"steps": [
				{"type": "flag", "key": "took_supplies", "text": "Open the supply chest in the safe house", "pos_fn": "kit_pos"},
				{"type": "goto", "pos": Vector3(-60, 0, 20), "radius": 8.0, "text": "Move through the dark streets toward the Duomo",
					"spawn": [Vector3(-70, 0, 36), Vector3(-80, 0, 24)]},
				{"type": "kill", "count": 3, "text": "Silence the sentries on the piazza: {left} left", "pos": Vector3(-56, 0, 8),
					"spawn": [Vector3(-82, 0, 0), Vector3(-76, 0, -10), Vector3(-66, 0, 12)]},
				{"type": "goto", "pos": Vector3(-52, 0, 0), "radius": 6.0, "text": "Reach the Duomo steps unseen"},
			],
		},
		{
			"id": "duomo", "title": "MISSION 2:  LIBERATE THE DUOMO", "reward": 300,
			"brief": "Dawn. The Germans hold the cathedral square. Take the steps, hold the church and raise our flag.",
			"steps": [
				{"type": "kill", "count": 6, "text": "Clear the piazza: {left} Germans left",
					"pos": Vector3(-52, 0, 0),
					"spawn": [Vector3(-80, 0, -22), Vector3(-82, 0, 22), Vector3(-56, 0, -26), Vector3(-56, 0, 26), Vector3(-90, 0, 0), Vector3(-44, 0, -30)]},
				{"type": "goto", "pos": Vector3(18, 0, 0), "radius": 5.0, "text": "Enter the Duomo and reach the crossing under the dome"},
				{"type": "kill", "count": 8, "text": "Hold the cathedral: {left} Germans in the counterattack",
					"pos": Vector3(18, 0, 0),
					"spawn": [Vector3(-60, 0, -8), Vector3(-60, 0, 8), Vector3(-72, 0, 0), Vector3(-66, 0, -20), Vector3(-66, 0, 20), Vector3(-78, 0, -10), Vector3(-78, 0, 10), Vector3(-84, 0, 0)]},
				{"type": "use", "pos": Vector3(18, 0, 6), "text": "Raise the partisan flag in the crossing", "prompt": "Raise the flag"},
			],
		},
		{
			"id": "signoria", "title": "MISSION 3:  FREE THE SIGNORIA", "reward": 350,
			"brief": "Piazza della Signoria is the Germans' command post, in the shadow of Palazzo Vecchio. Take the square and fly our flag from the palazzo steps.",
			"steps": [
				{"type": "goto", "pos": Vector3(-28, 0, 100), "radius": 9.0, "text": "Follow Via dei Calzaiuoli south to Piazza della Signoria"},
				{"type": "kill", "count": 10, "text": "Take the piazza: {left} Germans left", "pos": Vector3(-28, 0, 108),
					"spawn": [Vector3(-60, 0, 104), Vector3(-50, 0, 112), Vector3(-40, 0, 100), Vector3(-30, 0, 114), Vector3(-20, 0, 100),
						Vector3(-10, 0, 112), Vector3(-70, 0, 110), Vector3(-45, 0, 106), Vector3(-25, 0, 106), Vector3(-35, 0, 98)]},
				{"type": "use", "pos": Vector3(-4, 0, 108), "text": "Raise the flag before Palazzo Vecchio", "prompt": "Raise the flag"},
			],
		},
		{
			"id": "uffizi", "title": "MISSION 4:  THE UFFIZI JOB", "reward": 450,
			"brief": "The Germans are crating the Uffizi's paintings for shipment north. Get into the courtyard, take them back and carry them to the Loggia.",
			"steps": [
				{"type": "goto", "pos": Vector3(-14, 0, 128), "radius": 6.0, "text": "Enter the Uffizi courtyard, south of the Loggia"},
				{"type": "kill", "count": 6, "text": "Deal with the guards: {left} left", "pos": Vector3(-14, 0, 150),
					"spawn": [Vector3(-14, 0, 140), Vector3(-10, 0, 150), Vector3(-18, 0, 150), Vector3(-14, 0, 162), Vector3(-10, 0, 172), Vector3(-18, 0, 172)]},
				{"type": "use", "uses": [Vector3(-14, 0, 138), Vector3(-9, 0, 158), Vector3(-19, 0, 178)], "text": "Recover the crated paintings: {left} left",
					"prompt": "Take the painting", "kind": "painting"},
				{"type": "goto", "pos": Vector3(-17, 0, 101), "radius": 5.0, "text": "Carry them to the Loggia dei Lanzi",
					"ambush_at": Vector3(-14, 0, 128), "ambush_range": 14.0,
					"ambush": [Vector3(-30, 0, 108), Vector3(-6, 0, 108), Vector3(-17, 0, 96), Vector3(-26, 0, 100)]},
			],
		},
		{
			"id": "dumps", "title": "MISSION 5:  BLOW THE AMMO DUMPS", "reward": 500,
			"brief": "The Germans have stacked ammunition in Piazza Santa Croce for their last stand. Plant the charges, then get clear before they go up.",
			"steps": [
				{"type": "goto", "pos": Vector3(104, 0, 78), "radius": 8.0, "text": "Head east to Piazza Santa Croce"},
				{"type": "kill", "count": 6, "text": "Clear the guards: {left} left", "pos": Vector3(104, 0, 84),
					"spawn": [Vector3(90, 0, 96), Vector3(120, 0, 94), Vector3(100, 0, 98), Vector3(108, 0, 90), Vector3(92, 0, 72), Vector3(120, 0, 72)]},
				{"type": "use", "uses": [Vector3(94, 0, 84), Vector3(114, 0, 84), Vector3(104, 0, 94)], "text": "Plant the charges: {left} left",
					"prompt": "Plant the charge", "kind": "charge"},
				{"type": "goto", "pos": Vector3(104, 0, 20), "radius": 8.0, "text": "Run! The charges blow in seconds", "detonate": true},
			],
		},
		{
			"id": "hostages", "title": "MISSION 6:  FREE THE HOSTAGES", "reward": 550,
			"brief": "Three Florentines are being held at gunpoint in the cathedral square, a reprisal for last night. Kill the guards and cut them loose.",
			"steps": [
				{"type": "goto", "pos": Vector3(-60, 0, 0), "radius": 8.0, "text": "Return to the cathedral piazza"},
				{"type": "kill", "count": 7, "text": "Take out the captors: {left} left", "pos": Vector3(-70, 0, 0),
					"spawn": [Vector3(-82, 0, -16), Vector3(-82, 0, 16), Vector3(-62, 0, -24), Vector3(-62, 0, 24), Vector3(-86, 0, 0), Vector3(-76, 0, -6), Vector3(-76, 0, 6)]},
				{"type": "use", "uses": [Vector3(-70, 0, -12), Vector3(-66, 0, 12), Vector3(-74, 0, 2)], "text": "Cut the hostages loose: {left} left",
					"prompt": "Cut the hostage loose", "kind": "hostage"},
			],
		},
		{
			"id": "club", "title": "MISSION 7:  A NIGHT AT IL GATTO NERO", "reward": 700, "night": true,
			"brief": "Oberst Brandt, the garrison's butcher, drinks at Il Gatto Nero every night, with his ledger on the bar. Kill him, take the ledger, get out.",
			"steps": [
				{"type": "goto", "pos_city": "club_door", "radius": 4.0, "text": "Find Il Gatto Nero: look for the pink neon off Piazza della Signoria"},
				{"type": "kill", "count": 7, "text": "The officers have noticed you: {left} left", "pos_city": "club_floor",
					"spawn_city": "club_seats", "exact": true},
				{"type": "kill", "count": 1, "text": "Assassinate Oberst Brandt", "pos_city": "club_floor",
					"boss_city": "club_floor", "boss_rank": "Oberst", "boss_hp": 260.0, "exact": true},
				{"type": "flag", "key": "club_ledger", "text": "Take the Oberst's ledger from the bar", "pos_city": "club_ledger"},
				{"type": "goto", "pos": Vector3(-48, 0, 70), "radius": 8.0, "text": "Slip away up Via dei Calzaiuoli",
					"ambush_at": Vector3(-82, 0, 100), "ambush_range": 12.0,
					"ambush": [Vector3(-70, 0, 108), Vector3(-60, 0, 112), Vector3(-50, 0, 108), Vector3(-76, 0, 112)]},
			],
		},
		{
			"id": "croce", "title": "MISSION 8:  THE BELLS OF SANTA CROCE", "reward": 600,
			"brief": "The bell of Santa Croce is the signal for the partisans across the city. Ring it, hold the piazza, then run: the Gestapo are coming.",
			"steps": [
				{"type": "goto", "pos": Vector3(104, 0, 78), "radius": 8.0, "text": "Cross to Piazza Santa Croce, in the east of the city"},
				{"type": "use", "pos": Vector3(104, 0, 68), "text": "Ring the bell at the church door", "prompt": "Ring the bell"},
				{"type": "kill", "count": 10, "text": "Hold the piazza: {left} Germans in the counterattack", "pos": Vector3(104, 0, 82),
					"spawn": [Vector3(86, 0, 96), Vector3(126, 0, 96), Vector3(100, 0, 98), Vector3(110, 0, 92), Vector3(90, 0, 72),
						Vector3(122, 0, 72), Vector3(96, 0, 84), Vector3(116, 0, 84), Vector3(104, 0, 98), Vector3(88, 0, 90)]},
				{"type": "goto", "pos_city": "spawn_pos", "radius": 5.0, "text": "THE CHASE: the Gestapo are on your heels. Make it back to the safe house!",
					"ambush_at": Vector3(104, 0, 82), "ambush_range": 60.0,
					"ambush": [Vector3(92, 0, 60), Vector3(116, 0, 60), Vector3(104, 0, 56), Vector3(80, 0, 70), Vector3(124, 0, 70), Vector3(104, 0, 50)]},
			],
		},
		{
			"id": "pv", "title": "MISSION 9:  AIR RAID ON THE PONTE VECCHIO", "reward": 800,
			"brief": "Allied bombers are hitting the river crossings tonight. The Germans hold the old bridge. Take it, and stay out from under the bombs.",
			"steps": [
				{"type": "goto", "pos": north_end, "radius": 8.0, "text": "Head south to the Ponte Vecchio (follow the marker)"},
				{"type": "kill", "count": 6, "text": "Take the north end of the bridge: {left} Germans left",
					"pos": mid,
					"spawn": [mid + Vector3(-3, 0, -10), mid + Vector3(3, 0, -6), mid + Vector3(-3, 0, -2), mid + Vector3(3, 0, 2), mid + Vector3(-3, 0, 6), mid + Vector3(3, 0, 10)]},
				{"type": "survive", "time": 40.0, "text": "AIR RAID! Keep moving, stay clear of the bombs: {left}s", "pos": mid},
				{"type": "goto", "pos": south_end, "radius": 6.0, "text": "Cross the bridge: they're reinforcing the south bank",
					"ambush_at": mid, "ambush_range": 22.0,
					"ambush": [south_end + Vector3(-4, 0, 6), south_end + Vector3(4, 0, 8), south_end + Vector3(0, 0, 14), south_end + Vector3(-6, 0, 12), south_end + Vector3(6, 0, 4), south_end + Vector3(0, 0, 3)]},
				{"type": "goto", "pos": Vector3(-46, 0, 300), "radius": 10.0, "text": "Reach Piazza de' Pitti"},
			],
		},
		{
			"id": "pitti", "title": "FINAL MISSION:  THE BATTLE OF FLORENCE", "reward": 2000,
			"brief": "The last German strongpoint is the Medici's old palace across the river. Defeat the Nazi bastards, and raise the flag over Florence.",
			"steps": [
				{"type": "kill", "count": 12, "text": "Storm the piazza: {left} Germans left", "pos": Vector3(-46, 0, 302),
					"spawn": [Vector3(-90, 0, 300), Vector3(-70, 0, 296), Vector3(-60, 0, 310), Vector3(-46, 0, 296), Vector3(-30, 0, 310), Vector3(-20, 0, 300),
						Vector3(-46, 0, 312), Vector3(-80, 0, 310), Vector3(-10, 0, 296), Vector3(-100, 0, 300), Vector3(-56, 0, 304), Vector3(-36, 0, 304)]},
				{"type": "kill", "count": 10, "text": "Break the counterattack: {left} left", "pos": Vector3(-46, 0, 302),
					"spawn": [Vector3(-92, 0, 306), Vector3(-72, 0, 312), Vector3(-62, 0, 298), Vector3(-48, 0, 310), Vector3(-32, 0, 296), Vector3(-22, 0, 312),
						Vector3(-12, 0, 302), Vector3(-82, 0, 296), Vector3(-102, 0, 310), Vector3(-40, 0, 300)]},
				{"type": "kill", "count": 1, "text": "Kill the Stadtkommandant", "pos": Vector3(-46, 0, 302),
					"boss": Vector3(-46, 0, 308), "boss_rank": "Generalmajor", "boss_hp": 420.0},
				{"type": "use", "pos": Vector3(-46, 0, 296), "text": "Raise the flag over Palazzo Pitti", "prompt": "Raise the flag"},
			],
		},
	]


# ------------------------------------------------------------------ flow

func start(i: int) -> void:
	if i >= _missions.size():
		complete_all = true
		_say_banner("FLORENCE IS FREE", "4 August 1944. Chas Boden did not change what history records, but the city remembers the Ghosthound. Keep fighting, or wander Florence.")
		_set_night(false)
		_set_objective("", Vector3.INF)
		return
	mission_idx = i
	step_idx = -1
	var m: Dictionary = _missions[i]
	_say_banner(String(m["title"]), String(m["brief"]))
	if player != null and player.get("hud") != null:
		player.get("hud").mission_title = String(m["title"])
	_set_night(bool(m.get("night", false)))
	_wait = 4.0
	_after = func() -> void: _next_step()


func current() -> Dictionary:
	if mission_idx < 0 or mission_idx >= _missions.size() or step_idx < 0:
		return {}
	var steps: Array = _missions[mission_idx]["steps"]
	return steps[step_idx] if step_idx < steps.size() else {}


func _next_step() -> void:
	_clear_flag()
	step_idx += 1
	var steps: Array = _missions[mission_idx]["steps"]
	if step_idx >= steps.size():
		_finish_mission()
		return
	var s: Dictionary = steps[step_idx]
	kills_in_step = 0
	need = int(s.get("count", 0))
	_fired = {}
	var list: Array = []
	if s.has("spawn"):
		list = s["spawn"]
	elif s.has("spawn_city"):
		list = city.get(String(s["spawn_city"]))
	if not list.is_empty():
		active_squad = _spawn_squad(list, bool(s.get("exact", false)))
		if String(s["type"]) == "kill" and (need == 0 or need > active_squad.size()):
			need = maxi(need, active_squad.size()) if need == 0 else active_squad.size()
	if s.has("boss") or s.has("boss_city"):
		var bp: Vector3 = s["boss"] if s.has("boss") else (city.get(String(s["boss_city"])) as Vector3)
		var boss = director.call("spawn_mission_soldier", bp, bool(s.get("exact", false))) if director != null else null
		if boss != null:
			boss.rank = String(s.get("boss_rank", "Offizier"))
			boss.health = float(s.get("boss_hp", 300.0))
			active_squad.append(boss)
			if String(s["type"]) == "kill":
				need = maxi(need, 1) if list.is_empty() else need + 1
	_surv_t = 0.0
	_bomb_cd = 2.0
	if String(s["type"]) == "use":
		_flags_left = 0
		var spots: Array = s["uses"] if s.has("uses") else [s["pos"]]
		for sp in spots:
			_make_flag(sp, String(s.get("prompt", "Use")), String(s.get("kind", "flag")))
			_flags_left += 1
		need = _flags_left
	_refresh_objective()
	step_changed.emit()


func _finish_mission() -> void:
	var m: Dictionary = _missions[mission_idx]
	Game.add_money(int(m["reward"]))
	var hud = player.get("hud") if player != null else null
	if hud != null:
		hud.banner("MISSION COMPLETE", "+%d lire" % int(m["reward"]))
	finished.emit(String(m["id"]))
	_set_objective("", Vector3.INF)
	_wait = 6.0
	var nxt := mission_idx + 1
	_after = func() -> void: start(nxt)


func _refresh_objective() -> void:
	var s := current()
	if s.is_empty():
		return
	var txt := String(s["text"])
	if String(s["type"]) == "kill":
		txt = txt.replace("{left}", str(maxi(0, need - kills_in_step)))
	if String(s["type"]) == "use":
		txt = txt.replace("{left}", str(_flags_left))
	var pos := Vector3.INF
	if s.has("pos"):
		pos = s["pos"]
	elif s.has("uses"):
		pos = _nearest_use()
	elif s.has("pos_city"):
		pos = city.get(String(s["pos_city"]))
	elif s.has("pos_fn") and has_method(String(s["pos_fn"])):
		pos = call(String(s["pos_fn"]))
	_set_objective(txt, pos)


func _set_objective(txt: String, pos: Vector3) -> void:
	if player == null:
		return
	var hud = player.get("hud")
	if hud != null:
		hud.set_objective(txt, pos)
	_place_beacon(pos)


func _say_banner(title: String, sub: String) -> void:
	if player == null:
		return
	var hud = player.get("hud")
	if hud != null:
		hud.banner(title, sub)


# ------------------------------------------------------------------ per frame

func _process(delta: float) -> void:
	if player == null or not is_instance_valid(player):
		var ps := get_tree().get_nodes_in_group("player")
		if ps.is_empty():
			return
		player = ps[0]
		return
	if _wait > 0.0:
		_wait -= delta
		if _wait <= 0.0 and _after.is_valid():
			var f := _after
			_after = Callable()
			f.call()
		return
	var s := current()
	if s.is_empty() or bool(player.get("dead")):
		return
	var pp := player.global_position
	# an ambush springs when you get near its trigger point
	if s.has("ambush") and not _fired.has("ambush"):
		var at: Vector3 = s["ambush_at"]
		if Vector2(pp.x - at.x, pp.z - at.z).length() < float(s["ambush_range"]):
			_fired["ambush"] = true
			var more := _spawn_squad(s["ambush"])
			active_squad.append_array(more)
			Game.say("Germans on the south bank!")
	match String(s["type"]):
		"goto":
			var p: Vector3 = s["pos"] if s.has("pos") else (city.get(String(s["pos_city"])) as Vector3)
			if Vector2(pp.x - p.x, pp.z - p.z).length() < float(s["radius"]):
				if bool(s.get("detonate", false)):
					_detonate()
				_next_step()
		"survive":
			_surv_t += delta
			_bomb_cd -= delta
			if _bomb_cd <= 0.0:
				_bomb_cd = randf_range(1.1, 2.0)
				_drop_bomb(pp + Vector3(randf_range(-14, 14), 0, randf_range(-14, 14)) if randf() < 0.7 else pp + Vector3(randf_range(-2, 2), 0, randf_range(-2, 2)))
			var left := maxi(0, int(ceil(float(s["time"]) - _surv_t)))
			if left != _last_left:
				_last_left = left
				_set_objective(String(s["text"]).replace("{left}", str(left)), Vector3.INF)
			if _surv_t >= float(s["time"]):
				_next_step()
		"flag":
			if bool(Game.flags.get(String(s["key"]), false)):
				_next_step()
		"kill":
			if kills_in_step >= need:
				_next_step()
		"use":
			pass   # the flag's action advances the step
	_pulse_marker(delta)


func on_kill(s: Node) -> void:
	var st := current()
	if st.is_empty():
		return
	active_squad.erase(s)
	if String(st["type"]) == "kill":
		kills_in_step += 1
		_refresh_objective()


# ------------------------------------------------------------------ helpers

var _surv_t := 0.0
var _bomb_cd := 0.0
var _last_left := -1
var _charges: Array = []
var _night := false
var _day: Dictionary = {}


## Dim the sky and sun for the night missions, and restore them afterwards.
func _set_night(on: bool) -> void:
	if on == _night:
		return
	var root := get_parent()
	var we: WorldEnvironment = null
	var sun: DirectionalLight3D = null
	for c in root.get_children():
		if c is WorldEnvironment:
			we = c
		elif c is DirectionalLight3D:
			sun = c
	if we == null or sun == null:
		return
	_night = on
	var env := we.environment
	var sky := env.sky.sky_material as ProceduralSkyMaterial
	if on:
		_day = {"amb": env.ambient_light_energy, "sun": sun.light_energy, "top": sky.sky_top_color, "hor": sky.sky_horizon_color,
			"gh": sky.ground_horizon_color, "fog": env.fog_light_color, "ac": env.ambient_light_color}
		env.ambient_light_energy = 0.34
		env.ambient_light_color = Color(0.45, 0.5, 0.7)
		sun.light_energy = 0.12
		sun.light_color = Color(0.6, 0.7, 1.0)
		sky.sky_top_color = Color(0.02, 0.03, 0.08)
		sky.sky_horizon_color = Color(0.08, 0.09, 0.16)
		sky.ground_horizon_color = Color(0.06, 0.06, 0.1)
		env.fog_light_color = Color(0.06, 0.07, 0.12)
	elif not _day.is_empty():
		env.ambient_light_energy = _day["amb"]
		env.ambient_light_color = _day["ac"]
		sun.light_energy = _day["sun"]
		sun.light_color = Color(1.0, 0.93, 0.80)
		sky.sky_top_color = _day["top"]
		sky.sky_horizon_color = _day["hor"]
		sky.ground_horizon_color = _day["gh"]
		env.fog_light_color = _day["fog"]


## An air-raid bomb: a red warning ring, then a blast that hurts anything close.
func _drop_bomb(at: Vector3) -> void:
	var ring := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 5.0
	cm.bottom_radius = 5.0
	cm.height = 0.05
	ring.mesh = cm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.1, 0.05, 0.35)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring.material_override = mat
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	get_parent().add_child(ring)
	ring.global_position = Vector3(at.x, 0.1, at.z)
	var t := get_tree().create_timer(1.3)
	t.timeout.connect(func() -> void:
		if is_instance_valid(ring):
			ring.queue_free()
		_blast(Vector3(at.x, 0.5, at.z), 5.0, 45.0))


func _blast(at: Vector3, radius: float, dmg: float) -> void:
	FX.burst(self, at, Vector3.UP, "fire")
	FX.burst(self, at, Vector3.UP, "dust")
	FX.burst(self, at + Vector3(0, 1, 0), Vector3.UP, "fire")
	FX.sound(self, at, "rifle", 8.0)
	if director != null:
		director.call("hear_noise", at, 90.0)
	if player != null and is_instance_valid(player) and player.global_position.distance_to(at) < radius:
		player.take_damage(dmg * (1.0 - player.global_position.distance_to(at) / radius * 0.6), at, Vector3.UP, null)
	var sl: Array = director.get("soldiers").duplicate() if director != null else []
	for s in sl:
		if is_instance_valid(s) and (s as Node3D).global_position.distance_to(at) < radius and s.has_method("take_damage"):
			s.take_damage(300.0, at, Vector3.UP, null)


func _detonate() -> void:
	for c in _charges:
		_blast(c, 9.0, 80.0)
	_charges.clear()
	Game.say("The dumps go up!")


func kit_pos() -> Vector3:
	for c in get_tree().get_nodes_in_group("kit_crate"):
		if is_instance_valid(c):
			return (c as Node3D).global_position
	return Vector3.INF


func _spawn_squad(points: Array, exact: bool = false) -> Array:
	var out: Array = []
	if director == null or not director.has_method("spawn_mission_soldier"):
		return out
	for p in points:
		var s = director.call("spawn_mission_soldier", p, exact)
		if s != null:
			out.append(s)
	return out


var _flags_left := 0
var _use_nodes: Array = []


func _nearest_use() -> Vector3:
	var best := Vector3.INF
	var bd := 1.0e9
	for n in _use_nodes:
		if is_instance_valid(n) and player != null:
			var d := (n as Node3D).global_position.distance_to(player.global_position)
			if d < bd:
				bd = d
				best = (n as Node3D).global_position
	return best


func _make_flag(pos: Vector3, prompt_text: String, kind: String = "flag") -> Interactable:
	var f := Interactable.new(true)
	f.position = pos
	if kind == "charge":
		f.add_box_mesh(Vector3(1.2, 0.8, 0.8), CityMaterials.flat(Color(0.3, 0.33, 0.22), 0.8), Vector3(0, 0.4, 0))
		f.add_box_mesh(Vector3(1.22, 0.12, 0.82), CityMaterials.flat(Color(0.75, 0.1, 0.08), 0.8), Vector3(0, 0.55, 0))
		f.add_box_shape(Vector3(1.2, 0.8, 0.8), Vector3(0, 0.4, 0))
	elif kind == "hostage":
		var hm: Node3D = HumanModel.create({"kind": "partisan", "face": 3, "top": Color(0.45, 0.4, 0.35), "bottom": Color(0.25, 0.22, 0.2)})
		hm.scale = Vector3(1, 0.78, 1)
		f.add_child(hm)
		f.add_box_shape(Vector3(0.8, 1.4, 0.8), Vector3(0, 0.7, 0))
	elif kind == "painting":
		# a wooden shipping crate with a gilt frame leaning on it
		f.add_box_mesh(Vector3(1.3, 1.0, 0.5), CityMaterials.flat(Color(0.45, 0.32, 0.18), 0.8), Vector3(0, 0.5, 0))
		f.add_box_mesh(Vector3(0.9, 0.7, 0.06), CityMaterials.flat(Color(0.85, 0.65, 0.2), 0.4), Vector3(0, 0.8, 0.28))
		f.add_box_mesh(Vector3(0.72, 0.52, 0.07), CityMaterials.flat(Color(0.25, 0.4, 0.55), 0.8), Vector3(0, 0.8, 0.29))
		f.add_box_shape(Vector3(1.3, 1.0, 0.6), Vector3(0, 0.5, 0))
	else:
		var pole := CityMaterials.flat(Color(0.35, 0.25, 0.15), 0.8)
		f.add_box_mesh(Vector3(0.12, 4.0, 0.12), pole, Vector3(0, 2.0, 0))
		f.add_box_shape(Vector3(0.6, 4.0, 0.6), Vector3(0, 2.0, 0))
		f.add_box_mesh(Vector3(1.4, 0.9, 0.05), CityMaterials.flat(Color(0.75, 0.1, 0.08), 0.9), Vector3(0.75, 3.4, 0))
	f.prompt = prompt_text
	f.action = func(_p) -> void:
		if current().get("type", "") != "use":
			return
		if kind == "painting":
			Game.say("Painting recovered.")
			_use_nodes.erase(f)
			f.queue_free()
		elif kind == "charge":
			Game.say("Charge planted.")
			_charges.append(f.global_position)
			_use_nodes.erase(f)
			f.interactable_done()
		elif kind == "hostage":
			Game.say("\"Grazie, grazie!\" The hostage runs for cover.")
			_use_nodes.erase(f)
			f.queue_free()
		else:
			Game.say("The flag flies!" if prompt_text.begins_with("Raise") else "Done.")
			var cl := f.get_child(f.get_child_count() - 1) as MeshInstance3D
			if cl != null and cl.position.y > 3.0:
				cl.position.y = 4.3
			_use_nodes.erase(f)
			f.interactable_done()
		_flags_left -= 1
		if _flags_left <= 0:
			_next_step()
		else:
			_refresh_objective()
	_use_nodes.append(f)
	get_parent().add_child(f)
	_flag = f
	return f


func _clear_flag() -> void:
	# raised flags stay planted; pending pickups are dropped
	_use_nodes.clear()
	_flag = null


func _place_beacon(pos: Vector3) -> void:
	if _beacon != null and is_instance_valid(_beacon):
		_beacon.queue_free()
		_beacon = null
	if pos == Vector3.INF:
		return
	_beacon = Node3D.new()
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.6
	cm.bottom_radius = 0.6
	cm.height = 60.0
	mi.mesh = cm
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.0, 0.85, 0.3, 0.28)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.no_depth_test = false
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position.y = 30.0
	_beacon.add_child(mi)
	_beacon.position = Vector3(pos.x, 0, pos.z)
	get_parent().add_child(_beacon)


func _pulse_marker(_delta: float) -> void:
	if _beacon != null and is_instance_valid(_beacon):
		var s := 1.0 + 0.15 * sin(Time.get_ticks_msec() * 0.004)
		_beacon.scale = Vector3(s, 1.0, s)

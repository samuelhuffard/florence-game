extends SceneTree
## Plays every mission end to end, driven by the mission definitions themselves: teleport to goto targets,
## kill the spawned squads, trigger flag steps, press E on every pickup and flag.
##   godot --headless --fixed-fps 60 --path . -s tests/mission_test.gd

var ok := true
var G: Node
var main: Node
var mm
var player: Node3D
var city: Node


func check(cond: bool, msg: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + msg)
	if not cond:
		ok = false


func wait_frames(n: int) -> void:
	for i in n:
		G.health = 100.0
		await physics_frame


func wait_for_step(m_idx: int, s_idx: int, max_frames: int) -> bool:
	for i in max_frames:
		G.health = 100.0
		if mm.mission_idx == m_idx and mm.step_idx == s_idx:
			return true
		await physics_frame
	return false


func kill_squad() -> int:
	var n := 0
	var dir: Node = main.get_node("Director")
	for s in dir.soldiers.duplicate():
		if is_instance_valid(s) and s.has_meta("mission"):
			s.take_damage(9999.0, s.global_position + Vector3(0, 1.4, 0), Vector3(0, 0, -1), player)
			n += 1
	return n


func target_of(step: Dictionary) -> Vector3:
	if step.has("pos"):
		return step["pos"]
	if step.has("pos_city"):
		return city.get(String(step["pos_city"]))
	return Vector3.INF


func _initialize() -> void:
	G = root.get_node("Game")
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await wait_frames(30)
	mm = main.get_node("Missions")
	city = main.get_node("Florence")
	player = mm.player
	check(player != null, "mission manager found the player")
	check(city.club_door != Vector3.INF, "the nightclub exists and has a door position")
	var defs: Array = mm._missions
	check(defs.size() >= 10, "at least ten missions are defined (%d)" % defs.size())
	for mi in defs.size():
		var m: Dictionary = defs[mi]
		var steps: Array = m["steps"]
		var money: int = G.money
		check(await wait_for_step(mi, 0, 1500), "[%s] starts" % m["id"])
		for si in steps.size():
			var st: Dictionary = steps[si]
			check(mm.mission_idx == mi and mm.step_idx == si, "[%s] step %d: %s" % [m["id"], si, String(st["text"]).substr(0, 48)])
			var t := target_of(st)
			if String(st["type"]) == "use":
				var uses: Array = st["uses"] if st.has("uses") else [st["pos"]]
				var nodes: Array = mm._use_nodes.duplicate()
				check(nodes.size() == uses.size(), "[%s]   %d things to use" % [m["id"], uses.size()])
				for n in nodes:
					player.global_position = (n as Node3D).global_position + Vector3(1.5, 0.2, 0)
					await physics_frame
					n.interact(player)
			elif String(st["type"]) == "kill":
				await wait_frames(5)
				var k := kill_squad()
				check(k >= int(st["count"]), "[%s]   squad of %d spawned" % [m["id"], k])
			elif String(st["type"]) == "survive":
				player.global_position = Vector3(t.x, 0.2, t.z)
				await wait_frames(150)
				mm._surv_t = 9999.0
			elif String(st["type"]) == "flag":
				if t != Vector3.INF:
					player.global_position = t + Vector3(0, 0.2, 1.5)
				G.flags[String(st["key"])] = true
			elif String(st["type"]) == "goto":
				if st.has("ambush_at"):
					var at: Vector3 = st["ambush_at"]
					player.global_position = Vector3(at.x, 0.2, at.z)
					await wait_frames(10)
					var k2 := kill_squad()
					check(k2 >= (st["ambush"] as Array).size(), "[%s]   ambush of %d springs" % [m["id"], k2])
				player.global_position = Vector3(t.x, 0.2, t.z)
			var advanced := false
			for i in 300:
				G.health = 100.0
				if mm.mission_idx != mi or mm.step_idx != si:
					advanced = true
					break
				await physics_frame
			check(advanced, "[%s]   step %d completes" % [m["id"], si])
		await wait_frames(5)
		check(G.money >= money + int(m["reward"]), "[%s] pays %d lire" % [m["id"], int(m["reward"])])
	print("ALL OK" if ok else "SOME FAILED")
	quit()

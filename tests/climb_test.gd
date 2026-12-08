extends SceneTree
## A simulated player climbs from the street to the roof using only real holds.
## It plays like a human: jump at the drainpipe to grab, hold W to climb, and when stuck
## (a gap between holds) press Space + W to hop to the next one.
##   LIMIT=60 godot --headless --fixed-fps 60 --path . -s tests/climb_test.gd

func _side_origin(b: Dictionary, side: String) -> Dictionary:
	var w: float = b["w"]
	var d: float = b["d"]
	match side:
		"n":
			return {"o": Vector3(w, 0, 0), "n": Vector3(0, 0, -1)}
		"s":
			return {"o": Vector3(0, 0, d), "n": Vector3(0, 0, 1)}
		"e":
			return {"o": Vector3(w, 0, d), "n": Vector3(1, 0, 0)}
	return {"o": Vector3.ZERO, "n": Vector3(-1, 0, 0)}


func _initialize() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for c in main.get_children():
		if c is CharacterBody3D:
			c.queue_free()
	await physics_frame
	await physics_frame
	var city: Node = main.get_node("Florence")
	var player := CharacterBody3D.new()
	player.set_script(load("res://scripts/player.gd"))
	root.add_child(player)
	await physics_frame

	var limit := int(OS.get_environment("LIMIT")) if OS.get_environment("LIMIT") != "" else 60
	var blank_mode := OS.get_environment("MODE") == "blank"
	var tested := 0
	var ok := 0
	var windows := 0
	var by_style := {}
	var fails: Array[String] = []
	for b in city.buildings:
		if tested >= limit:
			break
		if not b["hollow"] or b["pipes"].is_empty() or b["style"] == "chiesa":
			continue
		var pipe: Dictionary = b["pipes"][0]
		for pp in b["pipes"]:
			if pp["side"] == b["door_side"]:
				pipe = pp
		var side: String = pipe["side"]
		var so := _side_origin(b, side)
		var n: Vector3 = so["n"]
		var ud := (-n).cross(Vector3.UP).normalized()
		var face_len: float = b["w"] if (side == "n" or side == "s") else b["d"]
		var u: float = pipe["u"]
		if blank_mode:
			# the middle of the wall, away from any window, door or pipe: bay boundary
			u = face_len * 0.5
			if b["style"] == "chiesa":
				continue
		var base: Vector3 = b["pos"]
		var wall_pt: Vector3 = base + (so["o"] as Vector3) + ud * u
		tested += 1
		player.state = 0
		player.motion_mode = CharacterBody3D.MOTION_MODE_GROUNDED
		player.global_position = wall_pt + n * 0.85 + Vector3(0, 0.05, 0)
		player.rotation.y = atan2(n.x, n.z)
		player.velocity = Vector3.ZERO
		player.sim = {}
		await physics_frame
		var h: float = b["h"]
		var reached := false
		var entered_window := false
		var max_y := 0.0
		var last_check_y := 0.0
		var hop_pulse := 0
		for frame in 1800:
			var st: int = player.state
			if st == 0:
				player.sim = {"fwd": true, "jump": (frame % 2 == 0)}
			elif st == 1:
				if hop_pulse > 0:
					hop_pulse -= 1
					player.sim = {"fwd": true, "jump": hop_pulse == 1}
				else:
					player.sim = {"fwd": true}
					if frame % 25 == 0:
						if player.global_position.y - last_check_y < 0.15:
							hop_pulse = 2
						last_check_y = player.global_position.y
			else:
				player.sim = {"fwd": true}
			await physics_frame
			var y: float = player.global_position.y
			max_y = maxf(max_y, y)
			if y >= h - 0.3 and player.state == 0:
				reached = true
				break
			var lp: Vector3 = player.global_position - base
			if player.state == 0 and y > 4.0 and lp.x > 0.3 and lp.x < (b["w"] as float) - 0.3 and lp.z > 0.3 and lp.z < (b["d"] as float) - 0.3:
				entered_window = true
				break
		player.sim = {}
		var sty: String = b["style"]
		if not by_style.has(sty):
			by_style[sty] = [0, 0]
		by_style[sty][1] += 1
		if reached or entered_window:
			ok += 1
			by_style[sty][0] += 1
			if entered_window:
				windows += 1
		else:
			fails.append("%-8s base=%s side=%s u=%.1f H=%.1f max_y=%.1f state=%d" % [sty, str(base), side, u, h, max_y, player.state])
	print("Got up from the street: %d / %d (%d of them in through a window)   by style: %s" % [ok, tested, windows, str(by_style)])
	for f in fails.slice(0, 14):
		print("  FAIL ", f)
	quit()

extends SceneTree
## Prints --cam= strings for a handful of buildings near the main piazza.

func _initialize() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await physics_frame
	var city: Node = main.get_node("Florence")
	var want := {"casa": 0, "palazzo": 0, "bottega": 0, "torre": 0}
	for b in city.buildings:
		if not b["hollow"] or not b.has("door_pos"):
			continue
		var p: Vector3 = b["pos"]
		if absf(p.x + 48) > 40 or p.z < 30 or p.z > 100:
			continue
		var st: String = b["style"]
		if want[st] >= 1:
			continue
		want[st] += 1
		var base: Vector3 = b["pos"]
		var dp: Vector3 = base + b["door_pos"]
		var n: Vector3 = b["door_n"]
		var out_cam := dp + n * 7.0 + Vector3(0, 2.0, 0)
		var in_cam := dp - n * 1.2 + Vector3(0, 1.7, 0)
		var in_target := dp - n * 8.0 + Vector3(0, 1.2, 0)
		var r: Rect2 = b["stair_rect"]
		print("%s %s door_side=%s stair_side=%s" % [st, str(base), b["door_side"], b["stair_side"]])
		print("  outside: --cam=%.1f,%.1f,%.1f,%.1f,%.1f,%.1f" % [out_cam.x, out_cam.y, out_cam.z, dp.x, 3.0, dp.z])
		print("  inside : --cam=%.1f,%.1f,%.1f,%.1f,%.1f,%.1f" % [in_cam.x, in_cam.y, in_cam.z, in_target.x, in_target.y, in_target.z])
		# upstairs: stand on the first floor looking at the street wall from the back
		var up_cam := dp - n * 6.0 + Vector3(0, 6.7, 0)
		var up_target := dp + n * 1.0 + Vector3(0, 6.2, 0)
		print("  upstairs: --cam=%.1f,%.1f,%.1f,%.1f,%.1f,%.1f" % [up_cam.x, up_cam.y, up_cam.z, up_target.x, up_target.y, up_target.z])
	quit()

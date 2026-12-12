extends SceneTree
## Prints --cam= strings (outside the door, and inside looking at the counter) for one shop of each kind.
##   godot --headless --path . -s tests/shoplist.gd

func _initialize() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await physics_frame
	var city: Node = main.get_node("Florence")
	var seen := {}
	for b in city.buildings:
		if not b["hollow"] or not b.has("door_pos"):
			continue
		for e in b["extras"]:
			if String(e["type"]) != "shop":
				continue
			var kind: String = e["kind"]
			if seen.has(kind):
				continue
			seen[kind] = true
			var base: Vector3 = b["pos"]
			var dp: Vector3 = base + b["door_pos"]
			var n: Vector3 = b["door_n"]
			var counter: Vector3 = base + e["counter"]
			var out_cam := dp + n * 7.0 + Vector3(0, 2.0, 0)
			var in_cam := dp - n * 1.0 + Vector3(0, 1.7, 0)
			var in_tgt := counter - n * 3.0 + Vector3(0, 1.2, 0)
			var labels := 0
			for e2 in b["extras"]:
				if String(e2["type"]) == "label":
					labels += 1
					print("   label ", e2["text"], " at ", e2["pos"], " n=", e2["normal"])
			print("%s at %s door_side=%s labels=%d" % [kind, str(base), b["door_side"], labels])
			print("  outside: --cam=%.1f,%.1f,%.1f,%.1f,%.1f,%.1f" % [out_cam.x, out_cam.y, out_cam.z, dp.x, 3.0, dp.z])
			print("  inside : --cam=%.1f,%.1f,%.1f,%.1f,%.1f,%.1f" % [in_cam.x, in_cam.y, in_cam.z, in_tgt.x, in_tgt.y, in_tgt.z])
	quit()

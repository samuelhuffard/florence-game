extends SceneTree
## Probes what blocks the doorstep of the buildings at the given world x,z (pass "x,z" after --).
##   godot --headless --fixed-fps 60 --path . -s tests/blockprobe.gd -- -127.9,8.1

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var want := PackedStringArray(args[0].split(","))
	var wx := float(want[0])
	var wz := float(want[1])
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 4:
		await physics_frame
	var city: Node = main.get_node("Florence")
	for b in city.buildings:
		var base: Vector3 = b["pos"]
		if absf(base.x - wx) > 0.3 or absf(base.z - wz) > 0.3 or not b.has("door_pos"):
			continue
		var dn: Vector3 = b["door_n"]
		var dp: Vector3 = base + b["door_pos"]
		print("building ", b["style"], " base=", base, " door_pos=", dp, " n=", dn, " w=", b["w"], " d=", b["d"])
		var space := root.get_world_3d().direct_space_state
		for k: float in [2.5, 2.0, 1.5, 1.0, 0.5, 0.0, -0.5]:
			var from := dp + dn * k + Vector3(0, 0.9, 0)
			var q := PhysicsShapeQueryParameters3D.new()
			var sh := CapsuleShape3D.new()
			sh.radius = 0.4
			sh.height = 1.8
			q.shape = sh
			q.transform = Transform3D(Basis(), from)
			var hits := space.intersect_shape(q, 8)
			var names := []
			for h in hits:
				var c: Node3D = h["collider"]
				var sz := ""
				for ch in c.get_children():
					if ch is CollisionShape3D and ch.shape is BoxShape3D:
						sz = str(ch.shape.size)
				names.append("%s pos=%s box=%s kids=%d" % [c.name, str(c.global_position), sz, c.get_child_count()])
			print("  k=%.1f at %s overlaps %s" % [k, str(from), str(names)])
	quit()

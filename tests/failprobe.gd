extends SceneTree
## Re-runs the door walk and stair climbs for the buildings at the given "x,z" world positions and reports
## which collider stops the walker.
##   godot --headless --fixed-fps 60 --path . -s tests/failprobe.gd -- -19.9,-115.9 -99.9,-55.9

func _describe(c: Node) -> String:
	var sz := ""
	for ch in c.get_children():
		if ch is CollisionShape3D and ch.shape is BoxShape3D:
			sz = str(ch.shape.size)
	return "%s pos=%s box=%s" % [c.name, str((c as Node3D).global_position), sz]


func _walk(body: CharacterBody3D, dir: Vector3, frames: int, speed: float) -> Array:
	var max_y := body.global_position.y
	var blockers := {}
	for i in frames:
		if not body.is_on_floor():
			body.velocity.y -= 9.8 / 60.0
		body.velocity.x = dir.x * speed
		body.velocity.z = dir.z * speed
		body.move_and_slide()
		for k in body.get_slide_collision_count():
			var col := body.get_slide_collision(k)
			var n: Vector3 = col.get_normal()
			blockers[_describe(col.get_collider())] = str(col.get_position()) + " n=" + str(n)
		max_y = maxf(max_y, body.global_position.y)
		await physics_frame
	return [max_y, blockers]


func _initialize() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 4:
		await physics_frame
	var city: Node = main.get_node("Florence")
	var body := CharacterBody3D.new()
	var shape := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.4
	cap.height = 1.8
	shape.shape = cap
	shape.position.y = 0.9
	body.add_child(shape)
	root.add_child(body)
	for arg in OS.get_cmdline_user_args():
		var p := PackedStringArray(arg.split(","))
		var wx := float(p[0])
		var wz := float(p[1])
		for b in city.buildings:
			var base: Vector3 = b["pos"]
			if absf(base.x - wx) > 0.3 or absf(base.z - wz) > 0.3 or not b.has("door_pos"):
				continue
			var dn: Vector3 = b["door_n"]
			var dp: Vector3 = base + b["door_pos"]
			body.global_position = dp + dn * 2.5 + Vector3(0, 0.05, 0)
			body.velocity = Vector3.ZERO
			var r: Array = await _walk(body, -dn, 130, 3.0)
			print("DOOR %s %s ended local %s blockers=%s" % [b["style"], str(base), str(body.global_position - base), str(r[1])])
			for fl in b["flights"]:
				var rc: Rect2 = fl["rect"]
				var plus: bool = fl["plus"]
				var y0: float = fl["y0"]
				var y1: float = fl["y1"]
				var sx: float = rc.position.x + (0.5 if plus else rc.size.x - 0.5)
				body.global_position = base + Vector3(sx, y0 + 0.05, rc.position.y + rc.size.y * 0.5)
				body.velocity = Vector3.ZERO
				var dir := Vector3(1, 0, 0) if plus else Vector3(-1, 0, 0)
				var rs: Array = await _walk(body, dir, 200, 3.0)
				if float(rs[0]) <= y1 - 0.5:
					print("STAIRS %s %s flight %.1f->%.1f rect=%s plus=%s max_y=%.2f ended local %s blockers=%s" % [
						b["style"], str(base), y0, y1, str(rc), str(plus), float(rs[0]), str(body.global_position - base), str(rs[1])])
	quit()

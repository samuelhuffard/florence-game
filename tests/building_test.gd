extends SceneTree
## For every hollow building: walk in through the front door, then walk up the stairs.

func _walk(body: CharacterBody3D, dir: Vector3, frames: int, speed: float) -> float:
	var max_y := body.global_position.y
	for i in frames:
		if not body.is_on_floor():
			body.velocity.y -= 9.8 / 60.0
		body.velocity.x = dir.x * speed
		body.velocity.z = dir.z * speed
		body.move_and_slide()
		max_y = maxf(max_y, body.global_position.y)
		await physics_frame
	return max_y


func _initialize() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await physics_frame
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

	var tested := 0
	var entered := 0
	var stairs_ok := 0
	var stairs_tested := 0
	var fails: Array[String] = []
	var limit := 100000
	for b in city.buildings:
		if tested >= limit:
			break
		if not b["hollow"] or not b.has("door_pos"):
			continue
		tested += 1
		var base: Vector3 = b["pos"]
		var dn: Vector3 = b["door_n"]
		var dp: Vector3 = base + b["door_pos"]
		# --- walk in
		body.global_position = dp + dn * 2.5 + Vector3(0, 0.05, 0)
		body.velocity = Vector3.ZERO
		await _walk(body, -dn, 130, 3.0)
		var local: Vector3 = body.global_position - base
		var inside: bool = local.x > 0.4 and local.x < b["w"] - 0.4 and local.z > 0.4 and local.z < b["d"] - 0.4
		if inside:
			entered += 1
		else:
			fails.append("DOOR %s at %s side=%s ended=%s" % [b["style"], str(base), b["door_side"], str(local)])
		# --- every flight of stairs, ground to attic
		for fl in b["flights"]:
			stairs_tested += 1
			var r: Rect2 = fl["rect"]
			var plus: bool = fl["plus"]
			var y0: float = fl["y0"]
			var y1: float = fl["y1"]
			var sx: float = r.position.x + (0.5 if plus else r.size.x - 0.5)
			body.global_position = base + Vector3(sx, y0 + 0.05, r.position.y + r.size.y * 0.5)
			body.velocity = Vector3.ZERO
			var dir := Vector3(1, 0, 0) if plus else Vector3(-1, 0, 0)
			var max_y: float = await _walk(body, dir, 200, 3.0)
			if max_y > y1 - 0.5:
				stairs_ok += 1
			else:
				fails.append("STAIRS %s at %s flight %.1f->%.1f max_y=%.2f" % [b["style"], str(base), y0, y1, max_y])
	print("Doors: %d / %d walked in    Stairs: %d / %d flights climbed" % [entered, tested, stairs_ok, stairs_tested])
	for f in fails.slice(0, 12):
		print("  ", f)
	quit()

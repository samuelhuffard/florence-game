extends SceneTree
## Walk a test capsule at each street end, with a jump, and report how far it gets.

var cases := [
	["Centre door -> straight through to altar wall", Vector3(-50, 1, 0), Vector3(1, 0, 0)],
	["Side door (z=7.5) -> hits pillar inside", Vector3(-50, 1, 7.5), Vector3(1, 0, 0)],
	["South wall of nave from outside", Vector3(-20, 1, 14), Vector3(0, 0, -1)],
	["Facade wall beside door", Vector3(-50, 1, 3.5), Vector3(1, 0, 0)],
	["Transept south end from inside", Vector3(18, 1, 5), Vector3(0, 0, 1)],
	["Calzaiuoli south end", Vector3(-48, 1, 100), Vector3(0, 0, 1)],
	["Via Roma west end (under bridge)", Vector3(-100, 1, 0), Vector3(-1, 0, 0)],
	["East street end", Vector3(100, 1, 0), Vector3(1, 0, 0)],
]


func _initialize() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await physics_frame
	await physics_frame
	for c in cases:
		var body := CharacterBody3D.new()
		var shape := CollisionShape3D.new()
		var cap := CapsuleShape3D.new()
		cap.radius = 0.4
		cap.height = 1.8
		shape.shape = cap
		shape.position.y = 0.9
		body.add_child(shape)
		root.add_child(body)
		body.global_position = c[1]
		var dir: Vector3 = c[2]
		var jumped := 0
		for i in 600:
			if body.is_on_floor() and i % 40 == 0:
				body.velocity.y = 5.0  # keep hopping, like a player mashing space
				jumped += 1
			elif not body.is_on_floor():
				body.velocity.y -= 9.8 / 60.0
			body.velocity.x = dir.x * 9.0
			body.velocity.z = dir.z * 9.0
			body.move_and_slide()
			await physics_frame
		print("%-36s start=%s end=(%.1f, %.1f, %.1f)" % [c[0], c[1], body.global_position.x,
			body.global_position.y, body.global_position.z])
		body.queue_free()
	quit()

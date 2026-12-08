extends SceneTree
func _try(player: CharacterBody3D, label: String, start: Vector3, n: Vector3, frames: int) -> void:
	player.state = 0
	player.motion_mode = CharacterBody3D.MOTION_MODE_GROUNDED
	player.global_position = start
	player.rotation.y = atan2(n.x, n.z)
	player.velocity = Vector3.ZERO
	await physics_frame
	player.sim = {"fwd": true, "jump": true}
	var max_y := 0.0
	for i in frames:
		await physics_frame
		max_y = maxf(max_y, player.global_position.y)
		if i == 30:
			player.sim = {"fwd": true}
	player.sim = {}
	print("%-28s reached y=%.1f  (final y=%.1f, state=%d)" % [label, max_y, player.global_position.y, player.state])

func _initialize() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for c in main.get_children():
		if c is CharacterBody3D:
			c.queue_free()
	await physics_frame
	await physics_frame
	var player := CharacterBody3D.new()
	player.set_script(load("res://scripts/player.gd"))
	root.add_child(player)
	await physics_frame
	await _try(player, "Campanile (51 m tower)", Vector3(-28.6, 0.05, 22), Vector3(1, 0, 0), 1500)
	await _try(player, "Duomo nave south wall", Vector3(-20, 0.05, 12.6), Vector3(0, 0, 1), 900)
	await _try(player, "Baptistery", Vector3(-59.0, 0.05, 0), Vector3(1, 0, 0), 700)
	await _try(player, "Palazzo Vecchio west face", Vector3(-1.0, 0.05, 110), Vector3(-1, 0, 0), 900)
	quit()

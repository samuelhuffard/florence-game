extends SceneTree
## Renders a close-up of the player model so the face texture can be checked.
##   godot --path . -s tests/portrait.gd -- out.png

func _initialize() -> void:
	var out := "portrait.png"
	for a in OS.get_cmdline_user_args():
		out = a
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.35, 0.4, 0.5)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.7, 0.7, 0.7)
	var we := WorldEnvironment.new()
	we.environment = env
	root.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-30, 25, 0)
	root.add_child(sun)
	var m: Node3D = load("res://scripts/human_model.gd").create({"kind": "partisan", "face": 0, "hat": "beret",
		"face_path": "res://assets/faces/chaz.png", "skin": Color(0.84, 0.62, 0.48), "hair": Color(0.24, 0.15, 0.08),
		"top": Color(0.35, 0.24, 0.15), "bottom": Color(0.24, 0.23, 0.21), "scarf": Color(0.7, 0.1, 0.08)})
	root.add_child(m)
	var cam := Camera3D.new()
	root.add_child(cam)
	cam.look_at_from_position(Vector3(0, 1.62, -1.0), Vector3(0, 1.58, 0))
	cam.current = true
	for i in 10:
		await process_frame
	root.get_viewport().get_texture().get_image().save_png(out)
	quit()

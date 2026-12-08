class_name Board
extends Interactable
## A wall board with a short caption in the world and the full text in a panel when you press E.

var title := ""
var body_text := ""


## `face` is the direction the board's front looks (away from the wall).
static func create(pos: Vector3, face: Vector3, size: Vector2, title_text: String, full_text: String,
		caption: String) -> Board:
	var b := Board.new(true)
	b.position = pos
	b.rotation.y = atan2(face.x, face.z)   # local +Z -> face
	b.title = title_text
	b.body_text = full_text
	b.prompt = "Read: " + title_text
	b.action = func(player) -> void:
		var hud: Object = player.get("hud")
		if hud != null:
			hud.show_text(b.title, b.body_text)
	var wood := CityMaterials.flat(Color(0.30, 0.20, 0.12), 0.8)
	var paper := CityMaterials.flat(Color(0.88, 0.82, 0.66), 1.0)
	b.add_box_mesh(Vector3(size.x, size.y, 0.06), wood, Vector3(0, 0, 0.03))
	b.add_box_mesh(Vector3(size.x - 0.16, size.y - 0.16, 0.02), paper, Vector3(0, 0, 0.07))
	b.add_box_shape(Vector3(size.x, size.y, 0.1), Vector3(0, 0, 0.05))
	var label := Label3D.new()
	label.text = caption
	label.font_size = 40
	label.pixel_size = 0.0036
	label.modulate = Color(0.12, 0.09, 0.06)
	label.position = Vector3(0, 0, 0.085)
	label.width = (size.x - 0.3) / 0.0036
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.double_sided = false
	b.add_child(label)
	return b


## A table with a map on it.
static func create_table(pos: Vector3, title_text: String, full_text: String) -> Board:
	var b := Board.new(true)
	b.position = pos
	b.title = title_text
	b.body_text = full_text
	b.prompt = "Study: " + title_text
	b.action = func(player) -> void:
		var hud: Object = player.get("hud")
		if hud != null:
			hud.show_text(b.title, b.body_text)
	var wood := CityMaterials.pbr("wood_planks", 0.6)
	var paper := CityMaterials.flat(Color(0.86, 0.80, 0.62), 1.0)
	b.add_box_mesh(Vector3(1.8, 0.08, 1.0), wood, Vector3(0, 0.78, 0))
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			b.add_box_mesh(Vector3(0.08, 0.76, 0.08), wood, Vector3(sx * 0.8, 0.38, sz * 0.4))
	b.add_box_mesh(Vector3(1.3, 0.01, 0.7), paper, Vector3(0, 0.83, 0))
	b.add_box_shape(Vector3(1.8, 0.85, 1.0), Vector3(0, 0.42, 0))
	return b

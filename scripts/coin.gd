class_name Coin
extends Area3D
## A coin: walk into it to pick it up. Spins and bobs so it catches the eye on a rooftop.

var value := 10
var _t := randf() * TAU
var _mesh: MeshInstance3D
var _base_y := 0.0


static func create(pos: Vector3, lire: int = 10) -> Coin:
	var c := Coin.new()
	c.position = pos
	c.value = lire
	c._base_y = pos.y
	c.collision_layer = 0
	c.collision_mask = 1
	var cs := CollisionShape3D.new()
	var sh := SphereShape3D.new()
	sh.radius = 0.7
	cs.shape = sh
	c.add_child(cs)
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.2
	cm.bottom_radius = 0.2
	cm.height = 0.04
	mi.mesh = cm
	mi.rotation.x = PI * 0.5
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.95, 0.75, 0.2)
	mat.metallic = 0.9
	mat.roughness = 0.3
	mat.emission_enabled = true
	mat.emission = Color(0.9, 0.6, 0.1)
	mat.emission_energy_multiplier = 0.5
	mi.material_override = mat
	c._mesh = mi
	c.add_child(mi)
	c.body_entered.connect(c._on_body)
	return c


func _process(delta: float) -> void:
	_t += delta * 3.0
	rotation.y += delta * 2.5
	position.y = _base_y + sin(_t) * 0.08


func _on_body(body: Node) -> void:
	if body.is_in_group("player"):
		Game.add_money(value)
		Game.say("+%d lire" % value)
		queue_free()

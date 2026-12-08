class_name FireZone
extends Area3D
## A burning patch: 3.5 m across, 7 seconds, 30 damage per second to anyone standing in it.

const RADIUS := 3.5
const DPS := 30.0
const LIFE := 7.0

var _t := 0.0
var _tick := 0.0
var _light: OmniLight3D
var _source: Node


static func spawn(n: Node, at: Vector3, source: Node) -> void:
	var z := FireZone.new()
	z._source = source
	z.collision_layer = 0
	z.collision_mask = 1 | 4
	var cs := CollisionShape3D.new()
	var sh := CylinderShape3D.new()
	sh.radius = RADIUS
	sh.height = 2.5
	cs.shape = sh
	cs.position = Vector3(0, 1.0, 0)
	z.add_child(cs)
	var world := n.get_tree().current_scene if n.get_tree().current_scene else n.get_tree().root
	world.add_child(z)
	z.global_position = at
	z._light = OmniLight3D.new()
	z._light.light_color = Color(1.0, 0.55, 0.2)
	z._light.light_energy = 4.0
	z._light.omni_range = 9.0
	z._light.position = Vector3(0, 1.0, 0)
	z.add_child(z._light)
	var p := CPUParticles3D.new()
	p.amount = 60
	p.lifetime = 0.9
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = RADIUS * 0.8
	p.direction = Vector3.UP
	p.spread = 15.0
	p.initial_velocity_min = 0.6
	p.initial_velocity_max = 2.0
	p.gravity = Vector3(0, 2.0, 0)
	p.scale_amount_min = 1.0
	p.scale_amount_max = 2.5
	var bm := SphereMesh.new()
	bm.radius = 0.12
	bm.height = 0.24
	p.mesh = bm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.5, 0.1, 0.8)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.45, 0.1)
	mat.emission_energy_multiplier = 3.0
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	p.material_override = mat
	z.add_child(p)


func _physics_process(delta: float) -> void:
	_t += delta
	_tick += delta
	_light.light_energy = 3.0 + sin(_t * 23.0) * 0.8 + sin(_t * 7.0) * 0.6
	if _tick >= 0.25:
		_tick = 0.0
		for b in get_overlapping_bodies():
			if b.has_method("take_damage"):
				b.call("take_damage", DPS * 0.25, b.global_position + Vector3(0, 1, 0), Vector3.UP, _source)
	if _t > LIFE:
		queue_free()

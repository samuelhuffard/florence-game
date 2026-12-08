class_name Ladder
extends Node3D
## A vertical ladder. The node origin is the foot of the rails against the wall; `normal` is the
## horizontal direction from the wall toward the climber. Mount with E (or E at the top hole to
## climb down). If `hatch` is set and shut, you can only climb to just under it.

var normal := Vector3(1, 0, 0)
var height := 5.0
var exit_rel := Vector3.ZERO     # where you step out at the top, relative to the origin
var hatch: Trapdoor = null


static func create(pos: Vector3, nrm: Vector3, height_m: float, exit_local: Vector3) -> Ladder:
	var l := Ladder.new()
	l.position = pos
	l.normal = nrm
	l.height = height_m
	l.exit_rel = exit_local - pos
	l._build()
	return l


func _build() -> void:
	var tangent := normal.cross(Vector3.UP).normalized()
	var mb := MeshBuilder.new()
	for s: float in [-1.0, 1.0]:
		var c := tangent * 0.25 * s
		mb.box("wood", c + Vector3(-0.035, 0, -0.035) + normal * 0.05, c + Vector3(0.035, height, 0.035) + normal * 0.05, 0.5, false)
	var y := 0.3
	while y < height:
		var a := -tangent * 0.25 + normal * 0.05
		var b := tangent * 0.25 + normal * 0.05
		mb.box("wood", Vector3(minf(a.x, b.x) - 0.025, y - 0.02, minf(a.z, b.z) - 0.025),
			Vector3(maxf(a.x, b.x) + 0.025, y + 0.02, maxf(a.z, b.z) + 0.025), 0.5, false)
		y += 0.3
	var mi := MeshInstance3D.new()
	mi.mesh = mb.to_mesh({"wood": CityMaterials.pbr("wood_planks", 0.6)})
	add_child(mi)

	# mount from anywhere along it
	var body := Interactable.new(false)
	body.prompt = "Climb ladder"
	body.action = func(p) -> void: p.mount_ladder(self, false)
	var depth := 0.6
	var size := Vector3(depth, height, 0.8) if absf(normal.x) > 0.5 else Vector3(0.8, height, depth)
	body.add_box_shape(size, Vector3(0, height * 0.5, 0) + normal * 0.35)
	add_child(body)

	# and a trigger over the hole at the top so you can climb down
	var top := Interactable.new(false)
	top.prompt = "Climb down the ladder"
	top.action = func(p) -> void: p.mount_ladder(self, true)
	top.add_box_shape(Vector3(1.3, 0.6, 1.3), Vector3(0, height - 0.1, 0) + normal * 0.5)
	add_child(top)


func w_base() -> Vector3:
	return global_position


func w_normal() -> Vector3:
	return (global_transform.basis * normal).normalized()


func w_exit() -> Vector3:
	return global_position + exit_rel


## Highest y a climber's feet may reach: just under the hatch while it is shut.
func w_max_y() -> float:
	if hatch != null and hatch.closed():
		return hatch.global_position.y - 1.9
	return global_position.y + height - 0.35

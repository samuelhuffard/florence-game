class_name Interactable
extends StaticBody3D
## Anything the player can look at and press E on.
## Physics layer 1 = world (the player collides with it), layer 2 = "interactable" (the
## player's E-ray only sees layer 2). An Interactable sits on both unless `solid` is false.

var prompt := "Use"
var prompt_fn := Callable()   # optional: returns the prompt text dynamically
var action := Callable()      # called with the player when E is pressed


func _init(solid: bool = true) -> void:
	collision_layer = 3 if solid else 2
	collision_mask = 0


func get_prompt() -> String:
	if prompt_fn.is_valid():
		return String(prompt_fn.call())
	return prompt


func interact(player: Node) -> void:
	if action.is_valid():
		action.call(player)


## Add a box collision shape (centered on this node).
func add_box_shape(size: Vector3, offset: Vector3 = Vector3.ZERO) -> void:
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	cs.position = offset
	add_child(cs)


func add_box_mesh(size: Vector3, mat: Material, offset: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = offset
	add_child(mi)
	return mi

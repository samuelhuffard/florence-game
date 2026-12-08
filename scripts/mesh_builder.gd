class_name MeshBuilder
extends RefCounted
## Collects indexed quads/triangles per material key, plus a separate triangle soup
## for collision, and turns them into an ArrayMesh.
##
## Conventions (matching Godot): front faces are clockwise. quad() takes four points
## around the perimeter starting at the bottom-left as seen from the front; pass
## `want_n` to have it flip itself to face a given direction. UV v DEcreases as you
## go up (Godot textures have v pointing down), so callers pass v0 = -y.

const WHITE := Color(1, 1, 1)


class Surf:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var uv := PackedVector2Array()
	var c := PackedColorArray()
	var t := PackedFloat32Array()
	var idx := PackedInt32Array()


var surfaces := {}
var col_tris := PackedVector3Array()


func _surf(key: String) -> Surf:
	if not surfaces.has(key):
		surfaces[key] = Surf.new()
	return surfaces[key]


func _add_vertex(s: Surf, p: Vector3, nrm: Vector3, uv: Vector2, col: Color, tan: Vector3) -> void:
	s.v.append(p)
	s.n.append(nrm)
	s.uv.append(uv)
	s.c.append(col)
	s.t.append(tan.x)
	s.t.append(tan.y)
	s.t.append(tan.z)
	s.t.append(1.0)


func _add_collision(a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	col_tris.append(a)
	col_tris.append(c)
	col_tris.append(b)
	col_tris.append(a)
	col_tris.append(d)
	col_tris.append(c)


## Quad with automatic UVs (metres * inv_tile). u0 / v0 are the UV origin in metres.
func quad(key: String, a: Vector3, b: Vector3, c: Vector3, d: Vector3, u0: float, v0: float,
		inv_tile: float = 0.25, want_n: Vector3 = Vector3.ZERO, col_lo: Color = WHITE,
		col_hi: Color = WHITE, collide: bool = false) -> void:
	var n := (b - a).cross(d - a)
	if n.length_squared() < 1e-9:
		return
	n = n.normalized()
	if want_n != Vector3.ZERO and n.dot(want_n) < 0.0:
		var ta := a
		var tc := c
		a = b
		b = ta
		c = d
		d = tc
		n = -n
	var ulen := (b - a).length() * inv_tile
	var vlen := (d - a).length() * inv_tile
	var ua := u0 * inv_tile
	var va := v0 * inv_tile
	_emit(key, a, b, c, d, Vector2(ua, va), Vector2(ua + ulen, va), Vector2(ua + ulen, va - vlen),
		Vector2(ua, va - vlen), n, col_lo, col_hi, collide)


## Quad with explicit UVs (used for shutters, which map a sub-rectangle of a texture).
func quad_uv(key: String, a: Vector3, b: Vector3, c: Vector3, d: Vector3, uva: Vector2, uvb: Vector2,
		uvc: Vector2, uvd: Vector2, want_n: Vector3 = Vector3.ZERO, collide: bool = false) -> void:
	var n := (b - a).cross(d - a)
	if n.length_squared() < 1e-9:
		return
	n = n.normalized()
	if want_n != Vector3.ZERO and n.dot(want_n) < 0.0:
		var ta := a
		var tc := c
		a = b
		b = ta
		c = d
		d = tc
		var t_uva := uva
		var t_uvc := uvc
		uva = uvb
		uvb = t_uva
		uvc = uvd
		uvd = t_uvc
		n = -n
	_emit(key, a, b, c, d, uva, uvb, uvc, uvd, n, WHITE, WHITE, collide)


func _emit(key: String, a: Vector3, b: Vector3, c: Vector3, d: Vector3, uva: Vector2, uvb: Vector2,
		uvc: Vector2, uvd: Vector2, n: Vector3, col_lo: Color, col_hi: Color, collide: bool) -> void:
	var s := _surf(key)
	var tan := (b - a).normalized()
	var base := s.v.size()
	_add_vertex(s, a, n, uva, col_lo, tan)
	_add_vertex(s, b, n, uvb, col_lo, tan)
	_add_vertex(s, c, n, uvc, col_hi, tan)
	_add_vertex(s, d, n, uvd, col_hi, tan)
	# clockwise from the front: (a, d, c) and (a, c, b)
	s.idx.append(base)
	s.idx.append(base + 3)
	s.idx.append(base + 2)
	s.idx.append(base)
	s.idx.append(base + 2)
	s.idx.append(base + 1)
	if collide:
		_add_collision(a, b, c, d)


func tri(key: String, a: Vector3, b: Vector3, c: Vector3, uva: Vector2, uvb: Vector2, uvc: Vector2,
		want_n: Vector3 = Vector3.ZERO, collide: bool = false) -> void:
	var n := (b - a).cross(c - a)
	if n.length_squared() < 1e-9:
		return
	n = n.normalized()
	if want_n != Vector3.ZERO and n.dot(want_n) < 0.0:
		var tb := b
		b = c
		c = tb
		var tuvb := uvb
		uvb = uvc
		uvc = tuvb
		n = -n
	var s := _surf(key)
	var tan := (b - a).normalized()
	var base := s.v.size()
	_add_vertex(s, a, n, uva, WHITE, tan)
	_add_vertex(s, b, n, uvb, WHITE, tan)
	_add_vertex(s, c, n, uvc, WHITE, tan)
	# a, b, c is counter-clockwise from the front -> emit (a, c, b)
	s.idx.append(base)
	s.idx.append(base + 2)
	s.idx.append(base + 1)
	if collide:
		col_tris.append(a)
		col_tris.append(b)
		col_tris.append(c)


## Axis-aligned box. `mask` bits: 1=+x 2=-x 4=+y 8=-y 16=+z 32=-z.
func box(key: String, mn: Vector3, mx: Vector3, inv_tile: float = 0.25, collide: bool = false,
		mask: int = 63, col_lo: Color = WHITE, col_hi: Color = WHITE) -> void:
	if mask & 16:
		quad(key, Vector3(mn.x, mn.y, mx.z), Vector3(mx.x, mn.y, mx.z), Vector3(mx.x, mx.y, mx.z),
			Vector3(mn.x, mx.y, mx.z), mn.x, -mn.y, inv_tile, Vector3.ZERO, col_lo, col_hi, collide)
	if mask & 32:
		quad(key, Vector3(mx.x, mn.y, mn.z), Vector3(mn.x, mn.y, mn.z), Vector3(mn.x, mx.y, mn.z),
			Vector3(mx.x, mx.y, mn.z), -mx.x, -mn.y, inv_tile, Vector3.ZERO, col_lo, col_hi, collide)
	if mask & 1:
		quad(key, Vector3(mx.x, mn.y, mx.z), Vector3(mx.x, mn.y, mn.z), Vector3(mx.x, mx.y, mn.z),
			Vector3(mx.x, mx.y, mx.z), -mx.z, -mn.y, inv_tile, Vector3.ZERO, col_lo, col_hi, collide)
	if mask & 2:
		quad(key, Vector3(mn.x, mn.y, mn.z), Vector3(mn.x, mn.y, mx.z), Vector3(mn.x, mx.y, mx.z),
			Vector3(mn.x, mx.y, mn.z), mn.z, -mn.y, inv_tile, Vector3.ZERO, col_lo, col_hi, collide)
	if mask & 4:
		quad(key, Vector3(mn.x, mx.y, mx.z), Vector3(mx.x, mx.y, mx.z), Vector3(mx.x, mx.y, mn.z),
			Vector3(mn.x, mx.y, mn.z), mn.x, mx.z, inv_tile, Vector3.ZERO, col_hi, col_hi, collide)
	if mask & 8:
		quad(key, Vector3(mn.x, mn.y, mn.z), Vector3(mx.x, mn.y, mn.z), Vector3(mx.x, mn.y, mx.z),
			Vector3(mn.x, mn.y, mx.z), mn.x, -mn.z, inv_tile, Vector3.ZERO, col_lo, col_lo, collide)


## Collision-only box (invisible blocker, e.g. behind window bars).
func collision_box(mn: Vector3, mx: Vector3) -> void:
	var p := [
		Vector3(mn.x, mn.y, mn.z), Vector3(mx.x, mn.y, mn.z), Vector3(mx.x, mn.y, mx.z), Vector3(mn.x, mn.y, mx.z),
		Vector3(mn.x, mx.y, mn.z), Vector3(mx.x, mx.y, mn.z), Vector3(mx.x, mx.y, mx.z), Vector3(mn.x, mx.y, mx.z),
	]
	_add_collision(p[0], p[1], p[2], p[3])  # bottom
	_add_collision(p[4], p[5], p[6], p[7])  # top
	_add_collision(p[0], p[1], p[5], p[4])  # -z
	_add_collision(p[3], p[2], p[6], p[7])  # +z
	_add_collision(p[0], p[3], p[7], p[4])  # -x
	_add_collision(p[1], p[2], p[6], p[5])  # +x


func collision_quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	_add_collision(a, b, c, d)


func to_mesh(mats: Dictionary) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	for key in surfaces:
		var s: Surf = surfaces[key]
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = s.v
		arrays[Mesh.ARRAY_NORMAL] = s.n
		arrays[Mesh.ARRAY_TANGENT] = s.t
		arrays[Mesh.ARRAY_COLOR] = s.c
		arrays[Mesh.ARRAY_TEX_UV] = s.uv
		arrays[Mesh.ARRAY_INDEX] = s.idx
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var si := mesh.get_surface_count() - 1
		if mats.has(key):
			mesh.surface_set_material(si, mats[key])
	return mesh

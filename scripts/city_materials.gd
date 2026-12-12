class_name CityMaterials
extends RefCounted
## Builds the material library keyed by the names BuildingFactory uses.
## Textures come from assets/textures/*.png (made by tools/gen_textures.py). They are
## loaded straight from disk and given mipmaps here, so no editor import step is needed.

const PLASTERS := ["ochre", "terracotta", "cream", "pink", "sage", "rust", "gray", "yellow"]

static var _tex_cache := {}


static func load_tex(tex_name: String, normal_map: bool = false) -> ImageTexture:
	if _tex_cache.has(tex_name):
		return _tex_cache[tex_name]
	var path := ProjectSettings.globalize_path("res://assets/textures/%s.png" % tex_name)
	if not FileAccess.file_exists(path):
		return null
	var img := Image.load_from_file(path)
	if img == null:
		return null
	img.generate_mipmaps(normal_map)
	var tex := ImageTexture.create_from_image(img)
	_tex_cache[tex_name] = tex
	return tex


## A PBR material from `<name>.png` (+ `<name>_n.png` if present).
static func pbr(tex_name: String, roughness: float = 0.9, two_sided: bool = false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = load_tex(tex_name)
	var nt := load_tex(tex_name + "_n", true)
	if nt:
		m.normal_enabled = true
		m.normal_texture = nt
		m.normal_scale = 1.0
	m.roughness = roughness
	m.vertex_color_use_as_albedo = true
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	if two_sided:
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


## Same, but mapped in world/object space (for primitive meshes without good UVs).
static func triplanar(tex_name: String, tile_metres: float, roughness: float = 0.9,
		tint: Color = Color(1, 1, 1)) -> StandardMaterial3D:
	var m := pbr(tex_name, roughness)
	m.vertex_color_use_as_albedo = false
	m.albedo_color = tint
	m.uv1_triplanar = true
	var s := 1.0 / tile_metres
	m.uv1_scale = Vector3(s, s, s)
	return m


static func flat(color: Color, roughness: float = 0.9, two_sided: bool = false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = roughness
	m.vertex_color_use_as_albedo = true
	if two_sided:
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


static func build() -> Dictionary:
	var m := {}
	for c in PLASTERS:
		m["plaster_" + c] = pbr("plaster_" + c, 0.95)
	m["wash"] = pbr("plaster_cream", 0.95)
	m["stone"] = pbr("stone_ashlar", 0.9)
	m["paving"] = pbr("stone_paving", 0.9)
	m["brick"] = pbr("brick", 0.95)
	m["roof"] = pbr("roof_tile", 0.75, true)
	m["wood"] = pbr("wood_planks", 0.7)

	var glass := flat(Color(0.05, 0.07, 0.10), 0.1)
	glass.metallic = 0.4
	glass.metallic_specular = 0.8
	m["glass"] = glass

	var iron := StandardMaterial3D.new()
	iron.albedo_texture = load_tex("iron_rail")
	iron.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	iron.alpha_scissor_threshold = 0.5
	iron.cull_mode = BaseMaterial3D.CULL_DISABLED
	iron.roughness = 0.5
	iron.metallic = 0.4
	m["iron"] = iron

	var tints := {
		"green": Color(0.20, 0.36, 0.24),
		"brown": Color(0.36, 0.22, 0.12),
		"gray": Color(0.52, 0.54, 0.54),
		"blue": Color(0.24, 0.34, 0.50),
		"red": Color(0.50, 0.17, 0.14),
	}
	for k in tints:
		var s := StandardMaterial3D.new()
		s.albedo_texture = load_tex("shutter")
		s.albedo_color = tints[k]
		s.roughness = 0.8
		s.cull_mode = BaseMaterial3D.CULL_DISABLED
		s.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		m["shutter_" + k] = s

	for k in ["red", "green", "cream", "blue"]:
		m["awning_" + k] = pbr("awning_" + k, 1.0, true)
	m["sign"] = flat(Color(0.10, 0.20, 0.15), 0.6)
	var pipe := flat(Color(0.14, 0.13, 0.12), 0.45)
	pipe.metallic = 0.5
	m["pipe"] = pipe
	var lamp := flat(Color(1.0, 0.9, 0.6), 0.4)
	lamp.emission_enabled = true
	lamp.emission = Color(1.0, 0.8, 0.45)
	lamp.emission_energy_multiplier = 2.5
	m["lamp"] = lamp
	var ivy := StandardMaterial3D.new()
	ivy.albedo_texture = load_tex("ivy")
	ivy.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	ivy.alpha_scissor_threshold = 0.5
	ivy.cull_mode = BaseMaterial3D.CULL_DISABLED
	ivy.roughness = 0.9
	ivy.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	m["ivy"] = ivy
	m["leaf"] = flat(Color(0.20, 0.40, 0.14), 1.0)
	m["dark"] = flat(Color(0.06, 0.05, 0.05), 0.8)
	m["paint"] = flat(Color(1, 1, 1), 0.85)
	return m

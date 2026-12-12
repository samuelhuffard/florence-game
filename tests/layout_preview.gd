extends SceneTree
## Renders the city plan (open ground, water, buildings) to a PNG: `godot --headless --path . -s tests/layout_preview.gd -- out.png`

func _initialize() -> void:
	var layout := CityLayout.new()
	layout.build()
	var out := "/tmp/layout.png"
	for a in OS.get_cmdline_user_args():
		out = a
	layout.make_image(6).save_png(out)
	var open := 0
	var bld := 0
	for v in layout.t:
		if v == CityLayout.OPEN:
			open += 1
		elif v == CityLayout.BLD:
			bld += 1
	print("open cells %d, building cells %d -> %s" % [open, bld, out])
	quit()

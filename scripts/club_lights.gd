extends OmniLight3D
## A party light that slowly cycles its colour and pulses with the music.

var phase := 0.0
var _t := 0.0


func _process(delta: float) -> void:
	_t += delta
	light_color = Color.from_hsv(fposmod(_t * 0.12 + phase * 0.16, 1.0), 0.8, 1.0)
	light_energy = 2.0 + 0.9 * sin(_t * 4.2 + phase)

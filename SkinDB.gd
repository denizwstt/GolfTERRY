extends Node

var _skins: Dictionary = {}

func _ready() -> void:
	_register_defaults()
	_load_tres_skins("res://skins/")

func get_skin(id: String) -> BallSkin:
	return _skins.get(id, _skins["classic"])

func get_all_ids() -> Array:
	return _skins.keys()

func _register_defaults() -> void:
	# 1. Klasik
	var m1 := StandardMaterial3D.new()
	m1.albedo_color = Color(0.95, 0.25, 0.25)
	m1.roughness = 0.25
	_add("classic", "Klasik", 0, m1, Color(1, 0.4, 0.4, 0.5))

	# 2. Altın
	var m2 := StandardMaterial3D.new()
	m2.albedo_color = Color(1.0, 0.82, 0.2)
	m2.metallic = 0.9
	m2.roughness = 0.15
	_add("gold", "Altın", 500, m2, Color(1, 0.85, 0.2, 0.6))

	# 3. Neon Siber
	var m3 := StandardMaterial3D.new()
	m3.albedo_color = Color(0.05, 0.05, 0.1)
	m3.emission_enabled = true
	m3.emission = Color(0.0, 0.95, 1.0)
	m3.emission_energy_multiplier = 2.0
	_add("neon", "Neon", 250, m3, Color(0.0, 0.95, 1.0, 0.7))

	# 4. Çizgili / Desenli (Shader'sız prosedürel doku - topun dönüşünü net gösterir)
	var m4 := StandardMaterial3D.new()
	m4.albedo_texture = _make_stripe_tex(Color.WHITE, Color(0.15, 0.45, 0.95))
	m4.roughness = 0.3
	_add("stripe", "Çizgili", 100, m4, Color(0.3, 0.6, 1.0, 0.5))

func _add(id: String, dname: String, price: int, mat: Material, trail_col: Color) -> void:
	var s := BallSkin.new()
	s.id = id
	s.display_name = dname
	s.price = price
	s.material = mat
	s.trail_color = trail_col
	_skins[id] = s

func _load_tres_skins(folder: String) -> void:
	var dir := DirAccess.open(folder)
	if not dir:
		return
	for f in dir.get_files():
		if f.ends_with(".tres") or f.ends_with(".res"):
			var res := load(folder + f)
			if res is BallSkin:
				_skins[res.id] = res

func _make_stripe_tex(c1: Color, c2: Color) -> ImageTexture:
	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	for x in 64:
		var col := c1 if (x / 16) % 2 == 0 else c2
		for y in 64:
			img.set_pixel(x, y, col)
	return ImageTexture.create_from_image(img)

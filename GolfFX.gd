extends RefCounted

static var _sfx_cache := {}


static func play_sfx(root: Node, key: String, f0: float, f1: float, dur: float, vol := 0.35, pitch := 1.0) -> void:
	if DisplayServer.get_name() == "headless":
		return
	if root == null or not root.is_inside_tree():
		return
	var p := AudioStreamPlayer.new()
	p.stream = _get_tone(key, f0, f1, dur, vol)
	p.pitch_scale = pitch
	root.add_child(p)
	p.finished.connect(p.queue_free)
	p.play()


static func _get_tone(key: String, f0: float, f1: float, dur: float, vol: float) -> AudioStreamWAV:
	if _sfx_cache.has(key):
		return _sfx_cache[key]
	var rate := 22050
	var count := int(dur * rate)
	var data := PackedByteArray()
	data.resize(count * 2)
	var phase := 0.0
	for i in count:
		var t := float(i) / float(count)
		var freq := lerpf(f0, f1, t)
		var env := pow(1.0 - t, 2.2) * vol
		phase += TAU * freq / float(rate)
		var sample := int(clampf(sin(phase) * env, -1.0, 1.0) * 32767.0)
		data.encode_s16(i * 2, sample)
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.data = data
	_sfx_cache[key] = wav
	return wav


static func confetti(root: Node, pos: Vector3) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var p := CPUParticles3D.new()
	p.position = pos + Vector3(0, 0.2, 0)
	p.one_shot = true
	p.explosiveness = 0.95
	p.amount = 42
	p.lifetime = 3.5
	p.direction = Vector3.UP
	p.spread = 32.0
	p.initial_velocity_min = 9.0
	p.initial_velocity_max = 16.0
	p.gravity = Vector3(0, -14, 0)
	p.angular_velocity_min = -180.0
	p.angular_velocity_max = 180.0

	var bm := BoxMesh.new()
	bm.size = Vector3(0.18, 0.04, 0.28)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	bm.material = mat
	p.mesh = bm

	var g := Gradient.new()
	g.colors = PackedColorArray([Color.RED, Color.YELLOW, Color.CYAN, Color.MAGENTA, Color.LIME])
	g.offsets = PackedFloat32Array([0.0, 0.25, 0.5, 0.75, 1.0])
	p.color_initial_ramp = g

	root.add_child(p)
	p.emitting = true
	root.get_tree().create_timer(3.5).timeout.connect(p.queue_free)

	var beam := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.9
	cm.bottom_radius = 1.1
	cm.height = 10.0
	beam.mesh = cm
	var bmat := StandardMaterial3D.new()
	bmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bmat.albedo_color = Color(1.0, 0.9, 0.3, 0.55)
	beam.material_override = bmat
	beam.position = pos + Vector3(0, 5.0, 0)
	root.add_child(beam)

	var tw := beam.create_tween().set_parallel(true)
	tw.tween_property(beam, "scale", Vector3(0.1, 1.4, 0.1), 0.65).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(bmat, "albedo_color:a", 0.0, 0.65)
	tw.chain().tween_callback(beam.queue_free)


static func sparks(root: Node, pos: Vector3, col := Color(1, 0.85, 0.35), count := 14) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var p := CPUParticles3D.new()
	p.position = pos
	p.one_shot = true
	p.explosiveness = 1.0
	p.amount = count
	p.lifetime = 0.32
	p.direction = Vector3.UP
	p.spread = 180.0
	p.initial_velocity_min = 4.0
	p.initial_velocity_max = 9.0
	p.gravity = Vector3(0, -10, 0)

	var sm := SphereMesh.new()
	sm.radius = 0.1
	sm.height = 0.2
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = col
	sm.material = mat
	p.mesh = sm

	var c := Curve.new()
	c.add_point(Vector2(0, 1))
	c.add_point(Vector2(1, 0))
	p.scale_amount_curve = c

	root.add_child(p)
	p.emitting = true
	root.get_tree().create_timer(0.45).timeout.connect(p.queue_free)

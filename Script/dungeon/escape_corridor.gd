extends Node3D
class_name EscapeCorridor

## Fuite de la grotte, après la revanche du boss : un long couloir qui monte
## vers le nord (le haut de l'écran), pendant que tout s'effondre.
##   - des rochers tombent sans arrêt devant le joueur (ombre au sol, puis
##     impact : voir FallingRock), certains visent là où il va passer ;
##   - derrière lui, un front d'éboulement avance et ensevelit le couloir.
##     S'il le rattrape : un coup, et il est projeté en avant ;
##   - au bout, une ouverture lumineuse : la sortie (signal finished).
##
## Construit par script par le Dungeon, loin des salles. Origine : milieu de
## l'entrée, au sol. Le couloir s'étend vers -Z.

signal finished

const EXIT_LIGHT := Color(1.0, 0.9, 0.7)
const SpawnFxLib := preload("res://Script/fx/spawn_fx.gd")

var length: float = 100.0
var width: float = 4.5
var wall_height: float = 4.0
var visual_wall_height: float = 5.0
var floor_color := Color("#7a5c3c")
var wall_color := Color("#4a3628")
var pillar_color := Color("#6e3a1e")
var player: CharacterBody3D

# --- Éboulement ---
## Délai avant que le front d'éboulement ne se mette en marche.
var front_grace: float = 1.5
## Vitesse du front (m/s) au départ et à la fin du couloir (marche du joueur : 6).
var front_speed := Vector2(3.0, 4.4)
## Un rocher devant le joueur toutes les… (secondes, au hasard entre les deux).
var rock_interval := Vector2(0.5, 0.9)
## Part des rochers qui visent l'endroit où le joueur sera à l'impact.
var aimed_ratio: float = 0.2

var _running: bool = false
var _done: bool = false
var _front_z: float = 2.0
var _rubble_z: float = 2.0
var _t: float = 0.0
var _rock_t: float = 1.0
var _front_rock_t: float = 0.0
var _rumble_t: float = 0.0
var _rng := RandomNumberGenerator.new()


# ---------------------------------------------------------------- CONSTRUCTION

func build() -> void:
	_rng.seed = 4242
	var hw: float = width * 0.5
	# Sol, un peu plus large que le couloir (sous les murs)
	_box(Vector3(width + 2.0, 1.0, length + 6.0), Vector3(0.0, -0.5, -length * 0.5), floor_color)
	# Murs latéraux en tronçons de 4 m : la caméra estompe celui qui gêne
	var seg: float = 4.0
	var z: float = 2.0
	while z > -length - 2.0:
		var zc: float = z - seg * 0.5
		for sx: float in [-1.0, 1.0]:
			_box(Vector3(1.0, wall_height, seg), Vector3(sx * (hw + 0.5), wall_height * 0.5, zc), wall_color, true, visual_wall_height)
		z -= seg
	# Entrée : éboulée, on ne revient pas en arrière
	_box(Vector3(width, wall_height, 1.0), Vector3(0.0, wall_height * 0.5, 2.5), wall_color.darkened(0.2), true, 0.0)
	_rubble_row(1.6, 6)
	# Fond : mur percé d'une ouverture lumineuse
	var gap: float = 3.0
	var side_w: float = (width - gap) * 0.5
	for sx: float in [-1.0, 1.0]:
		_box(Vector3(side_w, wall_height, 1.0), Vector3(sx * (gap * 0.5 + side_w * 0.5), wall_height * 0.5, -length - 0.5), wall_color, true, visual_wall_height)
	_build_exit(gap)
	_build_rock_mass()
	_build_lamps()


## Visuel + collision, comme les murs des salles (le visuel en métadonnée de
## la collision pour l'estompage de la caméra). visual_h = 0 : collision seule.
func _box(size: Vector3, pos: Vector3, color: Color, solid: bool = true, visual_h: float = -1.0) -> void:
	if visual_h != 0.0:
		var m := MeshInstance3D.new()
		var mesh := BoxMesh.new()
		mesh.size = size
		m.position = pos
		if visual_h > 0.0:
			mesh.size.y = visual_h
			m.position.y = pos.y - size.y * 0.5 + visual_h * 0.5
		m.mesh = mesh
		var mat := StandardMaterial3D.new()
		mat.albedo_color = color
		m.material_override = mat
		add_child(m)
		if solid:
			_body(size, pos, m)
		return
	if solid:
		_body(size, pos, null)


func _body(size: Vector3, pos: Vector3, visual: Node3D) -> void:
	var body := StaticBody3D.new()
	body.position = pos
	if visual != null:
		body.set_meta("visual", visual)
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	col.shape = shape
	body.add_child(col)
	add_child(body)


## Roche pleine tout autour du couloir, jusqu'aux bords de l'écran : on ne
## voit jamais le vide derrière les murs. Visuel seul (les murs fins
## portent les collisions).
func _build_rock_mass() -> void:
	var hw: float = width * 0.5
	var h: float = visual_wall_height
	var mass: float = 22.0          # épaisseur de chaque côté
	var top := wall_color.darkened(0.25)
	for sx: float in [-1.0, 1.0]:
		_box(Vector3(mass, h, length + 60.0), Vector3(sx * (hw + 1.0 + mass * 0.5), h * 0.5, -length * 0.5), top, false)
	# Derrière l'entrée éboulée et au-delà de la sortie
	_box(Vector3(width + 2.0, h, 25.0), Vector3(0.0, h * 0.5, 3.0 + 12.5), top, false)
	_box(Vector3(width + 2.0, h, 25.0), Vector3(0.0, h * 0.5, -length - 1.0 - 12.5), top, false)


func _build_lamps() -> void:
	var hw: float = width * 0.5
	var z: float = -6.0
	var side: float = -1.0
	while z > -length + 4.0:
		var light := OmniLight3D.new()
		light.light_color = Color(1.0, 0.6, 0.28)
		light.light_energy = 1.4
		light.omni_range = 9.0
		light.shadow_enabled = false
		light.position = Vector3(side * (hw - 0.4), wall_height * 0.75, z)
		add_child(light)
		var bulb := MeshInstance3D.new()
		bulb.mesh = ToonBuilder.box(Vector3(0.16, 0.18, 0.16))
		bulb.material_override = ToonBuilder.glow_material(Color(1.0, 0.63, 0.29))
		bulb.position = light.position + Vector3(side * 0.25, 0.0, 0.0)
		add_child(bulb)
		# Courant qui saute : la lampe vacille
		var t := light.create_tween().set_loops()
		t.tween_interval(_rng.randf_range(0.4, 1.6))
		t.tween_property(light, "light_energy", 0.2, 0.05)
		t.tween_property(light, "light_energy", 1.4, 0.07)
		t.tween_interval(_rng.randf_range(0.1, 0.5))
		t.tween_property(light, "light_energy", 0.5, 0.04)
		t.tween_property(light, "light_energy", 1.4, 0.1)
		side = -side
		z -= 12.0


## La lumière du dehors, au fond du couloir.
func _build_exit(gap: float) -> void:
	var glow := MeshInstance3D.new()
	glow.mesh = ToonBuilder.box(Vector3(gap, wall_height, 0.05))
	glow.material_override = ToonBuilder.glow_material(EXIT_LIGHT)
	glow.position = Vector3(0.0, wall_height * 0.5, -length - 0.9)
	add_child(glow)
	var light := OmniLight3D.new()
	light.light_color = EXIT_LIGHT
	light.light_energy = 2.5
	light.omni_range = 12.0
	light.position = Vector3(0.0, 2.0, -length + 1.0)
	add_child(light)


func _rock_mesh(pos: Vector3, s: float) -> void:
	var m := MeshInstance3D.new()
	m.mesh = ToonBuilder.box(Vector3.ONE * s)
	m.material_override = ToonBuilder.toon_material(FallingRock.ROCK if _rng.randf() > 0.5 else FallingRock.ROCK_DARK, 0.01)
	m.position = pos + Vector3.UP * s * 0.35
	m.rotation = Vector3(_rng.randf(), _rng.randf(), _rng.randf()) * 0.9
	add_child(m)


## Une rangée de gravats en travers du couloir, à la profondeur z.
func _rubble_row(z: float, count: int) -> void:
	var hw: float = width * 0.5
	for i in count:
		_rock_mesh(Vector3(_rng.randf_range(-hw, hw), _rng.randf_range(0.0, 0.6), z + _rng.randf_range(-0.6, 0.6)), _rng.randf_range(0.5, 1.3))


# ---------------------------------------------------------------- REPÈRES

## Où arrive le joueur (monde), juste devant l'entrée éboulée.
func arrival_point() -> Vector3:
	return to_global(Vector3(0.0, 1.0, -1.5))


## Rectangle x/z du couloir en coordonnées monde, pour borner la caméra.
func get_bounds() -> Rect2:
	var a: Vector3 = to_global(Vector3(-width * 0.5, 0.0, -length - 1.0))
	return Rect2(a.x, a.z, width, length + 3.0)


# ---------------------------------------------------------------- FUITE

func begin() -> void:
	_running = true
	_t = 0.0
	_front_z = 2.0
	_rubble_z = 2.0


func _physics_process(delta: float) -> void:
	if not _running or _done or player == null or not is_instance_valid(player):
		return
	_t += delta
	var p: Vector3 = to_local(player.global_position)

	# Arrivé au bout : la lumière
	if p.z < -length + 2.0:
		_done = true
		_running = false
		finished.emit()
		return

	_advance_front(delta, p)
	_drop_rocks(delta, p)

	# Grondement continu
	_rumble_t -= delta
	if _rumble_t <= 0.0:
		_rumble_t = _rng.randf_range(0.35, 0.7)
		var cam := get_viewport().get_camera_3d()
		if cam != null and cam.get_parent().has_method("shake"):
			cam.get_parent().shake(_rng.randf_range(0.06, 0.14))


## Le front d'éboulement avance vers le nord, ensevelit le couloir derrière
## lui, et rattrape le joueur trop lent.
func _advance_front(delta: float, p: Vector3) -> void:
	if _t < front_grace:
		return
	var progress: float = clampf(-_front_z / length, 0.0, 1.0)
	_front_z -= lerpf(front_speed.x, front_speed.y, progress) * delta

	# Gravats qui s'entassent derrière le front
	while _rubble_z - 1.5 > _front_z:
		_rubble_z -= 1.5
		_rubble_row(_rubble_z + 0.8, 4)
		if _rng.randf() < 0.35:
			SpawnFxLib.dust_ring(self, Vector3(_rng.randf_range(-2.0, 2.0), 0.0, _rubble_z + 0.5), 3.0)

	# Rochers qui s'abattent pile sur le front
	_front_rock_t -= delta
	if _front_rock_t <= 0.0:
		_front_rock_t = 0.12
		var ground := Vector3(_rng.randf_range(-width * 0.5 + 0.8, width * 0.5 - 0.8), 0.0, _front_z - _rng.randf_range(0.0, 1.2))
		FallingRock.spawn(self, to_global(ground), _rng.randf_range(0.8, 1.2), 0.35, 1, 3.5).silent = true

	# Rattrapé : un coup, et projeté en avant
	if p.z > _front_z - 0.6:
		if player.has_method("take_damage"):
			player.take_damage(1, Vector3.FORWARD)
		var safe: Vector3 = to_global(Vector3(p.x, 0.0, _front_z - 2.2))
		player.global_position = Vector3(safe.x, player.global_position.y, safe.z)
		player.velocity = global_transform.basis * Vector3.FORWARD * 8.0


## Rochers devant le joueur, dans le couloir. Une partie vise l'endroit où il
## sera à l'impact s'il garde sa course.
func _drop_rocks(delta: float, p: Vector3) -> void:
	_rock_t -= delta
	if _rock_t > 0.0:
		return
	_rock_t = _rng.randf_range(rock_interval.x, rock_interval.y)
	var warn: float = 1.1
	var r: float = _rng.randf_range(0.9, 1.3)
	var ground: Vector3
	if _rng.randf() < aimed_ratio:
		var v: Vector3 = global_transform.basis.inverse() * player.velocity
		ground = Vector3(p.x, 0.0, p.z) + Vector3(v.x, 0.0, v.z) * warn
	else:
		ground = Vector3(_rng.randf_range(-width * 0.5, width * 0.5), 0.0, p.z - _rng.randf_range(3.0, 12.0))
	ground.x = clampf(ground.x, -width * 0.5 + r * 0.6, width * 0.5 - r * 0.6)
	ground.z = clampf(ground.z, -length + 3.0, _front_z - 1.0)
	FallingRock.spawn(self, to_global(ground), r, warn, 1, 5.0).silent = true

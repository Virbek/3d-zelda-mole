class_name RoomGeometry
extends RefCounted

## Géométrie d'une salle du donjon, construite par script : sol, murs coupés
## autour des portes (avec linteaux), brèche et tunnel de la salle de
## départ, sortie est ouverte par le boss, décor de l'intro, cases du
## layout (piliers, coffre, clé, bornes, piédestaux), lampes murales et
## dalle du voile.
##
## Module de DungeonRoom : il lit ses réglages (taille, couleurs, portes,
## données) et range les pièces visibles dans sa liste _pieces pour que le
## voile les masque. La salle garde l'orchestration (build), le gameplay
## (vagues, récompense) et les points d'entrée publics.

var _room: DungeonRoom

var _south_pieces: Array[MeshInstance3D] = []   ## tronçons visibles du mur du bas (muret)
var _east_pieces: Array[MeshInstance3D] = []    ## tronçons du mur de droite (le boss y est jeté)
var _intro_set: Node3D = null    ## plafond + haut de mur, seulement pendant l'intro


func _init(room: DungeonRoom) -> void:
	_room = room


## Sol et quatre murs (avec la brèche et son tunnel pour la salle de départ).
func build_shell() -> void:
	var sp: Vector2 = _room.spacing
	var hx: float = _room.room_size.x * 0.5
	var hz: float = _room.room_size.y * 0.5
	var ht: float = _room.wall_thickness * 0.5   # chaque salle porte la moitié du mur commun

	# Le sol couvre aussi le dessous des murs : le passage d'une porte a un sol.
	_add_box("Floor", Vector3(sp.x, 1.0, sp.y), Vector3(0.0, -0.5, 0.0), _room.floor_color, false)

	_build_wall(Vector2i(0, -1), sp.x, Vector3(0.0, 0.0, -hz - ht * 0.5), true, ht)
	if _room.breach_south and not _room.doors.get(Vector2i(0, 1), false):
		_build_wall(Vector2i(0, 1), sp.x, Vector3(0.0, 0.0, hz + ht * 0.5), true, ht, _room.BREACH_WIDTH)
		if _room.breach_tunnel:
			_build_tunnel()
		else:
			_build_breach_rubble()
	else:
		_build_wall(Vector2i(0, 1), sp.x, Vector3(0.0, 0.0, hz + ht * 0.5), true, ht)
	_build_wall(Vector2i(-1, 0), _room.room_size.y, Vector3(-hx - ht * 0.5, 0.0, 0.0), false, ht)
	_build_wall(Vector2i(1, 0), _room.room_size.y, Vector3(hx + ht * 0.5, 0.0, 0.0), false, ht)


## Un mur, coupé en deux autour de la porte s'il y en a une, avec un linteau
## au-dessus : vu de la caméra, l'ouverture a une vraie forme de porte.
## gap > 0 : ouverture de cette largeur sans porte ni linteau (brèche).
func _build_wall(dir: Vector2i, length: float, center: Vector3, along_x: bool, thick: float, gap: float = -1.0) -> void:
	var n: String = "Wall_%d_%d" % [dir.x, dir.y]
	var y: float = _room.wall_height * 0.5

	if not _room.doors.get(dir, false) and gap <= 0.0:
		_add_wall_run(n, length, center + Vector3(0.0, y, 0.0), along_x, thick, dir)
		return

	var opening: float = gap if gap > 0.0 else _room.door_width
	var seg: float = (length - opening) * 0.5
	var off: float = opening * 0.5 + seg * 0.5
	for s in [-1.0, 1.0]:
		var p: Vector3 = center + Vector3(0.0, y, 0.0)
		if along_x:
			p.x += off * s
		else:
			p.z += off * s
		_add_wall_run("%s_%d" % [n, int(s)], seg, p, along_x, thick, dir)

	if gap > 0.0:
		return
	var lintel_h: float = _room.wall_height - _room.door_height
	if lintel_h > 0.01:
		var lp: Vector3 = center + Vector3(0.0, _room.door_height + lintel_h * 0.5, 0.0)
		var ls := Vector3(_room.door_width, lintel_h, thick) if along_x else Vector3(thick, lintel_h, _room.door_width)
		# Au-dessus d'un muret, un linteau flotterait : collision seule.
		# Sur un mur plus haut que la collision, il monte jusqu'en haut.
		var vh: float = _visual_wall_height(dir, lp)
		var lintel_visual: float = 0.0
		if vh > _room.wall_height:
			lintel_visual = vh - _room.door_height
		elif vh >= _room.wall_height:
			lintel_visual = -1.0
		_add_box(n + "_Lintel", ls, lp, _room.wall_color, true, lintel_visual)


## Décor de l'intro, vue de face : le mur du bas monte jusqu'au plafond
## rocheux de la raffinerie, qui ferme le haut de l'image. Retiré à la fin.
func set_intro_set(on: bool) -> void:
	set_south_wall_raised(on)
	if _intro_set != null and is_instance_valid(_intro_set):
		_intro_set.queue_free()
		_intro_set = null
	if not on:
		return
	_intro_set = Node3D.new()
	_intro_set.name = "IntroSet"
	_room.add_child(_intro_set)
	var sp: Vector2 = _room.spacing
	var bp: Vector3 = breach_point()
	var h: float = _room.INTRO_WALL_HEIGHT
	var rock := ToonBuilder.toon_material(_room.wall_color.darkened(0.35), 0.01, false, true)
	var beam := ToonBuilder.toon_material(ToonBuilder.RUST_DARK, 0.01, false, true)
	var steel := ToonBuilder.toon_material(ToonBuilder.STEEL_DARK, 0.0, false, true)
	# Haut du mur au-dessus de la brèche (le bloc qui casse fait wall_height)
	_intro_box(Vector3(_room.BREACH_WIDTH + 0.1, h - _room.wall_height, _room.wall_thickness * 0.5), bp + Vector3.UP * (_room.wall_height + (h - _room.wall_height) * 0.5), ToonBuilder.toon_material(_room.wall_color, 0.01, false, true))
	# Plafond : dalle de roche, poutres rouillées et une conduite
	var depth: float = _room.INTRO_CEILING_DEPTH
	var z_wall: float = bp.z + _room.wall_thickness * 0.25
	var cz: float = z_wall - depth * 0.5
	_intro_box(Vector3(sp.x + 1.0, 0.6, depth), Vector3(0.0, h + 0.3, cz), rock)
	# Poutres près du mur seulement : plus loin, la caméra passe juste dessous
	for i in 3:
		var z: float = z_wall - 1.2 - float(i) * 2.6
		_intro_box(Vector3(sp.x, 0.35, 0.4), Vector3(0.0, h - 0.18, z), beam)
	_intro_box(Vector3(0.35, 0.35, depth), Vector3(-_room.room_size.x * 0.25, h - 0.45, cz), steel)
	_intro_box(Vector3(0.35, 0.35, depth), Vector3(_room.room_size.x * 0.3, h - 0.45, cz), steel)


func _intro_box(size: Vector3, pos: Vector3, mat: Material) -> void:
	var m := MeshInstance3D.new()
	m.mesh = ToonBuilder.box(size)
	m.material_override = mat
	m.position = pos
	_intro_set.add_child(m)


## Mur du bas à pleine hauteur (vu de face, pendant l'intro) ou en muret.
func set_south_wall_raised(raised: bool) -> void:
	var h: float = _room.INTRO_WALL_HEIGHT if raised else _room.ledge_height
	for m in _south_pieces:
		if not is_instance_valid(m):
			continue
		var bm := m.mesh as BoxMesh
		bm.size.y = h
		m.position.y = h * 0.5   # posé au sol
		for c in m.get_children():
			if c is MeshInstance3D:
				(c as MeshInstance3D).position.y = h * 0.5 - 0.06 + _room.Z_LIFT   # arête du dessus


## Milieu de la brèche du mur de droite, au sol. Décalée vers le fond si une
## porte occupe déjà le milieu de ce mur.
func east_exit_center() -> Vector3:
	var z: float = -_room.room_size.y * 0.25 if _room.doors.get(Vector2i(1, 0), false) else 0.0
	return Vector3(_room.room_size.x * 0.5 + _room.wall_thickness * 0.25, 0.0, z)


## Le boss percute le mur de droite : les tronçons cèdent en volant vers
## l'extérieur, une lumière du jour entre par le trou, et passer la brèche
## termine le jeu (exit_reached).
func open_east_exit() -> void:
	_room.boss_thrown.emit(_room)
	var c: Vector3 = east_exit_center()
	var world: Vector3 = _room.to_global(c)
	for m in _east_pieces:
		if not is_instance_valid(m) or absf(m.position.z - c.z) > _room.EXIT_WIDTH * 0.5:
			continue
		var body: Variant = m.get_meta("body") if m.has_meta("body") else null
		if body is Node and is_instance_valid(body):
			(body as Node).queue_free()
		# Le tronçon part en morceaux vers l'extérieur
		var tw := m.create_tween().set_parallel(true)
		var out := Vector3(randf_range(2.0, 4.5), randf_range(-0.5, 1.5), randf_range(-1.2, 1.2))
		tw.tween_property(m, "position", m.position + out, 0.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_property(m, "rotation", Vector3(randf_range(-2, 2), randf_range(-2, 2), randf_range(-2, 2)), 0.45)
		tw.tween_property(m, "scale", Vector3.ONE * 0.3, 0.45).set_ease(Tween.EASE_IN)
		tw.chain().tween_callback(m.queue_free)
	_room.SpawnFxLib.sand_burst(_room, c + Vector3.LEFT * 0.6, 2.4, 24, 2.0)
	_room.SpawnFxLib.dust_ring(_room, c + Vector3.LEFT * 0.4, 5.0)
	Sfx.play("explosion", world, 4.0)
	Sfx.play("boss_land", world, 4.0)
	var cam := _room.get_viewport().get_camera_3d()
	if cam != null and cam.get_parent().has_method("shake"):
		cam.get_parent().shake(1.2)

	# Lumière du dehors : un rideau clair au fond du trou et sa lueur
	var glow := MeshInstance3D.new()
	glow.mesh = ToonBuilder.box(Vector3(0.05, _room.wall_height, _room.EXIT_WIDTH))
	glow.material_override = ToonBuilder.glow_material(_room.EXIT_LIGHT)
	glow.position = c + Vector3(_room.wall_thickness * 0.3, _room.wall_height * 0.5, 0.0)
	add_decor(glow)
	var light := OmniLight3D.new()
	light.light_color = _room.EXIT_LIGHT
	light.light_energy = 0.0
	light.omni_range = 9.0
	light.position = c + Vector3(-0.5, 2.0, 0.0)
	add_decor(light)
	_room.create_tween().tween_property(light, "light_energy", 2.5, 1.2)

	# Passer la brèche : fin du jeu
	var exit := Area3D.new()
	exit.collision_layer = 0
	exit.collision_mask = 1
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(0.8, 3.0, _room.EXIT_WIDTH)
	col.shape = shape
	col.position.y = 1.5
	exit.add_child(col)
	_room.add_child(exit)
	exit.position = c
	exit.body_entered.connect(func(b: Node3D) -> void:
		if b.is_in_group("player"):
			_room.exit_reached.emit()
	)


## Milieu de la brèche du mur du bas, au sol (repère de la salle).
func breach_point() -> Vector3:
	return Vector3(0.0, 0.0, _room.room_size.y * 0.5 + _room.wall_thickness * 0.25)


## Tunnel de terre derrière la brèche : sol, parois et fond (collisions
## comprises), plus des gravats aux bords de la brèche.
func _build_tunnel() -> void:
	var z0: float = _room.room_size.y * 0.5 + _room.wall_thickness * 0.5   # bout du sol de la salle
	var tunnel_len: float = _room.TUNNEL_LENGTH
	var w: float = _room.BREACH_WIDTH
	var cz: float = z0 + tunnel_len * 0.5
	_add_box("TunnelFloor", Vector3(w + 1.0, 1.0, tunnel_len), Vector3(0.0, -0.5, cz), _room.TUNNEL_COLOR.lightened(0.15), true)
	for sx in [-1.0, 1.0]:
		_add_box("TunnelSide%d" % int(sx), Vector3(0.5, _room.wall_height, tunnel_len), Vector3(sx * (w * 0.5 + 0.25), _room.wall_height * 0.5, cz), _room.TUNNEL_COLOR, true)
	_add_box("TunnelEnd", Vector3(w + 1.0, _room.wall_height, 0.5), Vector3(0.0, _room.wall_height * 0.5, z0 + tunnel_len + 0.25), _room.TUNNEL_COLOR.darkened(0.3), true)
	_add_box("TunnelRoof", Vector3(w + 1.0, 0.4, tunnel_len), Vector3(0.0, _room.wall_height + 0.2, cz), _room.TUNNEL_COLOR.darkened(0.5), true)
	_build_breach_rubble()


## Gravats aux deux bords de la brèche (visuel seul).
func _build_breach_rubble() -> void:
	var w: float = _room.BREACH_WIDTH
	var rng := RandomNumberGenerator.new()
	rng.seed = 41
	var bp: Vector3 = breach_point()
	for sx in [-1.0, 1.0]:
		for i in 5:
			var r := MeshInstance3D.new()
			r.mesh = ToonBuilder.box(Vector3.ONE * rng.randf_range(0.25, 0.5))
			r.material_override = ToonBuilder.toon_material(_room.wall_color.darkened(rng.randf_range(0.0, 0.25)), 0.01, false, true)
			r.position = bp + Vector3(sx * (w * 0.5 + rng.randf_range(-0.2, 0.4)), rng.randf_range(0.1, 0.35), rng.randf_range(-0.9, 0.1))
			r.rotation = Vector3(rng.randf(), rng.randf(), rng.randf()) * 0.8
			add_decor(r)


## Un pan de mur, découpé en tronçons pour que le voile le révèle petit à petit.
func _add_wall_run(n: String, length: float, center: Vector3, along_x: bool, thick: float, dir: Vector2i = Vector2i.ZERO) -> void:
	var count: int = maxi(1, int(ceil(length / maxf(_room.chunk_length, 0.5))))
	var piece: float = length / float(count)
	for i in count:
		var off: float = -length * 0.5 + piece * (float(i) + 0.5)
		var p: Vector3 = center + (Vector3(off, 0.0, 0.0) if along_x else Vector3(0.0, 0.0, off))
		var size := Vector3(piece, _room.wall_height, thick) if along_x else Vector3(thick, _room.wall_height, piece)
		var vh: float = _visual_wall_height(dir, p)
		var mesh := _add_box("%s_%d" % [n, i], size, p, _room.wall_color, true, vh if not is_equal_approx(vh, _room.wall_height) else -1.0)
		if mesh != null:
			_add_wall_cap(mesh, size, vh)
			if dir == Vector2i(0, 1):
				_south_pieces.append(mesh)
			elif dir == Vector2i(1, 0):
				_east_pieces.append(mesh)


## Hauteur visible d'un tronçon de mur. Bas (+Z) : muret, vu de dessus.
## Fond et côtés : une seule hauteur, sans palier. En perspective, les côtés
## montrent leur face intérieure et ne cachent rien.
func _visual_wall_height(dir: Vector2i, _p: Vector3) -> float:
	if dir == Vector2i(0, 1):
		return _room.ledge_height
	return maxf(_room.back_wall_height, _room.wall_height)


## Arête de roche plus sombre sur le dessus d'un tronçon : vue de haut, le
## mur a un bord net au lieu d'un aplat uni.
func _add_wall_cap(wall: MeshInstance3D, size: Vector3, _visible_h: float) -> void:
	var cap := MeshInstance3D.new()
	var b := BoxMesh.new()
	# Débord seulement dans l'épaisseur du mur : dans la longueur, l'arête
	# chevaucherait celle du tronçon voisin (deux dessus confondus = z-fighting)
	var along_x: bool = size.x > size.z
	b.size = Vector3(size.x if along_x else size.x + 0.06, 0.12, size.z + 0.06 if along_x else size.z)
	cap.mesh = b
	var mesh_h: float = (wall.mesh as BoxMesh).size.y
	# Légèrement au-dessus du mur : sinon les deux dessus sont au même niveau
	cap.position = Vector3(0.0, mesh_h * 0.5 - 0.06 + _room.Z_LIFT, 0.0)
	var m := StandardMaterial3D.new()
	m.albedo_color = _room.wall_color.darkened(0.35)
	cap.material_override = m
	cap.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	wall.add_child(cap)


## Convertit une case (colonne, rangée) d'une grille cols × rows en position
## locale : la grille est étirée sur tout l'intérieur de la salle.
## Taille de la grille de placement : une case = 2 m, comme dans le panneau
## « Donjon » de l'éditeur. Le jeu et l'éditeur placent donc tout au même endroit.
func grid_dims() -> Vector2i:
	return Vector2i(maxi(1, roundi(_room.room_size.x / 2.0)), maxi(1, roundi(_room.room_size.y / 2.0)))


func grid_to_local(col: int, row: int, cols: int, rows: int) -> Vector3:
	var cw: float = _room.room_size.x / float(maxi(cols, 1))
	var ch: float = _room.room_size.y / float(maxi(rows, 1))
	return Vector3(
		-_room.room_size.x * 0.5 + cw * (float(col) + 0.5),
		0.0,
		-_room.room_size.y * 0.5 + ch * (float(row) + 0.5)
	)


## Piliers (P), coffre (C) et emplacement de clé (k) placés case par case.
func build_layout() -> void:
	if _room.data.layout.strip_edges() == "":
		return
	var g: Dictionary = RoomData.parse_grid(_room.data.layout)
	var dims: Vector2i = grid_dims()
	var cols: int = dims.x
	var rows: int = dims.y
	var cell_size := Vector2(_room.room_size.x / float(maxi(cols, 1)), _room.room_size.y / float(maxi(rows, 1)))
	var i: int = 0
	for c in g["cells"]:
		if c["col"] >= cols or c["row"] >= rows:
			continue   # hors de la salle (dessin plus grand que la grille)
		var pos: Vector3 = grid_to_local(c["col"], c["row"], cols, rows)
		match c["ch"]:
			"P", "#":
				# Un pilier remplit sa case : plusieurs P côte à côte font un mur.
				_room._pillars.append(pos)
				_room._pillar_radius = maxf(cell_size.x, cell_size.y) * 0.5
				var bs := Vector3(cell_size.x, _room.wall_height, cell_size.y)
				var bh: float = _pillar_visual_height(pos)
				var block := _add_box("Block%d" % i, bs, pos + Vector3(0.0, _room.wall_height * 0.5, 0.0), _room.pillar_color, true, bh if bh < _room.wall_height else -1.0)
				_decorate_pillar(block, bs, bh)
			"C":
				_room._chest_pos = pos
			"k":
				_room._key_pos = pos
			"S":
				_room._post_positions.append(pos)
			"R":
				_room._pedestal_positions.append(pos)
			_:
				push_warning("%s : caractère '%s' inconnu dans layout (P C k S R .)" % [_room.name, c["ch"]])
		i += 1


func build_pillars() -> void:
	for i in _room.data.pillar_count:
		var a: float = TAU * float(i) / float(maxi(_room.data.pillar_count, 1)) + PI * 0.25
		var p := Vector3(
			cos(a) * _room.room_size.x * _room.data.pillar_spread,
			_room.wall_height * 0.5,
			sin(a) * _room.room_size.y * _room.data.pillar_spread
		)
		_room._pillars.append(Vector3(p.x, 0.0, p.z))
		_room._pillar_radius = _room.data.pillar_size * 0.5
		var ps := Vector3(_room.data.pillar_size, _room.wall_height, _room.data.pillar_size)
		var ph: float = _pillar_visual_height(p)
		var pillar := _add_box("Pillar%d" % i, ps, p, _room.pillar_color, true, ph if ph < _room.wall_height else -1.0)
		_decorate_pillar(pillar, ps, ph)


## En perspective, un pilier ne masque presque rien : pleine hauteur
## partout. Le rare pilier gênant est estompé par la caméra.
func _pillar_visual_height(_p: Vector3) -> float:
	return _room.wall_height


## Colonne de soutènement de la raffinerie : socle de roche, fût rouillé,
## bandes d'acier, bande de danger et chapiteau. Tout est enfant du visuel
## principal (matériaux standards) : la caméra estompe la colonne d'un bloc.
func _decorate_pillar(pillar: MeshInstance3D, size: Vector3, visible_h: float) -> void:
	if pillar == null:
		return
	var h: float = minf(visible_h, _room.wall_height)
	var bottom: float = -h * 0.5   # repère du visuel : centré sur sa hauteur
	var parts: Array = [
		# [taille XZ (× taille du pilier), hauteur, hauteur du centre depuis le sol, couleur]
		[1.18, 0.45, 0.225, _room.wall_color.darkened(0.2)],          # socle de roche
		[1.06, 0.12, 1.0, Color("#4a4c4b")],                    # bande d'acier
		[1.07, 0.2, 1.45, Color("#e0a23a")],                    # bande de danger
		[1.06, 0.12, 2.6, Color("#4a4c4b")],                    # bande d'acier
		[1.14, 0.25, h - 0.125 + _room.Z_LIFT, _room.pillar_color.darkened(0.4)],    # chapiteau / cassure
	]
	for part in parts:
		var y: float = part[2]
		if y + part[1] * 0.5 > h + _room.Z_LIFT + 0.01:
			continue   # colonne tronquée : la bande serait dans le vide
		var m := MeshInstance3D.new()
		var b := BoxMesh.new()
		b.size = Vector3(size.x * part[0], part[1], size.z * part[0])
		m.mesh = b
		m.position = Vector3(0.0, bottom + y, 0.0)
		var mat := StandardMaterial3D.new()
		mat.albedo_color = part[3]
		m.material_override = mat
		pillar.add_child(m)


## Quatre lampes accrochées aux murs : deux au fond, une de chaque côté
## (décalées vers le fond pour ne pas tomber dans l'embrasure des portes).
func build_lamps() -> void:
	var hx: float = _room.room_size.x * 0.5
	var hz: float = _room.room_size.y * 0.5
	var y: float = _room.wall_height * 0.7
	var inset: float = 0.12
	_add_lamp(Vector3(-hx * 0.5, y, -hz + inset), Vector3.BACK)
	_add_lamp(Vector3(hx * 0.5, y, -hz + inset), Vector3.BACK)
	_add_lamp(Vector3(-hx + inset, y, -hz * 0.4), Vector3.RIGHT)
	_add_lamp(Vector3(hx - inset, y, -hz * 0.4), Vector3.LEFT)


## Applique en acier + ampoule orange qui brille, et la lumière elle-même.
## facing : direction vers l'intérieur de la salle.
func _add_lamp(pos: Vector3, facing: Vector3) -> void:
	var lamp := Node3D.new()
	lamp.name = "Lamp"
	lamp.position = pos
	add_decor(lamp)   # masquée (et éteinte) tant que le voile couvre sa salle
	# Orientation en repère local : look_at_from_position() prend des
	# coordonnées monde et posait les lampes de toutes les salles autour de
	# l'origine du monde au lieu de leur propre salle.
	if facing.length() > 0.01:
		lamp.basis = Basis.looking_at(facing, Vector3.UP)

	var bracket := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.22, 0.3, 0.16)
	bracket.mesh = bm
	bracket.position = Vector3(0.0, 0.0, -0.08)
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color("#4a4c4b")
	bracket.material_override = steel
	lamp.add_child(bracket)

	var bulb := MeshInstance3D.new()
	var sm := BoxMesh.new()
	sm.size = Vector3(0.16, 0.18, 0.12)
	bulb.mesh = sm
	bulb.position = Vector3(0.0, -0.02, -0.2)
	var glow := StandardMaterial3D.new()
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow.albedo_color = _room.LAMP_COLOR
	bulb.material_override = glow
	bulb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	lamp.add_child(bulb)

	var light := OmniLight3D.new()
	light.light_color = _room.LAMP_COLOR
	light.light_energy = _room.LAMP_ENERGY
	light.omni_range = _room.LAMP_RANGE
	light.omni_attenuation = _room.LAMP_FALLOFF
	light.light_volumetric_fog_energy = _room.LAMP_FOG_ENERGY
	# Les ombres viennent des lampes, pas du soleil : elles partent bien de la
	# source qu'on voit. Seules les lampes de la salle courante sont allumées.
	light.shadow_enabled = true
	light.shadow_blur = 1.5
	light.shadow_bias = 0.08
	# Écartée du mur : sinon le mur juste sous la lampe brûle
	light.position = Vector3(0.0, 0.2, -1.3)
	lamp.add_child(light)


## Ajoute un élément de décor à la salle et au voile : il reste caché tant
## que sa partie de la salle est voilée.
func add_decor(node: Node3D) -> void:
	_room.add_child(node)
	_room._pieces.append(node)


func build_veil() -> void:
	_room._veil = MeshInstance3D.new()
	_room._veil.name = "Veil"
	var b := BoxMesh.new()
	b.size = Vector3.ONE
	_room._veil.mesh = b
	_room._veil.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color.BLACK
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_room._veil.material_override = mat
	_room.add_child(_room._veil)
	_room.set_veil(1.0, Vector3.RIGHT)


## Visuel + collision primitive séparée, et le visuel en métadonnée pour que
## la caméra puisse l'estomper. MeshInstance3D plutôt que CSG : il y a
## beaucoup de tronçons, et un CSG recalcule son maillage à la création.
## veiled : le voile masque ce morceau (tout sauf le sol).
## visual_h : hauteur visible, posée sur le sol (-1 = celle de la collision,
## 0 = aucun visuel, collision seule). Renvoie le visuel (null si aucun).
func _add_box(n: String, size: Vector3, pos: Vector3, color: Color, veiled: bool = true, visual_h: float = -1.0) -> MeshInstance3D:
	var box: MeshInstance3D = null
	if visual_h != 0.0:
		box = MeshInstance3D.new()
		box.name = n
		var mesh := BoxMesh.new()
		mesh.size = size
		box.position = pos
		if visual_h > 0.0:
			mesh.size.y = visual_h
			box.position.y = pos.y - size.y * 0.5 + visual_h * 0.5
		box.mesh = mesh
		var mat := StandardMaterial3D.new()
		mat.albedo_color = color
		box.material_override = mat
		_room.add_child(box)
		if veiled:
			_room._pieces.append(box)

	var body := StaticBody3D.new()
	body.name = n + "Collision"
	body.position = pos
	body.set_meta("visual", box)
	if box != null:
		box.set_meta("body", body)
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	col.shape = shape
	body.add_child(col)
	_room.add_child(body)
	return box

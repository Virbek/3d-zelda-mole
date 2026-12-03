@tool
extends Node3D
class_name Level

## Un niveau d'un seul tenant, sans salles : la carte entière est peinte
## case par case dans la vue 3D de l'éditeur (plugin « Éditeur de niveau »,
## voir docs/tuto_niveau.md) et enregistrée dans une LevelData.
##
## Le joueur se promène librement, la caméra le suit. Les zones de combat
## peintes sur la carte se ferment (grilles) quand il y entre, et se
## rouvrent quand leurs vagues sont vaincues. Les ennemis posés hors zone
## sont « libres » : ils apparaissent quand le joueur s'approche.
##
## Dans l'éditeur, le niveau est construit en aperçu (sans ennemis, avec des
## repères) et se met à jour à chaque coup de pinceau. Ces nœuds d'aperçu
## n'ont pas de propriétaire : ils ne sont jamais enregistrés dans la scène.

signal keys_changed(count: int)
signal zone_cleared(zone_id: int)

@export var data: LevelData:
	set(v):
		if data != null and data.content_changed.is_connected(queue_preview):
			data.content_changed.disconnect(queue_preview)
		data = v
		if data != null and not data.content_changed.is_connected(queue_preview):
			data.content_changed.connect(queue_preview)
		queue_preview()

@export var player_path: NodePath
@export var camera_rig_path: NodePath

@export_group("Murs")
@export var wall_height: float = 4.0:
	set(v):
		wall_height = v
		queue_preview()
## Hauteur visible des murs du fond et des côtés.
@export var tall_wall_height: float = 5.0:
	set(v):
		tall_wall_height = v
		queue_preview()
## Hauteur visible d'un mur qui a du sol juste au nord (côté caméra) : il
## ne cache pas le joueur. La collision garde toute la hauteur.
@export var ledge_height: float = 0.8:
	set(v):
		ledge_height = v
		queue_preview()
## Un mur devient un muret s'il y a du sol à moins de ce nombre de cases au nord.
@export_range(1, 4) var ledge_reach: int = 2:
	set(v):
		ledge_reach = v
		queue_preview()

@export_group("Couleurs")
@export var wall_color := Color("#4a3628"):
	set(v):
		wall_color = v
		queue_preview()
@export var pillar_color := Color("#6e3a1e"):
	set(v):
		pillar_color = v
		queue_preview()

@export_group("Ambiance")
@export var ambiance: UndergroundAmbiance = UndergroundAmbiance.new()
@export var lamps: bool = true
@export var lamp_spacing: float = 9.0
@export var lamp_shadows: bool = true

@export_group("Ennemis")
@export var charger_scene: PackedScene
@export var shooter_scene: PackedScene
@export var bomber_scene: PackedScene
@export var melee_scene: PackedScene
@export var boss_scene: PackedScene
## Un ennemi hors zone apparaît quand le joueur passe à moins de cette distance.
@export var roamer_spawn_radius: float = 16.0
## Distance minimale entre le joueur et les grilles de sa zone pour que le
## combat démarre : il ne doit pas être pris dans une grille qui se ferme.
@export var gate_clearance: float = 1.6

@export_group("Musique")
@export var music_explore_db: float = -6.0
@export var music_start_fade_in: float = 1.5

@export_group("Éditeur")
## Teintes des zones et repères des ennemis dans la vue 3D.
@export var show_markers: bool = true:
	set(v):
		show_markers = v
		queue_preview()

const DoorScript := preload("res://Script/dungeon/door.gd")

var keys: int = 0
var player: CharacterBody3D
var camera_rig: Node3D

var _preview_pending: bool = false
var _cursor: MeshInstance3D = null
var _arenas: Dictionary = {}          ## zone id → LevelArena
var _gates: Dictionary = {}           ## zone id → Array[DungeonDoor]
var _doors: Array[DungeonDoor] = []   ## portes à clé
var _rewards: Dictionary = {}         ## zone id → Array[Vector2i] (coffres de fin de combat)
var _chests: Dictionary = {}          ## Vector2i → DungeonChest
var _roamers: Array[Dictionary] = []  ## ennemis libres pas encore apparus
var _roamer_arena: LevelArena = null
var _active_zone: int = 0
var _last_zone: int = 0
var _music: LevelMusic = null
var _ready_done: bool = false
var _scan_t: float = 0.0


func _ready() -> void:
	if Engine.is_editor_hint():
		queue_preview()
		return
	add_to_group(&"dungeon")   # l'inventaire et le HUD y lisent le nombre de clés
	player = get_node_or_null(player_path) as CharacterBody3D
	camera_rig = get_node_or_null(camera_rig_path) as Node3D
	if player == null or data == null:
		push_warning("Level : player ou data manquant")
		set_physics_process(false)
		return
	_apply_ambiance()
	_music = LevelMusic.new()
	_music.name = "Music"
	_music.player = player
	_music.explore_db = music_explore_db
	add_child(_music)
	_music.setup()
	_build_world(false)
	_build_gameplay()
	_restore_progress()
	keys_changed.emit(keys)
	_start.call_deferred()


func _apply_ambiance() -> void:
	if ambiance == null or get_parent() == null:
		return
	var env: Environment = null
	var sun: DirectionalLight3D = null
	for c in get_parent().get_children():
		if c is WorldEnvironment and env == null:
			var we: WorldEnvironment = c
			if we.environment == null:
				we.environment = Environment.new()
			env = we.environment
		elif c is DirectionalLight3D and sun == null:
			sun = c
	ambiance.apply_to(env, sun)


# ================================================================ CONSTRUCTION

func _geometry(preview: bool) -> LevelGeometry:
	var g := LevelGeometry.new()
	g.data = data
	g.preview = preview
	g.wall_height = wall_height
	g.tall_wall_height = tall_wall_height
	g.ledge_height = ledge_height
	g.ledge_reach = ledge_reach
	g.wall_color = wall_color
	g.pillar_color = pillar_color
	g.with_lamps = lamps
	g.lamp_spacing = lamp_spacing
	g.lamp_shadows = lamp_shadows
	return g


func _build_world(preview: bool) -> void:
	var geo := Node3D.new()
	geo.name = "Geometry"
	add_child(geo)
	var g := _geometry(preview)
	g.root = geo
	g.build()
	_build_props(preview)


## Objets posés : coffres, bornes, piédestaux, portes et grilles. Identiques
## dans l'éditeur et en jeu (les ennemis, eux, ne sont que des repères).
func _build_props(preview: bool) -> void:
	var props := Node3D.new()
	props.name = "Props"
	add_child(props)
	var done: Dictionary = {}
	for c: Vector2i in data.things:
		var kind: String = data.things[c]
		var pos: Vector3 = data.cell_center(c)
		match kind:
			"chest":
				_spawn_chest(c, false)
			"post":
				var post := ChargePost.new()
				post.name = "Post_%d_%d" % [c.x, c.y]
				post.position = pos
				props.add_child(post)
			"pedestal":
				var ped := RelicPedestal.new()
				ped.name = "Pedestal_%d_%d" % [c.x, c.y]
				ped.item = data.items.get(c)
				ped.position = pos
				if not preview:
					ped.save_id = "%s|R" % _save_id(c)
				props.add_child(ped)
			"door", "gate":
				if not done.has(c):
					_build_door(props, c, kind, done)


## Porte à clé ou grille de combat. Les cases voisines du même type sont
## réunies en une seule porte, plus large. Elle barre le passage dans le
## sens où il y a du sol des deux côtés.
func _build_door(parent: Node3D, c: Vector2i, kind: String, done: Dictionary) -> void:
	var same := func(p: Vector2i) -> bool: return data.things.get(p, "") == kind
	var open := func(p: Vector2i) -> int: return 1 if data.is_walkable(p) and not same.call(p) else 0
	var score_z: int = open.call(c + Vector2i(0, -1)) + open.call(c + Vector2i(0, 1))
	var score_x: int = open.call(c + Vector2i(-1, 0)) + open.call(c + Vector2i(1, 0))
	var passage_z: bool = score_z >= score_x   # on traverse en montant / descendant
	var step := Vector2i(1, 0) if passage_z else Vector2i(0, 1)
	# Recule jusqu'au début de la rangée, puis la parcourt
	var first: Vector2i = c
	while same.call(first - step):
		first -= step
	var cells: Array[Vector2i] = []
	var p: Vector2i = first
	while same.call(p):
		cells.append(p)
		done[p] = true
		p += step
	var cs: float = data.cell_size

	var door: DungeonDoor = DoorScript.new()
	door.name = "%s_%d_%d" % [kind.capitalize(), first.x, first.y]
	door.axis_x = not passage_z
	door.cell_a = Vector2i.ZERO
	door.cell_b = Vector2i(0, 1) if passage_z else Vector2i(1, 0)
	door.width = cells.size() * cs
	door.height = minf(2.8, wall_height)
	door.depth = 1.0
	door.ledge_height = ledge_height
	door.state = DungeonDoor.DoorState.LOCKED if kind == "door" else DungeonDoor.DoorState.OPEN
	door.position = (data.cell_center(cells[0]) + data.cell_center(cells[-1])) * 0.5
	door.set_meta("cells", cells)
	parent.add_child(door)
	door.build()
	if Engine.is_editor_hint():
		return
	if kind == "door":
		door.unlock_requested.connect(_on_door_unlock_requested)
		door.has_key = keys > 0
		_doors.append(door)
	else:
		# Une grille ferme toutes les zones qui la touchent
		var zones: Dictionary = {}
		for cc in cells:
			for d: Vector2i in [Vector2i.ZERO, Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var z: int = data.zone_of(cc + d)
				if z > 0:
					zones[z] = true
		for z: int in zones:
			if not _gates.has(z):
				_gates[z] = []
			(_gates[z] as Array).append(door)


## Arènes des zones et ennemis libres (en jeu seulement).
func _build_gameplay() -> void:
	var scenes: Dictionary = {
		"charger": charger_scene,
		"shooter": shooter_scene,
		"bomber": bomber_scene,
		"melee": melee_scene,
		"boss": boss_scene,
	}
	var by_zone: Dictionary = {}   # zone → Array[Dictionary]
	for c: Vector2i in data.things:
		var kind: String = data.things[c]
		var z: int = data.zone_of(c)
		if kind == "reward" and z > 0:
			if not _rewards.has(z):
				_rewards[z] = []
			(_rewards[z] as Array).append(c)
		elif kind == "reward":
			_spawn_chest(c, false)   # hors zone : simple coffre
		if not data.is_enemy(kind):
			continue
		var s: Dictionary = {"kind": kind, "pos": to_global(data.cell_center(c)), "wave": int(data.waves.get(c, 0))}
		if z == 0:
			_roamers.append(s)
		else:
			if not by_zone.has(z):
				by_zone[z] = []
			(by_zone[z] as Array).append(s)

	for z: int in by_zone:
		var arena := _make_arena(z, scenes)
		for s in by_zone[z]:
			arena.spawns.append(s)
	_roamer_arena = _make_arena(0, scenes)
	_roamer_arena.is_active = true   # jamais « fini » : chaque ennemi libre arrive seul

	# Zone avec récompense mais sans ennemi : la récompense est là tout de suite
	for z: int in _rewards:
		if not _arenas.has(z):
			for c: Vector2i in _rewards[z]:
				_spawn_chest(c, false)


func _make_arena(z: int, scenes: Dictionary) -> LevelArena:
	var arena := LevelArena.new()
	arena.name = "Arena_%d" % z if z > 0 else "Roamers"
	arena.zone_id = z
	arena.zone = data.zone(z)
	arena.player = player
	arena.scenes = scenes
	# Centre et taille de la zone (le niveau entier pour les ennemis libres)
	var cells: Array = []
	for c: Vector2i in data.zone_cells:
		if data.zone_cells[c] == z:
			cells.append(c)
	var r: Rect2i = data.used_rect()
	if not cells.is_empty():
		r = Rect2i(cells[0], Vector2i.ONE)
		for c: Vector2i in cells:
			r = r.expand(c).expand(c + Vector2i.ONE)
	var cs: float = data.cell_size
	arena.position = Vector3((r.position.x + r.size.x * 0.5) * cs, 0.0, (r.position.y + r.size.y * 0.5) * cs)
	arena.room_size = Vector2(r.size.x * cs, r.size.y * cs)
	add_child(arena)
	if z > 0:
		_arenas[z] = arena
		arena.cleared.connect(_on_arena_cleared)
		arena.boss_spawned.connect(func(_a: LevelArena) -> void: _music.start_boss())
	return arena


# ================================================================ APERÇU (ÉDITEUR)

func queue_preview() -> void:
	if not Engine.is_editor_hint() or not is_inside_tree() or _preview_pending:
		return
	_preview_pending = true
	_rebuild_preview.call_deferred()


func _rebuild_preview() -> void:
	_preview_pending = false
	if not is_inside_tree():
		return
	for child in get_children():
		if child.owner == null and child != _cursor:
			remove_child(child)
			child.queue_free()
	if data == null:
		return
	_build_world(true)
	if show_markers:
		_build_markers()


## Repères visibles seulement dans l'éditeur : départ, ennemis (avec leur
## vague), coffres de fin de combat, et la teinte de chaque zone.
func _build_markers() -> void:
	var root := Node3D.new()
	root.name = "Markers"
	add_child(root)
	var cs: float = data.cell_size

	# Teinte des zones : un maillage par zone, posé juste au-dessus du sol
	var by_zone: Dictionary = {}
	for c: Vector2i in data.zone_cells:
		var z: int = data.zone_cells[c]
		if not by_zone.has(z):
			by_zone[z] = []
		(by_zone[z] as Array).append(c)
	for z: int in by_zone:
		var zone: LevelZone = data.zone(z)
		var col: Color = zone.color if zone != null else Color.RED
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var sum := Vector3.ZERO
		for c: Vector2i in by_zone[z]:
			_quad(st, c, 0.04, 0.0)
			sum += data.cell_center(c)
		var mi := MeshInstance3D.new()
		mi.mesh = st.commit()
		mi.material_override = _flat_mat(Color(col, 0.28))
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(mi)
		var title: String = zone.title if zone != null else "Zone %d" % z
		var waves: int = data.wave_count(z)
		_label(root, sum / float((by_zone[z] as Array).size()) + Vector3.UP * 0.3, "%s%s" % [title, ("  (%d vague%s)" % [waves, "s" if waves > 1 else ""]) if waves > 0 else ""], col, 64, false)

	for c: Vector2i in data.things:
		var kind: String = data.things[c]
		var pos: Vector3 = data.cell_center(c)
		if data.is_enemy(kind):
			var info: Array = ENEMY_LOOK.get(kind, ["?", Color.WHITE])
			var m := MeshInstance3D.new()
			var cap := CapsuleMesh.new()
			cap.radius = 0.45 if kind != "boss" else 0.9
			cap.height = 1.4 if kind != "boss" else 2.6
			m.mesh = cap
			m.position = pos + Vector3.UP * cap.height * 0.5
			m.material_override = _flat_mat(info[1], false)
			root.add_child(m)
			var w: int = int(data.waves.get(c, 0))
			var txt: String = info[0] if data.zone_of(c) == 0 else "%s%d" % [info[0], w + 1]
			_label(root, pos + Vector3.UP * (cap.height + 0.5), txt, info[1], 96)
		elif kind == "start":
			var m := MeshInstance3D.new()
			var cyl := CylinderMesh.new()
			cyl.top_radius = 0.0
			cyl.bottom_radius = 0.7
			cyl.height = 1.2
			m.mesh = cyl
			m.position = pos + Vector3.UP * 0.6
			m.material_override = _flat_mat(Color(0.3, 1.0, 0.45), false)
			root.add_child(m)
			_label(root, pos + Vector3.UP * 1.8, "DÉPART", Color(0.3, 1.0, 0.45), 80)
		elif kind == "reward":
			var m := MeshInstance3D.new()
			m.mesh = ToonBuilder.box(Vector3(1.3, 0.75, 0.9))
			m.position = pos + Vector3.UP * 0.375
			m.material_override = _flat_mat(Color(1.0, 0.82, 0.2, 0.45))
			root.add_child(m)
			var item: ItemData = data.items.get(c)
			_label(root, pos + Vector3.UP * 1.3, "Récompense : %s" % (item.display_name if item != null else "clé"), Color(1.0, 0.82, 0.2), 56)
		elif kind == "chest":
			var item: ItemData = data.items.get(c)
			if item != null:
				_label(root, pos + Vector3.UP * 1.3, item.display_name, Color(1.0, 0.9, 0.6), 56)


const ENEMY_LOOK := {
	"melee": ["m", Color(0.85, 0.35, 0.3)],
	"charger": ["c", Color(0.62, 0.62, 0.68)],
	"shooter": ["s", Color(0.9, 0.85, 0.3)],
	"bomber": ["b", Color(1.0, 0.55, 0.15)],
	"boss": ["BOSS", Color(0.4, 0.45, 1.0)],
}


func _quad(st: SurfaceTool, c: Vector2i, y: float, inset: float) -> void:
	var cs: float = data.cell_size
	var x0: float = c.x * cs + inset
	var z0: float = c.y * cs + inset
	var x1: float = (c.x + 1) * cs - inset
	var z1: float = (c.y + 1) * cs - inset
	st.set_normal(Vector3.UP)
	st.add_vertex(Vector3(x0, y, z0))
	st.add_vertex(Vector3(x1, y, z0))
	st.add_vertex(Vector3(x1, y, z1))
	st.add_vertex(Vector3(x0, y, z0))
	st.add_vertex(Vector3(x1, y, z1))
	st.add_vertex(Vector3(x0, y, z1))


func _flat_mat(c: Color, transparent: bool = true) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = c
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	if transparent:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return m


func _label(parent: Node3D, pos: Vector3, text: String, color: Color, size: int, on_top: bool = true) -> void:
	var l := Label3D.new()
	l.text = text
	l.position = pos
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.font_size = size
	l.pixel_size = 0.01
	l.modulate = color
	l.outline_size = 12
	l.no_depth_test = on_top
	parent.add_child(l)


## Surbrillance des cases sous le pinceau (appelée par le plugin).
func show_cursor(cells: Array[Vector2i], color: Color) -> void:
	if data == null:
		return
	if _cursor == null or not is_instance_valid(_cursor):
		_cursor = MeshInstance3D.new()
		_cursor.name = "EditorCursor"
		_cursor.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_cursor)
	if cells.is_empty():
		_cursor.visible = false
		return
	_cursor.visible = true
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for c in cells:
		_quad(st, c, 0.08, 0.06)
	_cursor.mesh = st.commit()
	var m := _flat_mat(Color(color, 0.55))
	m.no_depth_test = true
	_cursor.material_override = m


func hide_cursor() -> void:
	if _cursor != null and is_instance_valid(_cursor):
		_cursor.visible = false


# ================================================================ JEU

func _start() -> void:
	var start: Variant = data.find_thing("start")
	var start_pos: Vector3 = to_global(data.cell_center(start if start != null else _any_floor())) + Vector3.UP
	if not Checkpoints.has_checkpoint:
		player.global_position = start_pos
		Checkpoints.set_checkpoint(start_pos)
		# Pieds, buste et mains rejoignent le joueur d'un coup : sinon ils
		# traversent la carte depuis la position d'origine de la scène.
		var rig: Node = player.get_node_or_null("Rig")
		if rig != null and rig.has_method("snap_to_player"):
			rig.call("snap_to_player")
	if camera_rig != null and camera_rig.has_method("set_bounds"):
		var r: Rect2i = data.used_rect()
		var cs: float = data.cell_size
		var rect := Rect2(global_position.x + r.position.x * cs, global_position.z + r.position.y * cs, r.size.x * cs, r.size.y * cs)
		# La caméra borne son point suivi à rect rétréci de sa marge : on
		# l'agrandit d'autant pour qu'elle suive le joueur jusqu'aux bords.
		var margin: float = float(camera_rig.get("bounds_margin"))
		camera_rig.set_bounds(rect.grow(margin), true)
	_music.fade_in(music_start_fade_in)
	_last_zone = _zone_at(player.global_position)
	_ready_done = true


func _any_floor() -> Vector2i:
	for c: Vector2i in data.tiles:
		if data.is_walkable(c):
			return c
	return Vector2i.ZERO


func _zone_at(p: Vector3) -> int:
	return data.zone_of(data.world_to_cell(to_local(p)))


func _physics_process(delta: float) -> void:
	if Engine.is_editor_hint() or not _ready_done or not is_instance_valid(player):
		return
	var z: int = _zone_at(player.global_position)
	if z > 0 and z != _last_zone and _active_zone == 0 and _can_start(z):
		if _near_gate(z):
			return   # encore dans l'embrasure d'une grille : on retente à la frame suivante
		_start_fight(z)
	_last_zone = z

	_scan_t -= delta
	if _scan_t <= 0.0:
		_scan_t = 0.25
		_wake_roamers()


func _can_start(z: int) -> bool:
	var arena: LevelArena = _arenas.get(z)
	if arena == null or arena.is_active:
		return false
	var zone: LevelZone = data.zone(z)
	return not arena.is_cleared or (zone != null and zone.respawn)


func _near_gate(z: int) -> bool:
	for g: DungeonDoor in _gates.get(z, []):
		var v: Vector3 = player.global_position - g.global_position
		v.y = 0.0
		var cells: Array = g.get_meta("cells")
		var half_w: float = cells.size() * data.cell_size * 0.5
		# Distance au segment de la grille
		var along: float = v.z if g.axis_x else v.x
		var across: float = v.x if g.axis_x else v.z
		var d: float = Vector2(maxf(absf(along) - half_w, 0.0), across).length()
		if d < gate_clearance:
			return true
	return false


func _start_fight(z: int) -> void:
	var arena: LevelArena = _arenas[z]
	_active_zone = z
	for g: DungeonDoor in _gates.get(z, []):
		if g.state == DungeonDoor.DoorState.OPEN:
			g.close()
	var alive: int = arena.start()
	if alive > 0:
		_music.set_combat(true)


func _on_arena_cleared(arena: LevelArena) -> void:
	var z: int = arena.zone_id
	if _active_zone == z:
		_active_zone = 0
		HitStop.finale()
		var cam := get_viewport().get_camera_3d()
		if cam != null and cam.get_parent().has_method("shake"):
			cam.get_parent().shake(0.4)
	Sfx.play_ui("room_clear")
	_music.set_combat(false)
	for g: DungeonDoor in _gates.get(z, []):
		g.open()
	(_progress()["cleared"] as Dictionary)[z] = true
	for c: Vector2i in _rewards.get(z, []):
		if not _chests.has(c):
			_spawn_chest.call_deferred(c, true)
	zone_cleared.emit(z)


## Ennemis libres : chacun arrive quand le joueur s'approche, une seule fois.
func _wake_roamers() -> void:
	var i: int = _roamers.size() - 1
	while i >= 0:
		var s: Dictionary = _roamers[i]
		var v: Vector3 = (s["pos"] as Vector3) - player.global_position
		v.y = 0.0
		if v.length() <= roamer_spawn_radius:
			_roamers.remove_at(i)
			_roamer_arena.spawn_one(s["kind"], s["pos"])
		i -= 1


# ---------------------------------------------------------------- COFFRES ET CLÉS

func _spawn_chest(c: Vector2i, animated: bool) -> void:
	var chest := DungeonChest.new()
	chest.name = "Chest_%d_%d" % [c.x, c.y]
	chest.item = data.items.get(c)   # vide = petite clé
	var props: Node = get_node_or_null("Props")
	(props if props != null else self).add_child(chest)
	chest.position = data.cell_center(c)
	if Engine.is_editor_hint():
		return
	_chests[c] = chest
	chest.opened.connect(_on_chest_opened.bind(c))
	if _chest_given(c):
		chest.set_open_instant()
		return
	if animated:
		chest.appear()


func _chest_given(c: Vector2i) -> bool:
	var item: ItemData = data.items.get(c)
	if item != null and item.category != ItemData.Category.SMALL_KEY:
		return Inventory.is_chest_opened(_save_id(c))
	return (_progress()["key_given"] as Dictionary).has(c)


func _on_chest_opened(item: ItemData, c: Vector2i) -> void:
	if item.category != ItemData.Category.SMALL_KEY:
		Inventory.mark_chest_opened(_save_id(c))
	if item.id != &"key":
		return
	(_progress()["key_given"] as Dictionary)[c] = true
	keys += 1
	_progress()["keys"] = keys
	keys_changed.emit(keys)
	_sync_door_keys()


func _on_door_unlock_requested(door: DungeonDoor) -> void:
	if keys <= 0:
		door.deny()
		return
	keys -= 1
	var prog: Dictionary = _progress()
	prog["keys"] = keys
	(prog["doors"] as Dictionary)[door.name] = true
	keys_changed.emit(keys)
	_sync_door_keys()
	if player.has_method("begin_interaction"):
		player.begin_interaction(door.global_position)
	await door.play_unlock(player.global_position)
	if player.has_method("end_interaction"):
		player.end_interaction()
	door.open()


func _sync_door_keys() -> void:
	for d in _doors:
		d.has_key = keys > 0


# ---------------------------------------------------------------- PROGRESSION

func _save_id(c: Vector2i) -> String:
	var scene: Node = get_tree().current_scene
	return "%s|%s|%d,%d" % [scene.scene_file_path if scene != null else "", get_path(), c.x, c.y]


## Progression de ce niveau, gardée d'une mort à l'autre dans l'autoload
## Checkpoints (même mécanisme que le Dungeon).
func _progress() -> Dictionary:
	var scene: Node = get_tree().current_scene
	var id: String = "%s|%s" % [scene.scene_file_path if scene != null else "", get_path()]
	if not Checkpoints.dungeon_progress.has(id):
		Checkpoints.dungeon_progress[id] = {"keys": 0, "cleared": {}, "key_given": {}, "doors": {}}
	return Checkpoints.dungeon_progress[id]


func _restore_progress() -> void:
	var prog: Dictionary = _progress()
	keys = int(prog["keys"])
	for z: int in prog["cleared"]:
		var arena: LevelArena = _arenas.get(z)
		if arena != null:
			arena.is_cleared = true
		for c: Vector2i in _rewards.get(z, []):
			if not _chests.has(c):
				_spawn_chest(c, false)
	var opened: Dictionary = prog["doors"]
	for d in _doors:
		if opened.has(d.name):
			d.set_state_instant(DungeonDoor.DoorState.OPEN)
	_sync_door_keys()

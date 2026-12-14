@tool
extends Node3D
class_name DungeonRoom

## Une salle du donjon, construite par script à partir de sa RoomData.
##
## Le Dungeon la configure (taille, portes, scènes d'ennemis), puis appelle
## build(). Ensuite il ne fait que l'activer / la désactiver et animer son
## voile ; la salle gère elle-même ses ennemis, son coffre et sa clé, et
## prévient le Dungeon par signaux.
##
## Le voile est une dalle noire posée sur le sol, et tout ce qui dépasse
## (murs, piliers, coffre, clé) est masqué sous la partie voilée. Un bloc noir
## de la hauteur des murs aurait été plus simple, mais avec la caméra
## isométrique celui de la salle côté caméra masquait la moitié de la salle
## courante. Vu de l'intérieur, une porte ouverte donne donc sur du noir.
##
## Les murs sont découpés en tronçons de chunk_length : pendant une
## transition, ils apparaissent / disparaissent au fil du voile au lieu de
## surgir d'un bloc. Seule la salle courante est donc dessinée.

signal cleared(room: DungeonRoom)
## Le joueur passe la brèche ouverte par le boss : fin du jeu.
signal exit_reached
## Le boss vient d'être jeté dans le mur : le chemin du retour se ferme.
signal boss_thrown(room: DungeonRoom)
signal key_collected(room: DungeonRoom)
## Le boss est annoncé (son ombre tombe) : premier combat ou revanche.
signal boss_spawned(room: DungeonRoom, rematch: bool)
## Une vague commence (index à partir de 0), sur total vagues.
signal wave_started(room: DungeonRoom, index: int, total: int)

# --- Rempli par le Dungeon avant build() ---
var data: RoomData
var cell := Vector2i.ZERO
var room_size := Vector2(20.0, 16.0)
var wall_height: float = 4.0
var wall_thickness: float = 1.0
var door_width: float = 2.4
var door_height: float = 2.8
var doors: Dictionary = {}       ## Vector2i (direction) → bool
var player: CharacterBody3D
var scenes: Dictionary = {}      ## "charger" / "shooter" / "bomber" / "melee" / "boss" → PackedScene
var floor_color := Color(0.55, 0.52, 0.48)
var wall_color := Color(0.38, 0.36, 0.34)
var pillar_color := Color(0.45, 0.42, 0.40)
var with_lamps: bool = true
var with_decor: bool = true

## Lampes murales : seule vraie source de lumière de la raffinerie ensevelie
## Fortes et localisées : des flaques de lumière chaude entre des zones
## d'ombre froides (l'ambiante est bleutée, voir UndergroundAmbiance).
const LAMP_COLOR := Color(1.0, 0.63, 0.29)
const LAMP_ENERGY := 1.3
const LAMP_RANGE := 10.0
## 1 = décroissance douce. Plus haut, la lumière se concentre en un point
## chaud sous l'applique (halo trop marqué sur le mur et le sol).
const LAMP_FALLOFF := 1.0
## Part de la lampe qui éclaire la poussière en suspension (halo visible)
const LAMP_FOG_ENERGY := 0.8

var chunk_length: float = 2.0

## Caméra en perspective, au-dessus de la salle : les murs de côté montrent
## leur face intérieure et ne cachent rien. Seul le mur du bas (+Z), vu de
## dessus, n'est qu'un muret. Les collisions gardent toute la hauteur.
var ledge_height: float = 0.8
## Hauteur visible des murs du fond et des côtés. Plus haute que la
## collision, elle bouche le vide que la perspective laisse voir au-dessus.
var back_wall_height: float = 6.5

## Décalage des pièces posées sur un mur ou un pilier, pour qu'aucune face
## ne soit exactement au même niveau qu'une autre (sinon elles scintillent).
const Z_LIFT := 0.02
## Salle de départ : le mur du bas (+Z) a une brèche, avec derrière le
## tunnel par lequel la taupe arrive (cinématique d'intro).
var breach_south: bool = false
var breach_tunnel: bool = true   ## tunnel de terre derrière (seulement sans salle voisine)
const EXIT_WIDTH := 4.0
const EXIT_LIGHT := Color(1.0, 0.9, 0.7)
const INTRO_WALL_HEIGHT := 6.0
const INTRO_CEILING_DEPTH := 14.0
const BREACH_WIDTH := 3.2
const TUNNEL_LENGTH := 4.0
const TUNNEL_COLOR := Color("#3a2618")
var spawn_telegraph_time: float = 0.8   ## durée de l'annonce (sable qui tremble, ombre) avant l'arrivée
## Chargé par chemin plutôt que par son class_name : un éditeur déjà ouvert
## ne connaît pas encore la nouvelle classe tant qu'il n'a pas rescanné.
const SpawnFxLib := preload("res://Script/fx/spawn_fx.gd")
const EMERGE_TIME := 0.45      ## sortie du sol
const EMERGE_DEPTH := 1.8
const FLY_IN_TIME := 0.55      ## descente de l'abeille
const FLY_IN_HEIGHT := 7.0
const BOSS_DROP_TIME := 0.5    ## chute du boss
const BOSS_DROP_HEIGHT := 20.0
const BOSS_LAND_RADIUS := 2.6  ## le joueur pris dessous est touché

var is_cleared: bool = false
var is_active: bool = false

var _veil: MeshInstance3D
var _veil_k: float = 1.0
var _veil_anchor := Vector3.RIGHT
var _veil_tween: Tween
var _pieces: Array[Node3D] = []   ## tout ce que le voile masque

var _enemies: Array[Node] = []
var _alive: int = 0
var _pillars: Array[Vector3] = []
var _pillar_radius: float = 0.6
var _chest_pos := Vector3.ZERO           ## case « C » du layout, centre sinon
var _key_pos := Vector3.ZERO             ## case « k » du layout, centre sinon
var _post_positions: Array[Vector3] = [] ## cases « S » du layout : bornes de recharge (checkpoints)
var _rematch: bool = false                ## le combat en cours est la revanche du boss
var _pedestal_positions: Array[Vector3] = [] ## cases « R » du layout : piédestaux de relique
var _wave: int = 0                       ## index de la vague en cours
var _wave_pending: bool = false          ## la vague suivante est annoncée (délai en cours)
var _activation: int = 0                 ## change à chaque entrée/sortie : annule les vagues en attente

## Lettre d'une vague → type d'ennemi.
const WAVE_KINDS := {"c": "charger", "s": "shooter", "b": "bomber", "m": "melee", "B": "boss"}
var _key_given: bool = false
var _chest: DungeonChest = null


var spacing: Vector2:
	get:
		return room_size + Vector2(wall_thickness, wall_thickness)


# ---------------------------------------------------------------- CONSTRUCTION
# La géométrie (murs, portes, brèche, layout, piliers, lampes, voile) est
# dans room_geometry.gd (RoomGeometry). La salle orchestre la construction
# et garde les points d'entrée publics.

var _geo := RoomGeometry.new(self)


func build() -> void:
	if data == null:
		data = RoomData.new()

	_geo.build_shell()
	_geo.build_layout()
	if _pillars.is_empty():
		_geo.build_pillars()
	if with_lamps:
		_geo.build_lamps()
	if with_decor:
		var avoid: Array[Vector3] = _pillars.duplicate()
		avoid.append(_chest_pos)
		avoid.append(_key_pos)
		avoid.append_array(_post_positions)
		avoid.append_array(_pedestal_positions)
		if breach_south:
			avoid.append(breach_point() + Vector3.BACK * -1.5)
			avoid.append(breach_point() + Vector3(1.5, 0.0, -1.0))
			avoid.append(breach_point() + Vector3(-1.5, 0.0, -1.0))
		RoomDecor.build(self, avoid)
	_spawn_charge_posts()
	_spawn_pedestals()
	_geo.build_veil()

	# Le coffre est là où un « C » est dessiné dans le décor, et nulle part
	# ailleurs : le jeu montre exactement ce que montre l'éditeur. Seul
	# « coffre quand la salle est vidée » le fait attendre la fin du combat.
	if _has_chest() and data.key_source == RoomData.KeySource.CHEST:
		_spawn_chest(_chest_pos)


# ---------------------------------------------------------------- SORTIE

## Décor de l'intro : mur du bas monté jusqu'au plafond rocheux. Voir RoomGeometry.
func set_intro_set(on: bool) -> void:
	_geo.set_intro_set(on)


## Muret du bas relevé à pleine hauteur (pendant l'intro). Voir RoomGeometry.
func set_south_wall_raised(raised: bool) -> void:
	_geo.set_south_wall_raised(raised)


## Centre de la brèche du mur du bas, au sol (repère de la salle).
func breach_point() -> Vector3:
	return _geo.breach_point()


## Taille de la grille du layout (colonnes, lignes).
func grid_dims() -> Vector2i:
	return _geo.grid_dims()


## Case du layout → position dans le repère de la salle.
func grid_to_local(col: int, row: int, cols: int, rows: int) -> Vector3:
	return _geo.grid_to_local(col, row, cols, rows)


## Ajoute un élément de décor, masqué par le voile comme le reste.
func add_decor(node: Node3D) -> void:
	_geo.add_decor(node)


# ---------------------------------------------------------------- VOILE

## k = part de la salle couverte (1 = toute noire, 0 = visible).
## anchor = côté auquel le voile reste accroché pendant qu'il rétrécit/grandit.
func set_veil(k: float, anchor: Vector3) -> void:
	_veil_k = clampf(k, 0.0, 1.0)
	_veil_anchor = anchor
	_apply_veil(_veil_k)


func animate_veil(from_k: float, to_k: float, anchor: Vector3, duration: float) -> void:
	if _veil_tween != null and _veil_tween.is_running():
		_veil_tween.kill()
	_veil_anchor = anchor
	_apply_veil(from_k)
	_veil_tween = create_tween()
	_veil_tween.tween_method(_apply_veil, from_k, to_k, duration)\
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


func _apply_veil(k: float) -> void:
	_veil_k = k
	var sp: Vector2 = spacing
	var along_x: bool = absf(_veil_anchor.x) > 0.5
	var side: float = signf(_veil_anchor.x) if along_x else signf(_veil_anchor.z)
	var full: float = sp.x if along_x else sp.y
	var length: float = full * k
	# Le voile couvre [edge, full/2] le long de l'axe, côté ancre
	var edge: float = full * 0.5 - length

	for piece in _pieces:
		if not is_instance_valid(piece):
			continue
		# Position relative à la salle : certaines pièces (moitiés de porte)
		# appartiennent au Dungeon, pas à la salle.
		var lp: Vector3 = to_local(piece.global_position)
		var along: float = (lp.x if along_x else lp.z) * side
		piece.visible = along < edge

	if k <= 0.001:
		_veil.visible = false
		return
	_veil.visible = true

	var h: float = 0.04
	var s := Vector3(sp.x, h, sp.y)
	var p := Vector3(0.0, h * 0.5 + 0.005, 0.0)
	var offset: float = (full - length) * 0.5
	if along_x:
		s.x = length
		p.x = side * offset
	else:
		s.z = length
		p.z = side * offset
	_veil.scale = s
	_veil.position = p


## Ajoute au voile de cette salle un objet qui n'est pas son enfant.
func add_veil_piece(piece: Node3D) -> void:
	_pieces.append(piece)
	_apply_veil(_veil_k)


# ---------------------------------------------------------------- ÉTAT

## Rectangle (x, z) de l'intérieur de la salle, en coordonnées monde.
func get_bounds() -> Rect2:
	return Rect2(
		global_position.x - room_size.x * 0.5,
		global_position.z - room_size.y * 0.5,
		room_size.x, room_size.y
	)


## Vrai si le point est dans l'emprise de la salle (murs compris).
func contains(p: Vector3) -> bool:
	var sp: Vector2 = spacing
	var l: Vector3 = p - global_position
	return absf(l.x) <= sp.x * 0.5 and absf(l.z) <= sp.y * 0.5


## Le joueur vient d'entrer. Renvoie le nombre d'ennemis apparus.
func activate(entry: Vector3) -> int:
	is_active = true
	_activation += 1
	_wave = 0
	if is_cleared and not data.respawn_enemies:
		if _rematch_ready():
			_spawn_rematch()
			return _alive
		# Boss vaincu une première fois : sa carcasse est toujours là, couchée
		if _has_boss() and not Inventory.has_flag(_rematch_id()):
			_spawn_boss_corpse()
		return 0

	_wave_pending = false
	if data.wave_total() == 0:
		_spawn_random(entry)
	else:
		_start_wave(0)
	if _alive == 0:
		_on_all_dead()
	return _alive


## Le joueur est parti : les survivants disparaissent (ils reviendront).
func deactivate() -> void:
	is_active = false
	_activation += 1   # une vague en attente ne doit pas apparaître après le départ
	_wave_pending = false
	_rematch = false
	for e in _enemies:
		if is_instance_valid(e):
			e.queue_free()
	_enemies.clear()
	_alive = 0


# ---------------------------------------------------------------- ENNEMIS

## Lance la vague index : dessinée si la salle en a, sinon tirée au hasard.
## Les survivants de la vague précédente restent (renforts).
func _start_wave(index: int) -> void:
	# Oublie les ennemis morts et libérés (une instance libérée ne passe pas
	# dans un filtre typé)
	var alive: Array[Node] = []
	for e in _enemies:
		if is_instance_valid(e):
			alive.append(e)
	_enemies = alive
	if data.waves.is_empty():
		_spawn_auto_wave(index)
	else:
		_spawn_wave(index)
	var total: int = data.wave_total()
	if total > 1:
		wave_started.emit(self, index, total)


## Une vague dessinée : chaque lettre fait apparaître un ennemi sur sa case.
func _spawn_wave(index: int) -> void:
	var g: Dictionary = RoomData.parse_grid(data.waves[index])
	for c in g["cells"]:
		var kind: String = WAVE_KINDS.get(c["ch"], "")
		if kind == "":
			push_warning("%s : lettre '%s' inconnue dans la vague %d (c s b m B .)" % [name, c["ch"], index + 1])
			continue
		var dims: Vector2i = grid_dims()
		if c["col"] >= dims.x or c["row"] >= dims.y:
			continue   # hors de la salle (dessin plus grand que la grille)
		_spawn(kind, grid_to_local(c["col"], c["row"], dims.x, dims.y))


## Une vague auto : auto_wave_size ennemis (plus auto_wave_growth par
## vague), tirés dans auto_mix, placés loin du joueur là où il se trouve.
func _spawn_auto_wave(index: int) -> void:
	var kinds: Array[String] = []
	for ch in data.auto_mix:
		if ch != "B" and WAVE_KINDS.has(ch):
			kinds.append(WAVE_KINDS[ch])
	if kinds.is_empty():
		push_warning("%s : auto_mix sans lettre valide (c s b m)" % name)
		return
	var around: Vector3 = to_local(player.global_position)
	var n: int = maxi(data.auto_wave_size + index * data.auto_wave_growth, 1)
	for i in n:
		_spawn(kinds[randi() % kinds.size()], _random_point(around))


func _spawn_random(entry: Vector3) -> void:
	_enemies.clear()
	_alive = 0
	var local_entry: Vector3 = to_local(entry)

	for i in data.chargers:
		_spawn("charger", _random_point(local_entry))
	for i in data.shooters:
		_spawn("shooter", _random_point(local_entry))
	for i in data.bombers:
		_spawn("bomber", _random_point(local_entry))
	for i in data.melees:
		_spawn("melee", _random_point(local_entry))
	if data.boss:
		# Le boss se pose au centre, ou de l'autre côté si le joueur y est déjà
		var p := Vector3.ZERO
		if local_entry.length() < data.spawn_min_from_player:
			p = -local_entry.normalized() * room_size.y * 0.25
		_spawn("boss", p)


## Revanche : salle de boss déjà gagnée, objet déclencheur en poche, et
## revanche pas encore remportée.
func _rematch_ready() -> bool:
	if Engine.is_editor_hint() or data.boss_rematch_item == &"":
		return false
	if not _has_boss():
		return false
	return Inventory.has_key_item(data.boss_rematch_item) and not Inventory.has_flag(_rematch_id())


func _has_boss() -> bool:
	if data.boss:
		return true
	for w in data.waves:
		if w.contains("B"):
			return true
	return false


func _rematch_id() -> String:
	return "%s|boss_rematch" % _chest_id()


## Seul le boss revient, sur sa case « B » (au centre sinon).
func _spawn_rematch() -> void:
	_enemies.clear()
	_alive = 0
	_rematch = true
	var pos := Vector3.ZERO
	var dims: Vector2i = grid_dims()
	for w in data.waves:
		for c in RoomData.parse_grid(w)["cells"]:
			if c["ch"] == "B":
				pos = grid_to_local(c["col"], c["row"], dims.x, dims.y)
	_spawn("boss", pos, {"rematch": true})


## Case « B » du boss (centre de la salle sinon).
func _boss_cell_pos() -> Vector3:
	var pos := Vector3.ZERO
	var dims: Vector2i = grid_dims()
	for w in data.waves:
		for c in RoomData.parse_grid(w)["cells"]:
			if c["ch"] == "B":
				pos = grid_to_local(c["col"], c["row"], dims.x, dims.y)
	return pos


## La carcasse du boss, couchée, sans IA : un décor de plus dans la salle.
func _spawn_boss_corpse() -> void:
	var scene: PackedScene = scenes.get("boss")
	if scene == null:
		return
	var e: Node3D = scene.instantiate()
	e.set("player_path", player.get_path())
	e.set("spawn_dead", true)
	add_child(e)
	e.position = _boss_cell_pos() + Vector3.UP * 0.05
	_enemies.append(e)   # libérée avec les ennemis quand le joueur sort


func _spawn(kind: String, local_pos: Vector3, props: Dictionary = {}) -> void:
	var scene: PackedScene = scenes.get(kind)
	if scene == null:
		push_warning("%s : scène '%s' manquante dans le Dungeon" % [name, kind])
		return
	# Compté tout de suite : la vague n'est pas finie tant qu'un ennemi
	# annoncé n'est pas encore apparu (portes, vague suivante...).
	_alive += 1
	var token: int = _activation

	# Annonce, puis arrivée. Si le joueur sort entre-temps, deactivate()
	# change _activation et l'ennemi n'apparaît jamais.
	#   abeille : descend du haut ; boss : tombe du ciel en fracas ;
	#   les autres sortent du sol.
	var air: bool = kind == "shooter"
	var sky: bool = kind == "boss"
	var warn: float = spawn_telegraph_time * (1.5 if sky else 1.0)
	if sky:
		boss_spawned.emit(self, bool(props.get("rematch", false)))
		SpawnFxLib.falling_shadow(self, local_pos, warn + BOSS_DROP_TIME, 1.8)
	elif air:
		SpawnFxLib.falling_shadow(self, local_pos, warn + FLY_IN_TIME, 0.6)
	else:
		SpawnFxLib.ground_rumble(self, local_pos, warn, 0.8)
		Sfx.play("spawn", to_global(local_pos), -6.0)
	await get_tree().create_timer(warn, false).timeout
	if token != _activation or not is_active:
		return

	var e: Node3D = scene.instantiate()
	# Avant add_child : les ennemis lisent player_path dans leur _ready
	e.set("player_path", player.get_path())
	for k in props:
		e.set(k, props[k])
	add_child(e)
	var final: Vector3 = local_pos + Vector3.UP * 0.05
	_enemies.append(e)
	if e.has_signal("died"):
		e.died.connect(_on_enemy_died)
	# Revanche : le coup final jette le boss dans le mur de droite
	if props.get("rematch", false) and e.has_signal("crashed"):
		e.set("throw_target", to_global(_geo.east_exit_center() + Vector3.UP * 1.6))
		e.crashed.connect(_geo.open_east_exit)

	# Pendant l'arrivée : ni IA, ni physique, ni coups (le nœud est désactivé)
	e.process_mode = Node.PROCESS_MODE_DISABLED
	_face_player(e, final)
	var t := create_tween()
	if sky:
		e.position = final + Vector3.UP * BOSS_DROP_HEIGHT
		t.tween_property(e, "position", final, BOSS_DROP_TIME).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		t.tween_callback(_boss_impact.bind(local_pos))
	elif air:
		e.position = final + Vector3.UP * FLY_IN_HEIGHT
		t.tween_property(e, "position", final, FLY_IN_TIME).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	else:
		e.position = final + Vector3.DOWN * EMERGE_DEPTH
		SpawnFxLib.sand_burst(self, local_pos, 0.9)
		Sfx.play("hit_heavy", to_global(local_pos), -4.0)
		t.tween_property(e, "position", final, EMERGE_TIME).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	t.tween_callback(func() -> void:
		if is_instance_valid(e):
			_face_player(e, final)   # le joueur a pu bouger pendant l'annonce
			e.process_mode = Node.PROCESS_MODE_INHERIT
	)


## Tourne l'ennemi vers le joueur (même convention que leur _face : l'avant
## est -Z). local_pos : sa place finale dans la salle.
func _face_player(e: Node3D, local_pos: Vector3) -> void:
	if player == null or not is_instance_valid(player):
		return
	var dir: Vector3 = player.global_position - to_global(local_pos)
	dir.y = 0.0
	if dir.length() < 0.01:
		return
	e.rotation.y = atan2(-dir.x, -dir.z)


## Le boss s'écrase au sol : gerbe de sable, anneau de poussière, grosse
## secousse, et le joueur resté sous l'ombre est touché.
func _boss_impact(local_pos: Vector3) -> void:
	if not is_active:
		return
	var world: Vector3 = to_global(local_pos)
	SpawnFxLib.sand_burst(self, local_pos, 2.2, 22, 1.8)
	SpawnFxLib.dust_ring(self, local_pos, 6.0)
	Sfx.play("boss_land", world, 4.0)
	var cam := get_viewport().get_camera_3d()
	if cam != null and cam.get_parent().has_method("shake"):
		cam.get_parent().shake(1.0)
	if player != null and player.has_method("take_damage"):
		var v: Vector3 = player.global_position - world
		v.y = 0.0
		if v.length() <= BOSS_LAND_RADIUS:
			player.take_damage(1, v.normalized() if v.length() > 0.01 else Vector3.BACK)


## Un point libre : loin des murs, du joueur, des piliers et du coffre.
func _random_point(local_entry: Vector3) -> Vector3:
	var margin: float = 2.5
	var hx: float = room_size.x * 0.5 - margin
	var hz: float = room_size.y * 0.5 - margin
	var best := Vector3.ZERO
	var best_d: float = -1.0

	for attempt in 30:
		var p := Vector3(randf_range(-hx, hx), 0.0, randf_range(-hz, hz))
		if _blocked(p):
			continue
		var d: float = Vector2(p.x - local_entry.x, p.z - local_entry.z).length()
		if d >= data.spawn_min_from_player:
			return p
		if d > best_d:
			best_d = d
			best = p
	return best


func _blocked(p: Vector3) -> bool:
	for pl in _pillars:
		if Vector2(p.x - pl.x, p.z - pl.z).length() < _pillar_radius + 1.0:
			return true
	if _chest != null and Vector2(p.x - _chest_pos.x, p.z - _chest_pos.z).length() < 2.0:
		return true
	return false


func _on_enemy_died() -> void:
	_alive -= 1
	_check_progress()


## Après une mort ou une vague : renforts si la salle se vide (il reste au
## plus reinforce_at ennemis), fin du combat quand tout est mort et qu'il
## n'y a plus de vague à venir.
func _check_progress() -> void:
	if not is_active or _wave_pending:
		return
	if _rematch:
		if _alive > 0:
			return
		# Revanche gagnée : elle ne revient plus, même après une mort
		_rematch = false
		Inventory.set_flag(_rematch_id())
		Sfx.play_ui("room_clear")
		_on_all_dead()
		return
	if _wave + 1 < data.wave_total():
		if _alive <= maxi(data.reinforce_at, 0):
			_next_wave()
		return
	if _alive > 0:
		return
	Sfx.play_ui("room_clear")
	_on_all_dead()


func _next_wave() -> void:
	var token: int = _activation
	_wave_pending = true
	await get_tree().create_timer(data.wave_delay, false).timeout
	# Le joueur est peut-être sorti (ou revenu) entre-temps
	if token != _activation or not is_active:
		return
	_wave_pending = false
	_wave += 1
	var before: int = _alive
	_start_wave(_wave)
	# Vague vide (lettres inconnues) : on passe directement à la suite. Sinon
	# on attend les morts, pour ne pas enchaîner plusieurs petites vagues d'un coup.
	if _alive == before:
		_check_progress()


func _on_all_dead() -> void:
	is_cleared = true
	_give_reward()
	cleared.emit(self)


# ---------------------------------------------------------------- RÉCOMPENSE

func _give_reward() -> void:
	match data.key_source:
		RoomData.KeySource.ON_CLEAR:
			# Plus de clé posée au sol : un coffre apparaît à la place de la
			# clé (case « k »), ou sur la case « C », sinon au centre.
			if _chest == null and not _key_given:
				var pos: Vector3 = _key_pos if data.layout.contains("k") else _chest_pos
				_spawn_chest.call_deferred(pos, true)
		RoomData.KeySource.CHEST_ON_CLEAR:
			if _chest == null and _has_chest():
				_spawn_chest.call_deferred(_chest_pos, true)


## Remet la salle dans l'état mémorisé par le donjon après une mort :
## nettoyée (plus d'ennemis), et coffre déjà présent / déjà ouvert.
func restore_progress(was_cleared: bool, key_given: bool) -> void:
	is_cleared = was_cleared
	_key_given = key_given
	# Coffre qui n'apparaît qu'à la fin du combat : il est déjà là
	if was_cleared and _chest == null:
		match data.key_source:
			RoomData.KeySource.ON_CLEAR:
				_spawn_chest(_key_pos if data.layout.contains("k") else _chest_pos)
			RoomData.KeySource.CHEST_ON_CLEAR:
				if _has_chest():
					_spawn_chest(_chest_pos)
	# Clé déjà prise : le coffre reste ouvert et vide
	if key_given and _chest != null and not _chest.is_open:
		_chest.set_open_instant()


## Une borne de recharge (checkpoint) par case « S » du décor.
func _spawn_charge_posts() -> void:
	for i in _post_positions.size():
		var post := ChargePost.new()
		post.name = "ChargePost%d" % i
		post.position = _post_positions[i]   # avant add_child : la borne lit sa position dans _ready
		add_child(post)
		_pieces.append(post)


## Un piédestal par case « R » du décor. Son objet n'est donné qu'une fois
## pour toute la partie (mémorisé comme un coffre ouvert).
func _spawn_pedestals() -> void:
	for i in _pedestal_positions.size():
		var ped := RelicPedestal.new()
		ped.name = "Pedestal%d" % i
		ped.item = data.pedestal_item   # vide = le prisme
		ped.position = _pedestal_positions[i]
		if not Engine.is_editor_hint():
			ped.save_id = "%s|R%d" % [_chest_id(), i]
		add_child(ped)
		_pieces.append(ped)


## Coffre seulement si le décor en contient un.
func _has_chest() -> bool:
	return data.layout.contains("C")


func _spawn_chest(local_pos: Vector3, animated: bool = false) -> void:
	_chest = DungeonChest.new()
	_chest.name = "Chest"
	_chest.item = data.chest_item   # vide = petite clé
	add_child(_chest)
	_chest.position = local_pos
	_chest.opened.connect(_on_chest_opened)
	_pieces.append(_chest)
	_apply_veil(_veil_k)
	# Objet déjà pris lors d'une vie précédente : le coffre reste ouvert et vide
	if _chest_persists() and not Engine.is_editor_hint() and Inventory.is_chest_opened(_chest_id()):
		_chest.set_open_instant()
		return
	if animated and not Engine.is_editor_hint():
		_chest.appear()
		_push_player_out_of(_chest)


## Un coffre qui apparaît sur le joueur l'enfermerait dans sa boîte de
## collision : on le décale juste à côté.
func _push_player_out_of(chest: DungeonChest) -> void:
	var p := get_tree().get_first_node_in_group("player") as Node3D
	if p == null:
		return
	var min_d: float = maxf(chest.size.x, chest.size.z) * 0.5 + 0.6
	var d := p.global_position - chest.global_position
	d.y = 0.0
	if d.length() >= min_d:
		return
	if d.length_squared() < 0.0001:
		d = Vector3.BACK   # côté caméra
	p.global_position = chest.global_position + d.normalized() * min_d + Vector3.UP * (p.global_position.y - chest.global_position.y)


## Le coffre a été ouvert et l'objet présenté : on applique son effet.
func _on_chest_opened(item: ItemData) -> void:
	if _chest_persists():
		Inventory.mark_chest_opened(_chest_id())
	if item.id == &"key" and not _key_given:
		_key_given = true
		_on_key_collected()


## Les petites clés se redonnent à chaque rechargement (le donjon repart de
## zéro) ; tout autre objet n'est donné qu'une fois pour toute la partie.
func _chest_persists() -> bool:
	return data.chest_item != null and data.chest_item.category != ItemData.Category.SMALL_KEY


func _chest_id() -> String:
	var scene: Node = get_tree().current_scene
	var path: String = scene.scene_file_path if scene != null else ""
	return "%s|%d,%d" % [path, cell.x, cell.y]


func _on_key_collected() -> void:
	key_collected.emit(self)

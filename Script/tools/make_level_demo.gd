extends Node

## Fabrique LevelTest.tscn : copie de DungeonTest.tscn où le Dungeon en
## salles est remplacé par un Level d'un seul tenant, avec une carte
## d'exemple (data/levels/demo.tres). À relancer seulement pour repartir de
## l'exemple : ça écrase les deux fichiers. Lancé comme une scène (il a
## besoin des autoloads) : un nœud avec ce script, puis F6.

const SRC_SCENE := "res://DungeonTest.tscn"
const OUT_SCENE := "res://LevelTest.tscn"
const OUT_DATA := "res://data/levels/demo.tres"

const T := LevelData.Tile


func _ready() -> void:
	var data := _demo_data()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DATA.get_base_dir()))
	var err: int = ResourceSaver.save(data, OUT_DATA)
	if err != OK:
		push_error("Impossible d'enregistrer %s (%d)" % [OUT_DATA, err])
		get_tree().quit(1)
		return
	data = load(OUT_DATA) as LevelData

	var src: PackedScene = load(SRC_SCENE)
	var root: Node = src.instantiate()
	var dungeon: Node = null
	for c in root.get_children():
		if c.get_script() != null and (c.get_script() as Script).resource_path.ends_with("dungeon/dungeon.gd"):
			dungeon = c
	var level := Level.new()
	level.name = "Level"
	level.data = data
	if dungeon != null:
		level.player_path = dungeon.get("player_path")
		level.camera_rig_path = dungeon.get("camera_rig_path")
		level.charger_scene = dungeon.get("charger_scene")
		level.shooter_scene = dungeon.get("shooter_scene")
		level.bomber_scene = dungeon.get("bomber_scene")
		level.melee_scene = dungeon.get("melee_scene")
		level.boss_scene = dungeon.get("boss_scene")
		level.ambiance = dungeon.get("ambiance")
		root.add_child(level)
		root.move_child(level, dungeon.get_index())
		root.remove_child(dungeon)
		dungeon.free()
	else:
		root.add_child(level)
	level.owner = root
	var hud: Node = root.get_node_or_null("Hud")
	if hud != null:
		hud.set("dungeon_path", NodePath("../Level"))

	var packed := PackedScene.new()
	err = packed.pack(root)
	if err == OK:
		err = ResourceSaver.save(packed, OUT_SCENE)
	root.free()
	if err != OK:
		push_error("Impossible d'enregistrer %s (%d)" % [OUT_SCENE, err])
		get_tree().quit(1)
		return
	print("OK : %s et %s" % [OUT_SCENE, OUT_DATA])
	get_tree().quit(0)


func _rect(d: LevelData, x0: int, y0: int, x1: int, y1: int, t: int) -> void:
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			d.tiles[Vector2i(x, y)] = t


func _zone(d: LevelData, id: int, x0: int, y0: int, x1: int, y1: int) -> void:
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			d.set_zone(Vector2i(x, y), id)


func _enemy(d: LevelData, x: int, y: int, kind: String, wave: int = 0) -> void:
	d.set_thing(Vector2i(x, y), kind, wave)


## Un petit parcours : hall de départ, arène fermée (2 vagues) qui donne
## la clé, salle de sable avec des ennemis libres, porte à clé, arène du boss.
## Une aile ouest en métal avec un checkpoint et un coffre bonus.
func _demo_data() -> LevelData:
	var d := LevelData.new()
	# Hall de départ
	_rect(d, -5, 0, 4, 7, T.DIRT)
	d.tiles[Vector2i(-3, 2)] = T.PILLAR
	d.tiles[Vector2i(2, 2)] = T.PILLAR
	d.tiles[Vector2i(4, 7)] = T.BARREL
	d.set_thing(Vector2i(0, 5), "start")
	d.set_thing(Vector2i(-4, 6), "post")

	# Couloir nord → arène 1
	_rect(d, -1, -6, 0, -1, T.DIRT)
	_rect(d, -7, -18, 6, -7, T.DIRT)
	_rect(d, -2, -14, 1, -11, T.SAND)
	d.tiles[Vector2i(-4, -10)] = T.CRATE
	d.tiles[Vector2i(3, -15)] = T.CRATE
	d.tiles[Vector2i(-5, -15)] = T.PILLAR
	d.tiles[Vector2i(4, -10)] = T.PILLAR
	d.zones.append(_make_zone("Arène du puits", Color(0.95, 0.35, 0.3)))
	_zone(d, 1, -7, -18, 6, -7)
	_enemy(d, -3, -12, "melee")
	_enemy(d, 2, -12, "melee")
	_enemy(d, 0, -15, "melee")
	_enemy(d, -5, -16, "shooter", 1)
	_enemy(d, 5, -16, "shooter", 1)
	_enemy(d, 0, -9, "charger", 1)
	d.set_thing(Vector2i(0, -17), "reward")   # la clé
	d.set_thing(Vector2i(-1, -6), "gate")
	d.set_thing(Vector2i(0, -6), "gate")

	# Couloir est → salle de sable (ennemis libres)
	_rect(d, 7, -13, 14, -12, T.DIRT)
	d.set_thing(Vector2i(7, -13), "gate")
	d.set_thing(Vector2i(7, -12), "gate")
	_rect(d, 15, -16, 24, -6, T.SAND)
	_rect(d, 18, -11, 21, -9, T.METAL)
	d.tiles[Vector2i(16, -7)] = T.BARREL
	d.tiles[Vector2i(23, -15)] = T.BARREL
	_enemy(d, 22, -8, "bomber")
	_enemy(d, 17, -14, "bomber")
	d.set_thing(Vector2i(23, -7), "chest", 0, load("res://data/items/energy_fragment.tres") as ItemData)
	d.set_thing(Vector2i(16, -10), "post")

	# Porte à clé puis arène du boss
	_rect(d, 19, -22, 20, -17, T.DIRT)
	d.set_thing(Vector2i(19, -19), "door")
	d.set_thing(Vector2i(20, -19), "door")
	_rect(d, 12, -36, 27, -23, T.METAL)
	_rect(d, 14, -34, 25, -25, T.DIRT)
	for p: Vector2i in [Vector2i(14, -33), Vector2i(25, -33), Vector2i(14, -26), Vector2i(25, -26)]:
		d.tiles[p] = T.PILLAR
	d.zones.append(_make_zone("Antre du boss", Color(0.4, 0.45, 1.0)))
	_zone(d, 2, 12, -36, 27, -23)
	_enemy(d, 19, -31, "boss")
	d.set_thing(Vector2i(19, -22), "gate")
	d.set_thing(Vector2i(20, -22), "gate")

	# Aile ouest : couloir et atelier en métal
	_rect(d, -12, 3, -6, 4, T.DIRT)
	_rect(d, -20, -2, -13, 8, T.METAL)
	for p: Vector2i in [Vector2i(-19, -1), Vector2i(-18, -1), Vector2i(-19, 0), Vector2i(-14, 7)]:
		d.tiles[p] = T.CRATE
	d.tiles[Vector2i(-14, -1)] = T.BARREL
	_enemy(d, -17, 4, "charger")
	_enemy(d, -15, 1, "charger")
	d.set_thing(Vector2i(-19, 7), "chest", 0, load("res://data/items/energy_fragment.tres") as ItemData)
	return d


func _make_zone(title: String, color: Color) -> LevelZone:
	var z := LevelZone.new()
	z.title = title
	z.color = color
	z.wave_delay = 1.0
	return z

@tool
extends Resource
class_name LevelData

## Une carte entière, d'un seul tenant, sur une grille de cases carrées.
## Peinte à la souris dans la vue 3D (plugin « Éditeur de niveau »).
##
## Trois couches indépendantes, chacune un dictionnaire case → valeur :
##   tiles      : le terrain (sol, piliers, caisses...). Case absente = vide.
##                Les murs sont automatiques : toute case vide qui touche
##                du terrain devient un mur.
##   things     : un objet ou un ennemi posé sur une case de terrain.
##   zone_cells : la zone de combat à laquelle appartient la case (1, 2...).
##
## Colonne → axe X, rangée → axe Z (le haut de la carte est le fond, nord).

signal content_changed

enum Tile { NONE, DIRT, SAND, METAL, PILLAR, CRATE, BARREL }

## Terrain sur lequel on peut marcher (les autres sont des obstacles posés sur du sol).
const WALKABLE: Array[int] = [Tile.DIRT, Tile.SAND, Tile.METAL]

const ENEMY_KINDS: Array[String] = ["melee", "charger", "shooter", "bomber", "boss"]
## Objets qui ne peuvent exister qu'une fois sur la carte.
const UNIQUE_THINGS: Array[String] = ["start"]

## Taille d'une case en mètres.
@export var cell_size: float = 2.0:
	set(v):
		cell_size = maxf(v, 0.5)
		notify()

@export var tiles: Dictionary[Vector2i, int] = {}
## Valeurs : "start", "chest", "reward", "post", "pedestal", "door", "gate",
## ou un type d'ennemi (voir ENEMY_KINDS).
@export var things: Dictionary[Vector2i, String] = {}
## Vague (0 = première) de chaque ennemi posé dans une zone.
@export var waves: Dictionary[Vector2i, int] = {}
## Objet d'un coffre ou d'un piédestal. Absent = petite clé (coffre) ou prisme (piédestal).
@export var items: Dictionary[Vector2i, ItemData] = {}
@export var zone_cells: Dictionary[Vector2i, int] = {}
## zones[i] décrit la zone numéro i + 1.
@export var zones: Array[LevelZone] = []


func notify() -> void:
	content_changed.emit()
	emit_changed()


# ---------------------------------------------------------------- LECTURE

func is_floor(c: Vector2i) -> bool:
	return tiles.has(c)


func is_walkable(c: Vector2i) -> bool:
	return int(tiles.get(c, Tile.NONE)) in WALKABLE


func is_wall(c: Vector2i) -> bool:
	return not tiles.has(c)


func zone_of(c: Vector2i) -> int:
	return int(zone_cells.get(c, 0))


func zone(id: int) -> LevelZone:
	if id <= 0 or id > zones.size():
		return null
	return zones[id - 1]


func is_enemy(kind: String) -> bool:
	return kind in ENEMY_KINDS


func find_thing(kind: String) -> Variant:
	for c: Vector2i in things:
		if things[c] == kind:
			return c
	return null


## Centre d'une case, dans le repère du Level (y = 0, au ras du sol).
func cell_center(c: Vector2i) -> Vector3:
	return Vector3((c.x + 0.5) * cell_size, 0.0, (c.y + 0.5) * cell_size)


func world_to_cell(local: Vector3) -> Vector2i:
	return Vector2i(floori(local.x / cell_size), floori(local.z / cell_size))


## Rectangle (en cases) qui contient tout le terrain. Vide si aucune case.
func used_rect() -> Rect2i:
	if tiles.is_empty():
		return Rect2i()
	var mn := Vector2i(1 << 30, 1 << 30)
	var mx := Vector2i(-(1 << 30), -(1 << 30))
	for c: Vector2i in tiles:
		mn = Vector2i(mini(mn.x, c.x), mini(mn.y, c.y))
		mx = Vector2i(maxi(mx.x, c.x), maxi(mx.y, c.y))
	return Rect2i(mn, mx - mn + Vector2i.ONE)


## Toutes les cases vides qui touchent du terrain (8 voisins) : les murs.
func wall_cells() -> Dictionary:
	var out: Dictionary = {}
	for c: Vector2i in tiles:
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				var n := c + Vector2i(dx, dy)
				if not tiles.has(n):
					out[n] = true
	return out


## Nombre de vagues de la zone (0 si aucun ennemi dedans).
func wave_count(zone_id: int) -> int:
	var n: int = 0
	for c: Vector2i in things:
		if is_enemy(things[c]) and zone_of(c) == zone_id:
			n = maxi(n, int(waves.get(c, 0)) + 1)
	return n


# ---------------------------------------------------------------- ÉTAT (annuler / refaire)

## Copie complète des couches, pour l'annulation dans l'éditeur.
func get_state() -> Dictionary:
	var z: Array[LevelZone] = []
	for zz in zones:
		z.append(zz)
	return {
		"tiles": tiles.duplicate(),
		"things": things.duplicate(),
		"waves": waves.duplicate(),
		"items": items.duplicate(),
		"zone_cells": zone_cells.duplicate(),
		"zones": z,
	}


func set_state(s: Dictionary) -> void:
	tiles.assign(s["tiles"] as Dictionary)
	things.assign(s["things"] as Dictionary)
	waves.assign(s["waves"] as Dictionary)
	items.assign(s["items"] as Dictionary)
	zone_cells.assign(s["zone_cells"] as Dictionary)
	var z: Array[LevelZone] = []
	for zz in s["zones"]:
		z.append(zz)
	zones = z
	notify()


# ---------------------------------------------------------------- ÉCRITURE

## Pose du terrain. Effacer (NONE) retire aussi l'objet et la zone de la case.
func set_tile(c: Vector2i, t: int) -> void:
	if t == Tile.NONE:
		tiles.erase(c)
		clear_thing(c)
		zone_cells.erase(c)
		return
	tiles[c] = t
	# Un obstacle ne porte pas d'objet
	if not (t in WALKABLE):
		clear_thing(c)


func set_thing(c: Vector2i, kind: String, wave: int = 0, item: ItemData = null) -> void:
	if kind in UNIQUE_THINGS:
		var old: Variant = find_thing(kind)
		if old != null:
			clear_thing(old)
	if not is_walkable(c):
		tiles[c] = Tile.DIRT   # poser un objet dans le vide crée le sol dessous
	clear_thing(c)
	things[c] = kind
	if is_enemy(kind):
		waves[c] = maxi(wave, 0)
	if item != null and kind in ["chest", "reward", "pedestal"]:
		items[c] = item


func clear_thing(c: Vector2i) -> void:
	things.erase(c)
	waves.erase(c)
	items.erase(c)


func set_zone(c: Vector2i, id: int) -> void:
	if id <= 0:
		zone_cells.erase(c)
	elif tiles.has(c):
		zone_cells[c] = id


func add_zone() -> int:
	var z := LevelZone.new()
	var n: int = zones.size()
	z.title = "Zone %d" % (n + 1)
	z.color = Color.from_hsv(fmod(0.02 + n * 0.17, 1.0), 0.7, 0.95)
	var arr: Array[LevelZone] = zones.duplicate()
	arr.append(z)
	zones = arr
	return zones.size()


## Retire la zone id : ses cases n'ont plus de zone, les numéros suivants
## sont décalés pour rester contigus.
func remove_zone(id: int) -> void:
	if id <= 0 or id > zones.size():
		return
	var arr: Array[LevelZone] = zones.duplicate()
	arr.remove_at(id - 1)
	zones = arr
	var cells: Dictionary[Vector2i, int] = {}
	for c: Vector2i in zone_cells:
		var z: int = zone_cells[c]
		if z == id:
			continue
		cells[c] = z - 1 if z > id else z
	zone_cells = cells

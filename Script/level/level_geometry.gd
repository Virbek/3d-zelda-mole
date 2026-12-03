@tool
extends RefCounted
class_name LevelGeometry

## Construit le décor d'un Level à partir de sa LevelData : sol, murs
## automatiques, obstacles et lampes. Pas de logique de jeu ici.
##
## Murs : toute case vide qui touche du terrain. Vu par la caméra (placée
## au sud, +Z), un mur qui a du sol juste au nord cacherait ce sol : il est
## donc dessiné en muret (ledge_height), sa collision garde toute la hauteur.
## Les autres montent à tall_wall_height.
##
## preview = vrai dans l'éditeur : murs fusionnés en un seul maillage, pas de
## collisions ni de lumières, pour reconstruire vite à chaque coup de pinceau.

const FLOOR_COLORS := {
	LevelData.Tile.DIRT: Color("#7a5c3c"),
	LevelData.Tile.SAND: Color("#9c8566"),
	LevelData.Tile.METAL: Color("#5b5a55"),
}
const LAMP_COLOR := Color(1.0, 0.63, 0.29)
const Z_LIFT := 0.02

var data: LevelData
var root: Node3D
var preview: bool = false

var wall_height: float = 4.0         ## hauteur des collisions
var tall_wall_height: float = 5.0    ## hauteur visible des murs du fond et des côtés
var ledge_height: float = 0.8        ## hauteur visible d'un mur au sud du sol
## Un mur est un muret s'il y a du terrain à moins de ce nombre de cases au nord.
var ledge_reach: int = 2
var wall_color := Color("#4a3628")
var pillar_color := Color("#6e3a1e")
var with_lamps: bool = true
var lamp_spacing: float = 9.0
var lamp_shadows: bool = true

## Lampes posées : positions (repère du Level), pour que le décor les évite.
var lamp_cells: Array[Vector2i] = []


func build() -> void:
	if data == null or data.tiles.is_empty():
		return
	_build_floor()
	_build_walls()
	_build_obstacles()
	if with_lamps and not preview:
		_build_lamps()


# ---------------------------------------------------------------- SOL

## Un seul maillage pour tout le sol (couleur par sommet : chaque case a une
## nuance légèrement différente), et des boîtes de collision fusionnées.
func _build_floor() -> void:
	var cs: float = data.cell_size
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_normal(Vector3.UP)
	for c: Vector2i in data.tiles:
		var t: int = data.tiles[c]
		var base: Color = FLOOR_COLORS.get(t, FLOOR_COLORS[LevelData.Tile.DIRT])
		var h: int = hash(c)
		var k: float = float(h % 1000) / 1000.0
		var col: Color = base.darkened(k * 0.08) if (h >> 10) % 2 == 0 else base.lightened(k * 0.05)
		if t == LevelData.Tile.METAL and (c.x + c.y) % 2 == 0:
			col = col.darkened(0.08)   # plaques en damier
		st.set_color(col)
		var x0: float = c.x * cs
		var z0: float = c.y * cs
		var a := Vector3(x0, 0.0, z0)
		var b := Vector3(x0 + cs, 0.0, z0)
		var d := Vector3(x0, 0.0, z0 + cs)
		var e := Vector3(x0 + cs, 0.0, z0 + cs)
		st.set_uv(Vector2(a.x, a.z)); st.add_vertex(a)
		st.set_uv(Vector2(b.x, b.z)); st.add_vertex(b)
		st.set_uv(Vector2(e.x, e.z)); st.add_vertex(e)
		st.set_uv(Vector2(a.x, a.z)); st.add_vertex(a)
		st.set_uv(Vector2(e.x, e.z)); st.add_vertex(e)
		st.set_uv(Vector2(d.x, d.z)); st.add_vertex(d)
	var mesh := MeshInstance3D.new()
	mesh.name = "Floor"
	mesh.mesh = st.commit()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.albedo_color = Color.WHITE
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mesh.material_override = mat
	root.add_child(mesh)

	if preview:
		return
	var body := StaticBody3D.new()
	body.name = "FloorCollision"
	root.add_child(body)
	for r: Rect2i in merge_rects(data.tiles):
		var col := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = Vector3(r.size.x * cs, 1.0, r.size.y * cs)
		col.shape = shape
		col.position = Vector3((r.position.x + r.size.x * 0.5) * cs, -0.5, (r.position.y + r.size.y * 0.5) * cs)
		body.add_child(col)


# ---------------------------------------------------------------- MURS

func is_ledge(c: Vector2i) -> bool:
	for i in range(1, ledge_reach + 1):
		if data.tiles.has(c - Vector2i(0, i)):
			return true
	return false


func _build_walls() -> void:
	var cs: float = data.cell_size
	var walls: Dictionary = data.wall_cells()
	if preview:
		# Un seul maillage : murs et arêtes du dessus
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var cap_st := SurfaceTool.new()
		cap_st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for c: Vector2i in walls:
			var h: float = ledge_height if is_ledge(c) else tall_wall_height
			var center: Vector3 = data.cell_center(c) + Vector3.UP * h * 0.5
			st.append_from(ToonBuilder.box(Vector3(cs, h, cs)), 0, Transform3D(Basis(), center))
			cap_st.append_from(ToonBuilder.box(Vector3(cs + 0.04, 0.12, cs + 0.04)), 0, Transform3D(Basis(), data.cell_center(c) + Vector3.UP * (h - 0.06 + Z_LIFT)))
		_add_mesh("Walls", st.commit(), wall_color)
		_add_mesh("WallCaps", cap_st.commit(), wall_color.darkened(0.35))
		return

	# En jeu : un tronçon par case, avec sa collision. La caméra estompe
	# le tronçon qui cache le joueur (métadonnée « visual » sur la collision).
	var holder := Node3D.new()
	holder.name = "Walls"
	root.add_child(holder)
	var meshes: Dictionary = {}   # hauteur → BoxMesh partagé
	for c: Vector2i in walls:
		var h: float = ledge_height if is_ledge(c) else tall_wall_height
		if not meshes.has(h):
			meshes[h] = ToonBuilder.box(Vector3(cs, h, cs))
		var vis := MeshInstance3D.new()
		vis.mesh = meshes[h]
		vis.position = data.cell_center(c) + Vector3.UP * h * 0.5
		var m := StandardMaterial3D.new()
		m.albedo_color = wall_color.darkened(float(hash(c) % 100) / 100.0 * 0.06)
		vis.material_override = m
		holder.add_child(vis)
		var cap := MeshInstance3D.new()
		cap.mesh = ToonBuilder.box(Vector3(cs + 0.04, 0.12, cs + 0.04))
		cap.position = Vector3(0.0, h * 0.5 - 0.06 + Z_LIFT, 0.0)
		var cm := StandardMaterial3D.new()
		cm.albedo_color = wall_color.darkened(0.35)
		cap.material_override = cm
		cap.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		vis.add_child(cap)

		var body := StaticBody3D.new()
		body.position = data.cell_center(c) + Vector3.UP * wall_height * 0.5
		body.set_meta("visual", vis)
		vis.set_meta("body", body)
		var col := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = Vector3(cs, wall_height, cs)
		col.shape = shape
		body.add_child(col)
		holder.add_child(body)


func _add_mesh(n: String, mesh: Mesh, color: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = n
	mi.mesh = mesh
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	mi.material_override = m
	root.add_child(mi)
	return mi


# ---------------------------------------------------------------- OBSTACLES

func _build_obstacles() -> void:
	var holder := Node3D.new()
	holder.name = "Obstacles"
	root.add_child(holder)
	for c: Vector2i in data.tiles:
		match int(data.tiles[c]):
			LevelData.Tile.PILLAR:
				_pillar(holder, c)
			LevelData.Tile.CRATE:
				_crate(holder, c)
			LevelData.Tile.BARREL:
				_barrels(holder, c)


## Corps + collision : la caméra estompe le visuel s'il cache le joueur.
func _solid(holder: Node3D, c: Vector2i, size: Vector3, color: Color) -> MeshInstance3D:
	var vis := MeshInstance3D.new()
	vis.mesh = ToonBuilder.box(size)
	vis.position = data.cell_center(c) + Vector3.UP * size.y * 0.5
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	vis.material_override = m
	holder.add_child(vis)
	if not preview:
		var body := StaticBody3D.new()
		body.position = vis.position
		body.set_meta("visual", vis)
		var col := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = size
		col.shape = shape
		body.add_child(col)
		holder.add_child(body)
	return vis


## Colonne de soutènement : socle de roche, fût rouillé, bandes d'acier et de danger.
func _pillar(holder: Node3D, c: Vector2i) -> void:
	var s: float = data.cell_size * 0.6
	var h: float = wall_height
	var p := _solid(holder, c, Vector3(s, h, s), pillar_color)
	var parts: Array = [
		[1.18, 0.45, 0.225, wall_color.darkened(0.2)],
		[1.06, 0.12, 1.0, ToonBuilder.STEEL_DARK],
		[1.07, 0.2, 1.45, ToonBuilder.HAZARD],
		[1.06, 0.12, 2.6, ToonBuilder.STEEL_DARK],
		[1.14, 0.25, h - 0.125 + Z_LIFT, pillar_color.darkened(0.4)],
	]
	for part in parts:
		var m := MeshInstance3D.new()
		m.mesh = ToonBuilder.box(Vector3(s * part[0], part[1], s * part[0]))
		m.position = Vector3(0.0, -h * 0.5 + float(part[2]), 0.0)
		var mat := StandardMaterial3D.new()
		mat.albedo_color = part[3]
		m.material_override = mat
		p.add_child(m)


## Caisse de chantier : tôle rouillée cerclée d'acier.
func _crate(holder: Node3D, c: Vector2i) -> void:
	var s: float = data.cell_size * 0.8
	var h: float = 1.1
	var p := _solid(holder, c, Vector3(s, h, s), ToonBuilder.RUST_DARK)
	p.rotation.y = float(hash(c) % 7 - 3) * 0.05
	for y in [-h * 0.5 + 0.08, h * 0.5 - 0.08]:
		var band := MeshInstance3D.new()
		band.mesh = ToonBuilder.box(Vector3(s + 0.04, 0.1, s + 0.04))
		band.position.y = y
		var m := StandardMaterial3D.new()
		m.albedo_color = ToonBuilder.STEEL_DARK
		band.material_override = m
		p.add_child(band)


## Deux ou trois bidons serrés au milieu de la case.
func _barrels(holder: Node3D, c: Vector2i) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(c) + 77
	var colors: Array[Color] = [ToonBuilder.RUST, ToonBuilder.RUST_DARK, Color("#5d5f3a")]
	var n: int = rng.randi_range(2, 3)
	var offsets: Array[Vector3] = [Vector3(-0.38, 0, -0.3), Vector3(0.4, 0, -0.2), Vector3(0.0, 0, 0.4)]
	for i in n:
		var p: Vector3 = data.cell_center(c) + offsets[i]
		var col_c: Color = colors[rng.randi_range(0, colors.size() - 1)]
		var holder_node: Node3D = holder
		if not preview:
			var body := StaticBody3D.new()
			body.position = p
			var col := CollisionShape3D.new()
			var shape := CylinderShape3D.new()
			shape.radius = 0.36
			shape.height = 0.9
			col.shape = shape
			col.position.y = 0.45
			body.add_child(col)
			holder.add_child(body)
			holder_node = body
			p = Vector3.ZERO
		for part in [[0.36, 0.9, 0.45, col_c], [0.37, 0.08, 0.62, ToonBuilder.HAZARD], [0.37, 0.05, 0.25, ToonBuilder.STEEL_DARK]]:
			var m := MeshInstance3D.new()
			m.mesh = ToonBuilder.cylinder(part[0], part[1])
			m.position = p + Vector3.UP * float(part[2])
			m.material_override = ToonBuilder.toon_material(part[3], 0.01 if part[1] > 0.5 else 0.0, false, true)
			holder_node.add_child(m)


# ---------------------------------------------------------------- LAMPES

## Lampes accrochées aux grands murs qui donnent sur du sol, espacées
## d'au moins lamp_spacing. Les murets (côté caméra) n'en portent pas.
func _build_lamps() -> void:
	var cs: float = data.cell_size
	var holder := Node3D.new()
	holder.name = "Lamps"
	root.add_child(holder)
	var placed: Array[Vector3] = []
	# Ordre stable : la même carte donne toujours les mêmes lampes
	var walls: Array = data.wall_cells().keys()
	walls.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.y < b.y or (a.y == b.y and a.x < b.x))
	for c: Vector2i in walls:
		if is_ledge(c):
			continue
		# Côté où le mur donne sur du sol praticable : sud d'abord, puis côtés
		for dir: Vector2i in [Vector2i(0, 1), Vector2i(1, 0), Vector2i(-1, 0)]:
			if not data.is_walkable(c + dir):
				continue
			var facing := Vector3(dir.x, 0.0, dir.y)
			var pos: Vector3 = data.cell_center(c) + facing * (cs * 0.5 + 0.12) + Vector3.UP * wall_height * 0.7
			var ok: bool = true
			for p in placed:
				if p.distance_to(pos) < lamp_spacing:
					ok = false
					break
			if ok:
				placed.append(pos)
				_add_lamp(holder, pos, facing)
				lamp_cells.append(c + dir)
			break


func _add_lamp(holder: Node3D, pos: Vector3, facing: Vector3) -> void:
	var lamp := Node3D.new()
	lamp.position = pos
	holder.add_child(lamp)
	lamp.basis = Basis.looking_at(facing, Vector3.UP)

	var bracket := MeshInstance3D.new()
	bracket.mesh = ToonBuilder.box(Vector3(0.22, 0.3, 0.16))
	bracket.position = Vector3(0.0, 0.0, -0.08)
	var steel := StandardMaterial3D.new()
	steel.albedo_color = ToonBuilder.STEEL_DARK
	bracket.material_override = steel
	lamp.add_child(bracket)

	var bulb := MeshInstance3D.new()
	bulb.mesh = ToonBuilder.box(Vector3(0.16, 0.18, 0.12))
	bulb.position = Vector3(0.0, -0.02, -0.2)
	bulb.material_override = ToonBuilder.glow_material(LAMP_COLOR)
	bulb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	lamp.add_child(bulb)

	var light := OmniLight3D.new()
	light.light_color = LAMP_COLOR
	light.light_energy = 1.3
	light.omni_range = 10.0
	light.omni_attenuation = 1.0
	light.light_volumetric_fog_energy = 0.8
	light.shadow_enabled = lamp_shadows
	light.shadow_blur = 1.5
	light.shadow_bias = 0.08
	# Carte continue : beaucoup de lampes. Celles loin de la caméra s'éteignent.
	light.distance_fade_enabled = true
	light.distance_fade_begin = 28.0
	light.distance_fade_shadow = 20.0
	light.distance_fade_length = 6.0
	light.position = Vector3(0.0, 0.2, -1.3)
	lamp.add_child(light)


# ---------------------------------------------------------------- OUTILS

## Découpe un ensemble de cases en rectangles (fusion gloutonne) : beaucoup
## moins de formes de collision qu'une boîte par case.
static func merge_rects(cells: Dictionary) -> Array[Rect2i]:
	var left: Dictionary = {}
	for c in cells:
		left[c] = true
	var keys: Array = left.keys()
	keys.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.y < b.y or (a.y == b.y and a.x < b.x))
	var out: Array[Rect2i] = []
	for c: Vector2i in keys:
		if not left.has(c):
			continue
		var w: int = 1
		while left.has(c + Vector2i(w, 0)):
			w += 1
		var h: int = 1
		var grow: bool = true
		while grow:
			for x in w:
				if not left.has(c + Vector2i(x, h)):
					grow = false
					break
			if grow:
				h += 1
		for y in h:
			for x in w:
				left.erase(c + Vector2i(x, y))
		out.append(Rect2i(c, Vector2i(w, h)))
	return out

extends Node3D
class_name MachineDebris

## Mort d'une machine : elle ne s'aplatit plus, elle ÉCLATE. Plaques de
## tôle, engrenages et boulons sautent dans le sens du coup, rebondissent
## sur le sol et s'éteignent ; une bouffée de vapeur blanche puis de la
## fumée sombre montent ; une lueur orange brève éclaire le sol.
##
## Tout est simulé ici (trajectoire, rebonds, rotation) plutôt qu'avec des
## corps physiques : une vingtaine de pièces par mort, aucun coût pour le
## moteur physique, et le nœud se libère seul.
##
## Usage : MachineDebris.burst(get_parent(), global_position, direction)

const GRAVITY := 18.0
const BOUNCE := 0.35          ## vitesse gardée à chaque rebond (verticale)
const FRICTION := 0.55        ## vitesse horizontale gardée à chaque rebond
const LIFE := 1.6             ## secondes avant que les pièces disparaissent
const SHRINK := 0.35          ## durée du rétrécissement final

const PLATE_COLORS: Array[Color] = [
	ToonBuilder.RUST, ToonBuilder.RUST_DARK, ToonBuilder.STEEL,
	ToonBuilder.STEEL_DARK, ToonBuilder.HAZARD,
]
const SMOKE := Color(0.16, 0.13, 0.11)
const STEAM := Color(0.95, 0.93, 0.88)
const GLOW := Color(1.0, 0.55, 0.2)

var _ground_y: float = 0.0
var _t: float = 0.0
var _parts: Array[Dictionary] = []   ## { node, vel, spin, scale }


## Fait éclater une machine en pos. dir : sens du coup qui l'a tuée (les
## pièces partent surtout par là). size : 1 = taille d'un ennemi ordinaire.
static func burst(parent: Node, pos: Vector3, dir: Vector3, size: float = 1.0) -> MachineDebris:
	var fx := MachineDebris.new()
	fx.name = "MachineDebris"
	parent.add_child(fx)
	fx.global_position = pos
	fx._build(dir, size)
	return fx


func _build(dir: Vector3, size: float) -> void:
	_ground_y = global_position.y
	dir.y = 0.0
	dir = dir.normalized() if dir.length() > 0.01 else Vector3.ZERO

	# Plaques de tôle : les gros morceaux
	for i in 9:
		var c: Color = PLATE_COLORS[i % PLATE_COLORS.size()]
		var s := Vector3(randf_range(0.14, 0.3), randf_range(0.04, 0.09), randf_range(0.12, 0.24)) * size
		_spawn_part(ToonBuilder.box(s), ToonBuilder.toon_material(c, 0.012, true), dir, size, 1.0)
	# Engrenages / tuyaux : cylindres trapus
	for i in 4:
		var r: float = randf_range(0.07, 0.12) * size
		var m := ToonBuilder.cylinder(r, r * 0.6, 8)
		_spawn_part(m, ToonBuilder.toon_material(ToonBuilder.STEEL_DARK, 0.012, true), dir, size, 1.1)
	# Boulons : petits, clairs, ils volent plus loin
	for i in 7:
		var m := ToonBuilder.cylinder(0.035 * size, 0.07 * size, 6)
		_spawn_part(m, ToonBuilder.toon_material(ToonBuilder.STEEL_LIGHT, 0.0), dir, size, 1.5)

	_puff(STEAM, 0.55 * size, 0.8, 0.25, 0.9, Vector3.UP * 0.5)
	for i in 4:
		var off := Vector3(randf_range(-0.4, 0.4), randf_range(0.2, 0.6), randf_range(-0.4, 0.4)) * size
		_puff(SMOKE, randf_range(0.35, 0.55) * size, 1.6, randf_range(0.6, 1.0), 0.75, off)
	_glow(size)


func _spawn_part(mesh: Mesh, mat: Material, dir: Vector3, size: float, speed_k: float) -> void:
	var n := MeshInstance3D.new()
	n.mesh = mesh
	n.material_override = mat
	add_child(n)
	n.position = Vector3(randf_range(-0.25, 0.25), randf_range(0.3, 0.8), randf_range(-0.25, 0.25)) * size
	n.rotation = Vector3(randf() * TAU, randf() * TAU, randf() * TAU)
	# Éventail autour du sens du coup, et une bonne part qui monte
	var side := Vector3(randf_range(-1.0, 1.0), 0.0, randf_range(-1.0, 1.0))
	var flat: Vector3 = (dir * 1.4 + side).normalized() if dir != Vector3.ZERO else side.normalized()
	var vel: Vector3 = flat * randf_range(2.0, 4.5) * speed_k + Vector3.UP * randf_range(3.5, 6.5) * speed_k
	var spin := Vector3(randf_range(-14, 14), randf_range(-14, 14), randf_range(-14, 14))
	_parts.append({"node": n, "vel": vel, "spin": spin, "scale": n.scale})


## Nuage qui gonfle, monte et s'efface (vapeur ou fumée).
func _puff(color: Color, radius: float, rise: float, time: float, alpha: float, offset: Vector3) -> void:
	var p := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 1.0
	sphere.height = 2.0
	sphere.radial_segments = 10
	sphere.rings = 5
	p.mesh = sphere
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(color, alpha)
	p.material_override = m
	add_child(p)
	p.position = offset
	p.scale = Vector3.ONE * radius * 0.3
	var t := p.create_tween().set_parallel(true)
	t.tween_property(p, "scale", Vector3.ONE * radius, time).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	t.tween_property(p, "position", offset + Vector3.UP * rise, time).set_ease(Tween.EASE_OUT)
	t.tween_property(m, "albedo_color:a", 0.0, time).set_ease(Tween.EASE_IN)
	t.chain().tween_callback(p.queue_free)


## Lueur orange de l'éclatement, qui s'éteint vite.
func _glow(size: float) -> void:
	var l := OmniLight3D.new()
	l.light_color = GLOW
	l.light_energy = 3.0
	l.omni_range = 4.0 * size
	l.shadow_enabled = false
	add_child(l)
	l.position = Vector3.UP * 0.6
	var t := l.create_tween()
	t.tween_property(l, "light_energy", 0.0, 0.25).set_ease(Tween.EASE_OUT)
	t.tween_callback(l.queue_free)


func _physics_process(delta: float) -> void:
	_t += delta
	var floor_y: float = 0.03   # en local : le sol est à l'origine
	for p in _parts:
		var n: MeshInstance3D = p["node"]
		var vel: Vector3 = p["vel"]
		vel.y -= GRAVITY * delta
		n.position += vel * delta
		if n.position.y < floor_y and vel.y < 0.0:
			n.position.y = floor_y
			vel.y = -vel.y * BOUNCE
			vel.x *= FRICTION
			vel.z *= FRICTION
			p["spin"] = (p["spin"] as Vector3) * 0.5
			if absf(vel.y) < 0.6:
				vel.y = 0.0
		n.rotation += (p["spin"] as Vector3) * delta
		p["vel"] = vel
		# Les pièces rétrécissent à la fin, puis tout disparaît
		if _t > LIFE:
			var k: float = clampf(1.0 - (_t - LIFE) / SHRINK, 0.0, 1.0)
			n.scale = (p["scale"] as Vector3) * k
	if _t > LIFE + SHRINK:
		queue_free()

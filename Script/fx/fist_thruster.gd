extends Node3D
class_name FistThruster

## Mini-propulseurs à l'arrière d'un gantelet : deux petites tuyères d'acier
## qui crachent une flamme orange. Ils n'apparaissent que sur le poing qui
## frappe (coup du combo, frappe à deux mains, poing chargé lancé) et
## disparaissent dès que le coup est fini. Plus le poing file vite, plus la
## flamme s'allonge, blanchit au cœur et crache des étincelles.
##
## Enfant du gantelet : l'avant du poing est -Z, la flamme part vers +Z.
## Lit l'état du coup en cours sur le rig (_atk_kind, _punching).

## Vitesse du poing (m/s) pour une flamme à fond.
@export var full_speed: float = 9.0
## Flamme minimale pendant un coup (même à l'armé, quand le poing recule).
@export var strike_min: float = 0.35
@export var appear_time: float = 0.06       ## apparition / disparition des tuyères
@export var idle_length: float = 0.07
@export var boost_length: float = 0.5
@export var nozzle_offset: float = 0.09    ## écart latéral de chaque tuyère
@export var back_offset: float = 0.17      ## distance au centre du poing, vers l'arrière

const FLAME_OUT := Color(1.0, 0.42, 0.1)
const FLAME_IN := Color(1.0, 0.9, 0.6)

var _flames: Array[Node3D] = []     ## pivot de chaque flamme (échelle Z = longueur)
var _cores: Array[Node3D] = []
var _light: OmniLight3D
var _sparks: GPUParticles3D
var _prev := Vector3.ZERO
var _k: float = 0.0                 ## intensité lissée, 0..1
var _t: float = 0.0
var _show: float = 0.0              ## 0 = caché, 1 = sorti
var _rig: Node = null
var _side: float = 1.0


func _ready() -> void:
	var steel := ToonBuilder.toon_material(ToonBuilder.STEEL_DARK, 0.006)
	var rim := ToonBuilder.toon_material(ToonBuilder.RUST_DARK, 0.0)
	var outer := _flame_material(FLAME_OUT, 0.85)
	var inner := _flame_material(FLAME_IN, 1.0)
	for sx: float in [-1.0, 1.0]:
		var base := Vector3(sx * nozzle_offset, 0.02, back_offset)
		# Tuyère : petit cylindre couché dans l'axe du poing
		var nozzle := MeshInstance3D.new()
		nozzle.mesh = ToonBuilder.cylinder(0.045, 0.1, 8)
		nozzle.material_override = steel
		nozzle.rotation.x = PI * 0.5
		nozzle.position = base
		add_child(nozzle)
		var lip := MeshInstance3D.new()
		lip.mesh = ToonBuilder.cylinder(0.055, 0.025, 8)
		lip.material_override = rim
		lip.rotation.x = PI * 0.5
		lip.position = base + Vector3(0.0, 0.0, 0.05)
		add_child(lip)

		# Flamme : un cône extérieur orange, un cœur plus court et clair.
		# Le pivot est à la sortie de la tuyère ; son échelle Z fait la longueur.
		var pivot := Node3D.new()
		pivot.position = base + Vector3(0.0, 0.0, 0.06)
		add_child(pivot)
		pivot.add_child(_cone(0.045, outer))
		var core_pivot := Node3D.new()
		pivot.add_child(core_pivot)
		core_pivot.add_child(_cone(0.025, inner))
		_flames.append(pivot)
		_cores.append(core_pivot)

	_light = OmniLight3D.new()
	_light.light_color = FLAME_OUT
	_light.omni_range = 2.2
	_light.light_energy = 0.0
	_light.shadow_enabled = false
	_light.position = Vector3(0.0, 0.05, back_offset + 0.25)
	add_child(_light)

	_sparks = _build_sparks()
	_sparks.position = Vector3(0.0, 0.02, back_offset + 0.08)
	add_child(_sparks)
	_prev = global_position
	var g: Node = get_parent()
	if g != null and "side" in g:
		_side = float(g.get("side"))
	# Le rig est un ancêtre (gantelet → main → rig)
	var n: Node = g
	while n != null and not n.has_method("play_attack"):
		n = n.get_parent()
	_rig = n
	visible = false
	scale = Vector3.ONE * 0.01


## Vrai si ce poing est en train de frapper.
func _striking() -> bool:
	if _rig == null or not is_instance_valid(_rig):
		return false
	var kind: int = int(_rig.get("_atk_kind"))
	if kind == 3:
		return true                      # frappe à deux mains
	if kind == 1 and _side > 0.0:
		return true                      # coup du poing droit
	if kind == 2 and _side < 0.0:
		return true                      # coup du poing gauche
	return bool(_rig.get("_punching")) and _side > 0.0   # poing chargé lancé


## Cône de longueur 1 qui part de l'origine vers +Z (mis à l'échelle ensuite).
func _cone(radius: float, mat: Material) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = radius
	c.bottom_radius = 0.0
	c.height = 1.0
	c.radial_segments = 8
	c.rings = 1
	m.mesh = c
	m.material_override = mat
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Le cylindre est vertical, base large en haut : on le couche vers +Z
	m.rotation.x = -PI * 0.5
	m.position = Vector3(0.0, 0.0, 0.5)
	return m


func _flame_material(c: Color, alpha: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.albedo_color = Color(c * 1.6, alpha)   # au-dessus de 1 : le glow de l'ambiance la fait rayonner
	return m


func _build_sparks() -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = 24
	p.lifetime = 0.35
	p.local_coords = false
	p.emitting = false
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0.0, 0.0, 1.0)
	pm.spread = 25.0
	pm.initial_velocity_min = 1.5
	pm.initial_velocity_max = 3.5
	pm.gravity = Vector3(0.0, -6.0, 0.0)
	pm.scale_min = 0.6
	pm.scale_max = 1.2
	var fade := Gradient.new()
	fade.set_color(0, Color(1.0, 0.9, 0.5, 1.0))
	fade.set_color(1, Color(1.0, 0.3, 0.05, 0.0))
	var ramp := GradientTexture1D.new()
	ramp.gradient = fade
	pm.color_ramp = ramp
	p.process_material = pm
	var quad := QuadMesh.new()
	quad.size = Vector2(0.035, 0.035)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.vertex_color_use_as_albedo = true
	quad.material = mat
	p.draw_pass_1 = quad
	return p


func _process(delta: float) -> void:
	if delta <= 0.0:
		return
	_t += delta
	var now: Vector3 = global_position
	var speed: float = (now - _prev).length() / delta
	_prev = now
	# Un saut (téléport, recalage du rig) n'est pas une vitesse
	if speed > 60.0:
		speed = 0.0
	var striking: bool = _striking()
	# Les tuyères sortent d'un coup et rentrent aussi vite
	_show = move_toward(_show, 1.0 if striking else 0.0, delta / maxf(appear_time, 0.01))
	visible = _show > 0.001
	scale = Vector3.ONE * maxf(_show, 0.01)
	if not visible:
		_k = 0.0
		_sparks.emitting = false
		_light.light_energy = 0.0
		return
	var target: float = clampf(speed / maxf(full_speed, 0.01), 0.0, 1.0)
	if striking:
		target = maxf(target, strike_min)
	else:
		target = 0.0
	# Monte vite (le coup part), redescend plus doucement (la flamme s'éteint)
	var rate: float = 18.0 if target > _k else 5.0
	_k = lerpf(_k, target, 1.0 - exp(-rate * delta))

	for i in _flames.size():
		var flicker: float = 0.8 + 0.2 * sin(_t * 47.0 + i * 2.1) + 0.12 * sin(_t * 83.0 + i)
		var length: float = lerpf(idle_length, boost_length, _k) * flicker
		var width: float = lerpf(0.8, 1.25, _k)
		_flames[i].scale = Vector3(width, width, length)
		# Le cœur blanc n'apparaît qu'avec la poussée
		var cs: float = clampf(_k * 1.4, 0.05, 1.0)
		_cores[i].scale = Vector3(cs, cs, 0.65)
		_cores[i].visible = _k > 0.12
	_light.light_energy = lerpf(0.15, 1.4, _k) * (0.85 + 0.15 * sin(_t * 61.0)) * _show
	_sparks.emitting = _k > 0.45

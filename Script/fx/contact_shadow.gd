extends MeshInstance3D
class_name ContactShadow

## Ombre de contact : un disque sombre aux bords nets, posé au sol sous son
## parent. En vue plongeante, c'est elle qui dit où un personnage touche le
## sol, à quelle distance il est d'un autre, et à quelle hauteur il saute
## (l'ombre rétrécit et pâlit quand il s'élève).
##
## À ajouter comme enfant d'un Node3D (joueur, ennemi). Elle ne tourne pas
## avec lui (top_level) et cherche le sol par un rayon vers le bas.

@export var radius: float = 0.6
@export var opacity: float = 0.45
## Hauteur au-dessus du sol (en plus de la hauteur de repos) à laquelle
## l'ombre a disparu.
@export var fade_height: float = 4.0
## Calques qui comptent comme sol (le décor)
@export_flags_3d_physics var floor_mask: int = 1

var _target: Node3D = null
var _rest_height: float = -1.0   ## distance origine → sol quand le parent est posé
var _mat: StandardMaterial3D


func _ready() -> void:
	_target = get_parent() as Node3D
	top_level = true
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var plane := PlaneMesh.new()
	plane.size = Vector2.ONE * radius * 2.0
	mesh = plane

	# Disque plein avec un bord court : net, mais pas crénelé
	var grad := Gradient.new()
	grad.set_color(0, Color(0.0, 0.0, 0.0, 1.0))
	grad.set_color(1, Color(0.0, 0.0, 0.0, 0.0))
	grad.add_point(0.78, Color(0.0, 0.0, 0.0, 1.0))
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.0, 0.5)
	tex.width = 64
	tex.height = 64

	_mat = StandardMaterial3D.new()
	_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat.albedo_texture = tex
	# Brun très sombre plutôt que noir : reste dans la palette chaude
	_mat.albedo_color = Color(0.1, 0.06, 0.04, opacity)
	_mat.render_priority = -1   # sous les traces et effets au sol
	material_override = _mat
	visible = false


func _physics_process(_delta: float) -> void:
	if _target == null or not is_instance_valid(_target):
		visible = false
		return
	var from: Vector3 = _target.global_position + Vector3.UP * 0.2
	var q := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * (fade_height + 6.0), floor_mask)
	var body := _target as CollisionObject3D
	if body != null:
		q.exclude = [body.get_rid()]
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		visible = false
		return

	var ground: Vector3 = hit["position"]
	var dist: float = _target.global_position.y - ground.y
	# Hauteur de repos : mesurée quand le parent est posé au sol
	var cb := _target as CharacterBody3D
	if _rest_height < 0.0 or (cb != null and cb.is_on_floor()):
		_rest_height = dist
	var k: float = clampf(1.0 - maxf(dist - _rest_height, 0.0) / fade_height, 0.0, 1.0)

	global_position = ground + Vector3.UP * 0.025
	global_rotation = Vector3.ZERO
	scale = Vector3.ONE * lerpf(0.5, 1.0, k)
	_mat.albedo_color.a = opacity * k
	visible = k > 0.01

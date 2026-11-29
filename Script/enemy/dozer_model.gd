extends Node3D
class_name DozerModel

## Dozer : apparence de l'ennemi chargeur. Chenillard bas, yeux sur tiges,
## grosse lame bombée à l'avant qui pousse le boulet de sable.
##
## Modèle : nœud « Dozer » de machines.glb. Pivots : Blade, DzEyeStalk_L / _R.
##
## Origine au sol, avant en -Z. Même interface que l'ancien bousier :
##   - set_walk(speed, delta) : vibration du moteur, yeux qui ballottent
##   - set_push(k)            : 0 = repos, 1 = lame baissée, arrière levé
##   - set_shaping(t)         : lame qui tapote le boulet (façonnage) ;
##                              t < 0 rend la main à set_push
##   - set_tint(current, base), set_eyes_threat(k)

@export var outline_width: float = 0.012
@export var tint_strength: float = 0.7
@export var push_pitch_deg: float = 10.0   ## inclinaison du corps en poussée
@export var shaping_speed: float = 7.0

var _body_pivot: Node3D                 ## tout le corps : incliné par set_push
var _blade: Node3D
var _eyes: Array[Node3D] = []
var _eye_mat: StandardMaterial3D
var _tinted: Array = []
var _t: float = 0.0
var _push: float = 0.0
var _blade_rest := Vector3.ZERO


func _ready() -> void:
	# Charnière vers l'avant, au pied de la lame : l'arrière se lève en poussée
	_body_pivot = Node3D.new()
	_body_pivot.position = Vector3(0.0, 0.2, -0.5)
	add_child(_body_pivot)
	var built: Array = MachinePalette.build("Dozer", outline_width, _tinted)
	var part: Node3D = built[0]
	_eye_mat = built[1]
	part.position = -_body_pivot.position
	_body_pivot.add_child(part)
	_blade = part.find_child("Blade", true, false) as Node3D
	_blade_rest = _blade.position
	for s: String in ["L", "R"]:
		_eyes.append(part.find_child("DzEyeStalk_" + s, true, false) as Node3D)


func set_walk(speed: float, delta: float) -> void:
	_t += delta
	var k: float = clampf(speed / 3.0, 0.0, 1.0)
	# Moteur qui tremble au ralenti, chenilles qui cahotent en route
	_body_pivot.position.y = 0.2 + sin(_t * 40.0) * 0.004 + absf(sin(_t * 9.0)) * 0.015 * k
	for i in _eyes.size():
		var ph: float = _t * (5.0 + 5.0 * k) + float(i) * 2.1
		_eyes[i].rotation.x = sin(ph) * deg_to_rad(4.0 + 8.0 * k)
		_eyes[i].rotation.z = cos(ph * 0.8) * deg_to_rad(5.0)


func set_push(k: float) -> void:
	_push = clampf(k, 0.0, 1.0)
	_body_pivot.rotation.x = -deg_to_rad(push_pitch_deg) * _push
	# Lame baissée et rentrée contre le boulet
	_blade.rotation.x = deg_to_rad(8.0) * _push
	_blade.position = _blade_rest


func set_shaping(t: float) -> void:
	if t < 0.0:
		return
	# La lame tapote le boulet : petits coups secs vers le haut
	var ph: float = t * shaping_speed
	_blade.rotation.x = deg_to_rad(-6.0) * maxf(sin(ph), 0.0) + deg_to_rad(4.0)
	_blade.position.y = _blade_rest.y + absf(sin(ph)) * 0.03


func set_tint(current: Color, base: Color) -> void:
	MachinePalette.tint(_tinted, current, base, tint_strength)


func set_eyes_threat(k: float) -> void:
	if _eye_mat != null:
		_eye_mat.albedo_color = MachinePalette.eye_color(k)

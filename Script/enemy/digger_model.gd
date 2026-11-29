extends Node3D
class_name DiggerModel

## Digger : apparence de l'ennemi de mêlée. Chenillard rouillé, yeux sur
## tiges, et une longue queue articulée à l'arrière qui porte une grosse
## pioche. Au repos la pioche est dressée au-dessus du dos, pointe vers
## l'avant ; au télégraphe la queue s'arme vers l'arrière, puis s'abat et
## pique le joueur du bout de la pioche.
##
## Modèle : nœud « Digger » de machines.glb. Pivots : Arm (base de la queue),
## Forearm (milieu), Pick (poignet), DgEyeStalk_L / _R.
##
## Origine au sol, avant en -Z. L'ennemi pilote :
##   - set_pick(raise, strike) : raise 0..1 = armé en arrière (télégraphe),
##                               strike 0..1 = abattu, la pointe pique devant
##   - set_walk(speed, delta)  : yeux qui ballottent, queue qui oscille
##   - set_tint(current, base) : couleurs d'alerte sur la carcasse
##   - set_eyes_threat(k)      : yeux cyan → orange

@export var outline_width: float = 0.012
@export var tint_strength: float = 0.7

## Poses (rotation.x en degrés) de Arm, Forearm, Pick. La pioche est tournée
## au poignet pour que sa POINTE vise vers l'avant : au repos elle pointe sur
## le joueur comme un dard, armée elle se dresse, et à la frappe c'est le bout
## qui pique, à hauteur de torse. Le poignet tourne toujours dans le même sens
## (100 → 150 → 200) : la pointe mène le geste sur toute la trajectoire.
## Calé dans Blender (STRIKE_* et REST_PICK_DEG de machines.py).
const REST := Vector3(0.0, 0.0, 100.0)
const RAISED := Vector3(18.0, 22.0, 150.0)
const STRIKE := Vector3(-60.0, -60.0, 200.0)

var _arm: Node3D
var _forearm: Node3D
var _pick: Node3D
var _eyes: Array[Node3D] = []
var _eye_mat: StandardMaterial3D
var _tinted: Array = []
var _t: float = 0.0
var _speed: float = 0.0
var _raise: float = 0.0
var _strike: float = 0.0


func _ready() -> void:
	var built: Array = MachinePalette.build("Digger", outline_width, _tinted)
	var part: Node3D = built[0]
	_eye_mat = built[1]
	add_child(part)
	_arm = part.find_child("Arm", true, false) as Node3D
	_forearm = part.find_child("Forearm", true, false) as Node3D
	_pick = part.find_child("Pick", true, false) as Node3D
	for s: String in ["L", "R"]:
		_eyes.append(part.find_child("DgEyeStalk_" + s, true, false) as Node3D)
	_apply_pose()


func set_pick(raise: float, strike: float) -> void:
	_raise = clampf(raise, 0.0, 1.0)
	_strike = clampf(strike, 0.0, 1.0)
	_apply_pose()


func set_walk(speed: float, delta: float) -> void:
	_t += delta
	_speed = speed
	var k: float = clampf(speed / 3.0, 0.0, 1.0)
	for i in _eyes.size():
		var ph: float = _t * (6.0 + 4.0 * k) + float(i) * 1.7
		_eyes[i].rotation.x = sin(ph) * deg_to_rad(4.0 + 8.0 * k)
		_eyes[i].rotation.z = cos(ph * 0.7) * deg_to_rad(5.0)
	_apply_pose()


func set_tint(current: Color, base: Color) -> void:
	MachinePalette.tint(_tinted, current, base, tint_strength)


func set_eyes_threat(k: float) -> void:
	if _eye_mat != null:
		_eye_mat.albedo_color = MachinePalette.eye_color(k)


func _apply_pose() -> void:
	if _arm == null:
		return
	var pose: Vector3 = REST.lerp(RAISED, _ease(_raise)).lerp(STRIKE, _strike)
	# Oscillation de la queue au repos (scorpion aux aguets), effacée en attaque
	var calm: float = (1.0 - _raise) * (1.0 - _strike)
	var sway: float = sin(_t * 2.2) * 4.0 * calm
	_arm.rotation.x = deg_to_rad(pose.x + sway * 0.5)
	_forearm.rotation.x = deg_to_rad(pose.y + sway)
	_pick.rotation.x = deg_to_rad(pose.z - sway)
	_arm.rotation.z = sin(_t * 1.3) * deg_to_rad(3.0) * calm


static func _ease(k: float) -> float:
	return k * k * (3.0 - 2.0 * k)

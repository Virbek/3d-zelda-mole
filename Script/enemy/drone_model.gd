extends Node3D
class_name DroneModel

## Drone : apparence de l'ennemi tireur. Boîtier rouillé sous un rotor en
## étoile, lentille cyan, et deux pinces qui portent une caisse : c'est la
## caisse qu'il lance sur le joueur, puis une nouvelle reparaît entre ses
## pinces pendant le rechargement.
##
## Modèle : nœud « Drone » de machines.glb. Pivots : Body (flotte), Rotor,
## Claw_L / Claw_R, Crate.
##
## Origine au sol, avant en -Z. Le corps flotte à hover_height.
## L'ennemi pilote :
##   - set_aim(k)        : 0 = repos, 1 = nez baissé vers la cible, pinces
##                         qui balancent la caisse vers l'arrière (élan)
##   - set_load(k)       : 0 = pinces vides et ouvertes, 1 = caisse en main
##   - set_threat(k)     : yeux cyan → orange
##   - set_tint(c, b)    : couleurs d'alerte
##   - fly(speed, delta) : rotor, flottement, inclinaison en vol

@export var outline_width: float = 0.01
@export var hover_height: float = 1.0
@export var tint_strength: float = 0.7
@export var rotor_speed: float = 22.0      ## rad/s
@export var claw_open_deg: float = 28.0

var _body: Node3D
var _rotor: Node3D
var _claws: Array[Node3D] = []
var _crate: Node3D
var _eye_mat: StandardMaterial3D
var _tinted: Array = []
var _t: float = 0.0
var _aim: float = 0.0
var _load: float = 1.0


func _ready() -> void:
	var built: Array = MachinePalette.build("Drone", outline_width, _tinted)
	var part: Node3D = built[0]
	_eye_mat = built[1]
	add_child(part)
	_body = part.find_child("Body", true, false) as Node3D
	_rotor = part.find_child("Rotor", true, false) as Node3D
	_crate = part.find_child("Crate", true, false) as Node3D
	for s: String in ["L", "R"]:
		_claws.append(part.find_child("Claw_" + s, true, false) as Node3D)
	_body.position.y = hover_height
	_apply()


## Position monde de la caisse : point de départ du projectile.
func crate_position() -> Vector3:
	return _crate.global_position if _crate != null else global_position


func set_aim(k: float) -> void:
	_aim = clampf(k, 0.0, 1.0)
	_apply()


func set_load(k: float) -> void:
	_load = clampf(k, 0.0, 1.0)
	_apply()


func set_threat(k: float) -> void:
	if _eye_mat != null:
		_eye_mat.albedo_color = MachinePalette.eye_color(k)


func set_tint(current: Color, base: Color) -> void:
	MachinePalette.tint(_tinted, current, base, tint_strength)


func fly(speed: float, delta: float) -> void:
	_t += delta
	if _body == null:
		return
	_rotor.rotate_y(rotor_speed * delta)
	_body.position.y = hover_height + sin(_t * 3.0) * 0.06
	# Penche vers l'avant quand il file, et pique du nez en visée
	var tilt: float = clampf(speed / 4.5, 0.0, 1.0) * 14.0 + _aim * 12.0
	_body.rotation.x = -deg_to_rad(tilt)
	_body.rotation.z = sin(_t * 1.7) * deg_to_rad(3.0)
	_apply()


func _apply() -> void:
	if _crate == null:
		return
	# La caisse reparaît en grossissant, les pinces se referment dessus
	var s: float = maxf(_load, 0.001)
	_crate.scale = Vector3.ONE * s
	_crate.visible = _load > 0.01
	# Balancier d'élan : la caisse part vers l'arrière pendant la visée
	_crate.rotation.x = deg_to_rad(18.0) * _aim
	var open: float = deg_to_rad(claw_open_deg) * (1.0 - _load)
	for i in _claws.size():
		var side: float = -1.0 if i == 0 else 1.0
		_claws[i].rotation.z = open * side
		_claws[i].rotation.x = deg_to_rad(18.0) * _aim

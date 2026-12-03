class_name RigSpin
extends RefCounted

## Toupie et saisie du rig : leur état, et les trajectoires des mains.
##
##   - toupie simple : les deux poings tournent en opposition autour du
##     buste, le rayon s'ouvre au début et se referme à la fin ;
##   - saisie : les bras vont chercher la cible (le dozer étourdi) en arc,
##     puis la ramènent contre le torse ;
##   - toupie à deux mains (whirl) : les mains jointes, attirées par l'avant
##     du torse par un ressort, prennent du retard quand il accélère ; les
##     poings tombent quand ça tourne lentement et remontent avec la vitesse.
##
## Le rig garde les points d'entrée appelés par Combat (play_spin,
## play_grab, set_*_progress, end_*) et lit cet état pour le corps, les
## pieds et les gestes animés. Réglages : groupe « Toupie » du rig.

var _rig: PlayerRig

var active: bool = false      ## toupie en cours (simple ou à deux mains)
var k: float = 0.0            ## progression de la toupie, 0 → 1 (pilotée par Combat)
var angle: float = 0.0        ## angle du corps pendant la toupie (rad)
var two_hands: bool = false   ## toupie à deux mains (dozer tenu)
var grabbing: bool = false    ## saisie en cours, avant la toupie à deux mains
var grab_k: float = 0.0       ## progression de la saisie, 0 → 1
var grab_target: Node3D = null
var grab_from: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]   ## mains au début (gauche, droite)
var grab_seize: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]  ## mains au moment de la prise
var whirl_y: float = 0.0     ## décalage vertical des poings (ressort)
var whirl_ha: float = 0.0    ## angle des mains (rad), attiré par celui du corps
var whirl_hw: float = 0.0    ## vitesse angulaire des mains
var whirl_vy: float = 0.0
var angle0: float = 0.0     ## angle du corps au début de la toupie


func _init(rig: PlayerRig) -> void:
	_rig = rig


## Vitesse de la toupie à deux mains (fraction de whirl_rate) : lente au
## départ, de plus en plus rapide jusqu'au lâcher.
func whirl_speed() -> float:
	return lerpf(_rig.whirl_start_speed, 1.0, pow(k, _rig.whirl_accel_curve))


## Où la main side doit agripper la cible : de part et d'autre, côté joueur.
func _grip(side: float) -> Vector3:
	var fwd: Vector3 = -_rig.player.global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var right: Vector3 = fwd.cross(Vector3.UP)
	var p: Vector3 = _rig.player.global_position + fwd * 1.0 + Vector3.UP * (_rig.spin_height + 0.1)
	if grab_target != null and is_instance_valid(grab_target):
		p = grab_target.global_position + Vector3.UP * 0.35 - fwd * 0.25
	return p + right * side * (_rig.whirl_hand_gap + 0.18)


## Contre le torse, devant : là où la toupie reprendra les mains.
func _hold(side: float) -> Vector3:
	var fwd: Vector3 = -_rig.player.global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var right: Vector3 = fwd.cross(Vector3.UP)
	var rest_r: float = Vector2(_rig.hand_offset.x, _rig.hand_offset.z).length()
	return _rig.player.global_position + Vector3.UP * _rig.spin_height + fwd * rest_r + right * side * _rig.whirl_hand_gap


func grab_hand_position(side: float) -> Vector3:
	var i: int = 1 if side > 0.0 else 0
	var split: float = clampf(_rig.grab_reach_part, 0.05, 0.95)
	if grab_k < split:
		# Aller : les bras se tendent vers la cible en arc, vite puis en douceur
		var e: float = 1.0 - pow(1.0 - grab_k / split, 3.0)
		var p: Vector3 = grab_from[i].lerp(_grip(side), e)
		p.y += sin(e * PI) * _rig.grab_arc_height
		grab_seize[i] = p
		return p
	# Retour : la prise est ramenée contre le torse
	var back_k: float = (grab_k - split) / (1.0 - split)
	return grab_seize[i].lerp(_hold(side), smoothstep(0.0, 1.0, back_k))


## Les deux poings tournent en opposition, à hauteur de torse. Le rayon
## s'ouvre au démarrage et se referme à la fin : sans ça, les bras
## apparaissent et disparaissent d'un coup.
func hand_position(side: float, delta: float) -> Vector3:
	if side > 0.0 and not _rig.preview_mode:   # une seule fois par frame
		angle += (_rig.whirl_rate * whirl_speed() if two_hands else _rig.spin_rate) * delta
		if two_hands:
			# Mains attirées par l'avant du torse (ressort amorti sur l'écart
			# de vitesse, plus un frein de l'air qui creuse le retard)
			var w_body: float = _rig.whirl_rate * whirl_speed()
			var acc: float = (angle - whirl_ha) * _rig.whirl_follow_stiffness \
				+ (w_body - whirl_hw) * _rig.whirl_follow_damping - whirl_hw * _rig.whirl_follow_drag
			whirl_hw += acc * delta
			whirl_ha += whirl_hw * delta
			# Les poings remontent avec la vitesse (et redescendent au lâcher)
			var speed_k: float = minf(whirl_speed(), clampf((1.0 - k) / 0.1, 0.0, 1.0))
			# Seule la chute passe par le ressort : l'inclinaison tourne trop
			# vite pour lui (elle serait gommée), elle s'ajoute directement
			var want_y: float = -_rig.whirl_droop * (1.0 - speed_k)
			whirl_vy += ((want_y - whirl_y) * _rig.whirl_y_stiffness - whirl_vy * _rig.whirl_y_damping) * delta
			whirl_y += whirl_vy * delta

	# Ouverture/fermeture sur les 15 premiers et derniers pourcents
	var open: float = clampf(k / 0.15, 0.0, 1.0)
	var close: float = clampf((1.0 - k) / 0.15, 0.0, 1.0)
	# S'ouvre et se referme sur le rayon de repos des mains, pas sur 0 :
	# à 0, les deux poings finiraient au milieu du torse.
	var rest_r: float = Vector2(_rig.hand_offset.x, _rig.hand_offset.z).length()
	var r: float = lerpf(rest_r, _rig.spin_radius, minf(open, close))

	var center: Vector3 = _rig.body_center() + Vector3.UP * (_rig.spin_height - _rig.body_height)

	if two_hands:
		# Centré sur le joueur lui-même, pas sur le corps à ressort
		center = _rig.player.global_position + Vector3.UP * _rig.spin_height
		# Même ouverture que la toupie normale, les deux mains ensemble, côte
		# à côte, et DEVANT le torse : (cos, sin) tournait en sens inverse du
		# corps (body.rotation.y = angle). L'avant du corps est -Z tourné de
		# angle autour de +Y.
		var a2: float = whirl_ha   # angle des mains, pas celui du corps
		var dir := Vector3(-sin(a2), 0.0, -cos(a2))
		var perp: Vector3 = dir.cross(Vector3.UP)   # droite du corps : main droite à droite
		var r2: float = lerpf(rest_r, _rig.whirl_hand_radius, minf(open, close))
		var speed_k2: float = minf(whirl_speed(), clampf((1.0 - k) / 0.1, 0.0, 1.0))
		var y: float = whirl_y + _rig.whirl_tilt * sin(whirl_ha) * speed_k2
		return center + dir * r2 + perp * side * _rig.whirl_hand_gap + Vector3.UP * y

	var a: float = angle + (0.0 if side > 0.0 else PI)

	return center + Vector3(cos(a), 0.0, sin(a)) * r

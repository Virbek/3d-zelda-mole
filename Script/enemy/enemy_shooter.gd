extends EnemyBase

## Ennemi à distance. Cherche à rester dans une fourchette de distance
## (ni collé, ni hors de portée), vise avec un télégraphe, puis tire.
##
## Contrairement au chargeur, il ne prend PAS le jeton d'attaque : sinon
## un seul ennemi agirait à l'écran et les tireurs resteraient muets.
## Son télégraphe est plus long en compensation.
##
## Il vise la HurtBox du torse plutôt que la capsule du joueur : il tire donc
## là où le joueur se voit, et les esquives deviennent lisibles.
##
## Vie, recul, étourdissement, saisie (réaction « slam ») et mort : voir EnemyBase.

@export var projectile_scene: PackedScene

@export_group("Distances")
## Vrai : ne fuit jamais. Il fonce vers le joueur en tournoyant et tire dès
## qu'il est rechargé, à n'importe quelle distance ≤ keep_max (bout portant
## compris), sans abandonner sa visée si le joueur lui fonce dessus.
## Faux : ancien comportement (garde ses distances, fuit au contact).
@export var never_flee: bool = true
@export var flee_range: float = 5.5    ## trop près : il fuit (si never_flee est faux)
@export var keep_max: float = 9.0      ## trop loin : il avance
@export var strafe_speed: float = 2.4
@export var run_speed: float = 3.2     ## vitesse de fuite à distance (le joueur reste bien plus rapide)
## Au contact, il décroche mal : sa fuite tombe à cette part de run_speed,
## pour que le joueur puisse enchaîner quelques coups avant qu'il s'éloigne.
@export var close_flee_factor: float = 0.45
@export var close_range: float = 2.2
@export var panic_range: float = 3.2   ## si le joueur arrive à cette distance pendant la visée, il abandonne et fuit
@export var wall_probe: float = 1.6    ## distance de détection des murs dans la direction de fuite

@export_group("Tir")
@export var aim_time: float = 1.0      ## télégraphe : c'est lui qui rend le tir esquivable
## Tir à bout portant : collé au joueur, il tire quand même, avec une visée
## plus courte (part de aim_time) qu'il n'annule pas.
@export var close_aim_factor: float = 0.6
@export var close_shot_range: float = 3.0
@export var shoot_recover: float = 0.4
@export var shoot_cooldown: float = 1.6
@export var muzzle_offset: float = 0.75 ## distance de spawn devant lui (pointe du dard recourbé)
@export var muzzle_height: float = 0.75
@export var lead_factor: float = 0.25  ## anticipation du déplacement du joueur
@export var max_lead: float = 1.5      ## anticipation max (m)
@export var max_lead_angle: float = 25.0  ## écart max (degrés) entre le tir et la ligne directe
@export var projectile_speed: float = 6.5  ## écrase la vitesse du projectile
## Layers du décor qui bloquent la ligne de vue (murs, poteaux).
@export_flags_3d_physics var sight_mask: int = 1

@export_group("Couleurs")
@export var aim_color := Color(0.9, 0.85, 0.2)

@export_group("Apparence")
## Apparence du drone (null si désactivée : on garde la capsule)
@export var use_hornet_model: bool = true
## Taille de l'ennemi : tout le corps (modèle, collisions, zones de coup)
## est mis à l'échelle ; les barres de vie gardent leur taille à l'écran.
@export var size_scale: float = 1.4

var _strafe_dir: float = 1.0
var _player_hurt: Area3D = null
var _model: DroneModel = null
var _close_shot: bool = false   ## la visée en cours est un tir à bout portant


## Réglages propres au tireur (EnemyBase sert les mêmes champs à tous)
func _init() -> void:
	max_health = 3
	detect_range = 13.0
	lose_range = 17.0
	turn_speed = 7.0
	reaction = "slam"
	contact_shadow_radius = 0.6
	debris_size = 0.8


func _setup() -> void:
	_apply_size()
	_loop_sound = Sfx.attach_loop("drone_rotor" if use_hornet_model else "hornet_buzz", self, -10.0)

	# Le drone est rangé sous le mesh : il hérite de l'étirement de visée,
	# du vacillement d'étourdissement et de l'écrasement à la mort.
	if use_hornet_model:
		_model = DroneModel.new()
		mesh.add_child(_model)
		_model.position.y = -_mesh_rest_y   # repère au sol
		mesh.mesh = null

	_strafe_dir = 1.0 if randf() > 0.5 else -1.0
	# Décale les premiers tirs pour éviter les salves synchronisées
	_cooldown = randf_range(0.0, shoot_cooldown)

	# La zone de dégâts du joueur vit sur son torse, pas sur sa capsule
	for n in get_tree().get_nodes_in_group("player_hurt"):
		_player_hurt = n
		break


func _state_process(delta: float) -> void:
	match state:
		State.IDLE:
			_idle(delta)
		State.REPOSITION:
			_reposition(delta)
		State.AIM:
			_aim(delta)
		State.SHOOT:
			_shoot()
		State.RECOVER:
			_recover(delta)


# ---------------------------------------------------------------- CROCHETS D'ENEMYBASE

func _resume_state() -> State:
	return State.REPOSITION


## Il vise le torse (HurtBox) plutôt que la capsule : distances et
## directions sont mesurées vers ce point.
func _target_point() -> Vector3:
	return _aim_point()


func _is_machine() -> bool:
	return _model != null


func is_threatening() -> bool:
	return state == State.AIM


## Visuel uniquement : élan de la caisse, yeux qui s'allument, rotor et
## flottement. La caisse lancée reparaît entre les pinces au rechargement.
func _process(delta: float) -> void:
	if _model == null:
		return
	_model.set_tint(_mat.albedo_color, _base_color)
	var aim: float = 0.0
	var threat: float = 0.0
	match state:
		State.AIM:
			aim = clampf(_t / maxf(_aim_duration() * 0.7, 0.01), 0.0, 1.0)
			threat = clampf(_t / maxf(_aim_duration(), 0.01), 0.0, 1.0)
		State.SHOOT:
			aim = 1.0
			threat = 1.0
		State.RECOVER:
			aim = 1.0 - clampf(_t / maxf(shoot_recover, 0.01), 0.0, 1.0)
	_model.set_aim(aim)
	# Pinces vides juste après le lancer, nouvelle caisse en fin de recharge
	var reload: float = 1.0 - clampf((_cooldown - 0.2) / maxf(shoot_cooldown * 0.5, 0.01), 0.0, 1.0)
	_model.set_load(reload if _cooldown > 0.0 else 1.0)
	_model.set_threat(threat)
	_model.fly(Vector2(velocity.x, velocity.z).length(), delta)


func _aim_duration() -> float:
	return aim_time * (close_aim_factor if _close_shot else 1.0)


# ---------------------------------------------------------------- ÉTATS

func _idle(_delta: float) -> void:
	velocity.x = 0.0
	velocity.z = 0.0
	if always_aggro or _distance_to_player() < detect_range:
		_set_state(State.REPOSITION)


func _reposition(delta: float) -> void:
	var d: float = _distance_to_player()

	if not always_aggro and d > lose_range:
		_set_state(State.IDLE)
		return

	if never_flee:
		_reposition_aggressive(d, delta)
		return

	# En bonne fourchette, rechargé et avec une ligne de vue dégagée : il vise.
	# Sinon il continue de tourner autour pour trouver un angle.
	if d >= flee_range and d <= keep_max and _cooldown <= 0.0 and _has_line_of_sight():
		_close_shot = false
		_set_state(State.AIM)
		_start_aim()
		return

	# Le joueur lui colle aux ailes : plutôt que de seulement fuir, il riposte
	if d <= close_shot_range and _cooldown <= 0.0 and _has_line_of_sight():
		_close_shot = true
		_set_state(State.AIM)
		_start_aim()
		return

	var to_player: Vector3 = _dir_to_player()
	var move := Vector3.ZERO
	var spd := strafe_speed

	if d < flee_range:
		move = _flee_direction(-to_player)       # fuit en évitant les murs
		# Lent au contact, il accélère à mesure qu'il prend de la distance
		var k: float = clampf((d - close_range) / maxf(flee_range - close_range, 0.01), 0.0, 1.0)
		spd = run_speed * lerpf(close_flee_factor, 1.0, k)
	elif d > keep_max:
		move = to_player                         # approche
	else:
		move = to_player.cross(Vector3.UP) * _strafe_dir   # tourne en attendant

	move = move.normalized()
	velocity.x = move.x * spd
	velocity.z = move.z * spd
	# En fuite, il regarde où il court ; sinon il garde le joueur en vue
	_face(move if d < flee_range else to_player, delta)


## Sans fuite : il tire dès qu'il peut, sinon il fond sur le joueur en
## spirale (difficile à cueillir de face) et lui tourne autour au contact.
func _reposition_aggressive(d: float, delta: float) -> void:
	if d <= keep_max and _cooldown <= 0.0 and _has_line_of_sight():
		_close_shot = d <= close_shot_range   # bout portant : visée plus courte
		_set_state(State.AIM)
		_start_aim()
		return

	var to_player: Vector3 = _dir_to_player()
	var side: Vector3 = to_player.cross(Vector3.UP) * _strafe_dir
	var move: Vector3
	var spd: float
	if d > keep_max:
		move = to_player                          # trop loin : il fonce
		spd = run_speed
	elif d > close_range:
		move = to_player + side * 0.6             # approche en spirale
		spd = strafe_speed
	else:
		move = side                               # au contact : il tourne autour, sans reculer
		spd = strafe_speed * 0.8
	move = move.normalized()
	velocity.x = move.x * spd
	velocity.z = move.z * spd
	_face(to_player, delta)


## Direction de fuite : à l'opposé du joueur si possible, sinon l'angle libre
## le plus proche. Coincé de partout, il longe le mur pour tenter de passer.
func _flee_direction(away: Vector3) -> Vector3:
	away.y = 0.0
	if away.length() < 0.01:
		away = global_transform.basis.z
	away = away.normalized()
	for deg: float in [0.0, 35.0, 70.0, 105.0]:
		for side: float in [_strafe_dir, -_strafe_dir]:
			var dir: Vector3 = away.rotated(Vector3.UP, deg_to_rad(deg) * side)
			if _path_clear(dir):
				return dir
			if deg == 0.0:
				break
	# Dos au mur : il le longe, et ne change de côté que si celui-ci est bloqué
	var slide: Vector3 = away.cross(Vector3.UP) * _strafe_dir
	if not _path_clear(slide):
		_strafe_dir = -_strafe_dir
		slide = -slide
	return slide


func _path_clear(dir: Vector3) -> bool:
	var from: Vector3 = global_position + Vector3.UP * 0.5
	var query := PhysicsRayQueryParameters3D.create(from, from + dir * wall_probe, sight_mask)
	query.exclude = [get_rid()]
	var res: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
	if res.is_empty():
		return true
	# Le joueur ou un autre ennemi ne sont pas des murs
	return res["collider"] is CharacterBody3D


func _aim(delta: float) -> void:
	# Immobile pendant la visée : c'est sa fenêtre de vulnérabilité
	velocity.x = move_toward(velocity.x, 0.0, 14.0 * delta)
	velocity.z = move_toward(velocity.z, 0.0, 14.0 * delta)

	_face(_dir_to_player(), delta)

	# Le joueur a foncé sur lui : il abandonne son tir et prend la fuite
	# (sauf s'il a justement armé un tir à bout portant)
	if not never_flee and not _close_shot and _distance_to_player() < panic_range:
		_cancel_aim()
		_cooldown = maxf(_cooldown, 0.8)
		return

	# Il se ramasse puis s'étire, comme une arbalète qu'on bande
	var k: float = _t / _aim_duration()
	mesh.scale = _base_scale * Vector3(1.0 - k * 0.15, 1.0 + k * 0.3, 1.0 - k * 0.15)

	if _t >= _aim_duration():
		# Le joueur s'est caché derrière un obstacle : tir annulé
		if not _has_line_of_sight():
			_cancel_aim()
			return
		_set_state(State.SHOOT)


func _shoot() -> void:
	mesh.scale = _base_scale

	if projectile_scene != null:
		var p: Area3D = projectile_scene.instantiate()
		var dir: Vector3 = _aim_direction()

		# Avec le drone, c'est la caisse portée par ses pinces qui part
		p.set("crate", _model != null)
		get_tree().current_scene.add_child(p)
		p.global_position = global_position + dir * muzzle_offset + Vector3.UP * muzzle_height
		if _model != null:
			p.global_position = _model.crate_position() + dir * 0.3
		p.direction = dir
		p.speed = projectile_speed
		p.shooter = self
		Sfx.play("drone_throw" if _model != null else "hornet_shoot", global_position)

	_cooldown = shoot_cooldown
	_set_state(State.RECOVER)


func _recover(delta: float) -> void:
	velocity.x = move_toward(velocity.x, 0.0, 12.0 * delta)
	velocity.z = move_toward(velocity.z, 0.0, 12.0 * delta)

	if _t >= shoot_recover:
		_set_state(State.REPOSITION)


# ---------------------------------------------------------------- OUTILS

## Le point à viser : le torse s'il est disponible, la capsule sinon.
func _aim_point() -> Vector3:
	if _player_hurt != null and is_instance_valid(_player_hurt):
		return _player_hurt.global_position
	return player.global_position


## Vise légèrement devant le joueur s'il se déplace : un tir toujours
## parfaitement centré est trop facile à esquiver par simple strafe.
##
## Pendant une esquive, la vitesse du joueur est énorme et brève : s'en servir
## envoyait le tir loin à côté, dans une direction absurde. On l'ignore alors,
## et l'anticipation est bornée en distance et en angle.
func _aim_direction() -> Vector3:
	var direct: Vector3 = _dir_to_player()
	var lead := Vector3.ZERO
	if not bool(player.get("is_dodging")):
		lead = Vector3(player.velocity.x, 0.0, player.velocity.z) * lead_factor
		lead = lead.limit_length(max_lead)

	var v: Vector3 = _aim_point() + lead - global_position
	v.y = 0.0
	if v.length() < 0.01:
		return direct
	var dir: Vector3 = v.normalized()

	var ang: float = direct.signed_angle_to(dir, Vector3.UP)
	var lim: float = deg_to_rad(max_lead_angle)
	if absf(ang) > lim:
		dir = direct.rotated(Vector3.UP, signf(ang) * lim)
	return dir


## Vrai si aucun élément de décor ne sépare la bouche du canon du torse.
func _has_line_of_sight() -> bool:
	var from: Vector3 = global_position + Vector3.UP * muzzle_height
	var to: Vector3 = _aim_point()
	var query := PhysicsRayQueryParameters3D.create(from, to, sight_mask)
	var exclude: Array[RID] = [get_rid()]
	var space := get_world_3d().direct_space_state
	for i in 6:
		query.exclude = exclude
		var res: Dictionary = space.intersect_ray(query)
		if res.is_empty():
			return true
		# Joueur et autres ennemis ne cachent pas la cible (le tir les traverse)
		var col: Object = res["collider"]
		if col is CharacterBody3D or col is RigidBody3D:
			exclude.append(res["rid"])
			continue
		return false
	return true


func _cancel_aim() -> void:
	mesh.scale = _base_scale
	if _flash_tween != null and _flash_tween.is_running():
		_flash_tween.kill()
	_mat.albedo_color = _base_color
	_strafe_dir = -_strafe_dir   # change de côté pour chercher un angle
	_cooldown = 0.4
	_set_state(State.REPOSITION)


func _start_aim() -> void:
	if _flash_tween != null and _flash_tween.is_running():
		_flash_tween.kill()
	_flash_tween = create_tween()
	_flash_tween.tween_property(_mat, "albedo_color", aim_color, _aim_duration() * 0.8)
	_flash_tween.tween_property(_mat, "albedo_color", _base_color, _aim_duration() * 0.2)


## Agrandit tout l'ennemi d'un coup (même principe que le corps à corps).
func _apply_size() -> void:
	if is_equal_approx(size_scale, 1.0):
		return
	scale = Vector3.ONE * size_scale
	for bar in [get_node_or_null("HealthBar"), get_node_or_null("StunBar")]:
		if bar != null:
			(bar as Node3D).scale /= size_scale

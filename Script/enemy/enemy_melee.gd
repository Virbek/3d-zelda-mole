extends EnemyBase

## Ennemi de corps à corps. Marche sur le joueur, s'arrête à portée, arme
## son coup (télégraphe), frappe un arc devant lui, puis reste vulnérable.
##
## Le télégraphe est ce qui rend le coup esquivable : il se penche en arrière
## et change de couleur. La direction est verrouillée peu avant la frappe —
## un coup qui suit le joueur jusqu'au dernier instant serait impossible à
## esquiver par un pas de côté.
##
## Comme le chargeur, il prend le jeton d'attaque : sans jeton, il tourne
## autour du joueur à distance en attendant son tour.
##
## Il se déplace vers la capsule du joueur (stable) mais frappe sa HurtBox de
## torse (Area3D du groupe "player_hurt").
##
## Vie, recul, étourdissement et mort : voir EnemyBase.

@export_group("Déplacement")
@export var chase_speed: float = 3.2
@export var accel: float = 14.0
@export var stop_distance: float = 1.3     ## il ne pousse pas le joueur, il s'arrête devant

@export_group("Attaque")
@export var attack_range: float = 1.9      ## distance à laquelle il arme son coup
@export var windup_time: float = 0.42      ## télégraphe : ne descends pas sous ~0.4s
@export var windup_track: float = 0.6      ## part du télégraphe pendant laquelle il suit encore le joueur
@export var strike_time: float = 0.18      ## fenêtre active de la frappe
@export var strike_lunge: float = 4.5      ## petit pas en avant pendant la frappe
@export var recover_time: float = 0.45     ## fenêtre de punition pour le joueur
@export var attack_damage: int = 1
@export var attack_cooldown: float = 0.5
@export var lean_angle: float = 0.45       ## inclinaison (radians) pendant l'armement

@export_group("Encerclement")
@export var circle_distance: float = 3.5
@export var circle_speed: float = 2.2

@export_group("Flash")
@export var telegraph_color := Color(1.0, 0.55, 0.1)

@export_group("Étourdissement")
## PV rendus au joueur quand l'attaque réaction le touche étourdi (0 = aucun)
@export var reaction_heal: int = 1

@export_group("Apparence")
## Apparence du digger (null si désactivée : on garde la capsule)
@export var use_beetle_model: bool = true
## Taille de l'ennemi (modèle, collisions, zones de coup). Les distances
## d'approche et d'attaque suivent, pour qu'il touche toujours à portée.
@export var size_scale: float = 1.05

var _lose_t: float = 0.0
var _circle_dir: float = 1.0
var _strike_dir := Vector3.ZERO
var _hit_player: bool = false             ## un seul dégât par frappe
var _model: DiggerModel = null


## Réglages propres au corps à corps (EnemyBase sert les mêmes champs à tous)
func _init() -> void:
	max_health = 6
	detect_range = 10.0
	lose_range = 14.0
	turn_speed = 8.0
	reaction = "finisher"
	contact_shadow_radius = 0.55
	debris_size = 0.8


func _setup() -> void:
	_apply_size()
	# Le digger est rangé sous le mesh : il hérite de l'inclinaison, de
	# l'écrasement et des secousses que ce script applique déjà au mesh.
	if use_beetle_model:
		_model = DiggerModel.new()
		mesh.add_child(_model)
		_model.position.y = -_mesh_rest_y   # pattes au sol
		mesh.mesh = null
	_circle_dir = 1.0 if randf() > 0.5 else -1.0


func _state_process(delta: float) -> void:
	match state:
		State.IDLE:
			_idle()
		State.CHASE:
			_chase(delta)
		State.WINDUP:
			_windup(delta)
		State.STRIKE:
			_strike(delta)
		State.RECOVER:
			_recover(delta)


# ---------------------------------------------------------------- CROCHETS D'ENEMYBASE

func _is_machine() -> bool:
	return _model != null


func _cooldown_after_stun(_duration: float) -> float:
	return attack_cooldown


## Attaque réaction réussie sur lui : le joueur regagne de la vie.
func _on_reaction_hit() -> void:
	if reaction_heal > 0 and player != null and player.has_method("heal"):
		player.heal(reaction_heal)


func is_threatening() -> bool:
	return state == State.WINDUP or state == State.STRIKE


## Réduit tout l'ennemi d'un coup (échelle uniforme : collisions comprises),
## mais garde les barres de vie et d'étourdissement à leur taille lisible.
func _apply_size() -> void:
	if is_equal_approx(size_scale, 1.0):
		return
	scale = Vector3.ONE * size_scale
	for bar in [health_bar, stun_bar]:
		if bar != null:
			bar.scale /= size_scale
	stop_distance *= size_scale
	attack_range *= lerpf(1.0, size_scale, 0.6)
	circle_distance *= lerpf(1.0, size_scale, 0.5)


## Visuel uniquement : queue-pioche, yeux et teinte du digger.
func _process(delta: float) -> void:
	if _model == null:
		return
	_model.set_tint(_mat.albedo_color, _base_color)

	var raise: float = 0.0
	var strike: float = 0.0
	var threat: float = 0.0
	match state:
		State.WINDUP:
			# La queue s'arme vers l'arrière pendant tout le télégraphe
			raise = clampf(_t / windup_time, 0.0, 1.0)
			threat = raise
		State.STRIKE:
			# La pioche s'abat dans la première moitié de la frappe
			strike = clampf(_t / maxf(strike_time * 0.5, 0.01), 0.0, 1.0)
			strike = 1.0 - (1.0 - strike) * (1.0 - strike)
			raise = 1.0 - strike
			threat = 1.0
		State.RECOVER:
			# Pioche plantée : elle reste coincée, puis se dégage lentement
			var k: float = clampf(_t / maxf(recover_time, 0.01), 0.0, 1.0)
			strike = 1.0 - smoothstep(0.35, 1.0, k)
		State.STUNNED:
			strike = 0.25 + sin(_t * 7.0) * 0.12
	_model.set_pick(raise, strike)
	_model.set_eyes_threat(threat)

	var hv := Vector2(velocity.x, velocity.z)
	_model.set_walk(hv.length(), delta)


## Inclinaison du corps au télégraphe et à la frappe : réduite avec le
## digger, c'est sa queue qui porte le geste.
func _lean() -> float:
	return lean_angle * (0.35 if _model != null else 1.0)


# ---------------------------------------------------------------- ÉTATS

func _idle() -> void:
	velocity.x = 0.0
	velocity.z = 0.0
	if always_aggro or _distance_to_player() < detect_range:
		_lose_t = 0.0
		_set_state(State.CHASE)


func _chase(delta: float) -> void:
	var d: float = _distance_to_player()

	if not always_aggro and d > lose_range:
		_lose_t += delta
		if _lose_t >= lose_time:
			_set_state(State.IDLE)
			return
	else:
		_lose_t = 0.0

	var dir: Vector3 = _dir_to_player()

	# Prêt et proche : il prend sa place dans la file d'attente. Il attend
	# son tour en tournant autour du joueur (voir AttackToken).
	if _cooldown <= 0.0 and d < circle_distance + 2.0:
		AttackToken.enqueue(self)

	var can_attack: bool = _cooldown <= 0.0 and AttackToken.is_available(self)

	if d <= attack_range and can_attack and AttackToken.request(self):
		_start_windup()
		return

	# Pas de jeton (ou en recharge) : il garde ses distances en tournant,
	# plutôt que de rester collé au joueur sans rien faire. Le jeton n'est
	# demandé qu'au contact, pour ne pas le monopoliser pendant l'approche.
	if not can_attack and d < circle_distance + 1.0:
		_circle(delta, d)
		return

	var target_speed: float = chase_speed if d > stop_distance else 0.0
	velocity.x = move_toward(velocity.x, dir.x * target_speed, accel * delta)
	velocity.z = move_toward(velocity.z, dir.z * target_speed, accel * delta)
	_face(dir, delta)


## Tourne autour du joueur en gardant ses distances, en attendant son tour.
func _circle(delta: float, d: float) -> void:
	var to_player: Vector3 = _dir_to_player()
	var tangent: Vector3 = to_player.cross(Vector3.UP) * _circle_dir
	# Plus il est loin dans la file, plus il tourne large : les ennemis en
	# attente s'étagent au lieu de s'agglutiner sur le même cercle.
	var ring: float = circle_distance + 0.6 * float(clampi(AttackToken.queue_index(self), 0, 3))
	var radial: float = (d - ring) * 0.8
	var move: Vector3 = (tangent + to_player * radial).normalized()

	velocity.x = move_toward(velocity.x, move.x * circle_speed, accel * delta)
	velocity.z = move_toward(velocity.z, move.z * circle_speed, accel * delta)
	_face(to_player, delta)


func _windup(delta: float) -> void:
	velocity.x = move_toward(velocity.x, 0.0, 20.0 * delta)
	velocity.z = move_toward(velocity.z, 0.0, 20.0 * delta)

	var k: float = clampf(_t / windup_time, 0.0, 1.0)

	# Il suit le joueur au début, puis la direction se fige : le dernier
	# tiers du télégraphe est la fenêtre d'esquive latérale.
	if k < windup_track:
		_strike_dir = _dir_to_player()
	_face(_strike_dir, delta)

	# Il se penche en arrière en se tassant, comme pour prendre son élan
	mesh.rotation.x = _lean() * k
	mesh.scale = _base_scale * Vector3(1.0 + k * 0.12, 1.0 - k * 0.12, 1.0 + k * 0.12)

	if _t >= windup_time:
		mesh.scale = _base_scale
		_hit_player = false
		attack_box.monitoring = true
		Sfx.play("digger_strike" if _model != null else "beetle_snap", global_position)
		_set_state(State.STRIKE)


func _strike(_delta: float) -> void:
	# Petit pas en avant : la frappe couvre la distance qu'un joueur gagne
	# en reculant d'un demi-pas, mais pas plus.
	velocity.x = _strike_dir.x * strike_lunge
	velocity.z = _strike_dir.z * strike_lunge
	rotation.y = atan2(-_strike_dir.x, -_strike_dir.z)

	# Bascule rapide vers l'avant : c'est le coup visible
	var k: float = clampf(_t / strike_time, 0.0, 1.0)
	mesh.rotation.x = lerpf(_lean(), -_lean() * 0.8, minf(k * 2.5, 1.0))

	_check_strike_hit()

	if _t >= strike_time:
		attack_box.monitoring = false
		velocity.x = 0.0
		velocity.z = 0.0
		AttackToken.release(self)
		_cooldown = attack_cooldown
		_set_state(State.RECOVER)


func _recover(delta: float) -> void:
	velocity.x = move_toward(velocity.x, 0.0, 18.0 * delta)
	velocity.z = move_toward(velocity.z, 0.0, 18.0 * delta)

	# Il se redresse lentement : la posture penchée signale qu'il est ouvert
	var k: float = clampf(_t / recover_time, 0.0, 1.0)
	mesh.rotation.x = lerpf(-_lean() * 0.8, 0.0, k * k)

	if _t >= recover_time:
		mesh.rotation.x = 0.0
		_set_state(State.CHASE)


# ---------------------------------------------------------------- OUTILS

func _start_windup() -> void:
	_strike_dir = _dir_to_player()
	_set_state(State.WINDUP)
	Sfx.play("digger_windup" if _model != null else "beetle_windup", global_position, -4.0)

	if _tele_tween != null and _tele_tween.is_running():
		_tele_tween.kill()
	_tele_tween = create_tween()
	_tele_tween.tween_property(_mat, "albedo_color", telegraph_color, windup_time * 0.8)
	_tele_tween.tween_property(_mat, "albedo_color", _base_color, windup_time * 0.2)


## Cherche la HurtBox de torse du joueur dans l'arc de frappe.
## _hit_player garantit un seul dégât par coup, même si la zone reste
## superposée plusieurs frames.
func _check_strike_hit() -> void:
	if _hit_player:
		return

	for area in attack_box.get_overlapping_areas():
		if not area.is_in_group("player_hurt"):
			continue
		if not area.has_method("take_damage"):
			continue

		var dir: Vector3 = area.global_position - global_position
		dir.y = 0.0
		dir = dir.normalized() if dir.length() > 0.01 else _strike_dir
		area.take_damage(attack_damage, dir)
		_hit_player = true
		return

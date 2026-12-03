extends CharacterBody3D

@export var speed: float = 6.0
@export var acceleration: float = 25.0
@export var rotation_speed: float = 14.0
@export var gravity: float = 20.0
@onready var combat: Node = $Combat
@export var sprint_speed: float = 10.0
@export var spin_speed_factor: float = 0.7


@export_group("Esquive")
## Invincible et traverse les ennemis de l'appui sur la touche jusqu'à la
## fin du dash : esquiver À TRAVERS un ennemi est toujours une option sûre.
@export var dodge_speed: float = 16.0
@export var dodge_distance: float = 3.2
@export var dodge_duration: float = 0.26
@export var dodge_cooldown: float = 0.18
@export var iframe_window := Vector2(0.05, 0.65)

@export_group("Vie")
@export var max_health: int = 5
@export var hurt_iframes: float = 0.9
@export var hurt_knockback: float = 7.0
@export var blink_interval: float = 0.08

@export_group("Récupération")
@export var recover_hits_required: int = 6      ## coups à porter pour regagner 1 pv
@export var recover_drain_delay: float = 0.6    ## répit avant que la progression commence à redescendre
@export var recover_drain_rate: float = 0.8     ## coups perdus par seconde, une fois la latence passée

signal health_changed(current: int, maximum: int)
signal recover_changed(progress: float, required: int)
signal died

var is_sprinting: bool = false
@onready var rig: Node3D = $Rig


## Repli si aucune caméra n'est active. Sinon, les entrées suivent l'angle
## réel de la caméra : isométrique (45°) dans l'arène, de face (0°) dans le donjon.
const CAM_YAW := deg_to_rad(45.0)


func camera_yaw() -> float:
	var cam := get_viewport().get_camera_3d()
	return cam.global_rotation.y if cam != null else CAM_YAW

var is_dodging: bool = false

## Faux pendant un passage de porte : le Dungeon pilote alors la direction
## via set_auto_walk_dir, et les entrées du joueur sont ignorées.
var controls_enabled: bool = true
## Vrai quand un autre module déplace le joueur lui-même (accroche
## élastique de la démo) : le joueur ne bouge plus seul et ne lit plus ses
## entrées de déplacement, le temps que ce module rende la main.
var external_motion: bool = false
## Posé par le Dungeon : vrai tant que la salle courante a des ennemis.
## Aucune interaction (coffre, socle, porte, dalle) pendant un combat.
var in_combat: bool = false
var _auto_dir := Vector3.ZERO
var is_invulnerable: bool = false
var _dodge_t: float = 0.0
var _dodge_dir := Vector3.ZERO
var _dodge_cd: float = 0.0
var _ghosted: Array[PhysicsBody3D] = []   ## ennemis traversables pendant le dash

var health: int
var _hurt_t: float = 0.0
var _blink_t: float = 0.0
var _dead := false

var _recover_progress: float = 0.0
var _recover_idle_t: float = 0.0

var _ghosts: DodgeGhosts = null
var _base_max_health: int = 0   ## max_health de l'inspecteur, sans les piles d'énergie

func _ready() -> void:
	add_to_group("player")
	if Checkpoints.has_checkpoint:
		global_position = Checkpoints.position
		# Le rig s'est initialisé avant (enfant) à la position de la scène
		if rig != null and rig.has_method("snap_to_player"):
			rig.snap_to_player()
			_resnap_rig_on_ground()
	_base_max_health = max_health
	max_health = _base_max_health + Inventory.bonus_max_health()
	Inventory.changed.connect(_on_inventory_changed)
	health = max_health
	health_changed.emit(health, max_health)

	_ghosts = DodgeGhosts.new()
	_ghosts.name = "DodgeGhosts"
	add_child(_ghosts)
	_ghosts.setup(rig)

	# Éditeur de poses des coups (F2), seulement en lançant depuis Godot
	if OS.has_feature("editor"):
		var pose_editor := PoseEditor.new()
		pose_editor.name = "PoseEditor"
		add_child(pose_editor)

## Au tout premier instant, le sol n'est pas encore interrogeable : les pieds
## sont posés à hauteur du joueur. Une fois retombé, on recale tout le rig.
func _resnap_rig_on_ground() -> void:
	for i in 30:
		await get_tree().physics_frame
		if is_on_floor():
			break
	if rig != null and rig.has_method("snap_to_player"):
		rig.snap_to_player()


func _physics_process(delta: float) -> void:
	if _dead:
		_ghosts.active = false
		return
	# Le dernier état d'esquive connu suffit : un fantôme d'avance ou de
	# retard d'une frame ne se voit pas.
	_ghosts.active = is_dodging

	# --- Récupération de vie : redescend si on arrête de taper ---
	if health < max_health and _recover_progress > 0.0:
		_recover_idle_t += delta
		if _recover_idle_t >= recover_drain_delay:
			_recover_progress = maxf(_recover_progress - recover_drain_rate * delta, 0.0)
			recover_changed.emit(_recover_progress, recover_hits_required)

	# --- Invincibilité et clignotement après un coup reçu ---
	if _hurt_t > 0.0:
		_hurt_t = maxf(_hurt_t - delta, 0.0)
		_blink_t -= delta
		if _blink_t <= 0.0:
			_blink_t = blink_interval
			rig.visible = not rig.visible
		if _hurt_t == 0.0:
			rig.visible = true
	if external_motion:
		return

	# --- Entrées, converties dans le repère de la caméra ---
	var input := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var direction := Vector3(input.x, 0.0, input.y).rotated(Vector3.UP, camera_yaw())
	if not controls_enabled:
		direction = _auto_dir

	# --- Esquive : déclenchement ---
	if _dodge_cd > 0.0:
		_dodge_cd = maxf(_dodge_cd - delta, 0.0)

	# Fin du dash, quelle qu'en soit la cause (porte, coffre, toupie…) :
	# on redevient solide pour les ennemis.
	if not is_dodging and not _ghosted.is_empty():
		_set_ghost(false)

	if controls_enabled and Input.is_action_just_pressed("dodge") and not is_dodging and _dodge_cd <= 0.0 \
			and not combat.is_movement_locked:
		# L'esquive interrompt la toupie au lieu d'attendre sa fin
		combat.cancel_spin()
		is_dodging = true
		Sfx.play_ui("player_dodge", -4.0)
		is_invulnerable = true
		_set_ghost(true)
		_dodge_t = 0.0
		_dodge_cd = dodge_duration + dodge_cooldown
		# Sans input directionnel : pas en arrière
		if direction.length_squared() > 0.01:
			_dodge_dir = direction.normalized()
		else:
			_dodge_dir = global_transform.basis.z

	# --- Esquive : exécution (court-circuite le déplacement normal) ---
	if is_dodging and not combat.is_spinning:
		_dodge_t += delta / dodge_duration
		is_invulnerable = true

		# Tient la vitesse puis coupe net
		var e: float = 1.0 - pow(_dodge_t, 3.0)
		# La courbe de décélération intègre à ~0.75 : on compense pour que
		# dodge_distance corresponde à la distance réellement parcourue.
		var spd: float = dodge_distance / (dodge_duration * 0.75)
		velocity.x = _dodge_dir.x * spd * e
		velocity.z = _dodge_dir.z * spd * e

		# Le corps se tourne dans la direction de l'esquive
		var a := atan2(-_dodge_dir.x, -_dodge_dir.z)
		rotation.y = lerp_angle(rotation.y, a, 20.0 * delta)

		_apply_gravity(delta)
		move_and_slide()

		if _dodge_t >= 1.0:
			is_dodging = false
			is_invulnerable = false
			_set_ghost(false)
		return
	else:
		# Invincible pendant le coup lourd : le joueur y est immobile et
		# engagé, il ne doit pas être puni pour l'avoir déclenché.
		is_invulnerable = combat.is_movement_locked

	# Coup lourd ou propulsion du poing chargé : Combat pilote le corps
	if combat.is_movement_locked:
		is_sprinting = false
		_apply_gravity(delta)
		move_and_slide()
		return

	# --- Sprint ---
	is_sprinting = controls_enabled and Input.is_action_pressed("sprint") and direction.length_squared() > 0.01

	# --- Vitesse cible ---
	var current_speed: float = sprint_speed if is_sprinting else speed
	var target_vel: Vector3 = direction * current_speed

	# On ne bouge pas pendant une attaque, mais on garde l'inertie du bond
	if combat.is_attacking and controls_enabled:
		is_sprinting = false
		target_vel = Vector3.ZERO
	if combat.is_charging:
		target_vel *= 0.25
	elif combat.is_spinning:
		target_vel *= spin_speed_factor

	# En l'air, on laisse filer : le bond du coup 3 ne doit pas être écrasé
	if is_on_floor():
		velocity.x = move_toward(velocity.x, target_vel.x, acceleration * delta)
		velocity.z = move_toward(velocity.z, target_vel.z, acceleration * delta)

	# --- Orientation ---
	if direction.length_squared() > 0.01:
		var angle := atan2(-direction.x, -direction.z)
		rotation.y = lerp_angle(rotation.y, angle, rotation_speed * delta)

	_apply_gravity(delta)
	move_and_slide()


func is_dead() -> bool:
	return _dead


## Appelé par le Dungeon au passage d'une porte.
func start_auto_walk(dir: Vector3) -> void:
	controls_enabled = false
	is_dodging = false
	is_invulnerable = false
	_auto_dir = dir
	# Pleine vitesse d'emblée : un joueur arrêté contre une porte qui vient
	# de s'ouvrir doit traverser aussi vite qu'un joueur qui arrive en marchant.
	velocity.x = dir.x * speed
	velocity.z = dir.z * speed


## Appelé par un coffre : le joueur s'arrête, se tourne vers lui et ne
## répond plus aux commandes jusqu'à end_interaction().
func begin_interaction(face_pos: Vector3) -> void:
	controls_enabled = false
	is_dodging = false
	is_invulnerable = false
	_auto_dir = Vector3.ZERO
	velocity.x = 0.0
	velocity.z = 0.0
	var to := face_pos - global_position
	if Vector2(to.x, to.z).length_squared() > 0.0001:
		rotation.y = atan2(-to.x, -to.z)
	rig.visible = true


func end_interaction() -> void:
	controls_enabled = true
	_auto_dir = Vector3.ZERO


## Vrai si le joueur peut lancer une interaction (ouvrir un coffre...).
func can_interact() -> bool:
	return not _dead and controls_enabled and not in_combat and not is_dodging and is_on_floor() \
		and not combat.is_attacking and not combat.is_charging \
		and not combat.is_punching and not combat.is_spinning


func set_auto_walk_dir(dir: Vector3) -> void:
	_auto_dir = dir


func stop_auto_walk() -> void:
	controls_enabled = true
	_auto_dir = Vector3.ZERO


## Rend le joueur et les ennemis mutuellement traversables (dans les deux
## sens : sinon un ennemi qui avance pousserait encore le joueur).
func _set_ghost(on: bool) -> void:
	for b in _ghosted:
		if is_instance_valid(b):
			remove_collision_exception_with(b)
			b.remove_collision_exception_with(self)
	_ghosted.clear()
	if not on:
		return
	for e in get_tree().get_nodes_in_group("enemy"):
		var b := e as PhysicsBody3D
		if b == null or not is_instance_valid(b):
			continue
		add_collision_exception_with(b)
		b.add_collision_exception_with(self)
		_ghosted.append(b)


func _apply_gravity(delta: float) -> void:
	if is_on_floor():
		velocity.y = 0.0
	else:
		velocity.y -= gravity * delta

func take_damage(amount: int, direction: Vector3) -> void:
	if _dead or is_invulnerable or _hurt_t > 0.0:
		return

	health = maxi(health - amount, 0)
	health_changed.emit(health, max_health)
	Sfx.play_ui("player_hurt")

	# Un coup encaissé annule la récupération en cours : le prochain
	# emplacement à regagner repart de zéro.
	_recover_progress = 0.0
	_recover_idle_t = 0.0
	recover_changed.emit(0.0, recover_hits_required)

	_hurt_t = hurt_iframes
	velocity.x += direction.x * hurt_knockback
	velocity.z += direction.z * hurt_knockback

	# Retour visuel : secousse + vignette
	var cam := get_viewport().get_camera_3d()
	if cam != null and cam.get_parent().has_method("shake"):
		HitStop.hit(0.09, 0.0)
		cam.get_parent().shake(0.35)

	if health <= 0:
		_die()

## Une pile d'énergie complète (4 fragments) : une cellule de vie en plus,
## livrée pleine.
func _on_inventory_changed() -> void:
	var new_max: int = _base_max_health + Inventory.bonus_max_health()
	if new_max <= max_health:
		return
	health += new_max - max_health
	max_health = new_max
	health_changed.emit(health, max_health)
	Sfx.play_ui("heal", -4.0)


func heal(amount: int) -> void:
	if _dead:
		return
	health = mini(health + amount, max_health)
	health_changed.emit(health, max_health)
	Sfx.play_ui("heal", -4.0)

	_recover_progress = 0.0
	_recover_idle_t = 0.0
	recover_changed.emit(0.0, recover_hits_required)

## Rempli par un coup porté sur un ennemi (voir combat.gd). Une fois le
## quota atteint, regagne 1 pv automatiquement — même logique que la jauge
## d'étourdissement des ennemis, côté joueur cette fois.
func add_recover_hit(amount: float = 1.0) -> void:
	if _dead or health >= max_health:
		return

	_recover_progress = clampf(_recover_progress + amount, 0.0, float(recover_hits_required))
	_recover_idle_t = 0.0
	recover_changed.emit(_recover_progress, recover_hits_required)

	if _recover_progress >= float(recover_hits_required):
		_recover_progress = 0.0
		health = mini(health + 1, max_health)
		health_changed.emit(health, max_health)
		Sfx.play_ui("heal", -4.0)
		recover_changed.emit(0.0, recover_hits_required)


func _die() -> void:
	_dead = true
	is_dodging = false
	is_invulnerable = false
	_set_ghost(false)
	_ghosts.active = false
	Sfx.play_ui("player_death")
	died.emit()
	rig.visible = true
	set_physics_process(false)

	var cam := get_viewport().get_camera_3d()
	if cam != null and cam.get_parent().has_method("shake"):
		cam.get_parent().shake(0.9)

	rig.ragdoll()

	await get_tree().create_timer(1.0, false).timeout
	Checkpoints.respawn()


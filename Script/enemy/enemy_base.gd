extends CharacterBody3D
class_name EnemyBase

## Socle commun des ennemis « ordinaires » : le chargeur (enemy.gd), le
## corps à corps (enemy_melee.gd), le tireur (enemy_shooter.gd) et le
## kamikaze (enemy_bomber.gd). Le boss garde son propre script.
##
## Ce qui vit ici est identique pour tous :
##   - vie, recul, clignotement rouge, mort (projeté puis écrasé)
##   - jauge d'étourdissement, état étourdi, commande réaction
##   - saisie par le joueur (begin_grab / end_grab, réactions whirl / slam)
##   - outils de déplacement (gravité, distance / direction du joueur, rotation)
##
## Chaque sous-classe ne garde que son comportement propre : elle remplit
## _setup() (au lieu de _ready) et _state_process() (ses états à elle), et
## peut affiner les crochets marqués « À surcharger » plus bas.
##
## Les valeurs par défaut qui changent d'un ennemi à l'autre (vie, portées,
## réaction...) sont réappliquées dans le _init() de chaque sous-classe :
## une scène qui ne les a pas modifiées garde ainsi le réglage de son type.

## Tous les états, toutes sous-classes confondues. Chaque ennemi n'en utilise
## qu'une partie ; seuls HURT, STUNNED, DEAD et GRABBED sont gérés ici.
enum State {
	IDLE,
	CHASE,        ## chargeur, corps à corps : approche
	REPOSITION,   ## tireur : se place à bonne distance
	TELEGRAPH,    ## chargeur : annonce de la charge
	CHARGE,       ## chargeur : charge en ligne droite
	WINDUP,       ## corps à corps : armement du coup
	STRIKE,       ## corps à corps : frappe
	AIM,          ## tireur : visée
	SHOOT,        ## tireur : tir
	RECOVER,
	FLEE,         ## chargeur sans boulet : prend de la distance
	BUILD,        ## chargeur : façonne un nouveau boulet
	PRIMED,       ## kamikaze : amorcé, il se gonfle avant d'exploser
	HURT,
	STUNNED,
	GRABBED,      ## tenu par le joueur : c'est Combat qui le déplace
	DEAD,
}

signal died

@export var player_path: NodePath

@export_group("Vie")
@export var max_health: int = 5
@export var damage_per_hit: int = 1

@export_group("Détection")
## Vrai : attaque le joueur dès son apparition et ne lâche jamais (tous les
## ennemis d'une salle se battent). Faux : portées detect_range / lose_range.
@export var always_aggro: bool = true
@export var detect_range: float = 10.0     ## distance d'éveil
@export var lose_range: float = 14.0       ## distance d'abandon (plus grande : hystérésis)
@export var lose_time: float = 4.0         ## délai avant abandon hors de portée

@export_group("Déplacement")
@export var turn_speed: float = 7.0
@export var gravity: float = 20.0

@export_group("Recul")
@export var knockback_force: float = 3.5   ## recul d'un coup léger : faible, pour pouvoir enchaîner
## Multiplicateur max du recul pour un coup lourd (dégâts > damage_per_hit)
@export var heavy_knockback_mult: float = 2.5
@export var knockback_damping: float = 8.0
@export var hurt_time: float = 0.28

@export_group("Flash")
@export var flash_color := Color(1.0, 0.15, 0.15)
@export var flash_count: int = 3
@export var flash_duration: float = 0.4

@export_group("Mort")
@export var death_time: float = 0.45
@export var death_launch: float = 1.6
## Machine : courte secousse avant d'éclater en pièces (secondes)
@export var explode_delay: float = 0.12
## Taille de l'éclatement (pièces, fumée) : 1 = ennemi ordinaire
@export var debris_size: float = 1.0

@export_group("Rendu")
## Rayon de l'ombre de contact posée au sol sous l'ennemi
@export var contact_shadow_radius: float = 0.7

@export_group("Étourdissement")
@export var stun_duration: float = 1.0
@export var stun_color := Color(0.25, 1.0, 0.35)
@export var stun_wobble: float = 0.12       ## amplitude du vacillement
@export var stun_hits_required: int = 4     ## nombre de coups pour étourdir
@export var stun_drain_delay: float = 0.6   ## temps sans coup avant que la jauge commence à redescendre
@export var stun_drain_rate: float = 0.8    ## coups perdus par seconde, une fois la latence passée
## Distance à laquelle l'ennemi étourdi s'affiche en vert vif (= portée de
## la commande réaction du joueur).
@export var stun_highlight_range: float = 3.0
## Ce que déclenche la commande réaction du joueur une fois étourdi :
## "finisher" (coup lourd ciblé), "spin" (toupie), "whirl" (la taupe le tient
## et tourne sur elle-même), "slam" (attrapé et fracassé au sol).
@export var reaction: String = "spin"

var player: CharacterBody3D = null
@onready var mesh: MeshInstance3D = $MeshInstance3D
@onready var health_bar: Node3D = $HealthBar
@onready var stun_bar: Node3D = get_node_or_null("StunBar")
@onready var hurt_box: Area3D = $HurtBox
## Zone de coup de l'ennemi (absente chez le tireur, qui tire des projectiles)
@onready var attack_box: Area3D = get_node_or_null("AttackBox")

var state: State = State.IDLE
var health: int

var _t: float = 0.0                  ## temps passé dans l'état courant
var _cooldown: float = 0.0           ## délai avant la prochaine attaque
var _knockback := Vector3.ZERO
var _stun_bar: float = 0.0
var _stun_idle_t: float = 0.0
var _saved_layers := Vector3i.ZERO   ## corps (calque, masque) et HurtBox (calque) pendant la saisie

var _mat: StandardMaterial3D
var _base_color: Color
var _base_scale := Vector3.ONE
var _mesh_rest_y: float = 0.0        ## hauteur de repos du mesh (le vacillement oscille autour)
var _hit_react: HitReaction = null
var _flash_tween: Tween
var _tele_tween: Tween               ## changement de couleur du télégraphe
var _loop_sound: Node = null         ## moteur / rotor en boucle, coupé à la mort
var _hit_flash: HitFlash = null      ## éclair blanc à l'impact


func _ready() -> void:
	player = get_node_or_null(player_path)
	if player == null:
		push_warning("%s : player introuvable" % name)
		set_physics_process(false)
		return
	add_to_group("enemy")
	health = max_health
	_base_scale = mesh.scale
	_hit_react = HitReaction.attach(mesh)
	_mesh_rest_y = mesh.position.y
	var base := mesh.get_active_material(0)
	_mat = base.duplicate() if base != null else StandardMaterial3D.new()
	mesh.material_override = _mat
	_base_color = _mat.albedo_color

	health_bar.set_ratio(1.0)
	if attack_box != null:
		attack_box.monitoring = false
	_setup()
	# Après _setup : le modèle de machine et ses matériaux existent
	_hit_flash = HitFlash.new(mesh)
	var shadow := ContactShadow.new()
	shadow.radius = contact_shadow_radius
	add_child(shadow)


func _physics_process(delta: float) -> void:
	_t += delta
	if _cooldown > 0.0:
		_cooldown = maxf(_cooldown - delta, 0.0)
	_drain_stun(delta)

	match state:
		State.DEAD, State.GRABBED:
			return   # mort, ou porté par le joueur : rien ne bouge seul
		State.HURT:
			_hurt(delta)
		State.STUNNED:
			_stunned()
		_:
			_state_process(delta)

	_apply_gravity(delta)
	move_and_slide()


# ---------------------------------------------------------------- À SURCHARGER

## Fin du _ready propre à l'ennemi (modèle, sons, réglages). Appelé seulement
## si le joueur a été trouvé.
func _setup() -> void:
	pass


## Les états propres à l'ennemi (tout sauf HURT, STUNNED, DEAD, GRABBED).
func _state_process(_delta: float) -> void:
	pass


## État dans lequel l'ennemi reprend après un recul ou un étourdissement.
func _resume_state() -> State:
	return State.CHASE


## Point visé pour les distances et directions vers le joueur.
func _target_point() -> Vector3:
	return player.global_position


## Annule l'attaque en cours (coup reçu, étourdissement, mort).
func _interrupt_attack() -> void:
	if attack_box != null:
		attack_box.monitoring = false
	AttackToken.release(self)


## Délai sans attaque imposé au réveil d'un étourdissement.
func _cooldown_after_stun(duration: float) -> float:
	return duration


## Vrai si l'ennemi a son apparence de machine (sons de machine).
func _is_machine() -> bool:
	return false


## L'attaque réaction du joueur le touche alors qu'il est étourdi. Appelé
## avant les dégâts, pour compter aussi quand le coup l'achève.
func _on_reaction_hit() -> void:
	pass


## Juste avant le recul d'un coup reçu. Renvoie false pour ne pas reculer
## (le coup a déclenché autre chose, un étourdissement par exemple).
func _before_knockback() -> bool:
	return true


## Nettoyage propre à l'ennemi à sa mort (boulet, couloir de charge...).
func _on_death() -> void:
	pass


## Vrai pendant que l'ennemi prépare ou porte une attaque. Lu par le HUD
## pour signaler une menace hors de l'écran.
func is_threatening() -> bool:
	return false


# ---------------------------------------------------------------- ÉTATS COMMUNS

func _set_state(next: State) -> void:
	state = next
	_t = 0.0


func _hurt(delta: float) -> void:
	velocity.x = _knockback.x
	velocity.z = _knockback.z
	_knockback *= exp(-knockback_damping * delta)

	# Sans ça, un velocity.y accumulé (charge, chute) pousse l'ennemi dans
	# le sol pendant que le recul l'envoie sur le côté.
	if is_on_floor() and velocity.y < 0.0:
		velocity.y = 0.0

	if _t >= hurt_time:
		_set_state(_resume_state())


func _stunned() -> void:
	velocity.x = 0.0
	velocity.z = 0.0

	mesh.position.y = _mesh_rest_y + sin(_t * 9.0) * stun_wobble * 0.3
	mesh.rotation.z = sin(_t * 6.0) * stun_wobble

	# Vert vif seulement à portée : le joueur sait sans ambiguïté quand cliquer
	var d: float = _distance_to_player()
	_mat.albedo_color = stun_color if d <= stun_highlight_range else stun_color.darkened(0.45)

	if _t >= stun_duration:
		_reset_pose()
		_mat.albedo_color = _base_color
		_set_state(_resume_state())


## La jauge d'étourdissement redescend si le joueur arrête de frapper.
func _drain_stun(delta: float) -> void:
	if state == State.STUNNED or state == State.DEAD or _stun_bar <= 0.0:
		return
	_stun_idle_t += delta
	if _stun_idle_t >= stun_drain_delay:
		_stun_bar = maxf(_stun_bar - stun_drain_rate * delta, 0.0)
		if stun_bar != null:
			stun_bar.set_ratio(_stun_bar / float(stun_hits_required))


# ---------------------------------------------------------------- OUTILS

func _apply_gravity(delta: float) -> void:
	if is_on_floor():
		velocity.y = 0.0
	else:
		velocity.y -= gravity * delta


func _distance_to_player() -> float:
	var v: Vector3 = _target_point() - global_position
	v.y = 0.0
	return v.length()


func _dir_to_player() -> Vector3:
	var v: Vector3 = _target_point() - global_position
	v.y = 0.0
	if v.length() < 0.01:
		return -global_transform.basis.z
	return v.normalized()


func _face(dir: Vector3, delta: float) -> void:
	if dir.length() < 0.01:
		return
	var target: float = atan2(-dir.x, -dir.z)
	rotation.y = lerp_angle(rotation.y, target, turn_speed * delta)


## Remet le mesh dans sa pose de repos (télégraphe, vacillement annulés).
func _reset_pose() -> void:
	mesh.scale = _base_scale
	mesh.rotation = Vector3.ZERO
	mesh.position.y = _mesh_rest_y


func _kill_tweens() -> void:
	if _flash_tween != null and _flash_tween.is_running():
		_flash_tween.kill()
	if _tele_tween != null and _tele_tween.is_running():
		_tele_tween.kill()


# ---------------------------------------------------------------- DÉGÂTS

## damage a une valeur par défaut : les coups normaux appellent take_hit(dir),
## le poing chargé et les réactions passent leurs propres dégâts.
## breaks_stun : attaque réaction, la seule qui réveille un ennemi étourdi.
func take_hit(direction: Vector3, damage: int = damage_per_hit, breaks_stun: bool = false) -> void:
	# Tenu par le joueur : c'est Combat qui le relâche (end_grab) avant de
	# le frapper. Un coup reçu entre-temps casserait la saisie et le
	# laisserait sans collisions.
	if state == State.DEAD or state == State.GRABBED:
		return

	if state == State.STUNNED and breaks_stun:
		_on_reaction_hit()

	health -= damage
	health_bar.set_ratio(float(health) / float(max_health))
	# Image blanche d'impact, tenue pendant le gel ; le rouge prend la suite
	if _hit_flash != null:
		_hit_flash.play(self)

	if health <= 0:
		_die(direction)
		return

	# Recul visible : plus marqué pour un coup lourd
	var heavy: float = float(damage) / float(maxi(damage_per_hit, 1))
	_hit_react.play(direction, clampf(heavy, 1.0, 2.0))

	# Étourdi, il encaisse sans se réveiller
	if state == State.STUNNED and not breaks_stun:
		return

	if not _before_knockback():
		return

	# Une attaque interrompue par un coup : c'est la récompense du joueur
	_interrupt_attack()
	_reset_pose()

	# Coups légers : petit recul, l'ennemi reste à portée du combo.
	# Coups lourds (finisher, poing chargé) : recul proportionnel aux dégâts.
	_knockback = direction * knockback_force * clampf(heavy, 1.0, heavy_knockback_mult)
	_set_state(State.HURT)
	_flash()


func _flash() -> void:
	_kill_tweens()
	var step: float = flash_duration / (flash_count * 2)
	_flash_tween = create_tween()
	for i in flash_count:
		_flash_tween.tween_property(_mat, "albedo_color", flash_color, step * 0.4)
		_flash_tween.tween_property(_mat, "albedo_color", _base_color, step * 1.6)


func _die(direction: Vector3) -> void:
	if _hit_react != null:
		_hit_react.stop()
	Sfx.play("machine_death" if _is_machine() else "enemy_death", global_position)
	Sfx.stop_loop(_loop_sound)
	_loop_sound = null
	_set_state(State.DEAD)
	died.emit()
	_on_death()

	# On coupe toutes les interactions immédiatement
	_interrupt_attack()
	hurt_box.monitorable = false
	set_collision_layer_value(1, false)
	health_bar.visible = false
	if stun_bar != null:
		stun_bar.visible = false
	velocity = Vector3.ZERO

	_kill_tweens()
	_reset_pose()
	_mat.albedo_color = flash_color

	# Une machine ne s'aplatit pas : elle éclate en pièces
	if _is_machine():
		_explode(direction)
		return

	var away: Vector3 = global_position + direction * death_launch + Vector3.UP * 0.4

	var d := create_tween().set_parallel(true)
	d.tween_property(self, "global_position", away, death_time)\
		.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	d.tween_property(mesh, "scale", Vector3(1.3, 0.05, 1.3), death_time)\
		.set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_BACK)
	d.tween_property(_mat, "albedo_color:a", 0.0, death_time)

	await d.finished
	queue_free()


## Mort d'une machine : projetée un instant dans le sens du coup en
## tremblant, puis elle éclate (MachineDebris) et disparaît.
func _explode(direction: Vector3) -> void:
	var away: Vector3 = global_position + direction * death_launch * 0.35
	var t := create_tween().set_parallel(true)
	t.tween_property(self, "global_position", away, explode_delay)\
		.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	t.tween_method(_death_jitter, 0.0, 1.0, explode_delay)
	await t.finished

	var at: Vector3 = global_position
	at.y = global_position.y - _floor_offset()
	MachineDebris.burst(get_parent(), at, direction, debris_size)
	if Sfx.sounds.has("explosion"):
		Sfx.play("explosion", at, -8.0)
	var cam := get_viewport().get_camera_3d()
	if cam != null and cam.get_parent().has_method("shake"):
		cam.get_parent().shake(0.25)
	queue_free()


## Tremblement de la carcasse juste avant d'éclater.
func _death_jitter(k: float) -> void:
	var a: float = 0.06 * (1.0 - k * 0.5)
	mesh.position = Vector3(randf_range(-a, a), _mesh_rest_y + randf_range(-a, a), randf_range(-a, a))


## Distance de l'origine de l'ennemi au sol (les pièces rebondissent là).
func _floor_offset() -> float:
	var from: Vector3 = global_position + Vector3.UP * 0.2
	var q := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 6.0, 1)
	q.exclude = [get_rid()]
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return 0.0
	return maxf(global_position.y - (hit["position"] as Vector3).y, 0.0)


# ---------------------------------------------------------------- ÉTOURDISSEMENT

## Rempli par le joueur à chaque coup reçu (1 par défaut) ; une fois le
## quota atteint, déclenche l'étourdissement tout seul. Le délai avant que
## la jauge ne redescende repart à chaque coup.
func add_stun(amount: float = 1.0) -> void:
	if state == State.DEAD or state == State.STUNNED or state == State.GRABBED:
		return
	_stun_bar = clampf(_stun_bar + amount, 0.0, float(stun_hits_required))
	_stun_idle_t = 0.0
	if stun_bar != null:
		stun_bar.set_ratio(_stun_bar / float(stun_hits_required))
	if _stun_bar >= float(stun_hits_required) - 0.15:
		stun(stun_duration)


## Un ennemi étourdi est immobile et ouvert à la commande réaction.
func stun(duration: float) -> void:
	if state == State.DEAD or state == State.GRABBED:
		return
	Sfx.play("machine_stun" if _is_machine() else "stun", global_position)

	_stun_bar = 0.0
	_stun_idle_t = 0.0
	if stun_bar != null:
		stun_bar.set_ratio(0.0)

	stun_duration = duration
	_interrupt_attack()
	_reset_pose()
	velocity = Vector3.ZERO
	_cooldown = maxf(_cooldown, _cooldown_after_stun(duration))

	_set_state(State.STUNNED)
	_kill_tweens()
	_mat.albedo_color = stun_color


func is_stunned() -> bool:
	return state == State.STUNNED


func get_reaction() -> String:
	return reaction


# ---------------------------------------------------------------- SAISIE

## Le joueur l'attrape (réactions "whirl" et "slam"). Il ne bouge plus, ne
## collisionne plus et ne peut plus être frappé : c'est Combat qui le transporte.
func begin_grab() -> bool:
	if state != State.STUNNED:
		return false
	_saved_layers = Vector3i(collision_layer, collision_mask, hurt_box.collision_layer)
	collision_layer = 0
	collision_mask = 0
	hurt_box.collision_layer = 0
	velocity = Vector3.ZERO
	_reset_pose()
	_mat.albedo_color = stun_color
	_set_state(State.GRABBED)
	return true


## Relâché (juste avant le coup qui l'achève, ou lâché pendant une esquive) :
## il redevient un ennemi normal, sonné un court instant.
func end_grab() -> void:
	if state != State.GRABBED:
		return
	collision_layer = _saved_layers.x
	collision_mask = _saved_layers.y
	hurt_box.collision_layer = _saved_layers.z
	_mat.albedo_color = _base_color
	_knockback = Vector3.ZERO
	_set_state(State.HURT)

extends EnemyBase

## Ennemi kamikaze. Il ne frappe pas : il court sur le joueur et explose,
## soit en atteignant sa cible, soit en mourant.
##
## Son intérêt de design n'est pas la menace directe — il est lent et fragile —
## mais le fait qu'il transforme le SOL en problème. Le joueur ne peut plus
## rester où il veut, et le tuer au mauvais endroit lui coûte du terrain.
## C'est le seul ennemi qui rend la position du joueur plus importante que
## son timing.
##
## Il n'utilise pas le jeton d'attaque : il ne fait pas d'attaque au sens
## habituel, et l'attendre le rendrait inoffensif. Il ne s'étourdit jamais.
##
## Vie, recul, clignotement : voir EnemyBase. Sa mort est à lui : il explose.

@export var blast_scene: PackedScene

@export_group("Détection")
@export var trigger_range: float = 1.6   ## distance à laquelle il s'amorce

@export_group("Déplacement")
@export var chase_speed: float = 3.4
@export var accel: float = 9.0

@export_group("Amorçage")
@export var prime_time: float = 0.45     ## il se gonfle avant d'exploser
@export var prime_scale: float = 1.55
## Taille de l'ennemi : tout le corps (modèle, collisions, zones de coup)
## est mis à l'échelle ; les barres de vie gardent leur taille à l'écran.
@export var size_scale: float = 1.4

@export_group("Couleurs")
@export var prime_color := Color(1.0, 0.4, 0.1)
@export var pulse_base: float = 2.5      ## pulsation au repos, en Hz
@export var pulse_near: float = 11.0     ## pulsation quand il est proche

var _pulse_t: float = 0.0


func _init() -> void:
	max_health = 2          # fragile : il doit mourir vite
	detect_range = 11.0
	lose_range = 15.0
	turn_speed = 5.0
	knockback_force = 4.0
	knockback_damping = 9.0
	hurt_time = 0.3
	contact_shadow_radius = 0.6


func _setup() -> void:
	_apply_size()
	trigger_range *= lerpf(1.0, size_scale, 0.6)   # il s'amorce un peu plus loin, à sa taille


func _state_process(delta: float) -> void:
	match state:
		State.IDLE:
			_idle()
		State.CHASE:
			_chase(delta)
		State.PRIMED:
			_primed(delta)
	_pulse(delta)


# ---------------------------------------------------------------- ÉTATS

func _idle() -> void:
	velocity.x = 0.0
	velocity.z = 0.0
	if always_aggro or _distance_to_player() < detect_range:
		_set_state(State.CHASE)


func _chase(delta: float) -> void:
	var d: float = _distance_to_player()

	if not always_aggro and d > lose_range:
		_set_state(State.IDLE)
		return

	if d <= trigger_range:
		Sfx.play("bomber_fuse", global_position)
		_set_state(State.PRIMED)
		return

	var dir: Vector3 = _dir_to_player()
	velocity.x = move_toward(velocity.x, dir.x * chase_speed, accel * delta)
	velocity.z = move_toward(velocity.z, dir.z * chase_speed, accel * delta)
	_face(dir, delta)


## Il se fige et se gonfle. Ce temps d'arrêt est ce qui rend l'explosion
## esquivable : sans lui, atteindre le joueur voudrait dire le toucher.
func _primed(delta: float) -> void:
	velocity.x = move_toward(velocity.x, 0.0, 20.0 * delta)
	velocity.z = move_toward(velocity.z, 0.0, 20.0 * delta)

	var k: float = _t / maxf(prime_time, 0.01)
	var s: float = lerpf(1.0, prime_scale, k)
	mesh.scale = _base_scale * Vector3(s, s * 0.85, s)
	_mat.albedo_color = _base_color.lerp(prime_color, k)

	if _t >= prime_time:
		_detonate()


## Pulsation cardiaque : lente de loin, frénétique de près. Le joueur entend
## le danger monter sans avoir besoin de regarder l'ennemi.
func _pulse(delta: float) -> void:
	if state != State.IDLE and state != State.CHASE:
		return

	var d: float = _distance_to_player()
	var near: float = 1.0 - clampf(d / maxf(detect_range, 0.01), 0.0, 1.0)
	_pulse_t += delta * lerpf(pulse_base, pulse_near, near)

	var p: float = (sin(_pulse_t) + 1.0) * 0.5
	_mat.albedo_color = _base_color.lerp(prime_color, p * 0.45 * near)

	var s: float = 1.0 + p * 0.06 * near
	mesh.scale = _base_scale * Vector3(s, 1.0 / s, s)


# ---------------------------------------------------------------- SURCHARGES

## Amorcé, il ne réagit plus aux coups : l'explosion part quoi qu'il arrive.
func take_hit(direction: Vector3, damage: int = damage_per_hit, breaks_stun: bool = false) -> void:
	if state == State.PRIMED:
		return
	super.take_hit(direction, damage, breaks_stun)


## Il ne s'étourdit jamais : la jauge ne se remplit pas.
func add_stun(_amount: float = 1.0) -> void:
	pass


func stun(_duration: float) -> void:
	pass


func is_threatening() -> bool:
	return state == State.PRIMED


## Mort par les coups du joueur : il explose quand même. C'est tout l'intérêt
## de l'ennemi — le tuer ne suffit pas, il faut le tuer AU BON ENDROIT.
func _die(_direction: Vector3) -> void:
	if _hit_react != null:
		_hit_react.stop()
	_detonate()


# ---------------------------------------------------------------- EXPLOSION

func _detonate() -> void:
	if state == State.DEAD:
		return
	_set_state(State.DEAD)
	died.emit()
	Sfx.play("enemy_death", global_position)
	_kill_tweens()

	if blast_scene != null:
		var z: Node3D = blast_scene.instantiate()
		get_tree().current_scene.add_child(z)
		# Posée au sol sous l'ennemi, pas à sa hauteur : la zone est une
		# surface, elle doit être lisible depuis la caméra isométrique.
		z.global_position = Vector3(global_position.x, _ground_y(), global_position.z)

	hurt_box.monitorable = false
	set_collision_layer_value(1, false)
	health_bar.visible = false
	velocity = Vector3.ZERO

	var t := create_tween().set_parallel(true)
	t.tween_property(mesh, "scale", Vector3(0.05, 0.05, 0.05), 0.14)\
		.set_ease(Tween.EASE_IN)
	t.tween_property(_mat, "albedo_color:a", 0.0, 0.14)

	await t.finished
	queue_free()


func _ground_y() -> float:
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(
		global_position + Vector3.UP * 1.0,
		global_position + Vector3.DOWN * 3.0
	)
	q.exclude = [get_rid()]
	var hit := space.intersect_ray(q)
	return hit.position.y + 0.02 if not hit.is_empty() else global_position.y


## Agrandit tout l'ennemi d'un coup (même principe que le corps à corps).
func _apply_size() -> void:
	if is_equal_approx(size_scale, 1.0):
		return
	scale = Vector3.ONE * size_scale
	for bar in [get_node_or_null("HealthBar"), get_node_or_null("StunBar")]:
		if bar != null:
			(bar as Node3D).scale /= size_scale

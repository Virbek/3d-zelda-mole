extends Node3D
class_name ElasticHook

## PROTOTYPE « élastique » (scène ElasticDemo) : le poing s'accroche à
## l'ennemi visé, le fil se rétracte et catapulte la taupe sur lui, le choc
## la fait rebondir en l'air, et de là on accroche le suivant.
## Plus on enchaîne sans retomber au sol, plus ça va vite et plus ça frappe
## fort. Retomber trop longtemps, rater ou se faire toucher casse la chaîne.
##
## S'ajoute comme enfant du Player. Ne touche pas au combat existant : il
## attend que Combat ait fini son geste en cours pour accrocher.
##
## Touche : E, ou R1 / RB à la manette (action « elastic_hook », créée ici
## si le projet ne la définit pas).

signal chain_changed(count: int)
signal chain_broken(final_count: int)

const ACTION := &"elastic_hook"

@export_group("Visée")
@export var hook_range: float = 13.0
@export var aim_weight: float = 2.5          ## alignement avec la visée, face à la distance
@export var max_aim_angle: float = 75.0      ## degrés autour de la direction du stick
@export var repeat_penalty: float = 1.5      ## le dernier ennemi frappé passe après les autres

@export_group("Catapulte")
@export var hook_time: float = 0.07          ## le poing file jusqu'à l'ennemi
@export var pull_start_speed: float = 6.0
@export var pull_accel: float = 160.0        ## l'élastique accélère : départ mou, arrivée violente
@export var pull_max_speed: float = 26.0
@export var arrive_distance: float = 1.3     ## l'impact a lieu à cette distance (horizontale)
@export var pull_timeout: float = 0.9
@export var input_buffer: float = 0.18       ## appui mémorisé pendant une catapulte

@export_group("Rebond")
@export var bounce_up: float = 7.5
@export var bounce_back: float = 3.0
@export var land_grace: float = 0.3          ## au sol : délai pour relancer avant que la chaîne retombe

@export_group("Tension (chaîne)")
@export var speed_per_link: float = 0.12     ## +12 % de vitesse de catapulte par maillon
@export var max_speed_mult: float = 1.8
@export var base_damage: int = 2
@export var damage_every: int = 3            ## +1 dégât tous les N maillons
@export var hit_stop_base: float = 0.045
@export var hit_stop_per_link: float = 0.006
@export var hit_stop_max: float = 0.1
## Vitesse du temps pendant le gel. Pas 0 : à temps nul, un ennemi qui se
## déplace pendant le gel (projeté par le coup) se retrouve à une position
## invalide (NaN).
@export var hit_stop_scale: float = 0.03
@export var shake_base: float = 0.18
@export var shake_per_link: float = 0.04
@export var color_low := Color(1.0, 0.85, 0.25)
@export var color_high := Color(1.0, 0.2, 0.1)
@export var links_for_max: int = 10          ## maillons pour la couleur et la vitesse max

enum Phase { IDLE, HOOK, PULL }

var player: CharacterBody3D
var rig: Node3D
var combat: Node

var _phase: Phase = Phase.IDLE
var _phase_t: float = 0.0
var _target: Node3D = null
var _candidate: Node3D = null
var _last_hit: Node3D = null
var _chain: int = 0
var _ground_t: float = 0.0
var _buffer_t: float = 0.0
var _pull_speed: float = 0.0
var _last_health: int = 0
var _saved_punch_height: float = 0.0

# Poing du rig (on réutilise le poing chargé : il file, tient, puis revient)
var _fist_k: float = -1.0       ## progression rig en cours de retour, -1 = rien
var _fist_rate: float = 0.0     ## progression par seconde pendant le retour

# Visuels
var _reticle: MeshInstance3D
var _reticle_mat: StandardMaterial3D
var _rope: MeshInstance3D
var _rope_mat: StandardMaterial3D
var _chain_label: Label
var _chain_tween: Tween


func _ready() -> void:
	player = get_parent() as CharacterBody3D
	# Ajouté avant que le joueur soit prêt : ses @onready (rig, combat) ne
	# sont pas encore remplis
	set_physics_process(false)
	if not player.is_node_ready():
		await player.ready
	rig = player.get("rig")
	combat = player.get("combat")
	_ensure_action()
	_build_visuals()
	_last_health = int(player.get("health"))
	player.health_changed.connect(_on_health_changed)
	set_physics_process(true)


# ---------------------------------------------------------------- BOUCLE

func _physics_process(delta: float) -> void:
	if player.is_dead():
		_abort()
		_reticle.visible = false
		return

	if Input.is_action_just_pressed(ACTION):
		_buffer_t = input_buffer
	_buffer_t = maxf(_buffer_t - delta, 0.0)

	match _phase:
		Phase.IDLE:
			_candidate = _find_target()
			_update_chain_decay(delta)
			if _buffer_t > 0.0 and _can_hook():
				_buffer_t = 0.0
				_start_hook()
		Phase.HOOK:
			_process_hook(delta)
		Phase.PULL:
			_process_pull(delta)

	_update_fist(delta)
	_update_reticle()
	_update_rope()


func _can_hook() -> bool:
	if not player.controls_enabled or player.is_dodging:
		return false
	return not (combat.is_attacking or combat.is_charging or combat.is_punching
		or combat.is_spinning or combat.is_slamming or combat.is_movement_locked)


## Ennemi le mieux placé : dans la direction du stick (ou devant la taupe),
## pas trop loin. Le dernier frappé passe après les autres, pour enchaîner.
func _find_target() -> Node3D:
	var input := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var aim := Vector3(input.x, 0.0, input.y).rotated(Vector3.UP, player.camera_yaw())
	var has_aim: bool = aim.length_squared() > 0.04
	if not has_aim:
		aim = -player.global_transform.basis.z
	aim.y = 0.0
	aim = aim.normalized()
	var max_cos: float = cos(deg_to_rad(max_aim_angle if has_aim else 180.0))

	var best: Node3D = null
	var best_score: float = INF
	for n in get_tree().get_nodes_in_group("enemy"):
		var e := n as Node3D
		if e == null or not _is_alive(e):
			continue
		var to: Vector3 = e.global_position - player.global_position
		to.y = 0.0
		var d: float = to.length()
		if d > hook_range or d < 0.3:
			continue
		var c: float = aim.dot(to / d)
		if c < max_cos:
			continue
		var score: float = d / hook_range + aim_weight * (1.0 - c) * 0.5
		if e == _last_hit:
			score += repeat_penalty
		if score < best_score:
			best_score = score
			best = e
	return best


func _is_alive(e: Node3D) -> bool:
	if not is_instance_valid(e) or not e.is_inside_tree():
		return false
	var h: Variant = e.get("health")
	return h == null or int(h) > 0


# ---------------------------------------------------------------- GESTE

func _start_hook() -> void:
	_target = _candidate
	if _target == null:
		_whiff()
		return
	_phase = Phase.HOOK
	_phase_t = 0.0
	player.external_motion = true
	player.is_invulnerable = true
	_face(_target.global_position - player.global_position)

	# Le poing droit file vers l'ennemi (poing chargé du rig), à sa hauteur
	_saved_punch_height = float(rig.get("punch_height"))
	rig.set("punch_height", -0.2)
	rig.call("set_forced_magnet", _target)
	rig.call("end_punch")
	rig.call("play_punch", 1.0, _target.global_position)
	_fist_k = -1.0
	Sfx.play_ui("swing", -4.0)


func _process_hook(delta: float) -> void:
	_phase_t += delta
	if not _is_alive(_target):
		_end_pull()
		return
	# Suspendu un instant pendant que le poing part : on sent l'accroche
	player.velocity *= exp(-12.0 * delta)
	player.move_and_slide()
	var k: float = clampf(_phase_t / maxf(hook_time, 0.01), 0.0, 1.0)
	rig.call("set_punch_progress", k * _out_frac())
	if k >= 1.0:
		_phase = Phase.PULL
		_phase_t = 0.0
		_pull_speed = pull_start_speed * _speed_mult()


func _process_pull(delta: float) -> void:
	_phase_t += delta
	if not _is_alive(_target):
		_end_pull()
		return
	var to: Vector3 = _target.global_position - player.global_position
	var flat := Vector3(to.x, 0.0, to.z)
	if flat.length() <= arrive_distance:
		_impact()
		return

	# L'élastique se rétracte : de plus en plus vite
	var mult: float = _speed_mult()
	_pull_speed = move_toward(_pull_speed, pull_max_speed * mult, pull_accel * mult * delta)
	player.velocity = to.normalized() * _pull_speed
	_face(to)
	player.move_and_slide()
	rig.call("set_punch_progress", (_out_frac() + _hold_end_frac()) * 0.5)

	# Bloqué contre un obstacle : on frappe si on est presque arrivé, sinon on lâche
	var stuck: bool = _phase_t > 0.12 and player.get_real_velocity().length() < 2.0
	if stuck or _phase_t > pull_timeout:
		if flat.length() <= arrive_distance * 1.8:
			_impact()
		else:
			_end_pull()
			_break_chain()


func _impact() -> void:
	var to: Vector3 = _target.global_position - player.global_position
	to.y = 0.0
	var dir: Vector3 = to.normalized() if to.length() > 0.01 else -player.global_transform.basis.z

	_chain += 1
	chain_changed.emit(_chain)
	_show_chain()

	var dmg: int = base_damage + (_chain - 1) / maxi(damage_every, 1)
	if _target.has_method("take_hit"):
		_target.take_hit(dir, dmg)
	rig.call("hit_impact", 1.0)

	HitStop.hit(minf(hit_stop_base + hit_stop_per_link * _chain, hit_stop_max), hit_stop_scale)
	var cam := get_viewport().get_camera_3d()
	if cam != null and cam.get_parent().has_method("shake"):
		cam.get_parent().shake(shake_base + shake_per_link * minf(_chain, links_for_max))
	var key: String = "punch_%d" % (1 + randi() % 3)
	Sfx.play(key if Sfx.sounds.has(key) else "hit_light", _target.global_position)

	_last_hit = _target
	_end_pull()

	# Le choc renvoie la taupe en l'air : c'est là qu'on accroche le suivant.
	# Un premier déplacement tout de suite décolle du sol (sinon le joueur,
	# encore « au sol », écraserait la vitesse verticale).
	player.velocity = -dir * bounce_back + Vector3.UP * bounce_up
	player.move_and_slide()
	_ground_t = 0.0

	# Le poing revient (fin du poing chargé du rig)
	_fist_k = _out_frac()
	_fist_rate = (1.0 - _fist_k) / maxf((float(rig.get("punch_hold_time")) + float(rig.get("punch_back_time"))), 0.05)


## Rien à accrocher : le poing part dans le vide et revient. La chaîne casse.
func _whiff() -> void:
	rig.call("end_punch")
	var dest: Vector3 = player.global_position - player.global_transform.basis.z * 4.0
	rig.call("set_forced_magnet", null)
	rig.call("play_punch", 1.0, dest)
	_fist_k = 0.0
	_fist_rate = 1.0 / maxf(_punch_total(), 0.05)
	Sfx.play_ui("swing", -8.0)
	_break_chain()


func _end_pull() -> void:
	_phase = Phase.IDLE
	_target = null
	player.external_motion = false
	player.is_invulnerable = false
	rig.call("set_forced_magnet", null)
	rig.set("punch_height", _saved_punch_height)
	if _fist_k < 0.0:
		# Pas d'impact (cible perdue) : le poing revient depuis où il est
		_fist_k = _out_frac()
		_fist_rate = (1.0 - _fist_k) / maxf(float(rig.get("punch_back_time")), 0.05)


func _abort() -> void:
	if _phase != Phase.IDLE:
		_end_pull()
	if _fist_k >= 0.0:
		rig.call("end_punch")
		_fist_k = -1.0
	_break_chain()


func _update_fist(delta: float) -> void:
	if _fist_k < 0.0 or _phase != Phase.IDLE:
		return
	_fist_k += _fist_rate * delta
	if _fist_k >= 1.0:
		_fist_k = -1.0
		rig.call("end_punch")
		return
	rig.call("set_punch_progress", _fist_k)


# ---------------------------------------------------------------- CHAÎNE

func _update_chain_decay(delta: float) -> void:
	if _chain == 0:
		return
	if player.is_on_floor():
		_ground_t += delta
		if _ground_t >= land_grace:
			_break_chain()
	else:
		_ground_t = 0.0


func _break_chain() -> void:
	if _chain == 0:
		return
	var final: int = _chain
	_chain = 0
	_last_hit = null
	chain_broken.emit(final)
	_hide_chain(final)


func _on_health_changed(current: int, _maximum: int) -> void:
	if current < _last_health:
		_break_chain()
	_last_health = current


func _speed_mult() -> float:
	return minf(1.0 + speed_per_link * _chain, max_speed_mult)


func _tension_color() -> Color:
	return color_low.lerp(color_high, clampf(float(_chain) / maxf(links_for_max, 1), 0.0, 1.0))


# ---------------------------------------------------------------- OUTILS

func _punch_total() -> float:
	return float(rig.get("punch_out_time")) + float(rig.get("punch_hold_time")) + float(rig.get("punch_back_time"))


func _out_frac() -> float:
	return float(rig.get("punch_out_time")) / maxf(_punch_total(), 0.01)


func _hold_end_frac() -> float:
	return (float(rig.get("punch_out_time")) + float(rig.get("punch_hold_time"))) / maxf(_punch_total(), 0.01)


func _face(dir: Vector3) -> void:
	dir.y = 0.0
	if dir.length() > 0.01:
		player.rotation.y = atan2(-dir.x, -dir.z)


func _ensure_action() -> void:
	if InputMap.has_action(ACTION):
		return
	InputMap.add_action(ACTION)
	var key := InputEventKey.new()
	key.physical_keycode = KEY_E
	InputMap.action_add_event(ACTION, key)
	var pad := InputEventJoypadButton.new()
	pad.button_index = JOY_BUTTON_RIGHT_SHOULDER
	InputMap.action_add_event(ACTION, pad)


# ---------------------------------------------------------------- VISUELS

func _build_visuals() -> void:
	# Anneau au sol sous l'ennemi qui sera accroché
	_reticle = MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.62
	torus.outer_radius = 0.78
	torus.rings = 24
	torus.ring_segments = 6
	_reticle.mesh = torus
	_reticle_mat = _unshaded(color_low)
	_reticle.material_override = _reticle_mat
	_reticle.top_level = true
	_reticle.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_reticle.visible = false
	add_child(_reticle)

	# L'élastique : du buste au poing, plus fin quand il est tendu
	_rope = MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 1.0
	cyl.bottom_radius = 1.0
	cyl.height = 1.0
	cyl.radial_segments = 8
	cyl.rings = 1
	_rope.mesh = cyl
	_rope_mat = _unshaded(color_low)
	_rope.material_override = _rope_mat
	_rope.top_level = true
	_rope.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_rope.visible = false
	add_child(_rope)

	# Compteur de chaîne et aide
	var layer := CanvasLayer.new()
	layer.layer = 5
	add_child(layer)
	_chain_label = Label.new()
	_chain_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_chain_label.offset_top = 70
	_chain_label.offset_left = -200
	_chain_label.offset_right = 200
	_chain_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_chain_label.add_theme_font_size_override("font_size", 52)
	_chain_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_chain_label.add_theme_constant_override("outline_size", 10)
	_chain_label.modulate.a = 0.0
	layer.add_child(_chain_label)
	var help := Label.new()
	help.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	help.offset_left = 20
	help.offset_top = -70
	help.offset_bottom = -20
	help.add_theme_font_size_override("font_size", 18)
	help.add_theme_color_override("font_outline_color", Color.BLACK)
	help.add_theme_constant_override("outline_size", 6)
	help.text = "E / R1 : accrocher l'ennemi entouré (le stick choisit lequel)\nRappuie pendant le rebond pour enchaîner sans toucher le sol"
	layer.add_child(help)


func _unshaded(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = c
	return m


func _update_reticle() -> void:
	var t: Node3D = _target if _phase != Phase.IDLE else _candidate
	_reticle.visible = t != null and _is_alive(t)
	if not _reticle.visible:
		return
	var p: Vector3 = t.global_position
	p.y = player.global_position.y - 0.45 if player.is_on_floor() else p.y - 0.4
	_reticle.global_position = p
	var pulse: float = 1.0 + 0.08 * sin(Time.get_ticks_msec() * 0.012)
	_reticle.scale = Vector3.ONE * pulse * (0.85 if _phase != Phase.IDLE else 1.0)
	_reticle_mat.albedo_color = _tension_color()


func _update_rope() -> void:
	var active: bool = _phase != Phase.IDLE
	_rope.visible = active
	if not active:
		return
	var body: Node3D = rig.get("body")
	var hand: Node3D = rig.get("hand_r")
	var a: Vector3 = body.global_position
	var b: Vector3 = hand.global_position
	var d: Vector3 = b - a
	var length: float = d.length()
	if length < 0.05:
		_rope.visible = false
		return
	var y: Vector3 = d / length
	var x: Vector3 = y.cross(Vector3.UP)
	if x.length() < 0.01:
		x = y.cross(Vector3.RIGHT)
	x = x.normalized()
	var z: Vector3 = x.cross(y)
	# Plus il est tendu, plus il est fin
	var r: float = clampf(0.09 / sqrt(maxf(length, 0.3)), 0.025, 0.08)
	_rope.global_transform = Transform3D(Basis(x * r, y * length, z * r), (a + b) * 0.5)
	_rope_mat.albedo_color = _tension_color()


func _show_chain() -> void:
	_chain_label.text = "CHAÎNE ×%d" % _chain
	_chain_label.add_theme_color_override("font_color", _tension_color())
	_chain_label.pivot_offset = _chain_label.size * 0.5
	if _chain_tween != null and _chain_tween.is_valid():
		_chain_tween.kill()
	_chain_label.modulate.a = 1.0
	_chain_label.scale = Vector2.ONE * 1.5
	_chain_tween = create_tween()
	_chain_tween.tween_property(_chain_label, "scale", Vector2.ONE, 0.15) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _hide_chain(final: int) -> void:
	if final < 2:
		_chain_label.modulate.a = 0.0
		return
	_chain_label.text = "Chaîne de %d !" % final
	if _chain_tween != null and _chain_tween.is_valid():
		_chain_tween.kill()
	_chain_tween = create_tween()
	_chain_tween.tween_interval(0.6)
	_chain_tween.tween_property(_chain_label, "modulate:a", 0.0, 0.4)

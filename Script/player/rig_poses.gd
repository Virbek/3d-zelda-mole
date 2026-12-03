class_name RigPoses
extends RefCounted

## Poses scriptées du rig : la taupe lève l'objet obtenu (une main, ou deux
## mains au-dessus d'un coffre), ou prend les poses du coffre (mains sur le
## couvercle, buste penché). Pendant une pose, le rig ne simule plus rien :
## ces tweens placent eux-mêmes le corps et les mains, jusqu'à end_present().
##
## Les tweens tournent même jeu en pause : le coffre fige le monde pendant
## la présentation. Module du PlayerRig, qui garde les points d'entrée
## publics (present_item, pose_hands...) appelés par le coffre et le socle.

var _rig: PlayerRig
var _present_item: Node3D = null


func _init(rig: PlayerRig) -> void:
	_rig = rig


## Lève la main droite au-dessus de la tête, ouverte, paume vers le ciel,
## cambre le buste et fait flotter `item` au creux de la paume. Les tweens
## tournent même jeu en pause : le coffre fige le monde pendant la
## présentation. Le rig ne simule plus rien jusqu'à end_present().
func present_item(item: Node3D) -> Tween:
	_rig.set_presenting(true)
	_rig.clear_charge_glow()
	var yaw := Basis(Vector3.UP, _rig.player.rotation.y)
	var fwd: Vector3 = yaw * Vector3.FORWARD
	var center: Vector3 = _rig.body.global_position
	var fist_r: Vector3 = center + yaw * Vector3(0.12, _rig.present_fist_height, -0.05)
	var fist_l: Vector3 = center + yaw * Vector3(-0.5, -0.1, 0.05)

	# Paume vers le ciel : le dessous du gantelet (-Y) regarde en haut, les
	# doigts (-Z) pointent vers l'avant et un peu vers l'extérieur.
	var fingers: Vector3 = (fwd + yaw * Vector3.RIGHT * 0.35).normalized()
	var palm_basis := Basis.looking_at(fingers, Vector3.DOWN)
	var palm_center: Vector3 = fist_r
	var g_r: Gauntlet = _rig.gauntlets.right if _rig.gauntlets != null else null
	if g_r != null:
		g_r.set_open(true)
		var parent_rot: Basis = (g_r.get_parent() as Node3D).global_basis.orthonormalized()
		var local_q: Quaternion = (parent_rot.inverse() * palm_basis).get_rotation_quaternion()
		palm_center = fist_r + palm_basis * (Vector3(0.0, -0.12, -0.1) * _rig.gauntlet_scale)
		var gt := _rig.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
		gt.tween_property(g_r, "quaternion", local_q, 0.25)
		_rig.gauntlets.set_aim(g_r, fingers)   # reprise douce au retour
	var item_pos: Vector3 = palm_center + Vector3.UP * _rig.present_item_height

	_present_item = item
	_rig.add_child(item)
	item.top_level = true
	item.global_position = palm_center
	item.scale = Vector3.ONE * 0.01

	var t := _rig.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS).set_parallel(true)
	t.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	t.tween_property(_rig.hand_r, "global_position", fist_r, 0.3)
	t.tween_property(_rig.hand_l, "global_position", fist_l, 0.3)
	t.tween_property(_rig.body, "global_position", center + Vector3.UP * 0.06, 0.3)
	t.tween_property(_rig.body, "rotation", Vector3(deg_to_rad(_rig.present_lean_degrees), _rig.player.rotation.y, 0.0), 0.3)
	# L'objet jaillit de la paume un peu après le bras
	t.tween_property(item, "global_position", item_pos, 0.35).set_delay(0.15)
	t.tween_property(item, "scale", Vector3.ONE * _rig.present_item_scale, 0.35).set_delay(0.15)
	# Rotation lente + léger flottement ; les tweens vivent et meurent avec lui
	var spin := item.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS).set_loops()
	spin.tween_property(item, "rotation:y", TAU, 3.0).as_relative()
	var bob := item.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS).set_loops()
	bob.tween_interval(0.5)
	bob.tween_property(item, "global_position:y", item_pos.y + 0.05, 0.8).set_trans(Tween.TRANS_SINE)
	bob.tween_property(item, "global_position:y", item_pos.y, 0.8).set_trans(Tween.TRANS_SINE)
	return t


# ---------------------------------------------------------------- POSES SCRIPTÉES

## Le rig cesse de simuler : corps et mains sont placés par pose_* /
## place_hands (coffre). Se termine par end_present(), comme present_item.
func pose_begin() -> void:
	_rig.set_presenting(true)
	_rig.clear_charge_glow()
	_rig.reset_tether_bows()
	if _rig.gauntlets != null:
		_rig.gauntlets.set_open(true)


## Place les poings directement (suivi d'un objet animé, ex. couvercle).
func place_hands(left: Vector3, right: Vector3) -> void:
	_rig.hand_l.global_position = left
	_rig.hand_r.global_position = right


## Buste penché (degrés, + = en avant), abaissé de drop et avancé de forward.
func pose_body(lean_forward_deg: float, drop: float, forward: float, time: float) -> Tween:
	var fwd: Vector3 = -_rig.player.global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var pos: Vector3 = _rig.player.global_position + Vector3.UP * (_rig.body_height - drop) + fwd * forward
	var t := _rig.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS).set_parallel(true)
	t.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	t.tween_property(_rig.body, "global_position", pos, time)
	# +X = haut du corps vers l'arrière : pencher en avant = rotation négative
	t.tween_property(_rig.body, "rotation", Vector3(-deg_to_rad(lean_forward_deg), _rig.player.rotation.y, 0.0), time)
	return t


## Poings vers left / right, et buste dans la pose donnée, en time secondes.
## look_at : point visé par les doigts (INF = orientation inchangée).
## palm_down : paumes vers le sol (prise sur un dessus), sinon face à face.
func pose_hands(left: Vector3, right: Vector3, time: float, lean_forward_deg: float = 0.0, drop: float = 0.0, forward: float = 0.0, look_target: Vector3 = Vector3.INF, palm_down: bool = false) -> Tween:
	var t := pose_body(lean_forward_deg, drop, forward, time)
	t.tween_property(_rig.hand_l, "global_position", left, time)
	t.tween_property(_rig.hand_r, "global_position", right, time)
	if look_target.is_finite():
		var mid: Vector3 = (left + right) * 0.5
		var out_l: Vector3 = Vector3.UP if palm_down else Vector3(left.x - mid.x, 0.0, left.z - mid.z)
		var out_r: Vector3 = Vector3.UP if palm_down else Vector3(right.x - mid.x, 0.0, right.z - mid.z)
		if _rig.gauntlets != null:
			_rig.gauntlets.tween_to(t, look_target - left, out_l, look_target - right, out_r, time)
	return t


## Comme present_item, mais l'objet sort de `from` (le fond du coffre) tenu
## à deux mains : les poings remontent ensemble au-dessus de la tête et
## l'objet flotte juste au-dessus d'eux.
func present_item_two_hands(item: Node3D, from: Vector3) -> Tween:
	_rig.set_presenting(true)
	_rig.reset_tether_bows()
	var yaw := Basis(Vector3.UP, _rig.player.rotation.y)
	var right: Vector3 = yaw * Vector3.RIGHT
	var center: Vector3 = _rig.player.global_position + Vector3.UP * _rig.body_height
	var top: Vector3 = center + Vector3.UP * _rig.present_fist_height
	var item_pos: Vector3 = top + Vector3.UP * (_rig.present_item_height + 0.1)

	_present_item = item
	_rig.add_child(item)
	item.top_level = true
	item.global_position = from
	item.scale = Vector3.ONE * _rig.present_item_scale * 0.6

	var t := _rig.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS).set_parallel(true)
	t.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	t.tween_property(_rig.hand_l, "global_position", top - right * 0.15, 0.4)
	t.tween_property(_rig.hand_r, "global_position", top + right * 0.15, 0.4)
	# Doigts tournés vers l'objet, paumes face à face sous lui
	if _rig.gauntlets != null:
		_rig.gauntlets.set_open(true)
	if _rig.gauntlets != null:
		_rig.gauntlets.tween_to(t, item_pos - (top - right * 0.15), -right, item_pos - (top + right * 0.15), right, 0.4)
	t.tween_property(_rig.body, "global_position", center + Vector3.UP * 0.06, 0.4)
	t.tween_property(_rig.body, "rotation", Vector3(deg_to_rad(_rig.present_lean_degrees), _rig.player.rotation.y, 0.0), 0.4)
	# L'objet monte avec les poings, un rien en retard, et grossit
	t.tween_property(item, "global_position", item_pos, 0.45).set_delay(0.04)
	t.tween_property(item, "scale", Vector3.ONE * _rig.present_item_scale, 0.45).set_delay(0.04)
	var spin := item.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS).set_loops()
	spin.tween_property(item, "rotation:y", TAU, 3.0).as_relative()
	var bob := item.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS).set_loops()
	bob.tween_interval(0.6)
	bob.tween_property(item, "global_position:y", item_pos.y + 0.05, 0.8).set_trans(Tween.TRANS_SINE)
	bob.tween_property(item, "global_position:y", item_pos.y, 0.8).set_trans(Tween.TRANS_SINE)
	return t


## Fin de la présentation : l'objet disparaît, le corps se redresse puis le
## rig reprend la main. Les poings rejoignent leur place en arc.
func end_present() -> Tween:
	var t := _rig.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS).set_parallel(true)
	if _present_item != null and is_instance_valid(_present_item):
		t.tween_property(_present_item, "scale", Vector3.ONE * 0.01, 0.15).set_ease(Tween.EASE_IN)
	t.tween_property(_rig.body, "global_position", _rig.body_center(), 0.18)
	t.tween_property(_rig.body, "rotation", Vector3(0.0, _rig.player.rotation.y, 0.0), 0.18)
	t.chain().tween_callback(func() -> void:
		if _present_item != null and is_instance_valid(_present_item):
			_present_item.queue_free()
		_present_item = null
		if _rig.gauntlets != null:
			_rig.gauntlets.set_open(false)
		_rig.resume_after_pose()
	)
	return t

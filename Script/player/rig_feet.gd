class_name RigFeet
extends RefCounted

## Pieds du rig : où les poser, quand faire un pas, à quel rythme.
##
## Chaque pied reste planté au sol jusqu'à ce qu'il soit trop loin de sa
## place de repos (step_threshold) ; il fait alors un pas en arc. Un seul
## pied en l'air à la fois, sauf au départ de l'esquive où les deux décollent
## ensemble (ça fait un bond). Les pieds marchent normalement même pendant
## le poing chargé : le joueur reste au sol, seul son bras part.
##
## Les réglages restent exportés sur le rig (groupes « Pieds », « Sprint »,
## « Esquive », « Ressenti des pas ») : ce module les lit sur lui.


class Foot:
	var node: Node3D
	var side: float = 1.0
	var planted := Vector3.ZERO
	var stepping := false
	var t := 0.0
	var from := Vector3.ZERO
	var to := Vector3.ZERO
	var dur_k := 1.0   ## variation de durée tirée à chaque pas


var feet: Array[Foot] = []

var _rig: PlayerRig
var _player: CharacterBody3D
var _was_dodging := false
## Bruit de pas : variante jouée en dernier (step_1..3)
var _step_variant: int = 0


static func create(rig: PlayerRig, player: CharacterBody3D, foot_l: Node3D, foot_r: Node3D) -> RigFeet:
	var legs := RigFeet.new()
	legs._rig = rig
	legs._player = player
	for data in [[foot_l, -1.0], [foot_r, 1.0]]:
		var f := Foot.new()
		f.node = data[0]
		f.side = data[1]
		legs.feet.append(f)
	legs.snap()
	return legs


## Repose les deux pieds à leur place de repos, sans pas en cours.
func snap() -> void:
	for f: Foot in feet:
		f.stepping = false
		f.t = 0.0
		f.planted = rest_target(f)
		f.node.global_position = f.planted


## Le pied en l'air, ou null si les deux sont posés.
func stepping_foot() -> Foot:
	for f: Foot in feet:
		if f.stepping:
			return f
	return null


## Où le pied "devrait" être, compte tenu de la position et de la vitesse actuelles.
func rest_target(f: Foot) -> Vector3:
	var b: Basis = _player.global_transform.basis
	var hv := Vector3(_player.velocity.x, 0.0, _player.velocity.z)

	var lead := Vector3.ZERO
	if hv.length() > 0.1:
		var l: float = _rig.step_lead
		if _player.is_dodging:
			l *= _rig.dodge_lead_multiplier
		elif _player.is_sprinting:
			l *= _rig.sprint_lead_multiplier
		lead = hv.normalized() * l

	var p: Vector3 = _player.global_position + b.x * f.side * _rig.stance_width + lead

	# Cherche le sol réel sous la position visée
	var space := _rig.get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(
		p + Vector3.UP * 2.0,
		p + Vector3.DOWN * 2.0
	)
	q.exclude = [_player.get_rid()]
	var hit := space.intersect_ray(q)
	if hit.is_empty():
		p.y = _player.global_position.y
	else:
		p.y = hit.position.y

	return p


## 0 à la vitesse de marche, 1 à pleine course.
func run_k() -> float:
	var walk: float = float(_player.get("speed"))
	var run: float = float(_player.get("sprint_speed"))
	var v: float = Vector2(_player.velocity.x, _player.velocity.z).length()
	return clampf((v - walk) / maxf(run - walk, 0.01), 0.0, 1.0)


## Durée d'un pas selon l'allure : plus on court, plus les pas sont brefs.
func _step_duration() -> float:
	return lerpf(_rig.step_duration, _rig.sprint_step_duration, run_k())


## Bruit de pas : une des trois variantes (step_1..3) au point d'appui.
## Clés différentes à chaque pas : la dédup de Sfx ne coupe pas deux pieds
## qui se posent presque ensemble (atterrissage d'esquive).
func _play_step(pos: Vector3) -> void:
	var sfx: Node = _rig.get_node_or_null("/root/Sfx")
	if sfx == null:
		return
	_step_variant = (_step_variant + 1 + randi() % 2) % 3
	var vol: float = lerpf(_rig.step_volume_db, _rig.sprint_step_volume_db, run_k())
	sfx.call("play", "step_%d" % (_step_variant + 1), pos, vol + randf_range(-1.5, 1.5))


## Fait avancer les pas et en déclenche de nouveaux. body_vel : vitesse du
## ressort du buste, qui reçoit les coups de reins (départ de pas, esquive)
## et l'encaissement à la pose. Renvoie la vitesse modifiée.
func update(delta: float, body_vel: Vector3) -> Vector3:
	# Au démarrage de l'esquive, les deux pieds décollent ensemble : ça fait un bond
	if _player.is_dodging and not _was_dodging:
		for f: Foot in feet:
			f.stepping = true
			f.t = 0.0
			f.from = f.planted
			f.to = rest_target(f)
		body_vel += feet[0].to - feet[0].from
	_was_dodging = _player.is_dodging

	# 1. Faire avancer les pas en cours
	for f: Foot in feet:
		if f.stepping:
			var dur: float = _rig.dodge_step_duration if _player.is_dodging else _step_duration() * f.dur_k
			f.t += delta / dur
			if f.t >= 1.0:
				f.t = 1.0
				f.stepping = false
				f.planted = f.to
				body_vel.y -= _rig.land_impulse
				_play_step(f.planted)
			var p: Vector3 = f.from.lerp(f.to, f.t)
			p.y += sin(f.t * PI) * _rig.step_height
			f.node.global_position = p
		else:
			f.node.global_position = f.planted

	# 2. Un seul pied en l'air à la fois (sauf au départ de l'esquive, ci-dessus)
	if stepping_foot() != null:
		return body_vel

	# 3. Déclencher le pas du pied le plus en retard
	var worst: Foot = null
	var worst_dist: float = _rig.step_threshold
	for f: Foot in feet:
		var d: float = f.planted.distance_to(rest_target(f))
		if d > worst_dist:
			worst_dist = d
			worst = f

	if worst != null:
		worst.stepping = true
		worst.t = 0.0
		worst.dur_k = 1.0 + randf_range(-_rig.step_duration_jitter, _rig.step_duration_jitter)
		worst.from = worst.planted
		worst.to = rest_target(worst)

		var dir: Vector3 = worst.to - worst.from
		dir.y = 0.0
		if dir.length() > 0.01:
			body_vel += dir.normalized() * _rig.push_impulse
	return body_vel


## Toupie à deux mains : les pieds pivotent avec le corps autour du joueur,
## en petits pas alternés (un pied décolle pendant que l'autre fait pivot).
func update_spin(spin_angle: float) -> void:
	var right: Vector3 = Basis(Vector3.UP, spin_angle).x
	for f: Foot in feet:
		var p: Vector3 = _player.global_position + right * f.side * _rig.stance_width
		p.y = f.planted.y   # hauteur du sol au début de la toupie
		f.stepping = false
		f.planted = p
		var phase: float = spin_angle * 2.0 + (0.0 if f.side > 0.0 else PI)
		f.node.global_position = p + Vector3.UP * maxf(sin(phase), 0.0) * _rig.step_height * 0.6

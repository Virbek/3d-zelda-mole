class_name RigGauntlets
extends RefCounted

## Gantelets mécaniques posés sur les mains du rig, et leur orientation.
##
## Chaque gantelet est rangé sous la sphère d'origine de la main (dont on
## retire juste le maillage) : le gonflement du poing en charge pleine, qui
## agit sur l'échelle de cette sphère, s'applique donc aussi.
##
## Orientation à chaque image : jointures vers le sol au repos (ou dans
## l'axe du fil quand le poing pend), à l'horizontale en marche, vers
## l'ennemi pendant un coup — ce sont bien les doigts qui frappent.
##
## Module du PlayerRig : il lit son état (attaque en cours, magnétisme,
## buste) et ses réglages exportés (groupe « Gantelets ») directement sur lui.


class Entry:
	var gauntlet: Gauntlet
	var side: float = 1.0              ## -1 gauche, 1 droite
	var aim := Vector3.DOWN            ## direction actuelle des jointures
	var roll: float = 0.0              ## roulis actuel, en degrés
	var rest_scale := Vector3.ONE      ## échelle de repos (voir l'étirement de frappe)


var entries: Array[Entry] = []
## Gantelet droit : il porte la lueur de charge.
var right: Gauntlet = null
var _trail_l: FistTrail = null
var _trail_r: FistTrail = null
var _rig: PlayerRig


static func attach(rig: PlayerRig, hand_l: Node3D, hand_r: Node3D, use_trails: bool) -> RigGauntlets:
	var gs := RigGauntlets.new()
	gs._rig = rig
	for data in [[hand_l, -1.0], [hand_r, 1.0]]:
		var hand: Node3D = data[0]
		var side: float = data[1]
		var g := Gauntlet.create(side, rig.gauntlet_outline)

		var holder: Node3D = hand
		for c in hand.get_children():
			if c is MeshInstance3D:
				holder = c
				(c as MeshInstance3D).mesh = null
				break
		holder.add_child(g)
		# Les cotes du gantelet sont en mètres : on annule l'échelle du support
		var sc: Vector3 = holder.scale
		g.scale = Vector3(1.0 / maxf(sc.x, 0.001), 1.0 / maxf(sc.y, 0.001), 1.0 / maxf(sc.z, 0.001)) * rig.gauntlet_scale

		var e := Entry.new()
		e.gauntlet = g
		e.side = side
		e.roll = rig.gauntlet_roll
		e.rest_scale = g.scale
		gs.entries.append(e)
		if side > 0.0:
			gs.right = g

		if use_trails:
			var trail := FistTrail.new()
			trail.name = "FistTrail_R" if side > 0.0 else "FistTrail_L"
			trail.target = g
			rig.add_child(trail)
			if side > 0.0:
				gs._trail_r = trail
			else:
				gs._trail_l = trail
	return gs


## Traînées d'air derrière les poings (si activées).
func update_trails(left_on: bool, right_on: bool) -> void:
	if _trail_r != null:
		_trail_r.emitting = right_on
	if _trail_l != null:
		_trail_l.emitting = left_on


## Mains ouvertes (poses : objet tenu, coffre) ou poings fermés.
func set_open(open: bool) -> void:
	for e: Entry in entries:
		e.gauntlet.set_open(open)


## Repart de cette direction de jointures au retour en simulation (reprise
## douce après une pose).
func set_aim(g: Gauntlet, dir: Vector3) -> void:
	for e: Entry in entries:
		if e.gauntlet == g:
			e.aim = dir


## Oriente les gantelets : doigts (-Z) vers fingers, dos de la main (+Y) vers
## up (paume à l'opposé). Ajouté au tween t sur time secondes.
func tween_to(t: Tween, fingers_l: Vector3, up_l: Vector3, fingers_r: Vector3, up_r: Vector3, time: float) -> void:
	for e: Entry in entries:
		var right_side: bool = e.side > 0.0
		var f: Vector3 = (fingers_r if right_side else fingers_l).normalized()
		var u: Vector3 = (up_r if right_side else up_l).normalized()
		if f.length() < 0.01:
			continue
		if absf(f.dot(u)) > 0.97 or u.length() < 0.01:
			u = Vector3.UP if absf(f.y) < 0.9 else -_rig.player.global_transform.basis.z
		var b := Basis.looking_at(f, u)
		var parent_rot: Basis = (e.gauntlet.get_parent() as Node3D).global_basis.orthonormalized()
		t.tween_property(e.gauntlet, "quaternion", (parent_rot.inverse() * b).get_rotation_quaternion(), time)
		e.aim = f   # reprise douce au retour


## Oriente les jointures : vers le sol au repos (bras ballants), vers l'ennemi
## pendant un coup, pour que ce soient bien les doigts qui frappent.
func update(attacking: bool, spinning: bool, delta: float) -> void:
	var rig := _rig
	var player: CharacterBody3D = rig.player
	var rate: float = rig.gauntlet_aim_speed if attacking else rig.gauntlet_rest_speed
	var k: float = 1.0 - exp(-rate * delta)
	var fwd: Vector3 = -player.global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length() > 0.01 else Vector3.FORWARD
	var target = rig.get_magnet_target()
	# Pas de cible accrochée : on vise quand même l'ennemi le plus proche
	# devant, pour que le poing qui frappe pointe vers lui.
	if attacking and not spinning and target == null:
		target = _nearest_enemy_ahead(fwd)

	# Déplacement : direction et part de « poings à l'horizontale » (0 → 1)
	var hv := Vector3(player.velocity.x, 0.0, player.velocity.z)
	var move_k: float = clampf(hv.length() / maxf(rig.gauntlet_move_full_speed, 0.01), 0.0, 1.0)
	var move_dir: Vector3 = hv.normalized() if hv.length() > 0.05 else fwd

	for e: Entry in entries:
		var g: Gauntlet = e.gauntlet
		var side: float = e.side
		var cur: Vector3 = e.aim
		var hand_pos: Vector3 = g.global_position

		var want: Vector3 = Vector3.DOWN
		if attacking:
			want = _attack_dir(hand_pos, fwd, target, spinning)
		elif rig.hang_enabled:
			# Il pend : jointures dans l'axe du fil, manchette vers l'épaule
			var rope: Vector3 = hand_pos - rig.shoulder(side)
			want = rope.normalized() if rope.length() > 0.05 else Vector3.DOWN
		elif move_k > 0.0:
			# En marche : les poings passent à l'horizontale, jointures vers
			# l'arrière (ils traînent derrière le mouvement)
			want = PlayerRig.slerp_dir(Vector3.DOWN, -move_dir, move_k)
		cur = PlayerRig.slerp_dir(cur, want, k)
		e.aim = cur

		# Roulis : pouce en haut pour frapper, en bas en marche (transition douce)
		var want_roll: float = rig.gauntlet_roll if attacking \
			else lerpf(rig.gauntlet_roll, rig.gauntlet_move_roll, move_k)
		var roll: float = lerpf(e.roll, want_roll, k)
		e.roll = roll

		# Référence « haut » : le ciel quand le poing est à l'horizontale,
		# l'avant du joueur quand il pend (sinon la base est indéfinie)
		var up_hint: Vector3 = Vector3.UP.lerp(fwd, clampf(absf(cur.y), 0.0, 1.0))
		if absf(cur.normalized().dot(up_hint.normalized())) > 0.98:
			up_hint = fwd if absf(cur.dot(fwd)) < 0.98 else Vector3.RIGHT
		var aim := Basis.looking_at(cur, up_hint)
		# Poing vertical : pouce vers le haut (ou vers l'avant quand il pend)
		aim = aim * Basis(Vector3(0.0, 0.0, 1.0), deg_to_rad(-roll * side))

		# En frappe : le bout du poing pointe sur l'ennemi et la paume fait
		# face au joueur, quelle que soit la position du bras.
		if attacking and not spinning:
			aim = _strike_basis(cur, hand_pos)
		# Main droite pilotée de l'extérieur (pelle) : orientation imposée
		if side > 0.0 and rig.hand_r_driven:
			aim = rig.hand_r_basis.orthonormalized()
			e.aim = -aim.z
		elif side < 0.0 and rig.hand_l_driven:
			aim = rig.hand_l_basis.orthonormalized()
			e.aim = -aim.z

		var parent_rot: Basis = (g.get_parent() as Node3D).global_basis.orthonormalized()
		var want_q: Quaternion = (parent_rot.inverse() * aim).get_rotation_quaternion()
		g.quaternion = g.quaternion.slerp(want_q, k).normalized()

		# Étirement le long du poing (axe Z local) pendant la frappe
		var st: float = rig.swing_stretch(side) * rig.attack_stretch
		g.scale = e.rest_scale * Vector3(1.0 - st * 0.45, 1.0 - st * 0.45, 1.0 + st)


## Repère du poing qui frappe : -Z (le bout, les jointures) vers `dir`,
## -Y (la paume) tourné vers le joueur. Le dessous du gantelet est la paume
## (voir present_item), son dessus porte l'écran.
func _strike_basis(dir: Vector3, hand_pos: Vector3) -> Basis:
	var z: Vector3 = -dir.normalized()
	# Vers le joueur, sans la part dans l'axe du coup
	var to_player: Vector3 = _rig.body_center() - hand_pos
	to_player -= dir.normalized() * to_player.dot(dir.normalized())
	if to_player.length() < 0.05:
		to_player = Vector3.DOWN - dir.normalized() * Vector3.DOWN.dot(dir.normalized())
		if to_player.length() < 0.05:
			to_player = Vector3.RIGHT
	var y: Vector3 = -to_player.normalized()       # dessus de la main = à l'opposé de la paume
	var x: Vector3 = y.cross(z).normalized()
	y = z.cross(x).normalized()
	return Basis(x, y, z)


## Ennemi le plus proche devant le joueur, à portée de coup (ou null).
func _nearest_enemy_ahead(fwd: Vector3) -> Node3D:
	var best: Node3D = null
	var best_d: float = _rig.magnet_range
	var center: Vector3 = _rig.body_center()
	for e in _rig.get_tree().get_nodes_in_group("enemy"):
		var n := e as Node3D
		if n == null or not is_instance_valid(n):
			continue
		var to_e: Vector3 = n.global_position - center
		to_e.y = 0.0
		var d: float = to_e.length()
		if d >= best_d or d < 0.01 or to_e.normalized().dot(fwd) < 0.2:
			continue
		best = n
		best_d = d
	return best


## Où pointent les jointures pendant un coup : vers la cible si le magnétisme
## en tient une, sinon vers l'extérieur et l'avant (toupie : vers l'extérieur).
func _attack_dir(hand_pos: Vector3, fwd: Vector3, target, spinning: bool) -> Vector3:
	var out: Vector3 = hand_pos - _rig.body_center()
	out.y = 0.0
	if spinning:
		return out.normalized() if out.length() > 0.01 else fwd
	if target != null and is_instance_valid(target):
		var to_t: Vector3 = (target as Node3D).global_position + Vector3.UP * 0.5 - hand_pos
		if to_t.length() > 0.05:
			return to_t.normalized()
	var d: Vector3 = fwd + (out.normalized() * 0.4 if out.length() > 0.01 else Vector3.ZERO)
	return d.normalized()

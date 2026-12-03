class_name RigTethers
extends RefCounted

## Filaments électriques du rig : épaules → manchettes des gantelets,
## hanches → chevilles des bottes. Pendant un coup, les filaments des poings
## se courbent en arc à l'opposé du déplacement du poing : le câble
## « traîne » derrière lui comme un câble fouetté.
##
## Les réglages restent exportés sur le rig (use_tethers, tether_*) : il les
## passe à attach() et update_bow().

var node: EnergyTethers = null

var _body: Node3D
var _shoulder_anchor := Vector3.ZERO
## Gantelets (gauche, droite) : ce sont les filaments 0 et 1, dans l'ordre
## d'attach().
var _fists: Array[Node3D] = []
var _sides: Array[float] = []

var _bow_k: float = 0.0                       ## 0 tendu → 1 arc plein (lissé)
var _bow_dir: Array[Vector3] = [Vector3.UP, Vector3.UP]   ## sens de l'arc par poing
var _bow_prev: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]


## gauntlets / boots peuvent être null (pas d'équipement : pas de
## filaments vers ces membres).
static func attach(parent: Node3D, body: Node3D, gauntlets: RigGauntlets, boots: RigBoots,
		shoulder_anchor: Vector3, use_mole_model: bool) -> RigTethers:
	var t := RigTethers.new()
	t._body = body
	t._shoulder_anchor = shoulder_anchor

	t.node = EnergyTethers.new()
	t.node.name = "Tethers"
	# Redessinés même jeu en pause : pendant un coffre, le corps et les
	# poings bougent (tweens en pause) ; figés, les fils restaient en arrière
	t.node.process_mode = Node.PROCESS_MODE_ALWAYS
	parent.add_child(t.node)

	if gauntlets != null:
		for e: RigGauntlets.Entry in gauntlets.entries:
			var g: Gauntlet = e.gauntlet
			var side: float = e.side
			t._fists.append(g)
			t._sides.append(side)
			var shoulder := Vector3(shoulder_anchor.x * side, shoulder_anchor.y, shoulder_anchor.z)
			t.node.add_link(
				func() -> Vector3: return body.global_transform * shoulder,
				func() -> Vector3: return g.global_transform * g.cuff_anchor()   # manchette
			)
	if boots != null:
		for e: RigBoots.Entry in boots.entries:
			var b: MechBoot = e.boot
			# Hanche : sous le corps (plus bas, le fil ressortait entre les bottes)
			var hip := Vector3(0.16 * e.foot.side, -0.62 if use_mole_model else -0.85, 0.0)
			t.node.add_link(
				func() -> Vector3: return body.global_transform * hip,
				func() -> Vector3: return b.global_transform * b.ankle_anchor()   # cheville
			)
	return t


## bow : courbure en fraction de la longueur du filament (0 = toujours
## tendu) ; bow_in / bow_out : vitesses d'apparition et de retour.
func update_bow(attacking: bool, bow: float, bow_in: float, bow_out: float, delta: float) -> void:
	if _fists.is_empty() or delta <= 0.0:
		return
	var rate: float = bow_in if attacking else bow_out
	_bow_k = lerpf(_bow_k, 1.0 if attacking else 0.0, 1.0 - exp(-rate * delta))

	for i in mini(_fists.size(), 2):
		var g: Node3D = _fists[i]
		var side: float = _sides[i]
		var a: Vector3 = _body.global_transform * Vector3(_shoulder_anchor.x * side, _shoulder_anchor.y, _shoulder_anchor.z)
		var b: Vector3 = g.global_transform * Vector3(0.0, 0.0, 0.2)
		var rope: Vector3 = b - a
		var length: float = rope.length()

		# Vitesse du poing, sans sa part le long du fil : seule la part
		# transversale plie le câble.
		var vel: Vector3 = (b - _bow_prev[i]) / delta if _bow_prev[i] != Vector3.ZERO else Vector3.ZERO
		_bow_prev[i] = b
		if length > 0.01:
			var axis: Vector3 = rope / length
			vel -= axis * vel.dot(axis)
		if vel.length() > 0.5:
			_bow_dir[i] = PlayerRig.slerp_dir(_bow_dir[i], -vel.normalized(), 1.0 - exp(-12.0 * delta))

		node.set_bow(i, _bow_dir[i] * length * bow * _bow_k)


## Fils droits : l'arc d'un coup en cours ne doit pas rester figé pendant
## une pose (le rig ne le met plus à jour).
func reset_bows() -> void:
	_bow_k = 0.0
	for i in 2:
		_bow_prev[i] = Vector3.ZERO
		node.set_bow(i, Vector3.ZERO)

extends Resource
class_name PoseAnimation

## Animation d'un geste de la taupe, décrite par quelques POSES clés.
## Créée et retouchée avec l'éditeur de poses en jeu (F2, voir PoseEditor),
## jouée par le Rig à la place du geste calculé quand le fichier existe.
##
## Chaque geste a son fichier : data/animations/<geste>.tres (voir Rig.SLOTS).
##
## Chaque pose donne, à un instant du geste (0 = début, 1 = fin ; pour un
## geste en boucle, la position dans le tour) :
##   - hands / hands_l : position du poing droit / gauche, en mètres depuis le
##             buste (x = vers la droite, y = hauteur, z négatif = devant).
##             Pour les coups 1 et 2, hands est le poing QUI FRAPPE, écrit
##             pour la droite (le coup 2 le joue en miroir).
##   - yaw   : rotation du buste en degrés (positif = épaule droite qui passe
##             devant ; pour un coup, l'épaule du poing qui frappe)
##   - lean  : inclinaison avant / arrière en degrés (positif = penché en avant)
##   - roll  : bascule sur le côté en degrés (positif = penché vers la droite)
##   - shift : déplacement du buste (même repère que les poings), en mètres
##   - ease  : comment on va de cette pose à la suivante (voir Ease)

const DIR := "res://data/animations/"

enum Ease {
	SMOOTH,     ## doux au départ et à l'arrivée
	SNAP,       ## départ sec, freine à l'arrivée (une détente de coup)
	WIND,       ## lent au départ, accélère (une prise d'élan)
	LINEAR,     ## vitesse constante
}
const EASE_NAMES: PackedStringArray = ["Doux", "Départ sec", "Prise d'élan", "Constant"]

## Geste en boucle (charge, toupies) : après la dernière pose, on revient à la
## première, et l'instant 1 est l'instant 0 du tour suivant.
@export var loop: bool = false
@export var use_right: bool = true    ## le poing droit suit l'animation
@export var use_left: bool = false    ## le poing gauche suit l'animation
@export var times: PackedFloat32Array = []
@export var hands: PackedVector3Array = []
@export var hands_l: PackedVector3Array = []
@export var yaws: PackedFloat32Array = []
@export var leans: PackedFloat32Array = []
@export var rolls: PackedFloat32Array = []
@export var shifts: PackedVector3Array = []
@export var eases: PackedInt32Array = []
## Coups 1 et 2 : avant cet instant, le poing ne frappe pas (il prend son
## élan). Coup 3 : instant de l'impact au sol.
@export_range(0.0, 1.0) var hit_from: float = 0.25


static func path_for(slot: StringName) -> String:
	return DIR + String(slot) + ".tres"


## Animation enregistrée pour ce geste, ou null.
static func load_slot(slot: StringName) -> PoseAnimation:
	var path: String = path_for(slot)
	if not ResourceLoader.exists(path):
		return null
	var a := load(path) as PoseAnimation
	if a == null:
		return null
	a.ensure_tracks()
	return a if a.is_valid() else null


func save_slot(slot: StringName) -> Error:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIR))
	return ResourceSaver.save(self, path_for(slot))


func key_count() -> int:
	return times.size()


func is_valid() -> bool:
	var n: int = times.size()
	return n >= 2 and hands.size() == n and hands_l.size() == n and yaws.size() == n \
		and leans.size() == n and rolls.size() == n and shifts.size() == n and eases.size() == n


## Complète les pistes absentes (fichier écrit par une ancienne version) :
## poing gauche en miroir du droit, pas de bascule.
func ensure_tracks() -> void:
	var n: int = times.size()
	while hands_l.size() < n:
		var h: Vector3 = hands[hands_l.size()] if hands_l.size() < hands.size() else Vector3.ZERO
		hands_l.append(Vector3(-h.x, h.y, h.z))
	while rolls.size() < n:
		rolls.append(0.0)


func animates(side: float) -> bool:
	return use_right if side > 0.0 else use_left


func hand_track(side: float) -> PackedVector3Array:
	return hands if side > 0.0 else hands_l


func set_hand(i: int, side: float, p: Vector3) -> void:
	if side > 0.0:
		hands[i] = p
	else:
		hands_l[i] = p


## Ajoute une pose et garde les poses triées par temps. Renvoie son index.
func add_key(t: float, right: Vector3, left: Vector3, yaw: float = 0.0, lean: float = 0.0,
		roll: float = 0.0, shift := Vector3.ZERO, easing: int = Ease.SMOOTH) -> int:
	t = clampf(t, 0.0, 0.999 if loop else 1.0)
	var i: int = 0
	while i < times.size() and times[i] <= t:
		i += 1
	times.insert(i, t)
	hands.insert(i, right)
	hands_l.insert(i, left)
	yaws.insert(i, yaw)
	leans.insert(i, lean)
	rolls.insert(i, roll)
	shifts.insert(i, shift)
	eases.insert(i, easing)
	return i


## Ajoute une pose à l'instant t, telle que l'animation la joue déjà.
func add_key_here(t: float) -> int:
	return add_key(t, sample_hand(t, 1.0), sample_hand(t, -1.0), sample_yaw(t),
		sample_lean(t), sample_roll(t), sample_shift(t), Ease.SMOOTH)


func remove_key(i: int) -> void:
	if i < 0 or i >= times.size():
		return
	times.remove_at(i)
	hands.remove_at(i)
	hands_l.remove_at(i)
	yaws.remove_at(i)
	leans.remove_at(i)
	rolls.remove_at(i)
	shifts.remove_at(i)
	eases.remove_at(i)


## Change le temps d'une pose ; elle peut alors changer de place dans
## l'ordre. Renvoie son nouvel index.
func set_key_time(i: int, t: float) -> int:
	var r: Vector3 = hands[i]
	var l: Vector3 = hands_l[i]
	var yaw: float = yaws[i]
	var lean: float = leans[i]
	var roll: float = rolls[i]
	var shift: Vector3 = shifts[i]
	var easing: int = eases[i]
	remove_key(i)
	return add_key(t, r, l, yaw, lean, roll, shift, easing)


# ---------------------------------------------------------------- LECTURE

func sample_hand(t: float, side: float = 1.0) -> Vector3:
	return _sample_v3(hand_track(side), t)


func sample_shift(t: float) -> Vector3:
	return _sample_v3(shifts, t)


func sample_yaw(t: float) -> float:
	return _sample_f(yaws, t)


func sample_lean(t: float) -> float:
	return _sample_f(leans, t)


func sample_roll(t: float) -> float:
	return _sample_f(rolls, t)


## Segment qui contient t : [pose a, pose b, pose avant a, pose après b] et
## avancement u (0 → 1, déjà assoupli selon l'ease de la pose a).
func _segment(t: float) -> Array:
	var n: int = times.size()
	if n == 1:
		return [0, 0, 0, 0, 0.0]
	if loop:
		t = fposmod(t, 1.0)
		var a: int = n - 1
		for k in n:
			if times[k] <= t:
				a = k
		var b: int = (a + 1) % n
		var span: float = times[b] - times[a]
		var since: float = t - times[a]
		if b == 0:
			span += 1.0
			since = fposmod(since, 1.0)
		var u: float = clampf(since / maxf(span, 0.0001), 0.0, 1.0)
		return [a, b, (a - 1 + n) % n, (b + 1) % n, _ease(u, eases[a])]
	if t <= times[0]:
		return [0, 0, 0, 0, 0.0]
	if t >= times[n - 1]:
		return [n - 1, n - 1, n - 1, n - 1, 0.0]
	var i: int = 0
	while i < n - 2 and t >= times[i + 1]:
		i += 1
	var sp: float = maxf(times[i + 1] - times[i], 0.0001)
	var uu: float = clampf((t - times[i]) / sp, 0.0, 1.0)
	return [i, i + 1, maxi(i - 1, 0), mini(i + 2, n - 1), _ease(uu, eases[i])]


## Les positions suivent une courbe (Catmull-Rom) qui passe par chaque pose :
## pas d'angle brusque au passage d'une pose.
func _sample_v3(arr: PackedVector3Array, t: float) -> Vector3:
	if arr.is_empty():
		return Vector3.ZERO
	var s: Array = _segment(t)
	var p1: Vector3 = arr[s[0]]
	var p2: Vector3 = arr[s[1]]
	return p1.cubic_interpolate(p2, arr[s[2]], arr[s[3]], s[4])


func _sample_f(arr: PackedFloat32Array, t: float) -> float:
	if arr.is_empty():
		return 0.0
	var s: Array = _segment(t)
	return lerpf(arr[s[0]], arr[s[1]], s[4])


static func _ease(u: float, kind: int) -> float:
	match kind:
		Ease.SNAP:
			return 1.0 - pow(1.0 - u, 3.0)
		Ease.WIND:
			return u * u * u
		Ease.LINEAR:
			return u
	return u * u * (3.0 - 2.0 * u)

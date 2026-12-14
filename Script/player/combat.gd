extends Node

## Logique de combat du joueur.
##
## Deux boutons, deux chaînes de coups (voir ComboMove, light_chain et
## heavy_chain) :
##   - Léger (attack) : jab, jab, crochet, uppercut, puis balayage final qui
##     frappe tout autour. Maintenu : le poing chargé, à distance ; s'il
##     accroche un ennemi, le joueur est propulsé jusqu'à lui pour enchaîner.
##   - Lourd (attack_heavy) : marteau à deux poings, revers, coup au sol avec
##     onde de choc. Lent, remplit vite la jauge d'étourdissement.
##     Près d'un ennemi étourdi, le Lourd lance la commande réaction à la
##     place : toupie, coup lourd ciblé (finisher) ou slam (attraper
##     l'abeille, la fracasser au sol) selon ce que l'ennemi préfère.
## Un appui pendant la fin d'un coup est gardé et joue le coup suivant de sa
## chaîne ; changer de bouton repart au premier coup de l'autre chaîne.
## L'esquive interrompt un coup de chaîne.
##
## L'étourdissement n'est plus une chance sur un coup : chaque ennemi a sa
## propre jauge, remplie par les coups reçus (voir add_stun sur l'ennemi),
## qui se vide de lui-même si on arrête de le frapper.
##
## RÉPARTITION DES RÔLES :
##   - les pieds portent le déplacement (capsule du Player, au sol)
##   - le torse porte les dégâts subis   (HurtBox enfant de Body)
##   - les poings portent les dégâts infligés (FistBox enfant de HandL/HandR)
##
## Les hitbox ne sont donc pas calculées : ce sont de vraies Area3D attachées
## aux mains. Là où le poing se dessine, il frappe.
##
## Le clic gauche est ambigu par nature : appui court = coup normal,
## appui maintenu = charge. On ne peut pas déclencher l'attaque au moment
## de l'appui — il faut attendre charge_delay pour trancher.

@export var rig_path: NodePath
@export var fist_box_l_path: NodePath
@export var fist_box_r_path: NodePath

@export_group("Chaînes")
## Coups de la chaîne légère, dans l'ordre. Vide : chaîne par défaut
## (voir _build_default_chains).
@export var light_chain: Array[ComboMove] = []
## Coups de la chaîne lourde, dans l'ordre. Vide : chaîne par défaut.
@export var heavy_chain: Array[ComboMove] = []

@export_group("Combo")
## Seul l'index 2 sert encore : le finisher, déclenché par la commande
## réaction sur un ennemi étourdi. Les index 0 et 1 (ancienne boucle de deux
## coups) sont remplacés par les chaînes ci-dessus.
@export var durations: Array[float] = [0.18, 0.16, 0.42]
@export var hit_windows: Array[Vector2] = [
	Vector2(0.25, 0.65),
	Vector2(0.20, 0.60),
	Vector2(0.30, 0.75),
]
@export var chain_open: float = 0.35     ## à partir de quand on peut bufferiser
@export var chain_grace: float = 0.25    ## fenêtre après un coup pour enchaîner

@export_group("Bond du finisher")
@export var hop_force: float = 4.5
@export var hop_forward: float = 3.0
@export var finisher_damage_multiplier: float = 2.5
## Durée du coup lourd déclenché par la commande réaction. Remplace
## durations[2] : un finisher trop long casse le rythme du combat.
@export var finisher_duration: float = 0.45
## Ralentit les coups 1 et 2 du combo sans toucher aux durées réglées dans
## les scènes : 1 = durées d'origine, plus = coups plus posés et plus lourds.
@export var combo_slowdown: float = 1.35
## Durée minimale (s) d'un coup 1 ou 2, quels que soient les réglages
## ci-dessus : en dessous, l'élan pris derrière la taupe et la rotation du
## corps n'ont pas le temps de se voir.
@export var combo_min_duration: float = 0.4
## Distance à laquelle le joueur s'arrête devant l'ennemi étourdi.
@export var finisher_standoff: float = 1.2
## Vitesse max du bond vers l'ennemi étourdi (évite de traverser la salle).
@export var finisher_max_speed: float = 12.0

@export_group("Portée")
## Allonge le poing tendu des coups de chaîne (1 = animation telle quelle)
@export var punch_reach_scale: float = 1.45
## Rayon de la zone qui frappe autour de chaque poing (m)
@export var fist_hit_radius: float = 0.6

@export_group("Rapprochement")
@export var lunge_range: float = 4.5
## Poussée de départ (m/s) : freinée ensuite par l'accélération du joueur,
## 5 m/s donne un glissé d'environ un demi-mètre.
@export var lunge_speed: Array[float] = [5.0, 5.0, 4.0]
@export var lunge_standoff: float = 1.6  ## en dessous, pas de rapprochement
## Sans cible, le corps accompagne quand même le coup d'un petit pas en
## avant : le poids passe dans le poing, même dans le vide.
@export var whiff_step_speed: Array[float] = [2.2, 2.2, 3.0]

@export_group("Attaque chargée")
@export var charge_delay: float = 0.15       ## maintien avant d'entrer en charge
@export var charge_ramp_time: float = 0.18   ## mise en place du poing (recopiée dans le rig)
@export var charge_min_time: float = 0.30    ## en dessous : simple coup normal
@export var charge_max_time: float = 1.10    ## charge pleine

@export_group("Poing chargé")
## Seule source de ces trois durées : recopiées dans le rig, qui dessine le vol.
@export var punch_out_time: float = 0.14
@export var punch_hold_time: float = 0.08
@export var punch_back_time: float = 0.22
@export var punch_range_min: float = 3.0
@export var punch_range_max: float = 7.0
@export var punch_damage: int = 3
@export var punch_shake: float = 0.5
## Quand le poing chargé touche, le joueur est propulsé jusqu'à l'ennemi
## (le poing reste accroché, le corps est tiré vers lui), prêt à enchaîner.
@export var zip_speed: float = 24.0
@export var zip_standoff: float = 1.3      ## distance d'arrivée devant l'ennemi
@export var zip_max_time: float = 0.4      ## sécurité : abandon si l'ennemi est inatteignable
@export var zip_arrive_shake: float = 0.25

@export_group("Toupie")
@export var spin_trigger_range: float = 3.0  ## distance à l'ennemi étourdi
@export var spin_duration: float = 0.9
@export var spin_damage: int = 1
@export var spin_tick: float = 0.25          ## délai entre deux dégâts sur le même ennemi
@export var spin_shake: float = 0.2

@export_group("Toupie dozer")
## Réaction du dozer : la taupe l'attrape à deux mains et tourne sur
## elle-même en le tenant devant elle (vitesse : whirl_rate du rig). Il frappe les ennemis qu'il balaie et meurt à la fin.
@export var whirl_grab_time: float = 0.3     ## saisie visible avant la toupie (bras tendus, puis ramenés)
@export var whirl_duration: float = 1.2      ## toupie : lente au départ, de plus en plus rapide
@export var whirl_reach: float = 0.55        ## distance du dozer au-delà des mains
@export var whirl_hit_radius: float = 1.3    ## autour du dozer : ennemis touchés
@export var whirl_damage: int = 3
@export var whirl_tick: float = 0.3          ## délai entre deux dégâts sur le même ennemi
@export var whirl_shake: float = 0.3

@export_group("Slam (abeille)")
## Attraper l'abeille étourdie, la lever au-dessus de la tête, la fracasser
## au sol. Si elle retombe sur un autre ennemi, il est écrasé : gros dégâts.
## Pendant l'armé, le joueur peut tourner pour viser.
@export var slam_grab_time: float = 0.14     ## l'abeille rejoint les mains
@export var slam_duration: float = 0.62      ## armé + abattement + retour (anim coup 3 du rig)
@export var slam_damage: int = 4             ## sur l'abeille fracassée
@export var slam_shake: float = 0.6
@export var slam_aim_turn_speed: float = 9.0 ## vitesse de rotation pour viser (rad/s)
@export var slam_crush_radius: float = 1.8   ## autour du point d'impact : un ennemi là-dedans est écrasé
@export var slam_crush_damage: int = 8       ## sur l'ennemi écrasé
@export var slam_crush_bee_bonus: int = 2    ## dégâts en plus sur l'abeille quand elle écrase quelqu'un
@export var slam_crush_shake: float = 0.9

@export_group("Esquive")
## Un clic fait pendant l'esquive est gardé ce temps-là, puis rejoué à la sortie.
## Un peu moins que la durée de l'esquive : un clic du tout début est oublié.
@export var dodge_buffer_time: float = 0.2

@export_group("Indication de réaction")
@export var prompt_height: float = 2.2
@export var prompt_color := Color(1.0, 0.85, 0.2)

@export_group("Hit stop")
## Coup du combo : micro-gel à peine perceptible, qui donne du poids sans
## casser le rythme (0 = pas de gel)
@export var hit_stop_time: float = 0.045
@export var finisher_hit_stop_time: float = 0.11  ## coup lourd
@export var hit_stop_scale: float = 0.0           ## 0 = arrêt net, plus sec qu'un ralenti

@export_group("Impact")
@export var hit_shake: float = 0.15        ## secousse caméra d'un coup du combo
@export var finisher_shake: float = 0.45   ## secousse caméra du coup lourd

@onready var player: CharacterBody3D = get_parent()
@onready var rig: Node3D = get_node(rig_path)
@onready var fist_l: Area3D = get_node_or_null(fist_box_l_path)
@onready var fist_r: Area3D = get_node_or_null(fist_box_r_path)

## Ce que fait le joueur en ce moment. Une seule action à la fois : c'est ce
## qui garantit qu'on ne charge pas pendant une toupie, etc. L'appui en
## attente (coup ou charge ?) n'en est pas une : voir _press_t.
enum Action {
	NONE,
	COMBO,    ## coups 1/2 de la boucle, ou 3 (finisher)
	CHARGE,   ## clic maintenu, le poing se charge
	PUNCH,    ## poing chargé en vol (et propulsion vers l'ennemi accroché)
	SPIN,     ## toupie, ou toupie avec un ennemi tenu (whirl)
	SLAM,     ## ennemi attrapé, levé puis fracassé au sol
}
var _action: Action = Action.NONE

var is_charging: bool:
	get:
		return _action == Action.CHARGE
var is_punching: bool:
	get:
		return _action == Action.PUNCH
var is_spinning: bool:
	get:
		return _action == Action.SPIN
var is_slamming: bool:
	get:
		return _action == Action.SLAM

var _slam_target: Node3D = null
var _slam_t: float = 0.0          ## temps écoulé depuis le début du slam
var _slam_grab_from := Vector3.ZERO
var _slam_impacted: bool = false

## Progression de la mise en charge, 0 → 1. Lue par Player.gd pour ralentir
## le déplacement en même temps que le poing se met en place.
var charge_ramp: float = 0.0
var _charge_sound: Node = null    ## boucle de charge du gantelet, null hors charge

## Action créée par script (comme « interact ») : clic droit / Y.
const HEAVY_ACTION := "attack_heavy"

enum Chain { NONE = -1, LIGHT, HEAVY }

var _move: ComboMove = null       ## coup en cours (Action.COMBO), ou null
var _finisher_move: ComboMove = null
var _t: float = 0.0               ## progression normalisée du coup courant
var _last_chain: int = Chain.NONE ## chaîne du dernier coup joué
var _last_index: int = -1         ## rang du dernier coup joué dans sa chaîne
var _grace: float = 0.0
var _buffered_chain: int = Chain.NONE   ## appui gardé pendant le coup courant
var _shockwave_done: bool = false
var _hit_list: Array = []
## Balayage final en cours (toupie courte de la chaîne légère), ou null
var _sweep_move: ComboMove = null

var _press_t: float = -1.0        ## -1 = aucun appui en attente
var _press_index: int = 0         ## rang que l'appui jouera s'il est relâché
var _dodge_buffer_chain: int = Chain.NONE
var _charge_t: float = 0.0

var _punch_t: float = 0.0
var _punch_power: float = 0.0

## Ennemi accroché par le poing chargé, vers lequel le joueur est tiré.
var _zip_target: Node3D = null
var _zip_t: float = 0.0

var _spin_t: float = 0.0
var _spin_len: float = 0.9          ## durée de la toupie en cours
var _whirl_target: Node3D = null    ## dozer tenu pendant la toupie, ou null
var _whirl_ground_y: float = 0.0    ## hauteur de son origine posé au sol, avant la saisie
var _whirl_grabbing: bool = false   ## phase de saisie en cours (avant la rotation)
var _whirl_throw: bool = false      ## fin de la toupie : lancer (boss) au lieu de tuer
var _whirl_from := Vector3.ZERO     ## position du dozer au moment où la taupe va le chercher
var _spin_offset: float = 0.0       ## temps de la toupie passé avant la rotation (saisie)
var _spin_hits: Dictionary = {}   ## ennemi → temps du dernier dégât

var _dodge_buffer_t: float = 0.0

## Ennemi étourdi visé par le coup lourd en cours. Tant qu'il est défini,
## le joueur ne contrôle plus ni sa direction ni son déplacement.
var _finisher_target: Node3D = null

var _sparks: HitSparks = null

var _prompt: Label3D = null
var _using_pad: bool = false      ## dernier périphérique utilisé, pour le texte de la touche
var _prompt_t: float = 0.0


var is_attacking: bool:
	get:
		return _action == Action.COMBO

## Vrai pendant le coup lourd verrouillé sur un ennemi étourdi.
var is_finishing: bool:
	get:
		return _move != null and _move == _finisher_move and _finisher_target != null

## Vrai pendant que le joueur est tiré vers l'ennemi accroché.
var is_zipping: bool:
	get:
		return _zip_target != null

## Le joueur ne contrôle plus son déplacement et est invincible : Combat
## pilote le corps (coup lourd ou propulsion du poing chargé).
var is_movement_locked: bool:
	get:
		# Saisie du dozer : immobile, sinon les bras visent un point qui bouge
		return is_finishing or is_zipping or is_slamming or _whirl_grabbing


func _ready() -> void:
	ensure_heavy_action()
	_build_default_chains()
	_finisher_move = ComboMove.make(3, finisher_duration, hit_windows[2], finisher_damage_multiplier,
		1.0, lunge_speed[2], finisher_shake, true)
	_finisher_move.whiff_step = whiff_step_speed[2]
	_sync_rig_timings()
	_build_prompt()
	_sparks = HitSparks.new()
	_sparks.name = "HitSparks"
	add_child(_sparks)
	if fist_l == null or fist_r == null:
		push_warning("Combat : FistBox manquantes, les coups ne toucheront rien")
		return
	_set_fists(false, false)


## L'action du coup lourd est créée par script : aucun réglage du projet à
## toucher. Redéfinissable dans Projet → Réglages → Contrôles.
static func ensure_heavy_action() -> void:
	if InputMap.has_action(HEAVY_ACTION):
		return
	InputMap.add_action(HEAVY_ACTION)
	var mouse := InputEventMouseButton.new()
	mouse.button_index = MOUSE_BUTTON_RIGHT
	InputMap.action_add_event(HEAVY_ACTION, mouse)
	var pad := InputEventJoypadButton.new()
	pad.button_index = JOY_BUTTON_Y
	InputMap.action_add_event(HEAVY_ACTION, pad)


## Chaînes par défaut, quand la scène n'en règle pas.
##   Légère : jab, jab, crochet, uppercut, balayage tout autour.
##   Lourde : marteau à deux poings, revers, coup au sol avec onde de choc.
func _build_default_chains() -> void:
	var full := Vector2(0.05, 0.95)   # les poings de côté ne frappent qu'après l'armé (voir rig)
	if light_chain.is_empty():
		var sweep := ComboMove.make(1, 0.42, full, 2.0, 1.5, 0.0, 0.35, true)
		sweep.sweep = true
		light_chain = [
			ComboMove.make(1, 0.27, full, 1.0, 1.0, 7.0, 0.12, false),
			ComboMove.make(2, 0.27, full, 1.0, 1.0, 7.0, 0.12, false),
			ComboMove.make(1, 0.31, full, 1.5, 1.2, 7.5, 0.18, false),
			ComboMove.make(2, 0.33, full, 1.5, 1.3, 7.5, 0.22, false),
			sweep,
		]
	if heavy_chain.is_empty():
		var ground := ComboMove.make(3, 0.58, Vector2(0.5, 0.8), 2.5, 2.5, 4.5, 0.6, true)
		ground.shockwave_radius = 3.5
		ground.shockwave_damage_mult = 1.5
		heavy_chain = [
			ComboMove.make(3, 0.46, Vector2(0.45, 0.8), 2.0, 2.0, 6.0, 0.35, true),
			ComboMove.make(1, 0.40, full, 2.0, 2.0, 6.5, 0.3, true),
			ground,
		]


## Le rig dessine le poing chargé avec les durées réglées ici : une seule
## source, sinon le poing dessiné et sa hitbox se désynchronisent.
func _sync_rig_timings() -> void:
	rig.punch_out_time = punch_out_time
	rig.punch_hold_time = punch_hold_time
	rig.punch_back_time = punch_back_time
	rig.charge_windup = charge_ramp_time
	rig.punch_reach_scale = punch_reach_scale
	for fist in [fist_l, fist_r]:
		if fist == null:
			continue
		for c in fist.get_children():
			var shape := c as CollisionShape3D
			if shape != null and shape.shape is SphereShape3D:
				(shape.shape as SphereShape3D).radius = fist_hit_radius


func _chain_moves(chain: int) -> Array[ComboMove]:
	return heavy_chain if chain == Chain.HEAVY else light_chain


## Rang du prochain coup de chain : la suite du dernier coup si on enchaîne
## dans la fenêtre et sur la même chaîne, sinon le premier coup.
func _next_index(chain: int) -> int:
	if _grace > 0.0 and _last_chain == chain and _last_index + 1 < _chain_moves(chain).size():
		return _last_index + 1
	return 0


# ---------------------------------------------------------------- ENTRÉES

func _unhandled_input(event: InputEvent) -> void:
	# Passage de porte en cours, ou joueur mort : pas d'attaque
	if not player.controls_enabled or player.is_dead():
		return

	if event.is_action_pressed(HEAVY_ACTION):
		_on_heavy_pressed()
		return

	if not event.is_action_pressed("attack"):
		return
	if player.is_dodging:
		# Mémorisé : rejoué à la sortie de l'esquive (voir _consume_dodge_buffer)
		_dodge_buffer_t = dodge_buffer_time
		_dodge_buffer_chain = Chain.LIGHT
		return
	if _action != Action.NONE and _action != Action.COMBO:
		return

	if _action == Action.NONE:
		# On ne lance rien tout de suite : il faut voir si le joueur maintient
		_press_index = _next_index(Chain.LIGHT)
		_press_t = 0.0
	elif _can_buffer():
		_buffered_chain = Chain.LIGHT   # joué à la fin du coup courant


## Lourd : la commande réaction près d'un ennemi étourdi, sinon la chaîne
## lourde. Pas d'attente de maintien : le coup part à l'appui.
func _on_heavy_pressed() -> void:
	if player.is_dodging:
		_dodge_buffer_t = dodge_buffer_time
		_dodge_buffer_chain = Chain.HEAVY
		return
	if _press_t >= 0.0:
		return   # un appui léger est en attente (coup ou charge ?)
	if _action == Action.NONE:
		if not _try_reaction():
			_start_chain(Chain.HEAVY)
	elif _action == Action.COMBO and _can_buffer():
		_buffered_chain = Chain.HEAVY


## Vrai si un appui peut être gardé pour enchaîner : assez tard dans le coup
## courant, et pas pendant le finisher.
func _can_buffer() -> bool:
	return _move != null and _move != _finisher_move and _t >= chain_open


## Commande réaction sur l'ennemi étourdi à portée. Faux s'il n'y en a pas.
func _try_reaction() -> bool:
	if _is_busy():
		return false
	var target = _find_stunned_nearby()
	if target == null:
		return false
	var reaction: String = target.get_reaction() if target.has_method("get_reaction") else "spin"
	if reaction == "finisher":
		_start_finisher(target)
	elif reaction == "slam" and target.has_method("begin_grab"):
		_start_slam(target)
	elif reaction == "whirl" and target.has_method("begin_grab"):
		_start_whirl(target)
	elif reaction == "boss_throw" and target.has_method("throw_away"):
		_start_whirl(target, true)
	else:
		_start_spin()
	return true


# ---------------------------------------------------------------- BOUCLE

func _physics_process(delta: float) -> void:
	if player.is_dead():
		_abort_on_death()
		return
	match _action:
		Action.SLAM:
			_process_slam(delta)
			return
		Action.SPIN:
			_process_spin(delta)
			return

	_consume_dodge_buffer(delta)
	_handle_charge(delta)

	if _action == Action.PUNCH:
		return

	if _grace > 0.0:
		_grace = maxf(_grace - delta, 0.0)
		if _grace == 0.0:
			_last_chain = Chain.NONE
			_last_index = -1

	if _action != Action.COMBO:
		return

	# L'esquive coupe un coup de chaîne (le finisher, lui, verrouille le joueur)
	if player.is_dodging and not is_finishing:
		_end_move(false)
		return

	var dur: float = maxf(_move.duration, 0.01)
	_t += delta / dur
	if is_finishing:
		_steer_finisher(dur)
	rig.set_attack_progress(minf(_t, 1.0))

	# --- Fenêtre de coup : on n'active les poings que sur cet intervalle ---
	var w: Vector2 = _move.hit_window
	var open: bool = _t >= w.x and _t <= w.y

	match _move.rig_kind:
		3:
			_set_fists(open, open)
		1:
			_set_fists(false, open)
		_:
			_set_fists(open, false)

	# Pendant l'armé, le poing est derrière la taupe : il ne frappe pas encore
	if open and not rig.is_winding_up():
		_collect_hits()
	if open and _move.shockwave_radius > 0.0 and not _shockwave_done:
		_shockwave(_move)

	if _t >= 1.0:
		_end_move(true)


## Fin du coup en cours. completed : il est allé au bout, l'appui gardé
## pendant le coup est joué ; sinon (esquive) il est oublié.
func _end_move(completed: bool) -> void:
	rig.end_attack()
	_set_fists(false, false)
	if _finisher_target != null:
		_finisher_target = null
		rig.set_forced_magnet(null)
	_action = Action.NONE
	_move = null
	_t = 0.0
	_grace = chain_grace if completed else 0.0
	var buffered: int = _buffered_chain
	_buffered_chain = Chain.NONE
	if not completed:
		return
	if buffered == Chain.HEAVY:
		# Au milieu de la chaîne lourde, on la continue jusqu'au coup au sol ;
		# sinon (après un coup léger, ou chaîne finie), le Lourd exécute
		var mid_heavy: bool = _last_chain == Chain.HEAVY and _last_index + 1 < heavy_chain.size()
		if mid_heavy or not _try_reaction():
			_start_chain(Chain.HEAVY)
	elif buffered == Chain.LIGHT:
		_start_chain(Chain.LIGHT)


## Mort du joueur : tout ce qui est en cours s'arrête (boucle de charge,
## poings actifs, ennemi tenu), sinon le son de charge tourne pendant le
## fondu et un ennemi saisi reste sans collisions.
func _abort_on_death() -> void:
	_press_t = -1.0
	_dodge_buffer_t = 0.0
	_buffered_chain = Chain.NONE
	if is_charging:
		_stop_charge()
	if _charge_sound != null:
		Sfx.stop_loop(_charge_sound)
		_charge_sound = null
	_set_fists(false, false)
	if is_slamming:
		_end_slam()
	if is_spinning:
		cancel_spin()


## Durée réelle (s) du coup `step` : 1 et 2 pour les deux premiers coups de
## la chaîne légère, 3 pour le coup lourd du finisher. Lue par l'éditeur de
## poses pour rejouer le coup à la bonne vitesse.
func combo_duration(step: int) -> float:
	if step == 3:
		return finisher_duration
	if light_chain.is_empty():
		return combo_min_duration
	return light_chain[clampi(step - 1, 0, light_chain.size() - 1)].duration


## Un appui fait pendant l'esquive est rejoué dès qu'elle se termine, comme
## un appui frais : léger relâché → coup, maintenu → charge ; lourd → coup.
func _consume_dodge_buffer(delta: float) -> void:
	if _dodge_buffer_t <= 0.0:
		return
	_dodge_buffer_t = maxf(_dodge_buffer_t - delta, 0.0)
	if player.is_dodging or not player.controls_enabled:
		return
	if _action != Action.NONE or _press_t >= 0.0:
		return
	_dodge_buffer_t = 0.0
	if _dodge_buffer_chain == Chain.HEAVY:
		if not _try_reaction():
			_start_chain(Chain.HEAVY)
	else:
		_press_index = _next_index(Chain.LIGHT)
		_press_t = 0.0


## Joue le coup suivant de chain (ou le coup index s'il est donné).
func _start_chain(chain: int, index: int = -1) -> void:
	var moves: Array[ComboMove] = _chain_moves(chain)
	if moves.is_empty():
		return
	var i: int = index if index >= 0 else _next_index(chain)
	i = clampi(i, 0, moves.size() - 1)
	_last_chain = chain
	_last_index = i
	var m: ComboMove = moves[i]
	if m.sweep:
		_start_sweep(m)
	else:
		_start_move(m)


func _start_move(m: ComboMove) -> void:
	_action = Action.COMBO
	_move = m
	_t = 0.0
	_grace = 0.0
	_buffered_chain = Chain.NONE
	_shockwave_done = false
	_hit_list.clear()
	rig.play_attack(m.rig_kind)
	# Le whoosh part même dans le vide : c'est lui qui dit « le coup est parti »
	Sfx.play_ui("swing", m.swing_volume_db)

	_lunge(m)

	if m == _finisher_move:
		_hop()


func _hop() -> void:
	player.velocity.y = hop_force
	# Verrouillé sur une cible : c'est _steer_finisher qui gère l'horizontale
	if _finisher_target != null:
		return
	var fwd: Vector3 = -player.global_transform.basis.z
	player.velocity.x += fwd.x * hop_forward
	player.velocity.z += fwd.z * hop_forward


## Pendant le coup lourd : le joueur reste tourné vers l'ennemi étourdi et
## bondit pour arriver pile devant lui au moment où la fenêtre de coup s'ouvre.
func _steer_finisher(dur: float) -> void:
	if _finisher_target == null:
		return
	if not is_instance_valid(_finisher_target):
		_finisher_target = null
		rig.set_forced_magnet(null)
		return

	var to_t: Vector3 = _finisher_target.global_position - player.global_position
	to_t.y = 0.0
	var d: float = to_t.length()
	if d > 0.01:
		player.rotation.y = atan2(-to_t.x, -to_t.z)

	# Temps restant avant l'impact ; une fois l'impact atteint, on se pose
	var hit_at: float = _finisher_move.hit_window.x
	var remaining: float = (hit_at - _t) * dur
	if remaining <= 0.0 or d <= finisher_standoff:
		player.velocity.x = 0.0
		player.velocity.z = 0.0
		return
	var spd: float = minf((d - finisher_standoff) / maxf(remaining, 0.05), finisher_max_speed)
	var dir: Vector3 = to_t / d
	player.velocity.x = dir.x * spd
	player.velocity.z = dir.z * spd


## Le finisher n'est pas une suite de chaîne : c'est ce que déclenche la
## commande réaction sur un ennemi dont c'est la réaction préférée (coup à
## deux mains, bond, fenêtre de coup hit_windows[2]).
func _start_finisher(target: Node) -> void:
	if target == null or not is_instance_valid(target):
		return

	var to_t: Vector3 = target.global_position - player.global_position
	to_t.y = 0.0
	if to_t.length() > 0.01:
		player.rotation.y = atan2(-to_t.x, -to_t.z)

	_finisher_target = target as Node3D
	# Le poing vise l'ennemi étourdi, pas celui vers lequel pousse le stick
	rig.set_forced_magnet(target)
	# Après le finisher, la prochaine chaîne repart du premier coup
	_last_chain = Chain.NONE
	_last_index = -1
	_start_move(_finisher_move)


## Rapproche doucement le joueur de sa cible au démarrage d'un coup, et
## l'oriente vers elle. Seulement entre lunge_standoff et lunge_range : au
## contact on ne bouge pas, trop loin on ne « téléporte » pas.
func _lunge(m: ComboMove) -> void:
	var target = rig.get_magnet_target()
	if target == null:
		var fwd: Vector3 = -player.global_transform.basis.z
		fwd.y = 0.0
		if fwd.length() > 0.01:
			var step_v: Vector3 = fwd.normalized() * m.whiff_step
			player.velocity.x += step_v.x
			player.velocity.z += step_v.z
		return

	var to_e: Vector3 = target.global_position - player.global_position
	to_e.y = 0.0
	var d: float = to_e.length()
	if d < lunge_standoff or d > lunge_range:
		return

	player.rotation.y = atan2(-to_e.x, -to_e.z)

	var push: Vector3 = to_e.normalized() * m.lunge_speed
	player.velocity.x = push.x
	player.velocity.z = push.z


# ---------------------------------------------------------------- POINGS

func _set_fists(left: bool, right: bool) -> void:
	if fist_l == null or fist_r == null:
		return
	fist_l.monitoring = left
	fist_r.monitoring = right


## Premier contact du coup en cours avec e : remplit sa jauge
## d'étourdissement et la récupération du joueur, puis le note dans
## _hit_list. Faux si e n'est pas frappable ou a déjà encaissé ce coup.
func _register_hit(e, stun: float = 1.0) -> bool:
	if e == null or not is_instance_valid(e) or e in _hit_list or not e.has_method("take_hit"):
		return false
	if e.has_method("add_stun"):
		e.add_stun(stun)
	if player.has_method("add_recover_hit"):
		player.add_recover_hit()
	_hit_list.append(e)
	return true


## Lit ce que les poings touchent réellement. La liste évite qu'un même
## ennemi encaisse plusieurs fois le même coup, frame après frame.
func _collect_hits() -> void:
	for fist in [fist_l, fist_r]:
		if fist == null or not fist.monitoring:
			continue

		for area in fist.get_overlapping_areas():
			var e = area.get_parent()
			if not _register_hit(e, _move.stun):
				continue

			var dir: Vector3 = _hit_dir(e)
			var dmg: int = ComboMove.damage_on(e, _move.damage_mult)
			# Finisher = attaque réaction : réveille l'étourdi
			e.take_hit(dir, dmg, _move == _finisher_move)

			var heavy: bool = _move.heavy_impact
			if heavy:
				_play_hit_sound("hit_heavy", e.global_position, 3.0)
			else:
				_play_punch_sound(e.global_position)
			_sparks.burst(fist.global_position, dir, heavy)
			# Micro-gel sur un coup léger, gel franc sur un coup lourd
			_hit_stop(heavy)
			_shake(_move.shake)

			var side: float = 1.0 if fist == fist_r else -1.0
			rig.hit_impact(0.0 if _move.rig_kind == 3 else side)


## Coup au sol de la chaîne lourde : une onde part devant la taupe et
## frappe tous les ennemis dans le rayon (sauf ceux déjà touchés par ce coup).
func _shockwave(m: ComboMove) -> void:
	_shockwave_done = true
	var fwd: Vector3 = -player.global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length() > 0.01 else Vector3.FORWARD
	var center: Vector3 = player.global_position + fwd * 1.0
	center.y = player.global_position.y

	for e in get_tree().get_nodes_in_group("enemy"):
		if not is_instance_valid(e) or not (e is Node3D) or not e.has_method("take_hit"):
			continue
		if e in _hit_list:
			continue
		var v: Vector3 = (e as Node3D).global_position - center
		v.y = 0.0
		if v.length() > m.shockwave_radius:
			continue
		if e.has_method("add_stun"):
			e.add_stun(m.stun)
		e.take_hit(v.normalized() if v.length() > 0.01 else fwd, ComboMove.damage_on(e, m.shockwave_damage_mult))
		_hit_list.append(e)

	_shatter_breakables(center, m.shockwave_radius)
	var ring := ShockwaveRing.spawn(get_tree().current_scene, center + Vector3.UP * 0.05,
		m.shockwave_radius, 0.3, 0.6, 0)
	ring.hits_player = false
	_sparks.burst(center, Vector3.UP, true)
	Sfx.play("slam", center, 2.0)
	_hit_stop(true)
	_shake(m.shake)


## Direction horizontale joueur → ennemi. Collé au joueur (distance ~0),
## on prend l'avant du joueur : le coup ne doit pas être perdu pour autant.
func _hit_dir(e: Node3D) -> Vector3:
	var dir: Vector3 = e.global_position - player.global_position
	dir.y = 0.0
	if dir.length() > 0.01:
		return dir.normalized()
	var fwd: Vector3 = -player.global_transform.basis.z
	fwd.y = 0.0
	return fwd.normalized() if fwd.length() > 0.01 else Vector3.FORWARD


# ---------------------------------------------------------------- CHARGE

func _handle_charge(delta: float) -> void:
	if _action == Action.PUNCH:
		_process_punch(delta)
		return

	# Phase d'attente : coup normal ou début de charge ?
	if _press_t >= 0.0:
		_press_t += delta

		if player.is_dodging:
			_press_t = -1.0
			return

		if not Input.is_action_pressed("attack"):
			_press_t = -1.0
			_start_chain(Chain.LIGHT, _press_index)
		elif _press_t >= charge_delay:
			_press_t = -1.0
			_action = Action.CHARGE
			_charge_t = 0.0
			charge_ramp = 0.0
			rig.play_charge()
			_charge_sound = Sfx.attach_loop("charge_loop", player, -6.0, false)
		return

	if is_charging:
		if player.is_dodging:
			_stop_charge()
			return

		# Le ralentissement suit la mise en place du poing
		charge_ramp = minf(charge_ramp + delta / maxf(charge_ramp_time, 0.01), 1.0)

		var was_full: bool = _charge_t >= charge_max_time
		_charge_t = minf(_charge_t + delta, charge_max_time)
		rig.set_charge_progress(_charge_t / charge_max_time)
		if not was_full and _charge_t >= charge_max_time:
			rig.charge_full_flash()
			_shake(0.12)

		if not Input.is_action_pressed("attack"):
			_release_charge()


## Sort de la charge (relâchée, esquivée ou mort) : le rig quitte sa pose
## de charge et la boucle sonore s'arrête.
func _stop_charge() -> void:
	_action = Action.NONE
	charge_ramp = 0.0
	rig.end_charge()
	Sfx.stop_loop(_charge_sound)
	_charge_sound = null


func _release_charge() -> void:
	_stop_charge()

	# Charge avortée : on rend un coup normal plutôt que rien
	if _charge_t < charge_min_time:
		_start_chain(Chain.LIGHT, _press_index)
		return

	var span: float = maxf(charge_max_time - charge_min_time, 0.01)
	_punch_power = clampf((_charge_t - charge_min_time) / span, 0.0, 1.0)

	# La cible du magnétisme sert de destination ; à défaut, droit devant.
	var dist: float = lerpf(punch_range_min, punch_range_max, _punch_power)
	var fwd: Vector3 = -player.global_transform.basis.z
	fwd.y = 0.0
	var dest: Vector3 = player.global_position + fwd.normalized() * dist

	var t = rig.get_magnet_target()
	if t != null:
		var to_t: Vector3 = t.global_position - player.global_position
		to_t.y = 0.0
		# Plus de test de distance : si le magnétisme l'a accroché, c'est
		# qu'il est dans sa portée élargie — le poing peut l'atteindre.
		dest = t.global_position
		player.rotation.y = atan2(-to_t.x, -to_t.z)

	_punch_t = 0.0
	_action = Action.PUNCH
	_hit_list.clear()
	_set_fists(false, true)
	rig.play_punch(_punch_power, dest)
	Sfx.play_ui("swing", -3.0)
	Sfx.play_ui("charge_release", lerpf(-6.0, 0.0, _punch_power))


func _process_punch(delta: float) -> void:
	var total: float = punch_out_time + punch_hold_time + punch_back_time

	# Propulsion : le poing reste figé à l'impact pendant que le corps le rejoint
	if _zip_target != null:
		_punch_hits()
		_process_zip(delta, total)
		return

	_punch_t += delta
	rig.set_punch_progress(_punch_t / total)

	# Le poing ne frappe qu'à l'aller et pendant l'arrêt : au retour il rentre
	if _punch_t <= punch_out_time + punch_hold_time:
		_punch_hits()
	else:
		_set_fists(false, false)

	if _punch_t >= total:
		_action = Action.NONE
		_set_fists(false, false)
		rig.end_punch()
		_grace = chain_grace


func _punch_hits() -> void:
	if fist_r == null:
		return
	for area in fist_r.get_overlapping_areas():
		var e = area.get_parent()
		if not _register_hit(e):
			continue

		var dir: Vector3 = _hit_dir(e)
		var dmg: int = maxi(1, int(round(lerpf(1.0, float(punch_damage), _punch_power))))
		e.take_hit(dir, dmg)

		rig.hit_impact(1.0)
		_play_hit_sound("hit_heavy", e.global_position, 3.0)
		_sparks.burst(fist_r.global_position, dir, true)
		_hit_stop(true)   # poing chargé : gros coup
		_shake(punch_shake * _punch_power)

		# Premier ennemi accroché : c'est vers lui que le joueur part
		if _zip_target == null and e is Node3D:
			_zip_target = e
			_zip_t = 0.0


## Tire le joueur vers l'ennemi accroché. À l'arrivée, le poing chargé se
## termine aussitôt et le combo est disponible (coup 1).
func _process_zip(delta: float, total: float) -> void:
	_zip_t += delta
	# Le poing reste à l'arrêt sur l'impact tant que le corps n'est pas arrivé
	rig.set_punch_progress(minf(_punch_t, punch_out_time + punch_hold_time) / total)

	var arrived: bool = false
	if not is_instance_valid(_zip_target) or _zip_t >= zip_max_time:
		arrived = true
	else:
		var to_t: Vector3 = _zip_target.global_position - player.global_position
		to_t.y = 0.0
		var d: float = to_t.length()
		if d <= zip_standoff:
			arrived = true
		else:
			var dir: Vector3 = to_t / d
			player.rotation.y = atan2(-dir.x, -dir.z)
			# Ne dépasse pas le point d'arrivée en une frame
			var spd: float = minf(zip_speed, (d - zip_standoff) / maxf(delta, 0.001))
			player.velocity.x = dir.x * spd
			player.velocity.z = dir.z * spd

	if not arrived:
		return

	_zip_target = null
	player.velocity.x = 0.0
	player.velocity.z = 0.0
	_shake(zip_arrive_shake)
	_action = Action.NONE
	_set_fists(false, false)
	rig.end_punch()
	# Enchaînement direct : le prochain clic part du premier coup de chaîne
	_last_chain = Chain.NONE
	_last_index = -1
	_grace = chain_grace


# ---------------------------------------------------------------- TOUPIE

## La toupie ne se déclenche que près d'un ennemi étourdi : c'est ce qui en
## fait une récompense du combo, pas un outil disponible en permanence.
func _find_stunned_nearby():
	for e in get_tree().get_nodes_in_group("enemy"):
		if not is_instance_valid(e) or not e.has_method("is_stunned"):
			continue
		if not e.is_stunned():
			continue
		var v: Vector3 = e.global_position - player.global_position
		v.y = 0.0
		# Un gros ennemi (le boss) se saisit de plus loin
		var reach: float = float(e.get("reaction_range")) if "reaction_range" in e else spin_trigger_range
		if v.length() <= reach:
			return e
	return null


## Oublie le combo en cours et l'appui en attente : une réaction (toupie,
## slam) prend la main.
func _clear_combo() -> void:
	_move = null
	_t = 0.0
	_grace = 0.0
	_buffered_chain = Chain.NONE
	_press_t = -1.0


## Balayage final de la chaîne légère : une toupie courte qui frappe une
## fois chaque ennemi autour de la taupe, et repousse la foule.
func _start_sweep(m: ComboMove) -> void:
	_start_spin()
	_sweep_move = m
	_spin_len = m.duration
	Sfx.play_ui("swing", m.swing_volume_db)


func _start_spin() -> void:
	_clear_combo()
	_action = Action.SPIN
	_spin_t = 0.0
	_spin_len = spin_duration
	_spin_offset = 0.0
	_spin_hits.clear()
	_set_fists(true, true)
	rig.play_spin()


func _process_spin(delta: float) -> void:
	_spin_t += delta
	if _whirl_grabbing:
		_process_whirl_grab()
		return
	rig.set_spin_progress((_spin_t - _spin_offset) / maxf(_spin_len - _spin_offset, 0.01))

	_spin_hits_check()
	if _whirl_target != null:
		_process_whirl()

	if _spin_t >= _spin_len:
		cancel_spin()


## Termine la toupie. Appelé à la fin normale, ou par le joueur quand il
## esquive : l'esquive doit toujours partir immédiatement.
func cancel_spin() -> void:
	if not is_spinning:
		return
	_action = Action.NONE
	_sweep_move = null
	_set_fists(false, false)
	rig.end_spin()
	_grace = chain_grace
	if _whirl_grabbing:
		# Interrompu pendant la saisie (esquive) : le dozer est simplement lâché
		_whirl_grabbing = false
		rig.end_grab_pose()
		if _whirl_target != null and is_instance_valid(_whirl_target):
			_whirl_target.end_grab()
		_whirl_target = null
		return
	_finish_whirl()


# ---------------------------------------------------------------- TOUPIE DOZER

## La toupie, plus lente, mains jointes : le dozer est tenu devant elle.
## throw : à la fin, la cible est lancée (throw_away) au lieu d'être achevée.
func _start_whirl(target: Node, throw: bool = false) -> void:
	if target == null or not is_instance_valid(target) or not target.begin_grab():
		return
	_whirl_throw = throw
	_clear_combo()
	_action = Action.SPIN
	_spin_t = 0.0
	_spin_hits.clear()
	_set_fists(false, false)   # pas de coups pendant la saisie
	player.velocity.x = 0.0
	player.velocity.z = 0.0

	_whirl_target = target as Node3D
	_whirl_from = _whirl_target.global_position
	_whirl_ground_y = _whirl_target.global_position.y - player.global_position.y
	_whirl_grabbing = true
	_spin_offset = whirl_grab_time
	_spin_len = whirl_grab_time + whirl_duration

	# Face au dozer : les bras partent droit vers lui
	var to_t: Vector3 = _whirl_from - player.global_position
	to_t.y = 0.0
	if to_t.length() > 0.01:
		player.rotation.y = atan2(-to_t.x, -to_t.z)
	rig.play_grab(_whirl_target)


## Saisie : bras tendus vers le dozer, puis ramenés contre le torse avec
## lui. À la fin, la toupie démarre (lentement) depuis cette pose.
func _process_whirl_grab() -> void:
	var k: float = _spin_t / maxf(whirl_grab_time, 0.01)
	rig.set_grab_progress(k)
	if _whirl_target != null and is_instance_valid(_whirl_target):
		_place_whirl_target()
	if k >= 1.0:
		_whirl_grabbing = false
		rig.end_grab_pose()
		rig.play_spin(true)
		_set_fists(true, true)
		Sfx.play_ui("swing", -4.0)


func _whirl_hands() -> Vector3:
	return (rig.hand_l.global_position + rig.hand_r.global_position) * 0.5


## Direction horizontale joueur → mains (les bras tendus de la toupie).
func _whirl_out() -> Vector3:
	var out: Vector3 = _whirl_hands() - player.global_position
	out.y = 0.0
	return out.normalized() if out.length() > 0.01 else -player.global_transform.basis.z


## Le dozer est collé aux mains. Appelé aussi depuis _process : le Rig
## place les mains APRÈS Combat dans la frame physique, le dozer aurait
## sinon une image de retard (visible à cette vitesse de rotation).
func _place_whirl_target() -> Vector3:
	var out: Vector3 = _whirl_out()
	# Le boss se tient à bout de bras, plus loin, et reste au niveau du sol
	var reach: float = float(_whirl_target.get("whirl_reach")) if "whirl_reach" in _whirl_target else whirl_reach
	var keep_h: bool = "whirl_keep_height" in _whirl_target and bool(_whirl_target.get("whirl_keep_height"))
	var pos: Vector3 = _whirl_hands() + out * reach
	if keep_h:
		pos.y = player.global_position.y + _whirl_ground_y + 0.3
	if _whirl_grabbing:
		# Aller : il reste où il est ; retour : il suit les mains jusqu'au torse
		var k: float = _spin_t / maxf(whirl_grab_time, 0.01)
		var split: float = clampf(float(rig.get("grab_reach_part")), 0.05, 0.95)
		if k < split:
			return _whirl_target.global_position
		var e: float = smoothstep(0.0, 1.0, (k - split) / (1.0 - split) * 2.5)
		var held: Vector3 = _whirl_hands() + out * reach * (1.0 if keep_h else 0.6)
		if keep_h:
			held.y = pos.y
		pos = _whirl_from.lerp(held, e)
	_whirl_target.global_position = pos
	_whirl_target.rotation.y = atan2(-out.x, -out.z)   # tête vers l'extérieur
	return pos


func _process_whirl() -> void:
	if not is_instance_valid(_whirl_target):
		_whirl_target = null
		return
	var out: Vector3 = _whirl_out()
	var pos: Vector3 = _place_whirl_target()

	for e in get_tree().get_nodes_in_group("enemy"):
		if e == _whirl_target or not is_instance_valid(e) or not (e is Node3D) or not e.has_method("take_hit"):
			continue
		var v: Vector3 = (e as Node3D).global_position - pos
		v.y = 0.0
		if v.length() > whirl_hit_radius:
			continue
		var last: float = _spin_hits.get(e, -999.0)
		if _spin_t - last < whirl_tick:
			continue
		_spin_hits[e] = _spin_t
		var dir: Vector3 = (e as Node3D).global_position - player.global_position
		dir.y = 0.0
		e.take_hit(dir.normalized() if dir.length() > 0.01 else out, whirl_damage, true)
		_play_hit_sound("hit_heavy", pos, 2.0)
		_sparks.burst(pos, dir)
		_shake(whirl_shake)


## Fin de la toupie (normale ou esquive) : le dozer est lâché et meurt.
func _finish_whirl() -> void:
	if _whirl_target == null:
		return
	var t: Node3D = _whirl_target
	_whirl_target = null
	if not is_instance_valid(t):
		return
	var out: Vector3 = _whirl_out()
	if _whirl_throw and t.has_method("throw_away"):
		# Coup final : lâché à pleine vitesse, il part dans le mur
		_whirl_throw = false
		t.throw_away()
		_play_hit_sound("hit_heavy", t.global_position, 6.0)
		_shake(1.0)
		return
	var ground: Vector3 = t.global_position
	ground.y = player.global_position.y + _whirl_ground_y
	t.global_position = ground
	t.end_grab()
	t.take_hit(out, 999, true)   # tué sur le coup, projeté dans le sens du lancer
	_sparks.burst(ground, Vector3.UP, true)
	_play_hit_sound("hit_heavy", ground, 4.0)
	_shake(slam_shake)


## Contrairement au combo, un même ennemi peut être touché plusieurs fois :
## la toupie inflige des dégâts répétés tant qu'on reste dedans.
func _spin_hits_check() -> void:
	for fist in [fist_l, fist_r]:
		if fist == null:
			continue

		for area in fist.get_overlapping_areas():
			var e = area.get_parent()
			if e == null or not is_instance_valid(e):
				continue
			if not e.has_method("take_hit"):
				continue

			var dir: Vector3 = _hit_dir(e)
			# Balayage : chaque ennemi n'est touché qu'une fois, fort
			if _sweep_move != null:
				if _spin_hits.has(e):
					continue
				_spin_hits[e] = _spin_t
				if e.has_method("add_stun"):
					e.add_stun(_sweep_move.stun)
				e.take_hit(dir, ComboMove.damage_on(e, _sweep_move.damage_mult))
				_play_hit_sound("hit_heavy", e.global_position, 2.0)
				_sparks.burst(fist.global_position, dir, true)
				_hit_stop(true)
				_shake(_sweep_move.shake)
				continue

			var last: float = _spin_hits.get(e, -999.0)
			if _spin_t - last < spin_tick:
				continue
			_spin_hits[e] = _spin_t

			e.take_hit(dir, spin_damage, true)   # attaque réaction
			_play_punch_sound(e.global_position, -3.0)
			_sparks.burst(fist.global_position, dir)
			_shake(spin_shake)


# ---------------------------------------------------------------- SLAM

## Réaction de l'abeille : le joueur l'attrape à deux mains, la lève
## au-dessus de sa tête et la fracasse au sol. On réutilise l'animation du
## coup 3 du rig (armé haut, abattement), l'abeille suit simplement les mains.
func _start_slam(target: Node) -> void:
	if target == null or not is_instance_valid(target):
		return
	if not target.begin_grab():
		return

	_clear_combo()
	_action = Action.SLAM
	_slam_target = target as Node3D
	_slam_t = 0.0
	_slam_impacted = false
	_slam_grab_from = _slam_target.global_position
	_set_fists(false, false)

	player.velocity.x = 0.0
	player.velocity.z = 0.0
	var to_t: Vector3 = _slam_target.global_position - player.global_position
	to_t.y = 0.0
	if to_t.length() > 0.01:
		player.rotation.y = atan2(-to_t.x, -to_t.z)

	# Pas de magnétisme : les mains tiennent l'abeille, elles ne visent rien
	rig.set_forced_magnet(null)
	rig.play_attack(3)
	rig.set_attack_progress(0.0)
	Sfx.play_ui("swing", -4.0)


func _process_slam(delta: float) -> void:
	_slam_t += delta
	player.velocity.x = 0.0
	player.velocity.z = 0.0

	var held: bool = _slam_target != null and is_instance_valid(_slam_target)
	var hands: Vector3 = (rig.hand_l.global_position + rig.hand_r.global_position) * 0.5

	# --- 1. Saisie : l'abeille est tirée jusqu'aux mains ---
	if _slam_t < slam_grab_time:
		if held:
			var k: float = _slam_t / maxf(slam_grab_time, 0.01)
			_slam_target.global_position = _slam_grab_from.lerp(hands, k * k * (3.0 - 2.0 * k))
		return

	# --- 2. Armé + abattement : l'abeille suit les mains ---
	var t: float = (_slam_t - slam_grab_time) / maxf(slam_duration, 0.01)
	rig.set_attack_progress(minf(t, 1.0))

	# Visée : jusqu'à l'impact, le joueur tourne pour choisir où l'abeille tombe
	if not _slam_impacted:
		_slam_steer(delta)

	if not _slam_impacted:
		if held:
			_slam_target.global_position = hands
		if t >= rig.slam_impact_time():
			_slam_impact(hands)

	if t >= 1.0:
		_end_slam()


## Le joueur oriente le slam avec le déplacement (dans le repère caméra).
func _slam_steer(delta: float) -> void:
	if not player.controls_enabled:
		return
	var input := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	if input.length() < 0.2:
		return
	var dir := Vector3(input.x, 0.0, input.y).rotated(Vector3.UP, player.camera_yaw())
	var want: float = atan2(-dir.x, -dir.z)
	player.rotation.y = rotate_toward(player.rotation.y, want, slam_aim_turn_speed * delta)


## L'ennemi le plus proche du point d'impact (hors abeille tenue), ou null.
func _find_crush_victim(ground: Vector3) -> Node3D:
	var best: Node3D = null
	var best_d: float = slam_crush_radius
	for e in get_tree().get_nodes_in_group("enemy"):
		if e == _slam_target or not is_instance_valid(e) or not (e is Node3D) or not e.has_method("take_hit"):
			continue
		var v: Vector3 = (e as Node3D).global_position - ground
		v.y = 0.0
		var d: float = v.length()
		if d <= best_d:
			best_d = d
			best = e as Node3D
	return best


func _shatter_breakables(at: Vector3, radius: float) -> void:
	for b in get_tree().get_nodes_in_group("breakable"):
		if not is_instance_valid(b) or not b.has_method("shatter") or not (b is Node3D):
			continue
		if b.has_method("is_present") and not b.is_present():
			continue
		var c: Vector3 = b.visual_center() if b.has_method("visual_center") else (b as Node3D).global_position
		var v: Vector3 = c - at
		v.y = 0.0
		if v.length() <= radius:
			b.shatter()


## L'impact : l'abeille est écrasée au sol, et sur l'ennemi visé s'il y en a un.
func _slam_impact(hands: Vector3) -> void:
	_slam_impacted = true
	var ground: Vector3 = Vector3(hands.x, player.global_position.y, hands.z)
	var victim: Node3D = _find_crush_victim(ground)
	if victim != null:
		# L'abeille retombe pile sur lui : le rayon sert d'aimant
		ground = Vector3(victim.global_position.x, player.global_position.y, victim.global_position.z)

	var fwd: Vector3 = ground - player.global_position
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length() > 0.01 else -player.global_transform.basis.z

	if _slam_target != null and is_instance_valid(_slam_target):
		_slam_target.global_position = ground
		_slam_target.end_grab()
		var bee_dmg: int = slam_damage + (slam_crush_bee_bonus if victim != null else 0)
		_slam_target.take_hit(fwd, bee_dmg, true)   # attaque réaction
		_sparks.burst(ground, Vector3.UP, true)

	# Les boulets de sable sous l'impact éclatent (celui du dozer écrasé,
	# souvent devant lui, hors du rayon mesuré depuis son centre)
	_shatter_breakables(ground, slam_crush_radius + 0.6)

	if victim != null and is_instance_valid(victim):
		victim.take_hit(fwd, slam_crush_damage, true)
		_sparks.burst(victim.global_position + Vector3.UP * 0.5, Vector3.UP, true)
		_play_hit_sound("hit_heavy", ground, 6.0)

	_play_hit_sound("hit_heavy", ground, 4.0)
	Sfx.play("slam", ground, 2.0)
	_hit_stop(true)
	_shake(slam_crush_shake if victim != null else slam_shake)


func _end_slam() -> void:
	# Sécurité : si l'impact n'a pas eu lieu, on relâche quand même l'abeille
	if not _slam_impacted and _slam_target != null and is_instance_valid(_slam_target):
		_slam_target.end_grab()
	_action = Action.NONE
	_slam_target = null
	rig.end_attack()
	_grace = chain_grace


# ---------------------------------------------------------------- RESSENTI

## Micro-gel du temps à l'impact. C'est ce qui donne le poids aux coups.
func _hit_stop(heavy: bool = false) -> void:
	var dur: float = finisher_hit_stop_time if heavy else hit_stop_time
	if dur <= 0.0:
		return
	# Passe par l'autoload : un seul propriétaire de Engine.time_scale, sinon
	# deux gels concurrents se remettent mutuellement à 1.0.
	HitStop.hit(dur, hit_stop_scale)


## Coup du combo : une des trois variantes punch_1..3, jamais la même deux
## fois de suite.
var _punch_variant: int = 0

func _play_punch_sound(pos: Vector3, volume_db: float = 0.0) -> void:
	_punch_variant = (_punch_variant + 1 + randi() % 2) % 3
	_play_hit_sound("punch_%d" % (_punch_variant + 1), pos, volume_db)


## Joue key s'il existe, sinon retombe sur hit_light : un son manquant
## ne doit pas rendre un coup muet.
func _play_hit_sound(key: String, pos: Vector3, volume_db: float = 0.0) -> void:
	Sfx.play(key if Sfx.sounds.has(key) else "hit_light", pos, volume_db)


func _shake(strength: float) -> void:
	if strength <= 0.0:
		return
	var cam := player.get_viewport().get_camera_3d()
	if cam != null and cam.get_parent().has_method("shake"):
		cam.get_parent().shake(strength)


## Ce que le Lourd (clic droit / Y) ferait maintenant. Vide = rien de disponible.
## Une seule touche pour plusieurs actions : c'est cette chaîne qui dit
## au joueur laquelle, plutôt que de le laisser deviner.
func get_available_action() -> String:
	var target = _reaction_target()
	if target == null:
		return ""
	return target.get_reaction() if target.has_method("get_reaction") else "spin"


## Vrai si une action est en cours ou si le joueur esquive : la commande
## réaction attend qu'il soit libre.
func _is_busy() -> bool:
	return _action != Action.NONE or player.is_dodging


## L'ennemi étourdi sur lequel la commande réaction partirait maintenant.
func _reaction_target():
	if _is_busy():
		return null
	if not player.controls_enabled or player.is_dead():
		return null
	return _find_stunned_nearby()


# ---------------------------------------------------------------- INDICATION

## Étiquette flottante au-dessus de l'ennemi étourdi à portée : elle affiche
## la touche de la commande réaction. Créée par script, partagée par tous les
## ennemis — c'est la portée du joueur qu'elle signale, pas l'ennemi lui-même.
func _build_prompt() -> void:
	_prompt = Label3D.new()
	_prompt.top_level = true
	_prompt.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_prompt.no_depth_test = true
	_prompt.render_priority = 10
	_prompt.font_size = 72
	_prompt.outline_size = 18
	_prompt.pixel_size = 0.006
	_prompt.modulate = prompt_color
	_prompt.outline_modulate = Color.BLACK
	_prompt.visible = false
	add_child(_prompt)


func _input(event: InputEvent) -> void:
	if event is InputEventJoypadButton or event is InputEventJoypadMotion:
		if event is InputEventJoypadMotion and absf(event.axis_value) < 0.3:
			return
		_using_pad = true
	elif event is InputEventKey or event is InputEventMouseButton:
		_using_pad = false


func _process(delta: float) -> void:
	if _whirl_target != null and is_instance_valid(_whirl_target):
		_place_whirl_target()
	if _prompt == null:
		return
	var target = _reaction_target()
	if target == null or not is_instance_valid(target):
		_prompt.visible = false
		_prompt_t = 0.0
		return

	_prompt.text = _action_key_text(HEAVY_ACTION)
	_prompt.global_position = target.global_position + Vector3.UP * prompt_height
	# Apparition en pop puis légère pulsation, pour attirer l'œil sans clignoter
	_prompt_t += delta
	var pop: float = minf(_prompt_t / 0.12, 1.0)
	var pulse: float = 1.0 + 0.08 * sin(_prompt_t * 8.0)
	_prompt.scale = Vector3.ONE * lerpf(1.6, 1.0, pop) * pulse
	_prompt.visible = true


## Texte de la touche liée à action, pour le périphérique utilisé en dernier.
func _action_key_text(action: String) -> String:
	for ev in InputMap.action_get_events(action):
		if _using_pad and ev is InputEventJoypadButton:
			const PAD_NAMES := {0: "A", 1: "B", 2: "X", 3: "Y", 4: "Back", 6: "Start", 9: "LB", 10: "RB"}
			return PAD_NAMES.get(ev.button_index, "Bouton %d" % ev.button_index)
		if not _using_pad and ev is InputEventMouseButton:
			match ev.button_index:
				MOUSE_BUTTON_LEFT:
					return "Clic gauche"
				MOUSE_BUTTON_RIGHT:
					return "Clic droit"
				MOUSE_BUTTON_MIDDLE:
					return "Clic molette"
		if not _using_pad and ev is InputEventKey:
			var code: Key = ev.keycode
			if code == KEY_NONE:
				code = DisplayServer.keyboard_get_keycode_from_physical(ev.physical_keycode)
			return OS.get_keycode_string(code)
	return "?"
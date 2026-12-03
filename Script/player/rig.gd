extends Node3D

## Rig procédural style Rayman : pieds/mains détachés, corps tiré par un ressort.
## Les nœuds Body, FootL, FootR, HandL, HandR sont mis en top_level : ils vivent
## en coordonnées monde et peuvent donc prendre du retard sur le Player.
##
## RÈGLE CENTRALE : le corps est toujours attiré par une extrémité motrice.
## Au repos et à la marche, ce sont les pieds — l'attraction vient du bas, donc
## le buste décroche en arrière, comme pris de vitesse. Dès qu'une main frappe,
## l'attraction bascule vers elle — elle vient du haut et de l'avant, donc le
## buste part en avant. C'est le même calcul dans les deux cas ; seuls le point
## d'attraction et le signe de l'inclinaison changent.
##
## Le magnétisme dévie le poing vers l'ennemi visé. Comme le corps suit la main,
## une seule correction oriente toute la frappe — c'est ce qui permet de se
## passer d'un verrouillage de cible.
##
## Ce script ne gère QUE le visuel. La logique d'attaque (input, combo, dégâts)
## vit dans Combat.gd, qui pilote ce rig via play_attack / set_attack_progress /
## end_attack / play_charge / set_charge_progress / end_charge / play_punch /
## set_punch_progress / end_punch / hit_impact, et lit get_attack_position et
## get_magnet_target.

@export var player_path: NodePath

@export_group("Collision du rig")
@export var clip_enabled: bool = true
@export var body_clip_radius: float = 0.35   ## marge du buste au mur
@export var hand_clip_radius: float = 0.20   ## marge du poing au mur
@export var hand_stuck_time: float = 0.8     ## délai avant rappel de la main
@export_flags_3d_physics var clip_mask: int = 1   ## calque du décor

@export_group("Sécurité")
## Filet de sécurité : si le buste reste décroché de la capsule (ou devient
## invalide), le rig se recale tout seul et l'écrit dans la sortie.
@export var watchdog_enabled: bool = true
@export var watchdog_distance: float = 3.5   ## écart horizontal buste ↔ capsule jugé anormal
@export var watchdog_time: float = 0.75      ## durée d'écart tolérée (une propulsion dure moins)

@export_group("Pieds")
@export var stance_width: float = 0.30      ## écartement latéral des pieds
@export var step_threshold: float = 0.50    ## distance avant de déclencher un pas
@export var step_duration: float = 0.20     ## durée d'un pas
@export var sprint_step_duration: float = 0.14  ## durée d'un pas à pleine course : la cadence accélère
@export var step_duration_jitter: float = 0.12  ## ± variation de chaque pas : le rythme n'est pas métronomique
@export var step_volume_db: float = -16.0   ## bruit de pas : discret, on l'entend souvent
@export var sprint_step_volume_db: float = -13.0 ## en course, les pas tapent plus fort
@export var step_height: float = 0.20       ## hauteur de l'arc du pas
@export var step_lead: float = 0.45         ## anticipation dans la direction du mouvement

@export_group("Corps")
@export var body_height: float = 1.00
@export var stiffness: float = 90.0         ## force du champ d'attraction
@export var damping: float = 6.0            ## plus bas = plus de rebond
@export var lean_degrees: float = 20.0      ## inclinaison max quand les pieds mènent
@export var lean_pull_scale: float = 0.35   ## étirement (unités) pour l'inclinaison max
@export var lean_speed: float = 14.0        ## rapidité de la bascule

@export_group("Attraction par les mains")
@export var punch_attract: float = 0.40     ## poids de la main pour un coup simple
@export var slam_attract: float = 0.55      ## poids pour le coup 3
@export var charged_attract: float = 0.70   ## poids pour le poing chargé
@export var attract_speed: float = 12.0     ## vitesse de bascule entre pieds et main
@export var attract_gap: float = 0.55       ## distance à laquelle le corps suit la main
@export var attract_rise: float = 0.10      ## élévation du corps quand la main mène
@export var hand_lean_degrees: float = 75.0 ## inclinaison max quand la main mène

@export_group("Magnétisme")
@export var magnet_range: float = 3.5        ## portée de l'accrochage
@export var magnet_angle: float = 130.0      ## cône devant le joueur, en degrés
@export var magnet_strength: float = 0.75    ## 0 = aucun, 1 = le poing va pile dessus
@export var magnet_align_weight: float = 2.2 ## poids de l'alignement face à la distance
@export var magnet_standoff: float = 0.5     ## le poing s'arrête devant, pas dedans
@export var magnet_ramp_start: float = 0.35  ## avant ce point du coup (0-1) : aucune correction, l'arc est pur
@export var magnet_ramp_end: float = 0.85    ## à partir de ce point : correction à pleine puissance
@export_flags_3d_physics var magnet_mask: int = 2
## Distance horizontale max entre le buste et un poing du combo, même
## attiré par une cible lointaine : au-delà, le bras a l'air de s'arracher.
@export var max_fist_distance: float = 2.2

@export_group("Ressenti des pas")
@export var bob_height: float = 0.07        ## montée du corps pendant un pas
@export var sway_degrees: float = 5.0       ## roulis vers le pied d'appui
@export var push_impulse: float = 0.9       ## coup de reins au départ du pas
@export var land_impulse: float = 1.3       ## encaissement à la pose

@export_group("Sprint")
@export var sprint_lean_multiplier: float = 1.7
@export var sprint_lead_multiplier: float = 1.8
@export var sprint_swing_multiplier: float = 1.6

@export_group("Esquive")
@export var dodge_step_duration: float = 0.11
@export var dodge_lead_multiplier: float = 2.6

@export_group("Mains")
@export var hand_offset := Vector3(0.55, 0.02, 0.05)  ## x latéral, y hauteur, z arrière
@export var hand_stiffness: float = 55.0
@export var hand_damping: float = 7.0
@export var hand_swing: float = 0.35

@export_group("Mains pendantes")
## Au repos, chaque poing pend au bout de son fil électrique comme un pendule :
## accroché à l'épaule, il tombe sous l'effet de la gravité, traîne derrière
## le mouvement et se balance. Les coups le pilotent toujours directement.
@export var hang_enabled: bool = true
## Point d'accroche du fil (repère du buste, x par côté). Juste à la surface
## du corps : plus à l'intérieur, les poings frotteraient contre lui.
@export var shoulder_anchor := Vector3(0.4, -0.3, 0.0)
@export var hang_length: float = 0.34        ## longueur du fil : distance max épaule → poing
@export var hang_spread: float = 0.17        ## écart latéral du poing au repos, vers l'extérieur
@export var hang_body_margin: float = 0.03   ## jeu entre le poing et la surface du corps
## En course, les poings filent DERRIÈRE le corps, dans l'axe de la course
## (pas sur les côtés) : le fil s'allonge vers l'arrière jusqu'à cette
## distance en plein sprint.
@export var hang_run_trail: float = 0.5
## Remontée des poings en mouvement (fraction de la chute au repos) : portés
## par l'air, ils pendent moins. Dès la marche, puis davantage en sprint.
@export var hang_move_lift: float = 0.25
@export var hang_run_lift: float = 0.3
## Hauteur minimale du centre du poing au-dessus du sol : la longueur du
## poing qui pend (jointures vers le bas) plus un petit jeu. Ne traverse
## jamais le sol.
@export var hang_floor_clearance: float = 0.36
## Rappel renforcé en mouvement (× (1 + valeur) à pleine vitesse) : les
## poings tiennent leur place derrière au lieu de ballotter.
@export var hang_move_stiffness: float = 5.0
@export var hang_run_blend: float = 6.0      ## vitesse d'ouverture / fermeture
@export var hang_gravity: float = 16.0
@export var hang_stiffness: float = 10.0     ## rappel doux vers la position de repos
@export var hang_damping: float = 2.6        ## bas = balancement qui dure

@export_group("Attaque")
## Coups 1 et 2 sans animation : des DIRECTS. Le poing part de l'épaule et file en ligne
## droite vers l'avant (pas en arc de cercle, ce qui donnait des claques).
@export var attack_reach: float = 0.85      ## distance du poing tendu devant le buste
@export var attack_height: float = 0.15     ## hauteur relative au centre du corps
@export var attack_recover: float = 0.12    ## retour progressif au ressort
## Positions du poing dans le repère du joueur (x vers le côté du poing,
## z négatif = devant, y = hauteur en plus de attack_height)
@export var punch_guard := Vector3(0.32, 0.0, -0.3)    ## garde : devant l'épaule
@export var punch_cocked := Vector3(0.4, 0.05, 0.25)   ## armé : ramené contre l'épaule, en arrière
@export var punch_inward: float = 0.12      ## poing tendu : écart à l'axe du corps (il rentre vers le centre)
@export_group("Poids du coup")
## Le poing se ramène à l'épaule (il prend de l'élan), part d'un coup en
## ligne droite, dépasse un peu sa cible, puis revient en garde.
@export var attack_anticipation_end: float = 0.25  ## fin de l'armé (part du coup) : assez long pour se voir
@export var attack_strike_end: float = 0.55        ## fin de la détente (poing au bout)
@export var punch_overshoot: float = 0.15          ## dépassement au bout de la détente (part de la portée)
@export var attack_stretch: float = 0.35           ## étirement du gantelet pendant la frappe
@export var use_fist_trails: bool = false          ## traînée d'air (ruban blanc) derrière les poings qui frappent
## Rotation des épaules : à l'armé l'épaule qui frappe recule, à la détente
## elle passe devant (comme un vrai direct qui part de la hanche).
@export var attack_body_twist_deg: float = 22.0
## Transfert du poids : à l'armé le corps recule, à la détente il part en
## avant derrière le poing (mètres).
@export var attack_body_shift: float = 0.15
## Retour du buste en place une fois le coup fini (plus grand = plus sec)
@export var attack_body_settle: float = 10.0
@export_group("")

@export_group("Coup 3 (frappe verticale)")
@export var slam_wind_end: float = 0.45     ## fin de l'armé (fraction du coup)
@export var slam_strike_end: float = 0.72   ## fin de l'abattement
@export var slam_top: float = 1.15          ## hauteur au sommet de l'armé
@export var slam_back: float = 0.55         ## recul derrière le corps à l'armé
@export var slam_reach: float = 1.20        ## avancée au point d'impact
@export var slam_bottom: float = -0.30      ## hauteur au point d'impact
@export var slam_spread: float = 0.30       ## écartement des mains au repos
@export var slam_join: float = 0.06         ## écartement au sommet (mains collées)

@export_group("Attaque chargée")
## Mise en place avant que ça tourne. Réglée dans Combat.gd
## (charge_ramp_time), qui la recopie ici : le ralentissement du joueur suit
## exactement la mise en place du poing.
var charge_windup: float = 0.18
@export var charge_orbit_min: float = 0.18  ## rayon du cercle au début de la charge
@export var charge_orbit_max: float = 0.42  ## rayon à charge pleine
@export var charge_spin_min: float = 9.0    ## vitesse de rotation (rad/s) au début
@export var charge_spin_max: float = 38.0   ## vitesse à charge pleine
@export var charge_crouch: float = 0.15     ## tassement du corps
@export var charge_lean_back: float = 0.22  ## recul du corps pendant l'armement
@export var charge_shake: float = 0.03      ## vibration à charge pleine
@export var magnet_range_charged: float = 8.0


@export_group("Toupie")
@export var spin_radius: float = 0.95      ## rayon des poings pendant la rotation
@export var spin_rate: float = 16.0        ## rad/s
@export var spin_height: float = 0.75
@export var spin_body_tilt: float = 8.0    ## léger penché, en degrés
## Toupie à deux mains (dozer tenu) : même mouvement que la toupie
## normale, mais les deux mains tournent ensemble au même endroit.
@export var whirl_rate: float = 18.0       ## vitesse atteinte à la fin (rad/s)
@export var whirl_start_speed: float = 0.35  ## vitesse de départ (fraction de whirl_rate)
@export var whirl_accel_curve: float = 1.2   ## > 1 : démarre lentement, accélère de plus en plus
@export var whirl_hand_radius: float = 0.85 ## rayon des mains autour du joueur
@export var whirl_hand_gap: float = 0.2    ## demi-écart entre les deux mains
## Les mains ne sont pas collées au corps : un ressort les attire vers l'avant
## du torse. Elles prennent du retard quand il accélère, le rattrapent en
## oscillant, et le dépassent un peu au lâcher.
@export var whirl_follow_stiffness: float = 35.0  ## force d'attraction vers l'avant du torse
@export var whirl_follow_damping: float = 3.5     ## plus bas = ça oscille davantage
@export var whirl_follow_drag: float = 2.0        ## frein de l'air : retard qui grandit avec la vitesse
## Poids du dozer : les poings tombent quand ça tourne lentement (début,
## fin) et remontent avec la vitesse ; l'orbite penche comme un lancer de
## marteau. La hauteur suit un ressort : les poings se laissent porter.
@export var whirl_droop: float = 0.45      ## chute des poings à l'arrêt (m)
@export var whirl_lean_back: float = 14.0  ## buste penché en arrière pendant la rotation (degrés)
@export var whirl_lean_side: float = 8.0   ## buste penché du côté où il tourne (degrés)
@export var whirl_tilt: float = 0.22       ## inclinaison de l'orbite (m de haut en bas)
@export var whirl_y_stiffness: float = 35.0
@export var whirl_y_damping: float = 5.0
## Saisie du dozer, avant la toupie : les mains vont le chercher, puis le
## ramènent contre le torse ; le corps plonge en avant puis se redresse.
@export var grab_reach_part: float = 0.5   ## part de la saisie passée à tendre les bras
@export var grab_crouch: float = 0.22      ## le corps plonge de tant (m)
@export var grab_lean_forward: float = 22.0  ## penché en avant en tendant les bras (degrés)
@export var grab_lean_back: float = 10.0   ## penché en arrière en le ramenant (degrés)
@export var grab_arc_height: float = 0.3   ## arc des mains à l'aller (m)
@export_group("Poing chargé")
@export var punch_height: float = 0.85      ## hauteur de vol, relative au corps
## Durées du vol du poing : réglées dans Combat.gd (seule source), qui les
## recopie ici à son _ready. Deux réglages séparés désynchronisaient le
## poing dessiné et sa hitbox.
var punch_out_time: float = 0.14    ## aller
var punch_hold_time: float = 0.08   ## arrêt au bout
var punch_back_time: float = 0.22   ## retour

@export_group("Retour des mains")
## Après un coup, la main revient en arc autour du corps au lieu de couper
## au plus court : une ligne droite la ferait passer à travers le torse.
@export var return_time: float = 0.22
@export var return_bulge: float = 0.12        ## l'arc s'écarte du corps à mi-chemin
@export var body_avoid_radius: float = 0.55   ## distance minimale main ↔ axe du corps (torse 0.4 + poing 0.2, moins un léger contact)
## Au-delà de cet écart (degrés), passer par l'avant ferait un trop grand
## détour : la main prend le chemin le plus court, quitte à passer derrière.
@export var return_front_max_degrees: float = 240.0

@export_group("Impact")
@export var impact_hold: float = 0.10      ## durée du blocage du poing
@export var impact_recoil: float = 0.12    ## léger recul au contact

@export_group("Ragdoll (mort)")
@export var ragdoll_gravity: float = 20.0
@onready var player: CharacterBody3D = get_node(player_path)

@onready var body: Node3D = $Body
@onready var foot_l: Node3D = $FootL
@onready var foot_r: Node3D = $FootR
@onready var hand_l: Node3D = $HandL
@onready var hand_r: Node3D = $HandR


class Foot:
	var node: Node3D
	var side: float = 1.0
	var planted := Vector3.ZERO
	var stepping := false
	var t := 0.0
	var from := Vector3.ZERO
	var to := Vector3.ZERO
	var dur_k := 1.0   ## variation de durée tirée à chaque pas


class Hand:
	var node: Node3D
	var side: float = 1.0
	var pos := Vector3.ZERO
	var vel := Vector3.ZERO


var _feet := []
var _hands := []
var _hang_run_k: float = 0.0     ## 0 en marche → 1 en plein sprint (lissé)

var _body_pos := Vector3.ZERO
var _body_vel := Vector3.ZERO
var _watch_t: float = 0.0

var _was_dodging := false

var _ragdoll: bool = false
var _ragdoll_vel: Dictionary = {}   ## Node3D → vitesse de chute courante

var _spinning: bool = false
var _spin_k: float = 0.0
var _spin_angle_t: float = 0.0
var _spin_two_hands: bool = false
var _grabbing: bool = false
var _grab_k: float = 0.0
var _grab_target: Node3D = null
var _grab_from: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]   ## mains au début (gauche, droite)
var _grab_seize: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]  ## mains au moment de la prise
var _whirl_y: float = 0.0     ## décalage vertical des poings (ressort)
var _whirl_ha: float = 0.0    ## angle des mains (rad), attiré par celui du corps
var _whirl_hw: float = 0.0    ## vitesse angulaire des mains
var _whirl_vy: float = 0.0

## Poids courant de l'attraction par la main : 0 = pieds seuls, 1 = main seule.
## Lissé pour éviter les à-coups au début et à la fin d'un coup.
var _lead_w: float = 0.0

var _stuck_t := [0.0, 0.0]   ## index 0 = gauche, 1 = droite

## Attaque : 0 = aucune, 1 = main droite, 2 = main gauche, 3 = slam deux mains
var _atk_kind: int = 0
var _atk_t: float = 0.0
var _recover_t: float = 0.0
var _recover_side: float = 0.0   ## 0 = les deux mains récupèrent
## Corps qui accompagne le coup du combo : -1 = armé, +1 = bout de frappe
var _swing_body: float = 0.0
var _swing_side: float = 1.0     ## main qui frappe : 1 = droite, -1 = gauche
## Pose du buste ajoutée pendant un coup du combo (animation ou direct),
## qui revient doucement à zéro après le coup
var _swing_yaw: float = 0.0       ## radians
var _swing_lean: float = 0.0      ## radians, positif = penché en avant
var _swing_shift := Vector3.ZERO  ## repère du geste, x vers le côté du poing
var _swing_roll: float = 0.0      ## radians, positif = penché vers la droite (ou le poing)
var _swing_w: float = 0.0         ## poids de l'animation en cours (ouverture d'une toupie...)
var _swing_basis := Basis.IDENTITY   ## repère dans lequel _swing_shift s'applique
## Buste avant le décalage d'animation : origine des poses (voir pose_frame)
var _body_base := Vector3.ZERO
var _spin_angle0: float = 0.0     ## angle du corps au début de la toupie

## Gestes animables à l'éditeur de poses (F2 en jeu). Un geste qui a son
## fichier data/animations/<geste>.tres le joue ; sinon il garde son
## mouvement calculé, réglé par les paramètres de ce script.
##   punch          coups 1 et 2 (poing droit, le gauche en miroir)
##   slam           coup 3 et abeille fracassée (deux mains)
##   charge         armement du poing chargé (en boucle)
##   punch_release  poing chargé lancé (le poing droit vise seul la cible)
##   grab           saisie du dozer (deux mains)
##   spin           toupie (un tour, en boucle, dans le repère qui tourne)
##   whirl          toupie à deux mains avec le dozer (idem)
const SLOTS: Array[StringName] = [&"punch", &"slam", &"charge", &"punch_release", &"grab", &"spin", &"whirl"]
## Gestes en boucle : l'instant de l'animation est la position dans le tour
const LOOP_SLOTS: Array[StringName] = [&"charge", &"spin", &"whirl"]
## Animations chargées (geste → PoseAnimation)
var animations: Dictionary = {}

## Vrai pendant l'édition des poses : pas de magnétisme (le poing va
## exactement là où la pose le place)
var preview_mode: bool = false

## Cible du magnétisme. Non typée : un nœud libéré ne peut pas être assigné
## à une variable typée Node3D, ce qui ferait planter avant qu'on puisse tester.
var _magnet_target = null
## Cible imposée par Combat (coup lourd sur un ennemi étourdi) : remplace
## la recherche habituelle tant qu'elle est définie.
var _forced_magnet = null

## Charge : mise en place, puis cercle vertical devant le corps
var _charging: bool = false
var _charge_k: float = 0.0
var _spin_angle: float = 0.0
var _charge_from := Vector3.ZERO   ## d'où la main part
var _windup_t: float = 0.0         ## progression de la mise en place, 0 → 1

## Poing chargé : la main quitte le corps, vole, frappe, revient.
## Le joueur, lui, ne bouge pas — c'est ce qui distingue cette attaque du dash.
var _punching: bool = false
var _punch_k: float = 0.0          ## progression 0 → 1 sur l'aller-retour complet
var _punch_from := Vector3.ZERO
var _punch_target := Vector3.ZERO
var _punch_hit: bool = false       ## le poing a buté : il ne repart pas en avant

## Lueur de charge pleine (voir charge_full_flash)
@export var charge_glow_hold_alpha: float = 0.35

@export_group("Gantelets")
@export var use_gauntlets: bool = true      ## remplace les sphères des mains par les gantelets mécaniques
@export var gauntlet_outline: float = 0.008 ## épaisseur du contour noir (0 = aucun)
@export var gauntlet_scale: float = 1.1     ## taille des poings
## Rotation sur l'axe du bras : 90 = poing vertical (jointures à la verticale,
## pouce en haut), 0 = poing à plat.
@export var gauntlet_roll: float = 90.0
## Vitesse à laquelle les jointures se tournent vers la cible quand un coup part
@export var gauntlet_aim_speed: float = 45.0
## Vitesse de retour vers le sol une fois le coup fini (plus douce)
@export var gauntlet_rest_speed: float = 10.0
## Vitesse de déplacement à partir de laquelle les poings sont à l'horizontale
## (en dessous, ils se relèvent progressivement depuis la position « bras ballants »)
@export var gauntlet_move_full_speed: float = 4.0
## Rotation sur l'axe du bras pendant le déplacement : -90 = pouces vers le bas
@export var gauntlet_move_roll: float = -90.0
var _gauntlet_r: Gauntlet = null
var _trail_l: FistTrail = null
var _trail_r: FistTrail = null

@export_group("Bottes")
@export var use_boots: bool = true          ## remplace les sphères des pieds par des bottes mécaniques
@export var boot_scale: float = 1.15
@export var boot_toe_lift: float = 18.0     ## bascule de la pointe pendant un pas (degrés)
@export var boot_turn_limit: float = 70.0   ## au-delà, un pied posé pivote sur place
@export var use_outfit: bool = true         ## foulard, ceinture et petit sac de la taupe (ancien modèle)
## Taupe modélisée dans Blender (corps + tenue) à la place de Mole2.fbx et de
## la tenue en primitives. Désactiver pour revenir à l'ancien modèle.
@export var use_mole_model: bool = true
## Écart latéral ajouté aux mains avec la taupe Blender : le poncho est plus
## large que l'ancien cône, les poings s'en éloignent d'autant.
@export var mole_hand_spread: float = 0.15
@export var use_tethers: bool = true        ## filaments électriques corps ↔ membres
## Pendant un coup, les filaments des poings se courbent en arc, traînant
## derrière le mouvement du poing comme un câble fouetté. Fraction de la
## longueur du filament (0 = toujours tendu).
@export var tether_attack_bow: float = 0.35
@export var tether_bow_in: float = 14.0     ## vitesse d'apparition de l'arc
@export var tether_bow_out: float = 5.0     ## vitesse de retour à un fil tendu
var _tethers: EnergyTethers = null
var _bow_k: float = 0.0                       ## 0 tendu → 1 arc plein (lissé)
var _bow_dir: Array[Vector3] = [Vector3.UP, Vector3.UP]   ## sens de l'arc par poing
var _bow_prev: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
## Par pied : [botte, Foot, cap actuel, cap au début du pas, était en l'air]
var _boots: Array = []
## [gantelet, côté, direction actuelle des jointures, roulis actuel en degrés]
var _gauntlets: Array = []
var _glow_mat: StandardMaterial3D = null
var _glow_tween: Tween = null
var _glow_base_scale := Vector3.ZERO

## Retour en arc, par main (0 = gauche, 1 = droite).
## _return_t : 0 → 1 pendant le retour, -1 = démarrer à la prochaine frame libre,
## >= 1 = inactif. _return_from : départ en coordonnées polaires du corps.
var _return_t := [1.0, 1.0]
var _return_from := [Vector3.ZERO, Vector3.ZERO]

## Pose « objet obtenu » (voir present_item)
@export_group("Objet obtenu")
@export var present_lean_degrees: float = 14.0   ## cambrure du buste vers l'arrière
@export var present_fist_height: float = 0.95    ## poing au-dessus du centre du corps
@export var present_item_height: float = 0.3     ## centre de l'objet au-dessus de la paume
@export var present_item_scale: float = 0.65     ## taille de l'objet tenu (la clé fait 0,7 m)
var _presenting: bool = false
var _present_item: Node3D = null

## Impact
var _impact_t: float = 0.0
var _impact_pos := Vector3.ZERO
var _impact_side: float = 0.0


func _ready() -> void:
	for slot: StringName in SLOTS:
		var anim: PoseAnimation = PoseAnimation.load_slot(slot)
		if anim != null:
			animations[slot] = anim
	if use_mole_model:
		# Les poings pendent depuis les épaules : on écarte les deux
		shoulder_anchor.x += mole_hand_spread * 0.5
		hang_spread += mole_hand_spread
	for n in [body, foot_l, foot_r, hand_l, hand_r]:
		n.top_level = true

	for data in [[foot_l, -1.0], [foot_r, 1.0]]:
		var f := Foot.new()
		f.node = data[0]
		f.side = data[1]
		_feet.append(f)

	for f in _feet:
		f.planted = _rest_target(f)
		f.node.global_position = f.planted

	_body_pos = player.global_position + Vector3.UP * body_height
	body.global_position = _body_pos

	for data in [[hand_l, -1.0], [hand_r, 1.0]]:
		var h := Hand.new()
		h.node = data[0]
		h.side = data[1]
		h.pos = _body_pos + Vector3(hand_offset.x * h.side, hand_offset.y, hand_offset.z)
		h.node.global_position = h.pos
		_hands.append(h)

	if use_gauntlets:
		_attach_gauntlets()
	if use_boots:
		_attach_boots()
	if use_mole_model:
		_attach_mole_model()
	elif use_outfit:
		body.add_child(MoleOutfit.create(gauntlet_outline))
	if use_tethers:
		_attach_tethers()


func _physics_process(delta: float) -> void:
	if _ragdoll:
		_update_ragdoll(delta)
		return
	if _presenting:
		return   # la pose « objet obtenu » tient le corps et les mains

	# La cible est libre entre deux coups (le marqueur peut donc l'afficher en
	# continu), mais verrouillée pendant une frappe : sinon le poing zigzaguerait
	# entre deux ennemis en plein mouvement.
	if _atk_kind == 0 and not _punching:
		_acquire_magnet()
	

	_update_lead(delta)
	_update_feet(delta)
	_update_body(delta)
	_update_charge_body()
	_update_hands(delta)
	_update_gauntlets(delta)
	_update_trails()
	_update_boots(delta)
	_update_tether_bow(delta)
	if watchdog_enabled:
		_watchdog(delta)


## Bug rapporté : après un dard pris en pleine attaque, seuls les pieds
## suivaient, le buste et les mains restaient figés (vie > 0). Cause non
## reproduite. Ce garde-fou détecte l'état (position invalide, ou buste
## resté loin de la capsule trop longtemps), recale le haut du corps et
## décrit l'état du rig dans la sortie pour retrouver la cause.
func _watchdog(delta: float) -> void:
	var invalid: bool = not _body_pos.is_finite() or not _body_vel.is_finite() \
		or not body.global_transform.origin.is_finite()
	for h in _hands:
		if not h.pos.is_finite() or not h.vel.is_finite():
			invalid = true
	var off: float = Vector2(_body_pos.x - player.global_position.x, _body_pos.z - player.global_position.z).length()
	if invalid or off > watchdog_distance:
		_watch_t += delta
	else:
		_watch_t = 0.0
	if not invalid and _watch_t < watchdog_time:
		return

	push_warning("Rig : haut du corps décroché (%s), recalé. atk_kind=%d atk_t=%.2f lead_w=%.2f punching=%s charging=%s spinning=%s presenting=%s écart=%.2f m time_scale=%.2f" % [
		"position invalide" if invalid else "trop loin",
		_atk_kind, _atk_t, _lead_w, _punching, _charging, _spinning, _presenting, off, Engine.time_scale])
	_watch_t = 0.0
	_snap_upper_body()


## Le joueur vient d'être téléporté (checkpoint, cinématique) : pieds, buste,
## mains et fils sont remis d'un coup autour de lui. Sans ça, ils restent à
## l'ancienne position et rejoignent le corps en traversant la salle, fils
## électriques étirés derrière eux.
func snap_to_player() -> void:
	for f in _feet:
		f.stepping = false
		f.t = 0.0
		f.planted = _rest_target(f)
		f.node.global_position = f.planted
	_snap_upper_body()
	_reset_tether_bows()


## Remet buste et mains à leur place de repos, vitesses à zéro.
func _snap_upper_body() -> void:
	var yaw := Basis(Vector3.UP, player.rotation.y)
	_body_pos = player.global_position + Vector3.UP * body_height
	_body_vel = Vector3.ZERO
	body.global_transform = Transform3D(yaw, _body_pos)
	for h in _hands:
		h.pos = _body_pos + yaw * Vector3(hand_offset.x * h.side, hand_offset.y, hand_offset.z)
		h.vel = Vector3.ZERO
		h.node.global_position = h.pos


## Appelé par Player.gd à la mort. Chaque membre arrête d'être piloté par le
## rig et tombe en chute libre jusqu'au sol détecté sous lui.
func ragdoll() -> void:
	_ragdoll = true
	if _tethers != null:
		_tethers.visible = false   # les membres tombent chacun de leur côté
	_ragdoll_vel.clear()
	for n in [body, foot_l, foot_r, hand_l, hand_r]:
		_ragdoll_vel[n] = Vector3.ZERO


## Pas de vraie physique de corps rigide : chaque membre tombe seul, sans
## interagir avec les autres, jusqu'au sol qu'un rayon détecte sous lui —
## suffisant pour que le personnage s'effondre plutôt que de rester figé
## debout, sans avoir à transformer les membres en RigidBody3D.
func _update_ragdoll(delta: float) -> void:
	for n in [body, foot_l, foot_r, hand_l, hand_r]:
		var vel: Vector3 = _ragdoll_vel.get(n, Vector3.ZERO)
		var ground_y: float = _ground_below(n.global_position)

		if n.global_position.y > ground_y + 0.02:
			vel.y -= ragdoll_gravity * delta
			var pos: Vector3 = n.global_position
			pos.y += vel.y * delta
			if pos.y < ground_y:
				pos.y = ground_y
				vel.y = 0.0
			n.global_position = pos
		else:
			var pos: Vector3 = n.global_position
			pos.y = ground_y
			n.global_position = pos
			vel = Vector3.ZERO

		_ragdoll_vel[n] = vel


## Réutilise le même calque que le clip du rig (le décor) : sol, plateforme,
## rampe comptent tous, un membre qui meurt sur la plateforme s'arrête donc
## dessus plutôt que de traverser jusqu'au sol du dessous.
func _ground_below(pos: Vector3) -> float:
	var space := get_world_3d().direct_space_state
	var from: Vector3 = pos + Vector3.UP * 2.0
	var to: Vector3 = pos + Vector3.DOWN * 10.0

	var q := PhysicsRayQueryParameters3D.create(from, to)
	q.exclude = [player.get_rid()]
	q.collision_mask = clip_mask

	var hit := space.intersect_ray(q)
	if hit.is_empty():
		return pos.y - 10.0   # rien détecté : il continue de tomber plutôt que de rester bloqué en l'air
	return hit.position.y


# ---------------------------------------------------------------- MAGNÉTISME

func get_magnet_target():
	if _magnet_target != null and not is_instance_valid(_magnet_target):
		_magnet_target = null
	return _magnet_target


## L'intention du joueur : sa direction d'entrée s'il pousse le stick,
## son orientation actuelle sinon.
func _player_intent() -> Vector3:
	var v := Vector3(
		Input.get_axis("move_left", "move_right"),
		0.0,
		Input.get_axis("move_forward", "move_back")
	).rotated(Vector3.UP, player.camera_yaw() if player.has_method("camera_yaw") else deg_to_rad(45.0))

	if v.length() > 0.15:
		return v.normalized()
	return -player.global_transform.basis.z


## La cible visée. Le critère n'est PAS la proximité seule : c'est le meilleur
## compromis entre proximité et alignement avec l'intention du joueur. Un ennemi
## un peu plus loin mais pile dans l'axe du stick gagne contre un ennemi collé
## sur le côté — sans ça le joueur ne peut pas choisir sa cible, ce qui est
## indispensable quand il n'y a pas de verrouillage.
func _acquire_magnet() -> void:
	_magnet_target = null
	if _forced_magnet != null and is_instance_valid(_forced_magnet):
		_magnet_target = _forced_magnet
		return

	var space := get_world_3d().direct_space_state
	var shape := SphereShape3D.new()
	# Portée élargie pendant la charge : le poing vole beaucoup plus loin
	# qu'un coup au contact, la recherche doit suivre.
	var reach: float = magnet_range_charged if _charging else magnet_range
	shape.radius = reach

	var params := PhysicsShapeQueryParameters3D.new()
	params.shape = shape
	params.transform = Transform3D(Basis(), _body_pos)
	params.collision_mask = magnet_mask
	params.collide_with_areas = true
	params.collide_with_bodies = false

	var intent: Vector3 = _player_intent()
	var half: float = cos(deg_to_rad(magnet_angle) * 0.5)
	var best_score: float = -INF

	for hit in space.intersect_shape(params, 8):
		var e = hit.collider.get_parent()
		if e == null or not is_instance_valid(e):
			continue
		if not e.has_method("take_hit"):
			continue

		var to_e: Vector3 = e.global_position - _body_pos
		to_e.y = 0.0
		var d: float = to_e.length()
		if d < 0.01:
			continue

		var dir: Vector3 = to_e / d
		var align: float = intent.dot(dir)
		if align < half:
			continue   # hors du cône : on ne frappe jamais dans le dos

		var near: float = 1.0 - clampf(d / reach, 0.0, 1.0)
		var score: float = near + align * magnet_align_weight

		if score > best_score:
			best_score = score
			_magnet_target = e

## Dévie une position de main vers la cible. Comme le corps est attiré par la
## main, tout le personnage suit — le magnétisme oriente donc la frappe entière.
##
## La correction est nulle en début de coup et monte progressivement : sans
## cette rampe, la main est tirée vers la cible dès la première frame et
## l'arc de l'animation ne se voit plus, ça a l'air d'un téléport.
func _magnetize(pos: Vector3, t: float) -> Vector3:
	var target = get_magnet_target()
	if target == null:
		return pos

	var aim: Vector3 = target.global_position
	aim.y = pos.y   # on ne corrige que l'horizontale

	# Le poing s'arrête devant l'ennemi, pas dedans
	var to_aim: Vector3 = aim - _body_pos
	var d: float = to_aim.length()
	if d > 0.01:
		aim = _body_pos + to_aim / d * maxf(d - magnet_standoff, 0.3)

	var ramp: float = clampf(
		inverse_lerp(magnet_ramp_start, magnet_ramp_end, t), 0.0, 1.0
	)
	return _clamp_to_body(pos.lerp(aim, magnet_strength * ramp))


## Ramène une position de main à max_fist_distance du buste (à l'horizontale).
func _clamp_to_body(pos: Vector3) -> Vector3:
	var off := Vector3(pos.x - _body_pos.x, 0.0, pos.z - _body_pos.z)
	var d: float = off.length()
	if d <= max_fist_distance or d < 0.001:
		return pos
	off *= max_fist_distance / d
	return Vector3(_body_pos.x + off.x, pos.y, _body_pos.z + off.z)


## Combat impose la cible du prochain coup (null pour revenir à la normale).
func set_forced_magnet(target) -> void:
	_forced_magnet = target


# ------------------------------------------------------- ATTRACTION UNIFIÉE

## Poids visé de l'attraction par la main, selon ce qui se passe.
func _target_lead_weight() -> float:
	if _punching:
		return charged_attract
	if _charging:
		return 0.0          # la charge tire le corps en arrière, pas en avant
	match _atk_kind:
		1, 2:
			return punch_attract
		3:
			return slam_attract
	return 0.0


func _update_lead(delta: float) -> void:
	var t: float = 1.0 - exp(-attract_speed * delta)
	_lead_w = lerpf(_lead_w, _target_lead_weight(), t)


## La main qui mène le mouvement. Lue avec une frame de retard, ce qui est
## exactement ce qu'on veut : le corps réagit après la main, pas avec elle.
func _lead_hand_position() -> Vector3:
	if _punching:
		return hand_r.global_position
	if _atk_kind == 3:
		return (hand_l.global_position + hand_r.global_position) * 0.5
	if _atk_kind == 2:
		return hand_l.global_position
	return hand_r.global_position


# ---------------------------------------------------------------- API ATTAQUE
# Appelée par Combat.gd. Le rig ne décide de rien, il joue.

## kind : 1 = main droite, 2 = main gauche, 3 = slam des deux mains
func play_attack(kind: int) -> void:
	_atk_kind = kind
	_atk_t = 0.0
	_acquire_magnet()   # verrouille la cible pour toute la durée du coup


## Combat.gd fait avancer le temps, pour que visuel et hitbox restent synchrones
func set_attack_progress(t: float) -> void:
	_atk_t = t


## Vrai pendant l'armé d'un coup du combo : le poing est encore derrière la
## taupe, il ne doit rien toucher (Combat ignore alors ses contacts).
func is_winding_up() -> bool:
	return (_atk_kind == 1 or _atk_kind == 2) and _atk_t < _strike_window().x


func end_attack() -> void:
	# Le coup 3 finit déjà en garde ; les balayages finissent de l'autre côté
	if _atk_kind == 1:
		_return_t[1] = -1.0
	elif _atk_kind == 2:
		_return_t[0] = -1.0
	_recover_side = 0.0 if _atk_kind == 3 else (1.0 if _atk_kind == 1 else -1.0)
	_atk_kind = 0
	_recover_t = attack_recover

func get_attack_position(t: float, side: float) -> Vector3:
	var slot: StringName = &"slam" if _atk_kind == 3 else &"punch"
	var anim_p: Variant = _anim_hand(slot, side, t)
	var p: Vector3
	if anim_p != null:
		p = anim_p
	elif _atk_kind == 3:
		p = _slam_position(t, side)
	else:
		p = _punch_position(t, side)
	return p if preview_mode else _magnetize(p, t)


## Fenêtre de l'élan et fin de la détente, pour la frappe et l'étirement
func _strike_window() -> Vector2:
	var anim: PoseAnimation = get_animation(&"punch")
	if anim != null:
		var h: float = clampf(anim.hit_from, 0.0, 0.95)
		return Vector2(h, minf(h + 0.3, 0.99))
	var a_end: float = clampf(attack_anticipation_end, 0.01, 0.9)
	return Vector2(a_end, clampf(attack_strike_end, a_end + 0.05, 0.98))


## Instant (fraction du coup 3) où les mains touchent le sol
func slam_impact_time() -> float:
	var anim: PoseAnimation = get_animation(&"slam")
	return clampf(anim.hit_from, 0.05, 0.98) if anim != null else slam_strike_end


## Direct : garde → poing ramené à l'épaule → détente en ligne droite
## jusqu'au bout du bras (avec un léger dépassement) → retour en garde.
## Repère : le cap du joueur (stable, jamais incliné), ancré sur le buste.
func _punch_position(t: float, side: float) -> Vector3:
	var a_end: float = clampf(attack_anticipation_end, 0.01, 0.9)
	var s_end: float = clampf(attack_strike_end, a_end + 0.05, 0.98)
	var out := Vector3(punch_inward, 0.0, -attack_reach)   # bras tendu

	var local: Vector3
	if t < a_end:
		var k: float = t / a_end
		local = punch_guard.lerp(punch_cocked, k * k * (3.0 - 2.0 * k))
	elif t < s_end:
		var k: float = (t - a_end) / (s_end - a_end)
		var e: float = 1.0 - pow(1.0 - k, 3.0)          # départ sec, freine au bout
		local = punch_cocked.lerp(out, e)
		local.z -= attack_reach * punch_overshoot * sin(PI * k)
	else:
		var k: float = (t - s_end) / (1.0 - s_end)
		local = out.lerp(punch_guard, k * k * (3.0 - 2.0 * k))

	local.x *= side   # x positif = côté du poing qui frappe
	var origin: Vector3 = body.global_position + Vector3.UP * attack_height
	return origin + Basis(Vector3.UP, player.rotation.y) * local


## La traînée d'air suit le poing qui frappe : main droite (coup 1, poing
## chargé), main gauche (coup 2), les deux (slam, toupie).
func _update_trails() -> void:
	if _trail_r != null:
		_trail_r.emitting = (_atk_kind == 1 and not is_winding_up()) or _atk_kind == 3 or _punching or _spinning
	if _trail_l != null:
		_trail_l.emitting = (_atk_kind == 2 and not is_winding_up()) or _atk_kind == 3 or _spinning


## Déformation du gantelet qui frappe : étiré pendant la frappe (la vitesse
## se voit), un peu écrasé quand il s'arrête au bout. 0 = forme normale.
func _swing_stretch(side: float) -> float:
	var mine: bool = (_atk_kind == 1 and side > 0.0) or (_atk_kind == 2 and side < 0.0)
	if not mine:
		return 0.0
	var w: Vector2 = _strike_window()
	var a_end: float = w.x
	var s_end: float = w.y
	if _atk_t < a_end:
		return 0.0
	if _atk_t < s_end:
		return sin(PI * (_atk_t - a_end) / (s_end - a_end))
	var k: float = (_atk_t - s_end) / (1.0 - s_end)
	return -0.35 * sin(PI * minf(k * 2.0, 1.0))


## Frappe verticale : armé haut et en arrière, abattement en arc, retour en garde.
func _slam_position(t: float, side: float) -> Vector3:
	return body.global_position + Vector3.UP * attack_height \
		+ Basis(Vector3.UP, player.rotation.y) * _slam_local(t, side)


## Même trajectoire, dans le repère des poses (depuis le buste, cap du joueur)
func _slam_local(t: float, side: float) -> Vector3:

	# Points clés de la trajectoire, en coordonnées (avant, hauteur)
	var p_rest := Vector2(hand_offset.z * -1.0, hand_offset.y)
	var p_top := Vector2(-slam_back, slam_top)
	var p_hit := Vector2(slam_reach, slam_bottom)

	var pos: Vector2
	var spread: float

	if t < slam_wind_end:
		# --- 1. Armé : les mains montent en arrière et se rejoignent ---
		var k: float = t / slam_wind_end
		var e: float = k * k * (3.0 - 2.0 * k)   # doux au départ et à l'arrivée
		pos = p_rest.lerp(p_top, e)
		spread = lerp(slam_spread, slam_join, e)

	elif t < slam_strike_end:
		# --- 2. Abattement : arc vertical, accélération brutale ---
		var k: float = (t - slam_wind_end) / (slam_strike_end - slam_wind_end)
		var e: float = pow(k, 2.4)

		# Arc de cercle : le centre est devant et en haut du corps
		var a_start := atan2(p_top.y, p_top.x)
		var a_end := atan2(p_hit.y, p_hit.x)
		var radius: float = lerp(p_top.length(), p_hit.length(), e)
		var a: float = lerp_angle(a_start, a_end, e)

		pos = Vector2(cos(a), sin(a)) * radius
		spread = slam_join

	else:
		# --- 3. Retour en garde ---
		var k: float = (t - slam_strike_end) / (1.0 - slam_strike_end)
		var e: float = k * k * (3.0 - 2.0 * k)
		pos = p_hit.lerp(p_rest, e)
		spread = lerp(slam_join, slam_spread, e)

	return Vector3(side * spread, pos.y - attack_height, -pos.x)


# ---------------------------------------------------------------- ANIMATIONS

## Gestes animables (voir SLOTS), pour l'éditeur de poses
func get_slots() -> Array[StringName]:
	return SLOTS


## Animation jouée pour ce geste, ou null (il garde son mouvement calculé).
func get_animation(slot: StringName) -> PoseAnimation:
	var anim := animations.get(slot) as PoseAnimation
	return anim if anim != null and anim.is_valid() else null


## null : le geste reprend son mouvement calculé.
func set_animation(slot: StringName, anim: PoseAnimation) -> void:
	if anim == null:
		animations.erase(slot)
	else:
		animations[slot] = anim


## Geste joué en ce moment (un seul à la fois), ou &"".
func _active_slot() -> StringName:
	if _spinning:
		return &"whirl" if _spin_two_hands else &"spin"
	if _grabbing:
		return &"grab"
	if _charging:
		return &"charge"
	if _punching:
		return &"punch_release"
	if _atk_kind == 3:
		return &"slam"
	if _atk_kind == 1 or _atk_kind == 2:
		return &"punch"
	return &""


## Instant du geste (0 → 1). Gestes en boucle : position dans le tour.
func _slot_time(slot: StringName) -> float:
	match slot:
		&"punch", &"slam":
			return _atk_t
		&"grab":
			return _grab_k
		&"charge":
			return fposmod(_spin_angle / TAU, 1.0)
		&"punch_release":
			return _punch_k
		&"spin":
			return fposmod((_spin_angle_t - _spin_angle0) / TAU, 1.0)
		&"whirl":
			return fposmod((_whirl_ha - _spin_angle0) / TAU, 1.0)
	return 0.0


## Part de l'animation dans la pose (0 = repos, 1 = pleine) : la charge se met
## en place, les toupies s'ouvrent au début et se referment à la fin.
func _slot_weight(slot: StringName) -> float:
	match slot:
		&"charge":
			return smoothstep(0.0, 1.0, _windup_t)
		&"spin", &"whirl":
			return minf(clampf(_spin_k / 0.15, 0.0, 1.0), clampf((1.0 - _spin_k) / 0.15, 0.0, 1.0))
	return 1.0


## Axes des poses : le cap du joueur, ou le corps qui tourne pour les toupies.
func _frame_basis(slot: StringName, t: float) -> Basis:
	if slot == &"spin" or slot == &"whirl":
		return Basis(Vector3.UP, _spin_angle0 + t * TAU)
	return Basis(Vector3.UP, player.rotation.y)


## Repère des poses d'un geste à l'instant t : origine au buste (un peu
## au-dessus du centre, plus le décalage du buste prévu à cet instant), axes
## de _frame_basis. mirror = -1 : coup 2 (le coup 1 joué en miroir).
func pose_frame(slot: StringName, t: float, mirror: float = 1.0) -> Transform3D:
	var b: Basis = _frame_basis(slot, t)
	var origin: Vector3 = _body_base + Vector3.UP * attack_height
	var anim: PoseAnimation = get_animation(slot)
	if anim != null:
		var sh: Vector3 = anim.sample_shift(t) * _swing_w
		sh.x *= mirror
		origin += b * sh
	return Transform3D(b, origin)


## Position monde du poing side dans l'animation du geste, ou null (pas
## d'animation, ou ce poing n'est pas animé).
func _anim_hand(slot: StringName, side: float, t: float) -> Variant:
	var anim: PoseAnimation = get_animation(slot)
	if anim == null:
		return null
	if slot == &"punch":
		# Écrit pour le poing droit qui frappe ; le coup 2 en miroir
		var l: Vector3 = anim.sample_hand(t, 1.0)
		l.x *= side
		return pose_frame(slot, t, side) * l
	if not anim.animates(side):
		return null
	return pose_frame(slot, t) * anim.sample_hand(t, side)


## Éditeur de poses : met la taupe dans le geste `slot`, figé à l'instant t
## (l'éditeur fait avancer t). mirror = -1 : coup 2.
func preview_pose(slot: StringName, t: float, mirror: float = 1.0) -> void:
	_atk_kind = 0
	_grabbing = false
	_charging = false
	_punching = false
	_spinning = false
	match slot:
		&"punch":
			_atk_kind = 1 if mirror > 0.0 else 2
			_atk_t = t
		&"slam":
			_atk_kind = 3
			_atk_t = t
		&"grab":
			_grabbing = true
			_grab_k = t
			_grab_target = null
			for h in _hands:
				var i: int = 1 if h.side > 0.0 else 0
				_grab_from[i] = _hand_rest_world(h.side)
		&"charge":
			_charging = true
			_charge_k = 1.0
			_windup_t = 1.0
			_spin_angle = t * TAU
		&"punch_release":
			_punching = true
			_punch_k = t
			_punch_hit = false
			_punch_from = _hand_home()
			_punch_target = player.global_position - player.global_transform.basis.z * 5.0
			_punch_target.y = _body_pos.y + punch_height
		&"spin", &"whirl":
			_spinning = true
			_spin_two_hands = slot == &"whirl"
			_spin_k = 0.5
			_spin_angle0 = player.rotation.y
			_spin_angle_t = _spin_angle0 + t * TAU
			_whirl_ha = _spin_angle_t
			_whirl_hw = 0.0
			_whirl_y = 0.0
			_whirl_vy = 0.0


## Fin de l'aperçu : plus aucun geste, les mains reviennent en arc.
func end_preview() -> void:
	_atk_kind = 0
	_grabbing = false
	_charging = false
	_punching = false
	_spinning = false
	_grab_target = null
	_return_t[0] = -1.0
	_return_t[1] = -1.0


func _hand_rest_world(side: float) -> Vector3:
	return body.global_position + body.global_transform.basis \
		* Vector3(hand_offset.x * side, hand_offset.y, hand_offset.z)


## Point de départ de l'éditeur pour un geste : son mouvement calculé actuel,
## traduit en quelques poses.
func default_animation(slot: StringName) -> PoseAnimation:
	var a := PoseAnimation.new()
	a.loop = slot in LOOP_SLOTS
	var ah: float = attack_height
	var rest_r := Vector3(hand_offset.x, hand_offset.y - ah, hand_offset.z)
	var rest_l := Vector3(-hand_offset.x, hand_offset.y - ah, hand_offset.z)
	const SM := PoseAnimation.Ease.SMOOTH
	const SNAP := PoseAnimation.Ease.SNAP
	const WIND := PoseAnimation.Ease.WIND
	const LIN := PoseAnimation.Ease.LINEAR
	match slot:
		&"punch":
			# Direct : garde → armé contre l'épaule → détente → retour en garde
			var out := Vector3(punch_inward, 0.0, -attack_reach)
			var tw: float = attack_body_twist_deg
			var sh: float = attack_body_shift
			var a_end: float = clampf(attack_anticipation_end, 0.01, 0.9)
			var s_end: float = clampf(attack_strike_end, a_end + 0.05, 0.98)
			a.hit_from = a_end
			a.use_left = false
			var over: Vector3 = out + Vector3(0.0, 0.0, -attack_reach * punch_overshoot)
			a.add_key(0.0, punch_guard, _mx(punch_guard), 0.0, 0.0, 0.0, Vector3.ZERO, SM)
			a.add_key(a_end, punch_cocked, _mx(punch_cocked), -tw, -5.0, 0.0, Vector3(0.15 * sh, 0.0, sh), SNAP)
			a.add_key(lerpf(a_end, s_end, 0.55), over, _mx(over), tw, 8.0, 0.0, Vector3(-0.15 * sh, 0.0, -sh), SM)
			a.add_key(s_end, out, _mx(out), tw * 0.9, 6.0, 0.0, Vector3(-0.12 * sh, 0.0, -sh * 0.8), SM)
			a.add_key(1.0, punch_guard, _mx(punch_guard), tw * 0.15, 0.0, 0.0, Vector3.ZERO, SM)
		&"slam":
			# Repos → armé haut derrière (mains jointes) → abattement en arc → garde
			a.use_left = true
			a.hit_from = slam_strike_end
			var mid: float = slam_wind_end + (slam_strike_end - slam_wind_end) * pow(0.5, 1.0 / 2.4)
			for k: Array in [[0.0, SM], [slam_wind_end, WIND], [mid, LIN], [slam_strike_end, SM], [1.0, SM]]:
				var t: float = k[0]
				a.add_key(t, _slam_local(t, 1.0), _slam_local(t, -1.0), 0.0, 0.0, 0.0, Vector3.ZERO, k[1])
		&"charge":
			# Le poing droit tourne en cercle vertical, le corps tassé en arrière
			var c := Vector3(hand_offset.x, hand_offset.y - ah, hand_offset.z)
			var r: float = (charge_orbit_min + charge_orbit_max) * 0.5
			var crouch := Vector3(0.0, -charge_crouch, charge_lean_back)
			for k: Array in [[0.0, Vector3.UP], [0.25, Vector3.FORWARD], [0.5, Vector3.DOWN], [0.75, Vector3.BACK]]:
				a.add_key(k[0], c + (k[1] as Vector3) * r, rest_l, 0.0, -4.0, 0.0, crouch, LIN)
		&"punch_release":
			# Le poing droit vise seul ; ici le buste (et la main gauche si voulu)
			a.use_right = false
			var out_end: float = punch_out_time / maxf(punch_out_time + punch_hold_time + punch_back_time, 0.01)
			a.add_key(0.0, rest_r, rest_l, 0.0, 0.0, 0.0, Vector3.ZERO, SNAP)
			a.add_key(out_end, rest_r, rest_l + Vector3(0.0, 0.0, 0.2), 25.0, 10.0, 0.0, Vector3(0.0, 0.0, -0.15), SM)
			a.add_key(1.0, rest_r, rest_l, 0.0, 0.0, 0.0, Vector3.ZERO, SM)
		&"grab":
			# Bras tendus vers le dozer, puis ramenés contre le torse
			a.use_left = true
			var split: float = clampf(grab_reach_part, 0.05, 0.95)
			var gap: float = whirl_hand_gap + 0.18
			var grip_y: float = spin_height + 0.1 - body_height - ah
			var hold_y: float = spin_height - body_height - ah
			var hold_z: float = -Vector2(hand_offset.x, hand_offset.z).length()
			a.add_key(0.0, rest_r, rest_l, 0.0, 0.0, 0.0, Vector3.ZERO, SNAP)
			a.add_key(split * 0.5, Vector3(gap, grip_y + grab_arc_height, -0.55), Vector3(-gap, grip_y + grab_arc_height, -0.55),
				0.0, grab_lean_forward * 0.7, 0.0, Vector3(0.0, -grab_crouch * 0.7, 0.0), SM)
			a.add_key(split, Vector3(gap, grip_y, -1.0), Vector3(-gap, grip_y, -1.0),
				0.0, grab_lean_forward, 0.0, Vector3(0.0, -grab_crouch, 0.0), SM)
			a.add_key(1.0, Vector3(whirl_hand_gap, hold_y, hold_z), Vector3(-whirl_hand_gap, hold_y, hold_z),
				0.0, -grab_lean_back, 0.0, Vector3.ZERO, SM)
		&"spin":
			# Poings écartés de part et d'autre, dans le repère du corps qui tourne
			a.use_left = true
			var y: float = spin_height - body_height - ah
			for t: float in [0.0, 0.5]:
				a.add_key(t, Vector3(spin_radius, y, 0.0), Vector3(-spin_radius, y, 0.0), 0.0, -spin_body_tilt, 0.0, Vector3.ZERO, LIN)
		&"whirl":
			# Mains jointes devant (le dozer au bout), l'orbite penche
			a.use_left = true
			var y2: float = spin_height - body_height - ah
			var g: float = whirl_hand_gap
			var rr: float = whirl_hand_radius
			for k: Array in [[0.0, 0.0], [0.25, whirl_tilt], [0.5, 0.0], [0.75, -whirl_tilt]]:
				var hy: float = y2 + float(k[1])
				a.add_key(k[0], Vector3(g, hy, -rr), Vector3(-g, hy, -rr), 0.0, -whirl_lean_back, -whirl_lean_side, Vector3.ZERO, LIN)
	return a


static func _mx(v: Vector3) -> Vector3:
	return Vector3(-v.x, v.y, v.z)


# ---------------------------------------------------------------- API CHARGE

func play_charge() -> void:
	_charging = true
	_charge_k = 0.0
	_spin_angle = 0.0
	_windup_t = 0.0
	_charge_from = hand_r.global_position


func set_charge_progress(k: float) -> void:
	_charge_k = clampf(k, 0.0, 1.0)


func end_charge() -> void:
	_charging = false
	_clear_charge_glow()


## Appelé par Combat.gd quand la charge atteint son maximum : un flash blanc
## et un gonflement du poing disent « relâche maintenant » sans regarder de jauge.
## Une lueur résiduelle reste tant que la charge pleine est maintenue.
func charge_full_flash() -> void:
	var m := _hand_r_mesh()
	if m == null:
		return
	if _glow_mat == null:
		_glow_mat = StandardMaterial3D.new()
		_glow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_glow_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_glow_mat.albedo_color = Color(1.0, 1.0, 0.85, 0.0)
	if _glow_base_scale == Vector3.ZERO:
		_glow_base_scale = m.scale
	_set_hand_r_overlay(_glow_mat)

	if _glow_tween != null and _glow_tween.is_running():
		_glow_tween.kill()
	_glow_tween = create_tween().set_parallel(true)
	_glow_mat.albedo_color.a = 0.95
	_glow_tween.tween_property(_glow_mat, "albedo_color:a", charge_glow_hold_alpha, 0.22)
	m.scale = _glow_base_scale * 1.6
	_glow_tween.tween_property(m, "scale", _glow_base_scale, 0.22)\
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _clear_charge_glow() -> void:
	if _glow_tween != null and _glow_tween.is_running():
		_glow_tween.kill()
	var m := _hand_r_mesh()
	if m == null:
		return
	_set_hand_r_overlay(null)
	if _glow_base_scale != Vector3.ZERO:
		m.scale = _glow_base_scale


## Filaments électriques : épaules → poignets des gantelets, hanches →
## chevilles des bottes (ou centre des mains / pieds sans équipement).
## Points d'ancrage du corps exprimés dans le repère Body (avant -Z).
func _attach_tethers() -> void:
	_tethers = EnergyTethers.new()
	_tethers.name = "Tethers"
	# Redessinés même jeu en pause : pendant un coffre, le corps et les
	# poings bougent (tweens en pause) ; figés, les fils restaient en arrière
	_tethers.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_tethers)
	for entry in _gauntlets:
		var g: Node3D = entry[0]
		var side: float = entry[1]
		var shoulder := Vector3(shoulder_anchor.x * side, shoulder_anchor.y, shoulder_anchor.z)
		_tethers.add_link(
			func() -> Vector3: return body.global_transform * shoulder,
			func() -> Vector3: return g.global_transform * (g as Gauntlet).cuff_anchor()   # manchette
		)
	for entry in _boots:
		var b: Node3D = entry[0]
		var f: Foot = entry[1]
		# Hanche : sous le corps (plus bas, le fil ressortait entre les bottes)
		var hip := Vector3(0.16 * f.side, -0.62 if use_mole_model else -0.85, 0.0)
		_tethers.add_link(
			func() -> Vector3: return body.global_transform * hip,
			func() -> Vector3: return b.global_transform * (b as MechBoot).ankle_anchor()   # cheville
		)


## Remplace l'ancien modèle (Mole2.fbx, instancié dans la scène) par la taupe
## Blender. L'ancien est seulement masqué : la scène n'est pas modifiée.
func _attach_mole_model() -> void:
	for c in body.get_children():
		if c.name == "Mole2" and c is Node3D:
			(c as Node3D).visible = false
	body.add_child(MoleModel.create(gauntlet_outline))


## Pose une botte sur chaque pied, rangée sous la sphère d'origine (dont on
## retire juste le maillage), comme les gantelets.
func _attach_boots() -> void:
	for f in _feet:
		var foot: Foot = f
		var b := MechBoot.create(foot.side, gauntlet_outline)
		var holder: Node3D = foot.node
		for c in foot.node.get_children():
			if c is MeshInstance3D:
				holder = c
				(c as MeshInstance3D).mesh = null
				break
		holder.add_child(b)
		var sc: Vector3 = holder.scale
		b.scale = Vector3(1.0 / maxf(sc.x, 0.001), 1.0 / maxf(sc.y, 0.001), 1.0 / maxf(sc.z, 0.001)) * boot_scale
		# La sphère est centrée sur le point de contact : la semelle s'y pose
		b.position = Vector3.ZERO
		_boots.append([b, foot, player.rotation.y, player.rotation.y, false])


## Un pied posé garde son cap (il ne glisse pas au sol). Pendant un pas, la
## botte pivote vers la direction du joueur, relève la pointe au décollage et
## la rabat à l'atterrissage.
func _update_boots(delta: float) -> void:
	var target_yaw: float = player.rotation.y
	for entry in _boots:
		var b: MechBoot = entry[0]
		var foot: Foot = entry[1]
		var yaw: float = entry[2]
		var pitch: float = 0.0

		if foot.stepping:
			if not entry[4]:
				entry[3] = yaw          # début du pas : on mémorise le cap de départ
			var k: float = smoothstep(0.0, 1.0, foot.t)
			yaw = lerp_angle(entry[3], target_yaw, k)
			pitch = sin(foot.t * TAU) * deg_to_rad(boot_toe_lift)
		elif absf(angle_difference(yaw, target_yaw)) > deg_to_rad(boot_turn_limit):
			# Le joueur a tourné sans faire de pas : le pied pivote sur place
			yaw = lerp_angle(yaw, target_yaw, 1.0 - exp(-10.0 * delta))

		entry[2] = yaw
		entry[4] = foot.stepping
		b.rotation = Vector3(pitch, yaw, 0.0)


## Oriente les jointures : vers le sol au repos (bras ballants), vers l'ennemi
## pendant un coup, pour que ce soient bien les doigts qui frappent.
func _update_gauntlets(delta: float) -> void:
	if _gauntlets.is_empty():
		return
	var attacking: bool = _atk_kind != 0 or _punching or _spinning or _charging
	var rate: float = gauntlet_aim_speed if attacking else gauntlet_rest_speed
	var k: float = 1.0 - exp(-rate * delta)
	var fwd: Vector3 = -player.global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length() > 0.01 else Vector3.FORWARD
	var target = get_magnet_target()
	# Pas de cible accrochée : on vise quand même l'ennemi le plus proche
	# devant, pour que le poing qui frappe pointe vers lui.
	if attacking and not _spinning and target == null:
		target = _nearest_enemy_ahead(fwd)

	# Déplacement : direction et part de « poings à l'horizontale » (0 → 1)
	var hv := Vector3(player.velocity.x, 0.0, player.velocity.z)
	var move_k: float = clampf(hv.length() / maxf(gauntlet_move_full_speed, 0.01), 0.0, 1.0)
	var move_dir: Vector3 = hv.normalized() if hv.length() > 0.05 else fwd

	for entry in _gauntlets:
		var g: Gauntlet = entry[0]
		var side: float = entry[1]
		var cur: Vector3 = entry[2]
		var hand_pos: Vector3 = g.global_position

		var want: Vector3 = Vector3.DOWN
		if attacking:
			want = _gauntlet_attack_dir(hand_pos, fwd, target)
		elif hang_enabled:
			# Il pend : jointures dans l'axe du fil, manchette vers l'épaule
			var rope: Vector3 = hand_pos - _shoulder(side)
			want = rope.normalized() if rope.length() > 0.05 else Vector3.DOWN
		elif move_k > 0.0:
			# En marche : les poings passent à l'horizontale, jointures vers
			# l'arrière (ils traînent derrière le mouvement)
			want = _slerp_dir(Vector3.DOWN, -move_dir, move_k)
		cur = _slerp_dir(cur, want, k)
		entry[2] = cur

		# Roulis : pouce en haut pour frapper, en bas en marche (transition douce)
		var want_roll: float = gauntlet_roll if attacking \
			else lerpf(gauntlet_roll, gauntlet_move_roll, move_k)
		var roll: float = lerpf(entry[3], want_roll, k)
		entry[3] = roll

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
		if attacking and not _spinning:
			aim = _strike_basis(cur, hand_pos)

		var parent_rot: Basis = (g.get_parent() as Node3D).global_basis.orthonormalized()
		var want_q: Quaternion = (parent_rot.inverse() * aim).get_rotation_quaternion()
		g.quaternion = g.quaternion.slerp(want_q, k).normalized()

		# Étirement le long du poing (axe Z local) pendant la frappe
		var st: float = _swing_stretch(side) * attack_stretch
		var base_scale: Vector3 = entry[4]
		g.scale = base_scale * Vector3(1.0 - st * 0.45, 1.0 - st * 0.45, 1.0 + st)


## Repère du poing qui frappe : -Z (le bout, les jointures) vers `dir`,
## -Y (la paume) tourné vers le joueur. Le dessous du gantelet est la paume
## (voir present_item), son dessus porte l'écran.
func _strike_basis(dir: Vector3, hand_pos: Vector3) -> Basis:
	var z: Vector3 = -dir.normalized()
	# Vers le joueur, sans la part dans l'axe du coup
	var to_player: Vector3 = _body_pos - hand_pos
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
	var best_d: float = magnet_range
	for e in get_tree().get_nodes_in_group("enemy"):
		var n := e as Node3D
		if n == null or not is_instance_valid(n):
			continue
		var to_e: Vector3 = n.global_position - _body_pos
		to_e.y = 0.0
		var d: float = to_e.length()
		if d >= best_d or d < 0.01 or to_e.normalized().dot(fwd) < 0.2:
			continue
		best = n
		best_d = d
	return best


## Où pointent les jointures pendant un coup : vers la cible si le magnétisme
## en tient une, sinon vers l'extérieur et l'avant (toupie : vers l'extérieur).
func _gauntlet_attack_dir(hand_pos: Vector3, fwd: Vector3, target) -> Vector3:
	var out: Vector3 = hand_pos - _body_pos
	out.y = 0.0
	if _spinning:
		return out.normalized() if out.length() > 0.01 else fwd
	if target != null and is_instance_valid(target):
		var to_t: Vector3 = (target as Node3D).global_position + Vector3.UP * 0.5 - hand_pos
		if to_t.length() > 0.05:
			return to_t.normalized()
	var d: Vector3 = fwd + (out.normalized() * 0.4 if out.length() > 0.01 else Vector3.ZERO)
	return d.normalized()


## Interpolation de direction sans passer par un vecteur nul.
func _slerp_dir(from: Vector3, to: Vector3, k: float) -> Vector3:
	if from.length() < 0.01:
		return to
	var a: Vector3 = from.normalized()
	if a.dot(to) < -0.999:
		# Demi-tour pile : on passe par l'avant pour éviter l'ambiguïté
		a = (a + Vector3.FORWARD * 0.01).normalized()
	return a.slerp(to, k).normalized()


## Le poing pendu ne traverse jamais le corps : s'il passe sous la surface
## du cône (plus le demi-gabarit du gantelet), il est repoussé vers
## l'extérieur et perd la vitesse qui le faisait rentrer.
func _push_out_of_body(h: Hand) -> void:
	var inv: Transform3D = body.global_transform.affine_inverse()
	var lp: Vector3 = inv * h.pos
	var flat := Vector2(lp.x, lp.z)
	var torso_r: float = MoleModel.body_radius(lp.y) if use_mole_model else MoleOutfit.body_radius(lp.y)
	var min_r: float = torso_r + 0.14 * gauntlet_scale + hang_body_margin
	if flat.length() >= min_r:
		return
	var dir2: Vector2 = flat.normalized() if flat.length() > 0.01 else Vector2(h.side, 0.0)
	flat = dir2 * min_r
	h.pos = body.global_transform * Vector3(flat.x, lp.y, flat.y)
	var n: Vector3 = body.global_transform.basis * Vector3(dir2.x, 0.0, dir2.y)
	n = n.normalized()
	var inward: float = h.vel.dot(n)
	if inward < 0.0:
		h.vel -= n * inward


## Le poing pendu reste en l'air : il est arrêté au-dessus du sol et perd
## sa vitesse vers le bas (pas de rebond).
func _keep_above_floor(h: Hand) -> void:
	# Rayon court, lancé juste au-dessus du poing : un rayon parti de haut
	# toucherait le dessus d'une caisse voisine et y percherait le poing.
	var space := get_world_3d().direct_space_state
	var from: Vector3 = h.pos + Vector3.UP * 0.4
	var q := PhysicsRayQueryParameters3D.create(from, h.pos + Vector3.DOWN * 1.5)
	q.exclude = [player.get_rid()]
	q.collision_mask = clip_mask
	var hit := space.intersect_ray(q)
	# Rien dessous, ou « sol » au-dessus du poing (il frôle une caisse) :
	# c'est le clip contre le décor qui gère, pas le sol.
	if hit.is_empty() or hit.position.y > h.pos.y:
		return
	var min_y: float = hit.position.y + hang_floor_clearance * gauntlet_scale / 1.1
	if h.pos.y < min_y:
		h.pos.y = min_y
		if h.vel.y < 0.0:
			h.vel.y = 0.0


## Courbe les filaments des poings pendant un coup. L'arc se creuse à
## l'opposé du déplacement du poing : le câble « traîne » derrière lui.
## Les filaments 0 et 1 sont ceux des gantelets (gauche, droit), dans
## l'ordre de _attach_tethers.
func _update_tether_bow(delta: float) -> void:
	if _tethers == null or _gauntlets.is_empty() or delta <= 0.0:
		return
	var attacking: bool = _atk_kind != 0 or _punching or _spinning or _charging
	var rate: float = tether_bow_in if attacking else tether_bow_out
	_bow_k = lerpf(_bow_k, 1.0 if attacking else 0.0, 1.0 - exp(-rate * delta))

	for i in mini(_gauntlets.size(), 2):
		var g: Node3D = _gauntlets[i][0]
		var side: float = _gauntlets[i][1]
		var a: Vector3 = body.global_transform * Vector3(shoulder_anchor.x * side, shoulder_anchor.y, shoulder_anchor.z)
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
			_bow_dir[i] = _slerp_dir(_bow_dir[i], -vel.normalized(), 1.0 - exp(-12.0 * delta))

		_tethers.set_bow(i, _bow_dir[i] * length * tether_attack_bow * _bow_k)


## Point d'accroche du fil d'une main, en coordonnées monde.
func _shoulder(side: float) -> Vector3:
	return body.global_transform * Vector3(shoulder_anchor.x * side, shoulder_anchor.y, shoulder_anchor.z)


## La lueur de charge va sur le gantelet s'il existe, sinon sur la sphère.
func _set_hand_r_overlay(mat: Material) -> void:
	if _gauntlet_r != null:
		_gauntlet_r.set_overlay(mat)
		return
	var m := _hand_r_mesh()
	if m != null:
		m.material_overlay = mat


## Pose un gantelet sur chaque main. Il est rangé sous la sphère d'origine
## (dont on retire juste le maillage) : le gonflement du poing en charge
## pleine, qui agit sur l'échelle de cette sphère, s'applique donc aussi.
func _attach_gauntlets() -> void:
	for data in [[hand_l, -1.0], [hand_r, 1.0]]:
		var hand: Node3D = data[0]
		var side: float = data[1]
		var g := Gauntlet.create(side, gauntlet_outline)

		var holder: Node3D = hand
		for c in hand.get_children():
			if c is MeshInstance3D:
				holder = c
				(c as MeshInstance3D).mesh = null
				break
		holder.add_child(g)
		_gauntlets.append([g, side, Vector3.DOWN, gauntlet_roll])
		# Les cotes du gantelet sont en mètres : on annule l'échelle du support
		var sc: Vector3 = holder.scale
		g.scale = Vector3(1.0 / maxf(sc.x, 0.001), 1.0 / maxf(sc.y, 0.001), 1.0 / maxf(sc.z, 0.001)) * gauntlet_scale
		_gauntlets[_gauntlets.size() - 1].append(g.scale)   # échelle de repos (voir _swing_stretch)

		if side > 0.0:
			_gauntlet_r = g

		if use_fist_trails:
			var trail := FistTrail.new()
			trail.name = "FistTrail_R" if side > 0.0 else "FistTrail_L"
			trail.target = g
			add_child(trail)
			if side > 0.0:
				_trail_r = trail
			else:
				_trail_l = trail


func _hand_r_mesh() -> MeshInstance3D:
	for c in hand_r.get_children():
		if c is MeshInstance3D:
			return c
	return null


## dest : le point du monde que le poing doit atteindre (fourni par Combat.gd,
## qui a déjà résolu la cible et orienté le joueur).
func play_punch(_power: float, dest: Vector3) -> void:
	_charging = false
	_punching = true
	_punch_k = 0.0
	_punch_hit = false
	_punch_from = hand_r.global_position
	_punch_target = dest
	_punch_target.y = _body_pos.y + punch_height


func set_punch_progress(k: float) -> void:
	_punch_k = clampf(k, 0.0, 1.0)


func end_punch() -> void:
	_punching = false


## Centre du cercle de charge : la position de repos de la main droite.
## On ne prend PAS sa position réelle : en déplacement le ressort la laisse
## traîner derrière, et ce retard serait figé pour toute la charge.
func _charge_center() -> Vector3:
	return player.global_transform * Vector3(
		hand_offset.x, hand_offset.y + body_height, hand_offset.z
	)


## Deux temps : la main rejoint d'abord le sommet du cercle, puis tourne.
## Avec une animation « charge », le tour suit les poses au lieu du cercle.
func _charge_hand_position(delta: float) -> Vector3:
	var center: Vector3 = _charge_center()
	var fwd: Vector3 = -player.global_transform.basis.z
	var radius: float = lerpf(charge_orbit_min, charge_orbit_max, _charge_k)

	var winding: bool = _windup_t < 1.0
	if not preview_mode:
		if winding:
			_windup_t = minf(_windup_t + delta / maxf(charge_windup, 0.01), 1.0)
		else:
			_spin_angle += lerpf(charge_spin_min, charge_spin_max, _charge_k) * delta

	# cos(0) = 1 : le tour part du sommet du cercle
	var target: Vector3 = center \
		+ Vector3.UP * cos(_spin_angle) * radius \
		+ fwd * sin(_spin_angle) * radius
	var anim_p: Variant = _anim_hand(&"charge", 1.0, _slot_time(&"charge"))
	if anim_p != null:
		target = anim_p

	# --- Mise en place : la main rejoint le début du tour ---
	if winding:
		var e: float = _windup_t * _windup_t * (3.0 - 2.0 * _windup_t)
		return _charge_from.lerp(target, e)
	return target


## Position de repos de la main droite, dans le repère du corps incliné.
func _hand_home() -> Vector3:
	return body.global_position + body.global_transform.basis \
		* Vector3(hand_offset.x, hand_offset.y, hand_offset.z)


## Aller vif, arrêt net, retour élastique. Le poing quitte vraiment le corps :
## c'est ce détachement qui rend l'attaque lisible à distance.
## Il réévalue sa cible à chaque frame : sans ça, un ennemi qui se décale
## pendant le vol est raté alors que le joueur avait bien visé.
func _punch_hand_position() -> Vector3:
	var total: float = punch_out_time + punch_hold_time + punch_back_time
	var t: float = _punch_k * total
	var out_end: float = punch_out_time
	var hold_end: float = punch_out_time + punch_hold_time

	if _punch_hit:
		if t < hold_end:
			return _impact_pos
		var back_k: float = clampf((t - hold_end) / punch_back_time, 0.0, 1.0)
		return _arc(_to_polar(_impact_pos), _to_polar(_hand_home()), back_k)

	# Destination réévaluée : le poing suit sa cible si elle bouge
	var dest: Vector3 = _punch_target
	var tgt = get_magnet_target()
	if tgt != null and not preview_mode:
		dest = tgt.global_position
		dest.y = _body_pos.y + punch_height

	if t < out_end:
		var k: float = t / out_end
		# Droit devant : ligne droite. Cible sur le côté opposé : la ligne
		# droite traverserait le torse, le poing le contourne en arc.
		if _crosses_body(_punch_from, dest):
			return _arc(_to_polar(_punch_from), _to_polar(dest), k)
		return _punch_from.lerp(dest, 1.0 - pow(1.0 - k, 3.0))

	if t < hold_end:
		return dest

	var kb: float = clampf((t - hold_end) / punch_back_time, 0.0, 1.0)
	return _arc(_to_polar(dest), _to_polar(_hand_home()), kb)


## Effets propres à la charge : tassement et recul.
func _update_charge_body() -> void:
	if not _charging or get_animation(&"charge") != null:
		return   # avec une animation, c'est elle qui tient le corps

	var fwd: Vector3 = -player.global_transform.basis.z
	var shake: float = _charge_k * charge_shake

	body.global_position += -fwd * charge_lean_back * _charge_k \
		+ Vector3.DOWN * charge_crouch * _charge_k \
		+ Vector3(
			randf_range(-shake, shake),
			randf_range(-shake, shake),
			randf_range(-shake, shake)
		)


# ---------------------------------------------------------------- PIEDS

## Où le pied "devrait" être, compte tenu de la position et de la vitesse actuelles.
func _rest_target(f: Foot) -> Vector3:
	var b: Basis = player.global_transform.basis
	var hv := Vector3(player.velocity.x, 0.0, player.velocity.z)

	var lead := Vector3.ZERO
	if hv.length() > 0.1:
		var l := step_lead
		if player.is_dodging:
			l *= dodge_lead_multiplier
		elif player.is_sprinting:
			l *= sprint_lead_multiplier
		lead = hv.normalized() * l

	var p: Vector3 = player.global_position + b.x * f.side * stance_width + lead

	# Cherche le sol réel sous la position visée
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(
		p + Vector3.UP * 2.0,
		p + Vector3.DOWN * 2.0
	)
	q.exclude = [player.get_rid()]
	var hit := space.intersect_ray(q)
	if hit.is_empty():
		p.y = player.global_position.y
	else:
		p.y = hit.position.y

	return p


## Bruit de pas : une des trois variantes (step_1..3) au point d'appui.
## Clés différentes à chaque pas : la dédup de Sfx ne coupe pas deux pieds
## qui se posent presque ensemble (atterrissage d'esquive).
var _step_variant: int = 0

func _play_step(pos: Vector3) -> void:
	var sfx: Node = get_node_or_null("/root/Sfx")
	if sfx == null:
		return
	_step_variant = (_step_variant + 1 + randi() % 2) % 3
	var vol: float = lerpf(step_volume_db, sprint_step_volume_db, _run_k())
	sfx.call("play", "step_%d" % (_step_variant + 1), pos, vol + randf_range(-1.5, 1.5))


## 0 à la vitesse de marche, 1 à pleine course.
func _run_k() -> float:
	var walk: float = float(player.get("speed"))
	var run: float = float(player.get("sprint_speed"))
	var v: float = Vector2(player.velocity.x, player.velocity.z).length()
	return clampf((v - walk) / maxf(run - walk, 0.01), 0.0, 1.0)


## Durée d'un pas selon l'allure : plus on court, plus les pas sont brefs.
func _step_duration() -> float:
	return lerpf(step_duration, sprint_step_duration, _run_k())


## Les pieds marchent normalement même pendant le poing chargé : le joueur
## reste au sol, seul son bras part. C'est la différence avec l'ancien dash.
func _update_feet(delta: float) -> void:
	if _spinning and _spin_two_hands:
		_spin_feet()
		return

	# Au démarrage de l'esquive, les deux pieds décollent ensemble : ça fait un bond
	if player.is_dodging and not _was_dodging:
		for f in _feet:
			f.stepping = true
			f.t = 0.0
			f.from = f.planted
			f.to = _rest_target(f)
		_body_vel += _feet[0].to - _feet[0].from
	_was_dodging = player.is_dodging

	# 1. Faire avancer les pas en cours
	for f in _feet:
		if f.stepping:
			var dur: float = dodge_step_duration if player.is_dodging else _step_duration() * f.dur_k
			f.t += delta / dur
			if f.t >= 1.0:
				f.t = 1.0
				f.stepping = false
				f.planted = f.to
				_body_vel.y -= land_impulse
				_play_step(f.planted)
			var p: Vector3 = f.from.lerp(f.to, f.t)
			p.y += sin(f.t * PI) * step_height
			f.node.global_position = p
		else:
			f.node.global_position = f.planted

	# 2. Un seul pied en l'air à la fois (sauf au départ de l'esquive, ci-dessus)
	for f in _feet:
		if f.stepping:
			return

	# 3. Déclencher le pas du pied le plus en retard
	var worst: Foot = null
	var worst_dist := step_threshold
	for f in _feet:
		var d: float = f.planted.distance_to(_rest_target(f))
		if d > worst_dist:
			worst_dist = d
			worst = f

	if worst != null:
		worst.stepping = true
		worst.t = 0.0
		worst.dur_k = 1.0 + randf_range(-step_duration_jitter, step_duration_jitter)
		worst.from = worst.planted
		worst.to = _rest_target(worst)

		var dir: Vector3 = worst.to - worst.from
		dir.y = 0.0
		if dir.length() > 0.01:
			_body_vel += dir.normalized() * push_impulse


## Toupie à deux mains : les pieds pivotent avec le corps autour du joueur,
## en petits pas alternés (un pied décolle pendant que l'autre fait pivot).
func _spin_feet() -> void:
	var right: Vector3 = Basis(Vector3.UP, _spin_angle_t).x
	for f in _feet:
		var p: Vector3 = player.global_position + right * f.side * stance_width
		p.y = f.planted.y   # hauteur du sol au début de la toupie
		f.stepping = false
		f.planted = p
		var phase: float = _spin_angle_t * 2.0 + (0.0 if f.side > 0.0 else PI)
		f.node.global_position = p + Vector3.UP * maxf(sin(phase), 0.0) * step_height * 0.6


# ---------------------------------------------------------------- CORPS

func _update_body(delta: float) -> void:
	# --- Le point qui attire le corps ---
	var mid: Vector3 = (foot_l.global_position + foot_r.global_position) * 0.5
	var foot_anchor: Vector3 = mid + Vector3.UP * body_height
	var target: Vector3 = foot_anchor

	if _lead_w > 0.01:
		var lead_pos: Vector3 = _lead_hand_position()

		# Le corps se place en retrait de la main, dans l'axe main-corps :
		# ça marche aussi bien pour un coup latéral que pour une frappe avant.
		var to_hand: Vector3 = lead_pos - _body_pos
		to_hand.y = 0.0
		var dir: Vector3 = to_hand.normalized() if to_hand.length() > 0.01 \
			else -player.global_transform.basis.z

		var hand_anchor: Vector3 = lead_pos - dir * attract_gap
		hand_anchor.y = foot_anchor.y + attract_rise

		target = foot_anchor.lerp(hand_anchor, _lead_w)

	# --- Ressort : la traction, lente ---
	var to_target: Vector3 = target - _body_pos
	_body_vel += to_target * stiffness * delta
	_body_vel *= exp(-damping * delta)
	_body_pos += _body_vel * delta

	# Toupie à deux mains : le corps est l'axe de rotation, il reste collé au
	# joueur (sans ressort) pour que le dozer tourne à distance constante.
	if _spinning and _spin_two_hands:
		_body_pos = player.global_position + Vector3.UP * body_height
		_body_vel = player.velocity

	if clip_enabled:
		var anchor: Vector3 = player.global_position + Vector3.UP * body_height
		var clipped: Vector3 = _clip(anchor, _body_pos, body_clip_radius)
		if clipped != _body_pos:
			# On tue la vitesse qui pousse dans le mur, sinon le corps vibre
			var into: Vector3 = _body_pos - clipped
			into.y = 0.0
			if into.length() > 0.01:
				var n: Vector3 = -into.normalized()
				var v: float = _body_vel.dot(n)
				if v < 0.0:
					_body_vel -= n * v
			_body_pos = clipped

	# --- Rythme des pas : rapide, hors ressort ---
	var step_t := -1.0
	var support := 0.0
	for f in _feet:
		if f.stepping:
			step_t = f.t
			support = -f.side   # l'appui est sur le pied resté au sol

	var bob := 0.0
	var sway := 0.0
	if step_t >= 0.0:
		var s: float = sin(step_t * PI)
		bob = s * bob_height
		sway = s * support * deg_to_rad(sway_degrees)

	body.global_position = _body_pos + Vector3.UP * bob

	# --- Inclinaison : dictée par l'origine de la traction ---
	# Tiré par le bas (pieds) : le haut décroche en arrière.
	# Tiré par le haut (main) : le haut part en avant. D'où le signe qui bascule.
	var pull := to_target
	pull.y = 0.0
	var local_pull: Vector3 = Basis(Vector3.UP, player.rotation.y).inverse() * pull
	local_pull /= lean_pull_scale

	var lean_max: float = lerpf(lean_degrees, hand_lean_degrees, _lead_w)
	if player.is_sprinting and _lead_w < 0.01:
		lean_max *= sprint_lean_multiplier
	var lean := deg_to_rad(lean_max)

	var lean_sign: float = lerpf(1.0, -1.0, _lead_w)
	var t: float = 1.0 - exp(-lean_speed * delta)

	body.rotation.y = player.rotation.y
	body.rotation.x = lerp(
		body.rotation.x,
		-clampf(local_pull.z, -1.0, 1.0) * lean * lean_sign,
		t
	)
	body.rotation.z = lerp(
		body.rotation.z,
		clampf(local_pull.x, -1.0, 1.0) * lean * lean_sign,
		t
	) + sway

	# Toupie et saisie calculées. Avec une animation, c'est elle qui tient
	# le buste (ajoutée juste après).
	_update_swing_body(delta)
	var slot: StringName = _active_slot()
	var animated: bool = get_animation(slot) != null
	if _spinning:
		body.rotation.y = _spin_angle_t
		if animated:
			body.rotation.x = 0.0
			body.rotation.z = 0.0
		else:
			body.rotation.x = deg_to_rad(spin_body_tilt) * _spin_k
		if _spin_two_hands and not animated:
			# Contrepoids : le buste part en arrière, à l'opposé du dozer,
			# d'autant plus que ça tourne vite (+X = haut du corps vers l'arrière)
			var lean_k: float = minf(_whirl_speed(), clampf((1.0 - _spin_k) / 0.1, 0.0, 1.0))
			body.rotation.x = deg_to_rad(whirl_lean_back) * lean_k
			# Et un peu sur le côté où il tourne : _spin_angle_t croît, le
			# corps tourne vers sa gauche ; +Z = haut du corps vers la gauche
			body.rotation.z = deg_to_rad(whirl_lean_side) * lean_k
	elif _grabbing and not animated:
		# Plonge en avant en tendant les bras, se redresse en arrière en
		# ramenant la prise (+X = haut du corps vers l'arrière)
		var split: float = clampf(grab_reach_part, 0.05, 0.95)
		var grab_lean: float
		if _grab_k < split:
			grab_lean = -grab_lean_forward * sin(_grab_k / split * PI * 0.5)
		else:
			var k2: float = (_grab_k - split) / (1.0 - split)
			grab_lean = lerpf(-grab_lean_forward, grab_lean_back, smoothstep(0.0, 1.0, k2))
		body.rotation.x = deg_to_rad(grab_lean)
		body.global_position += Vector3.DOWN * grab_crouch * sin(_grab_k * PI)
	elif _grabbing:
		body.rotation.x = 0.0
		body.rotation.z = 0.0

	# Pose du geste (animation, ou direct calculé) : ajoutée à la pose, pas
	# au ressort, pour rester nette et en phase avec les poings, qui partent
	# du buste et suivent donc ce déplacement.
	_body_base = body.global_position
	if absf(_swing_yaw) + absf(_swing_lean) + absf(_swing_roll) + _swing_shift.length() > 0.0005:
		body.rotation.y += _swing_yaw * _swing_side
		body.rotation.x -= _swing_lean                  # +X = haut du corps vers l'arrière
		body.rotation.z -= _swing_roll * _swing_side    # +Z = haut du corps vers la gauche
		var off := Vector3(_swing_shift.x * _swing_side, _swing_shift.y, _swing_shift.z)
		body.global_position += _swing_basis * off


## Pose du buste pendant le geste en cours : celle de son animation s'il en
## a une, sinon le direct calculé pour les coups 1 et 2 (armé → -1, épaule
## et poids en arrière ; détente → +1, en avant ; puis retour en garde).
## Hors geste, elle revient doucement à 0.
func _update_swing_body(delta: float) -> void:
	var slot: StringName = _active_slot()
	var anim: PoseAnimation = get_animation(slot)
	if anim != null:
		var t: float = _slot_time(slot)
		var w: float = _slot_weight(slot)
		_swing_side = -1.0 if slot == &"punch" and _atk_kind == 2 else 1.0
		_swing_w = w
		_swing_basis = _frame_basis(slot, t)
		_swing_yaw = deg_to_rad(anim.sample_yaw(t)) * w
		_swing_lean = deg_to_rad(anim.sample_lean(t)) * w
		_swing_roll = deg_to_rad(anim.sample_roll(t)) * w
		_swing_shift = anim.sample_shift(t) * w
		return
	_swing_basis = Basis(Vector3.UP, player.rotation.y)
	if slot != &"punch":
		var settle: float = exp(-attack_body_settle * delta)
		_swing_body *= settle
		_swing_yaw *= settle
		_swing_lean *= settle
		_swing_roll *= settle
		_swing_shift *= settle
		return
	_swing_side = 1.0 if _atk_kind == 1 else -1.0
	_swing_w = 1.0
	_swing_roll = 0.0
	var a_end: float = clampf(attack_anticipation_end, 0.01, 0.9)
	var s_end: float = clampf(attack_strike_end, a_end + 0.05, 0.98)
	var t: float = _atk_t
	if t < a_end:
		var k: float = t / a_end
		_swing_body = -k * k * (3.0 - 2.0 * k)
	elif t < s_end:
		var k: float = (t - a_end) / (s_end - a_end)
		_swing_body = lerpf(-1.0, 1.0, 1.0 - pow(1.0 - k, 3.0))
	else:
		# Retour en garde : les épaules se replacent avec le poing
		var k: float = (t - s_end) / (1.0 - s_end)
		_swing_body = lerpf(1.0, 0.15, k * k * (3.0 - 2.0 * k))
	# Direct sans animation : épaules et poids suivent la phase du coup
	_swing_yaw = deg_to_rad(attack_body_twist_deg) * _swing_body
	_swing_lean = 0.0
	_swing_shift = Vector3(-0.15 * _swing_body, 0.0, -_swing_body) * attack_body_shift


# ---------------------------------------------------------------- MAINS

func _update_hands(delta: float) -> void:
	if _impact_t > 0.0:
		_impact_t = maxf(_impact_t - delta, 0.0)

	# Le temps de l'attaque est piloté par Combat.gd ; ici, juste la récupération
	if _atk_kind == 0 and _recover_t > 0.0:
		_recover_t = maxf(_recover_t - delta, 0.0)

	# Ces positions sont calculées une seule fois par frame : l'angle de rotation
	# de la charge s'incrémente dedans, l'appeler par main le ferait tourner double.
	var driven_pos := Vector3.ZERO
	if _charging:
		driven_pos = _charge_hand_position(delta)
	elif _punching:
		driven_pos = _punch_hand_position()

	# --- Balancement : la main opposée au pied en l'air part devant ---
	var swing := 0.0
	var swing_side := 0.0
	for f in _feet:
		if f.stepping:
			swing = sin(f.t * PI) * hand_swing
			if player.is_sprinting:
				swing *= sprint_swing_multiplier
			swing_side = -f.side

	# On travaille dans le repère du corps : les mains héritent de son inclinaison
	var b: Basis = body.global_transform.basis

	# Course : écart latéral et longueur de fil, recalculés une fois par frame
	# _run_k : 0 en marche, 1 en plein sprint
	var run_target: float = _run_k()
	_hang_run_k = lerpf(_hang_run_k, run_target, 1.0 - exp(-hang_run_blend * delta))
	var spread: float = hang_spread
	var trail: float = hang_run_trail * _hang_run_k
	var move_k: float = clampf(Vector2(player.velocity.x, player.velocity.z).length() \
		/ maxf(float(player.get("sprint_speed")), 0.01), 0.0, 1.0)
	var hang_k: float = hang_stiffness * (1.0 + hang_move_stiffness * move_k)
	var drop: float = sqrt(maxf(hang_length * hang_length - hang_spread * hang_spread, 0.01)) \
		* clampf(1.0 - hang_move_lift * move_k - hang_run_lift * _hang_run_k, 0.2, 1.0)
	var rope_len: float = sqrt(drop * drop + spread * spread + trail * trail)

	for h in _hands:
		var local := Vector3(hand_offset.x * h.side, hand_offset.y, hand_offset.z)
		if _grabbing:
			var grab_p: Vector3 = _grab_hand_position(h.side)
			var grab_a: Variant = _anim_hand(&"grab", h.side, _grab_k)
			if grab_a != null:
				grab_p = grab_a
			h.pos = _clip_world(body.global_position, grab_p, hand_clip_radius)
			h.vel = Vector3.ZERO
			h.node.global_position = h.pos
			h.node.rotation = body.rotation
			continue
		if _spinning:
			var spin_p: Vector3 = _spin_hand_position(h.side, delta)
			var spin_slot: StringName = &"whirl" if _spin_two_hands else &"spin"
			var spin_a: Variant = _anim_hand(spin_slot, h.side, _slot_time(spin_slot))
			if spin_a != null:
				# Les bras s'ouvrent depuis le repos et s'y referment à la fin
				spin_p = (body.global_position + b * local).lerp(spin_a, _slot_weight(spin_slot))
			h.pos = _clip_world(body.global_position, spin_p, hand_clip_radius)
			h.vel = Vector3.ZERO
			h.node.global_position = h.pos
			h.node.rotation = body.rotation
			continue
		if h.side == swing_side:
			local.z -= swing   # -Z = avant en Godot
		else:
			local.z += swing * 0.6

		# --- Charge et poing chargé : seule la main droite est pilotée ---
		# Testé AVANT l'impact : pendant le poing chargé, c'est
		# _punch_hand_position qui gère le blocage sur la cible.
		if h.side > 0.0 and (_charging or _punching):
			h.pos = _clip_world(body.global_position, driven_pos, hand_clip_radius)
			h.vel = Vector3.ZERO
			h.node.global_position = h.pos
			h.node.rotation = body.rotation
			continue

		# --- Main gauche pendant la charge et le poing chargé : animée si
		# l'animation du geste le demande, sinon elle pend ---
		if h.side < 0.0 and (_charging or _punching):
			var off_slot: StringName = &"charge" if _charging else &"punch_release"
			var off_a: Variant = _anim_hand(off_slot, h.side, _slot_time(off_slot))
			if off_a != null:
				h.pos = _clip_world(body.global_position, off_a, hand_clip_radius)
				h.vel = Vector3.ZERO
				h.node.global_position = h.pos
				h.node.rotation = body.rotation
				continue

		# --- Impact : le poing est bloqué là où il a touché ---
		if _impact_t > 0.0 and (_impact_side == 0.0 or h.side == _impact_side):
			h.pos = _impact_pos
			h.vel = Vector3.ZERO
			h.node.global_position = h.pos
			h.node.rotation = body.rotation
			continue

		var target: Vector3 = body.global_position + b * local
		var anchor: Vector3 = _shoulder(h.side)
		if hang_enabled:
			# Repos : sous l'épaule, au bout du fil. Le balancement de la
			# marche se garde, il pousse simplement le pendule. En course,
			# le poing recule derrière l'épaule (+Z = arrière du buste).
			target = anchor + b * Vector3(spread * h.side, 0.0, local.z - hand_offset.z + trail) \
				+ Vector3.DOWN * drop

		# --- Cette main est-elle pilotée par l'attaque en cours ? ---
		var driven := false
		if _atk_kind == 3:
			driven = true
		elif _atk_kind == 1 and h.side > 0.0:
			driven = true
		elif _atk_kind == 2 and h.side < 0.0:
			driven = true

		if driven:
			h.pos = _clip_world(body.global_position, get_attack_position(_atk_t, h.side), hand_clip_radius)
			h.vel = Vector3.ZERO
			h.node.global_position = h.pos
			h.node.rotation = body.rotation
			continue

		# --- Retour en arc après un coup ---
		var ri: int = 1 if h.side > 0.0 else 0
		if _return_t[ri] < 1.0:
			if _return_t[ri] < 0.0:
				# Départ capturé ici, au premier instant où la main est libre
				# (après le blocage d'impact éventuel), pas à la fin du coup.
				_return_from[ri] = _to_polar(h.pos)
				_return_t[ri] = 0.0
			_return_t[ri] = minf(_return_t[ri] + delta / maxf(return_time, 0.01), 1.0)
			h.pos = _clip_world(body.global_position, _arc(_return_from[ri], _to_polar(target), _return_t[ri]), hand_clip_radius)
			h.vel = Vector3.ZERO
			h.node.global_position = h.pos
			h.node.rotation = body.rotation
			continue

		# Reprise en douceur après le coup : la raideur remonte progressivement
		var stiff := hand_stiffness
		if _recover_t > 0.0 and (_recover_side == 0.0 or h.side == _recover_side):
			stiff *= 1.0 - (_recover_t / attack_recover)

		if hang_enabled:
			h.vel += Vector3.DOWN * hang_gravity * delta
			h.vel += (target - h.pos) * hang_k * (stiff / maxf(hand_stiffness, 0.01)) * delta
			h.vel *= exp(-hang_damping * delta)
			h.pos += h.vel * delta
			# Le fil est tendu : le poing ne s'éloigne jamais plus que sa
			# longueur, et la vitesse qui tirait sur le fil est absorbée.
			var rope: Vector3 = h.pos - anchor
			var rl: float = rope.length()
			if rl > rope_len and rl > 0.001:
				var n: Vector3 = rope / rl
				h.pos = anchor + n * rope_len
				var out: float = h.vel.dot(n)
				if out > 0.0:
					h.vel -= n * out
			_push_out_of_body(h)
			_keep_above_floor(h)
		else:
			h.vel += (target - h.pos) * stiff * delta
			h.vel *= exp(-hand_damping * delta)
			h.pos += h.vel * delta

		var idx: int = 1 if h.side > 0.0 else 0
		var clipped: Vector3 = _clip(body.global_position, h.pos, hand_clip_radius)

		if clipped.distance_to(h.pos) > 0.02:
			_stuck_t[idx] += delta
			h.pos = clipped
			h.vel = Vector3.ZERO

			# Bloquée trop longtemps : elle rentre plutôt que de rester plaquée
			# contre le mur, ce qui se lit comme un bug.
			if _stuck_t[idx] >= hand_stuck_time:
				_stuck_t[idx] = 0.0
				h.pos = body.global_position + b * Vector3(
					hand_offset.x * h.side, hand_offset.y, hand_offset.z
				)
		else:
			_stuck_t[idx] = 0.0

		h.node.global_position = h.pos
		h.node.rotation = body.rotation

		h.node.global_position = h.pos
		h.node.rotation = body.rotation


# ---------------------------------------------------------------- OBJET OBTENU

## Lève la main droite au-dessus de la tête, ouverte, paume vers le ciel,
## cambre le buste et fait flotter `item` au creux de la paume. Les tweens
## tournent même jeu en pause : le coffre fige le monde pendant la
## présentation. Le rig ne simule plus rien jusqu'à end_present().
func present_item(item: Node3D) -> Tween:
	_presenting = true
	_clear_charge_glow()
	var yaw := Basis(Vector3.UP, player.rotation.y)
	var fwd: Vector3 = yaw * Vector3.FORWARD
	var center: Vector3 = body.global_position
	var fist_r: Vector3 = center + yaw * Vector3(0.12, present_fist_height, -0.05)
	var fist_l: Vector3 = center + yaw * Vector3(-0.5, -0.1, 0.05)

	# Paume vers le ciel : le dessous du gantelet (-Y) regarde en haut, les
	# doigts (-Z) pointent vers l'avant et un peu vers l'extérieur.
	var fingers: Vector3 = (fwd + yaw * Vector3.RIGHT * 0.35).normalized()
	var palm_basis := Basis.looking_at(fingers, Vector3.DOWN)
	var palm_center: Vector3 = fist_r
	if _gauntlet_r != null:
		_gauntlet_r.set_open(true)
		var parent_rot: Basis = (_gauntlet_r.get_parent() as Node3D).global_basis.orthonormalized()
		var local_q: Quaternion = (parent_rot.inverse() * palm_basis).get_rotation_quaternion()
		palm_center = fist_r + palm_basis * (Vector3(0.0, -0.12, -0.1) * gauntlet_scale)
		var gt := create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
		gt.tween_property(_gauntlet_r, "quaternion", local_q, 0.25)
		for entry in _gauntlets:
			if entry[0] == _gauntlet_r:
				entry[2] = fingers   # reprise douce au retour
	var item_pos: Vector3 = palm_center + Vector3.UP * present_item_height

	_present_item = item
	add_child(item)
	item.top_level = true
	item.global_position = palm_center
	item.scale = Vector3.ONE * 0.01

	var t := create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS).set_parallel(true)
	t.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	t.tween_property(hand_r, "global_position", fist_r, 0.3)
	t.tween_property(hand_l, "global_position", fist_l, 0.3)
	t.tween_property(body, "global_position", center + Vector3.UP * 0.06, 0.3)
	t.tween_property(body, "rotation", Vector3(deg_to_rad(present_lean_degrees), player.rotation.y, 0.0), 0.3)
	# L'objet jaillit de la paume un peu après le bras
	t.tween_property(item, "global_position", item_pos, 0.35).set_delay(0.15)
	t.tween_property(item, "scale", Vector3.ONE * present_item_scale, 0.35).set_delay(0.15)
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
	_presenting = true
	_clear_charge_glow()
	_reset_tether_bows()
	for entry in _gauntlets:
		(entry[0] as Gauntlet).set_open(true)


## Fils droits : l'arc d'un coup en cours ne doit pas rester figé pendant
## une pose (le rig ne le met plus à jour).
func _reset_tether_bows() -> void:
	_bow_k = 0.0
	for i in 2:
		_bow_prev[i] = Vector3.ZERO
		if _tethers != null:
			_tethers.set_bow(i, Vector3.ZERO)


## Oriente les gantelets : doigts (-Z) vers fingers, dos de la main (+Y) vers
## up (paume à l'opposé). Ajouté au tween t sur time secondes.
func _tween_gauntlets(t: Tween, fingers_l: Vector3, up_l: Vector3, fingers_r: Vector3, up_r: Vector3, time: float) -> void:
	for entry in _gauntlets:
		var g: Node3D = entry[0]
		var right_side: bool = float(entry[1]) > 0.0
		var f: Vector3 = (fingers_r if right_side else fingers_l).normalized()
		var u: Vector3 = (up_r if right_side else up_l).normalized()
		if f.length() < 0.01:
			continue
		if absf(f.dot(u)) > 0.97 or u.length() < 0.01:
			u = Vector3.UP if absf(f.y) < 0.9 else -player.global_transform.basis.z
		var b := Basis.looking_at(f, u)
		var parent_rot: Basis = (g.get_parent() as Node3D).global_basis.orthonormalized()
		t.tween_property(g, "quaternion", (parent_rot.inverse() * b).get_rotation_quaternion(), time)
		entry[2] = f   # reprise douce au retour


## Place les poings directement (suivi d'un objet animé, ex. couvercle).
func place_hands(left: Vector3, right: Vector3) -> void:
	hand_l.global_position = left
	hand_r.global_position = right


## Buste penché (degrés, + = en avant), abaissé de drop et avancé de forward.
func pose_body(lean_forward_deg: float, drop: float, forward: float, time: float) -> Tween:
	var fwd: Vector3 = -player.global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var pos: Vector3 = player.global_position + Vector3.UP * (body_height - drop) + fwd * forward
	var t := create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS).set_parallel(true)
	t.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	t.tween_property(body, "global_position", pos, time)
	# +X = haut du corps vers l'arrière : pencher en avant = rotation négative
	t.tween_property(body, "rotation", Vector3(-deg_to_rad(lean_forward_deg), player.rotation.y, 0.0), time)
	return t


## Poings vers left / right, et buste dans la pose donnée, en time secondes.
## look_at : point visé par les doigts (INF = orientation inchangée).
## palm_down : paumes vers le sol (prise sur un dessus), sinon face à face.
func pose_hands(left: Vector3, right: Vector3, time: float, lean_forward_deg: float = 0.0, drop: float = 0.0, forward: float = 0.0, look_target: Vector3 = Vector3.INF, palm_down: bool = false) -> Tween:
	var t := pose_body(lean_forward_deg, drop, forward, time)
	t.tween_property(hand_l, "global_position", left, time)
	t.tween_property(hand_r, "global_position", right, time)
	if look_target.is_finite():
		var mid: Vector3 = (left + right) * 0.5
		var out_l: Vector3 = Vector3.UP if palm_down else Vector3(left.x - mid.x, 0.0, left.z - mid.z)
		var out_r: Vector3 = Vector3.UP if palm_down else Vector3(right.x - mid.x, 0.0, right.z - mid.z)
		_tween_gauntlets(t, look_target - left, out_l, look_target - right, out_r, time)
	return t


## Comme present_item, mais l'objet sort de `from` (le fond du coffre) tenu
## à deux mains : les poings remontent ensemble au-dessus de la tête et
## l'objet flotte juste au-dessus d'eux.
func present_item_two_hands(item: Node3D, from: Vector3) -> Tween:
	_presenting = true
	_reset_tether_bows()
	var yaw := Basis(Vector3.UP, player.rotation.y)
	var right: Vector3 = yaw * Vector3.RIGHT
	var center: Vector3 = player.global_position + Vector3.UP * body_height
	var top: Vector3 = center + Vector3.UP * present_fist_height
	var item_pos: Vector3 = top + Vector3.UP * (present_item_height + 0.1)

	_present_item = item
	add_child(item)
	item.top_level = true
	item.global_position = from
	item.scale = Vector3.ONE * present_item_scale * 0.6

	var t := create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS).set_parallel(true)
	t.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	t.tween_property(hand_l, "global_position", top - right * 0.15, 0.4)
	t.tween_property(hand_r, "global_position", top + right * 0.15, 0.4)
	# Doigts tournés vers l'objet, paumes face à face sous lui
	for entry in _gauntlets:
		(entry[0] as Gauntlet).set_open(true)
	_tween_gauntlets(t, item_pos - (top - right * 0.15), -right, item_pos - (top + right * 0.15), right, 0.4)
	t.tween_property(body, "global_position", center + Vector3.UP * 0.06, 0.4)
	t.tween_property(body, "rotation", Vector3(deg_to_rad(present_lean_degrees), player.rotation.y, 0.0), 0.4)
	# L'objet monte avec les poings, un rien en retard, et grossit
	t.tween_property(item, "global_position", item_pos, 0.45).set_delay(0.04)
	t.tween_property(item, "scale", Vector3.ONE * present_item_scale, 0.45).set_delay(0.04)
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
	var t := create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS).set_parallel(true)
	if _present_item != null and is_instance_valid(_present_item):
		t.tween_property(_present_item, "scale", Vector3.ONE * 0.01, 0.15).set_ease(Tween.EASE_IN)
	t.tween_property(body, "global_position", _body_pos, 0.18)
	t.tween_property(body, "rotation", Vector3(0.0, player.rotation.y, 0.0), 0.18)
	t.chain().tween_callback(func() -> void:
		if _present_item != null and is_instance_valid(_present_item):
			_present_item.queue_free()
		_present_item = null
		for entry in _gauntlets:
			(entry[0] as Gauntlet).set_open(false)
		for h in _hands:
			h.pos = h.node.global_position
			h.vel = Vector3.ZERO
		_return_t[0] = -1.0
		_return_t[1] = -1.0
		_presenting = false
	)
	return t


## Le poing bute sur ce qu'il a touché au lieu de poursuivre sa trajectoire.
func hit_impact(side: float) -> void:
	_impact_side = side
	_impact_t = impact_hold

	var current: Vector3 = hand_r.global_position if side > 0.0 else hand_l.global_position
	var back: Vector3 = _body_pos - current
	back.y = 0.0
	if back.length() > 0.01:
		current += back.normalized() * impact_recoil

	_impact_pos = current

	if _punching:
		_punch_hit = true

## two_hands : les deux mains jointes devant le torse (dozer tenu), plus lent.
func play_spin(two_hands: bool = false) -> void:
	_spinning = true
	_spin_two_hands = two_hands
	_whirl_y = 0.0
	_whirl_vy = 0.0
	_spin_k = 0.0
	_spin_angle_t = 0.0
	if two_hands:
		# Repart de l'orientation du corps : les mains sont devant lui à la
		# fin de la saisie, la toupie enchaîne sans saut
		_spin_angle_t = body.rotation.y
		_whirl_ha = _spin_angle_t
		_whirl_hw = 0.0
	_spin_angle0 = _spin_angle_t


func set_spin_progress(k: float) -> void:
	_spin_k = clampf(k, 0.0, 1.0)


## Vitesse de la toupie à deux mains (fraction de whirl_rate) : lente au
## départ, de plus en plus rapide jusqu'au lâcher.
func _whirl_speed() -> float:
	return lerpf(whirl_start_speed, 1.0, pow(_spin_k, whirl_accel_curve))


# ---------------------------------------------------------------- SAISIE

## La taupe va chercher target à deux mains et le ramène contre elle.
## Combat pilote la progression (set_grab_progress), puis lance la toupie.
func play_grab(target: Node3D) -> void:
	_grabbing = true
	_grab_k = 0.0
	_grab_target = target
	for h in _hands:
		var i: int = 1 if h.side > 0.0 else 0
		_grab_from[i] = h.pos
		_grab_seize[i] = h.pos


func set_grab_progress(k: float) -> void:
	_grab_k = clampf(k, 0.0, 1.0)


func end_grab_pose() -> void:
	_grabbing = false
	_grab_target = null


## Où la main side doit agripper la cible : de part et d'autre, côté joueur.
func _grab_grip(side: float) -> Vector3:
	var fwd: Vector3 = -player.global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var right: Vector3 = fwd.cross(Vector3.UP)
	var p: Vector3 = player.global_position + fwd * 1.0 + Vector3.UP * (spin_height + 0.1)
	if _grab_target != null and is_instance_valid(_grab_target):
		p = _grab_target.global_position + Vector3.UP * 0.35 - fwd * 0.25
	return p + right * side * (whirl_hand_gap + 0.18)


## Contre le torse, devant : là où la toupie reprendra les mains.
func _grab_hold(side: float) -> Vector3:
	var fwd: Vector3 = -player.global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var right: Vector3 = fwd.cross(Vector3.UP)
	var rest_r: float = Vector2(hand_offset.x, hand_offset.z).length()
	return player.global_position + Vector3.UP * spin_height + fwd * rest_r + right * side * whirl_hand_gap


func _grab_hand_position(side: float) -> Vector3:
	var i: int = 1 if side > 0.0 else 0
	var split: float = clampf(grab_reach_part, 0.05, 0.95)
	if _grab_k < split:
		# Aller : les bras se tendent vers la cible en arc, vite puis en douceur
		var e: float = 1.0 - pow(1.0 - _grab_k / split, 3.0)
		var p: Vector3 = _grab_from[i].lerp(_grab_grip(side), e)
		p.y += sin(e * PI) * grab_arc_height
		_grab_seize[i] = p
		return p
	# Retour : la prise est ramenée contre le torse
	var k: float = (_grab_k - split) / (1.0 - split)
	return _grab_seize[i].lerp(_grab_hold(side), smoothstep(0.0, 1.0, k))


func end_spin() -> void:
	_spinning = false
	_return_t[0] = -1.0
	_return_t[1] = -1.0


## Les deux poings tournent en opposition, à hauteur de torse. Le rayon
## s'ouvre au démarrage et se referme à la fin : sans ça, les bras
## apparaissent et disparaissent d'un coup.
func _spin_hand_position(side: float, delta: float) -> Vector3:
	if side > 0.0 and not preview_mode:   # une seule fois par frame
		_spin_angle_t += (whirl_rate * _whirl_speed() if _spin_two_hands else spin_rate) * delta
		if _spin_two_hands:
			# Mains attirées par l'avant du torse (ressort amorti sur l'écart
			# de vitesse, plus un frein de l'air qui creuse le retard)
			var w_body: float = whirl_rate * _whirl_speed()
			var acc: float = (_spin_angle_t - _whirl_ha) * whirl_follow_stiffness \
				+ (w_body - _whirl_hw) * whirl_follow_damping - _whirl_hw * whirl_follow_drag
			_whirl_hw += acc * delta
			_whirl_ha += _whirl_hw * delta
			# Les poings remontent avec la vitesse (et redescendent au lâcher)
			var speed_k: float = minf(_whirl_speed(), clampf((1.0 - _spin_k) / 0.1, 0.0, 1.0))
			# Seule la chute passe par le ressort : l'inclinaison tourne trop
			# vite pour lui (elle serait gommée), elle s'ajoute directement
			var want_y: float = -whirl_droop * (1.0 - speed_k)
			_whirl_vy += ((want_y - _whirl_y) * whirl_y_stiffness - _whirl_vy * whirl_y_damping) * delta
			_whirl_y += _whirl_vy * delta

	# Ouverture/fermeture sur les 15 premiers et derniers pourcents
	var open: float = clampf(_spin_k / 0.15, 0.0, 1.0)
	var close: float = clampf((1.0 - _spin_k) / 0.15, 0.0, 1.0)
	# S'ouvre et se referme sur le rayon de repos des mains, pas sur 0 :
	# à 0, les deux poings finiraient au milieu du torse.
	var rest_r: float = Vector2(hand_offset.x, hand_offset.z).length()
	var r: float = lerpf(rest_r, spin_radius, minf(open, close))

	var center: Vector3 = _body_pos + Vector3.UP * (spin_height - body_height)

	if _spin_two_hands:
		# Centré sur le joueur lui-même, pas sur le corps à ressort
		center = player.global_position + Vector3.UP * spin_height
		# Même ouverture que la toupie normale, les deux mains ensemble, côte
		# à côte, et DEVANT le torse : (cos, sin) tournait en sens inverse du
		# corps (body.rotation.y = _spin_angle_t). L'avant du corps est -Z
		# tourné de _spin_angle_t autour de +Y.
		var a2: float = _whirl_ha   # angle des mains, pas celui du corps
		var dir := Vector3(-sin(a2), 0.0, -cos(a2))
		var perp: Vector3 = dir.cross(Vector3.UP)   # droite du corps : main droite à droite
		var r2: float = lerpf(rest_r, whirl_hand_radius, minf(open, close))
		var speed_k2: float = minf(_whirl_speed(), clampf((1.0 - _spin_k) / 0.1, 0.0, 1.0))
		var y: float = _whirl_y + whirl_tilt * sin(_whirl_ha) * speed_k2
		return center + dir * r2 + perp * side * whirl_hand_gap + Vector3.UP * y

	var a: float = _spin_angle_t + (0.0 if side > 0.0 else PI)

	return center + Vector3(cos(a), 0.0, sin(a)) * r


# ---------------------------------------------------------------- ARCS

## Position monde → (angle, rayon, hauteur) autour de l'axe vertical du corps,
## dans le repère du joueur. Angle 0 = devant, positif = à droite.
func _to_polar(world: Vector3) -> Vector3:
	var v: Vector3 = world - body.global_position
	var local: Vector3 = Basis(Vector3.UP, player.rotation.y).inverse() * v
	return Vector3(atan2(local.x, -local.z), Vector2(local.x, local.z).length(), local.y)


func _from_polar(p: Vector3) -> Vector3:
	var local := Vector3(sin(p.x) * p.y, p.z, -cos(p.x) * p.y)
	return body.global_position + Basis(Vector3.UP, player.rotation.y) * local


## Trajet en arc de from_p à to_p (polaires), k de 0 à 1. La main tourne
## autour du corps au lieu de le traverser : son rayon ne descend jamais sous
## body_avoid_radius, et s'écarte un peu à mi-chemin pour que l'arc se lise.
func _arc(from_p: Vector3, to_p: Vector3, k: float) -> Vector3:
	var e: float = 1.0 - pow(1.0 - clampf(k, 0.0, 1.0), 3.0)   # départ vif, arrivée douce

	# Sans repliement, l'interpolation passe par l'avant (angle 0). Si ce
	# détour est trop grand, on prend le chemin le plus court, par l'arrière.
	var a_from: float = from_p.x
	var a_to: float = to_p.x
	if absf(a_to - a_from) > deg_to_rad(return_front_max_degrees):
		a_to = a_from + wrapf(a_to - a_from, -PI, PI)

	var a: float = lerpf(a_from, a_to, e)
	var r: float = lerpf(from_p.y, to_p.y, e) + sin(e * PI) * return_bulge
	r = maxf(r, body_avoid_radius)
	var y: float = lerpf(from_p.z, to_p.z, e)
	return _from_polar(Vector3(a, r, y))


## Vrai si le segment a → b passe trop près de l'axe du corps (vue de dessus).
func _crosses_body(a: Vector3, b: Vector3) -> bool:
	var c := Vector2(body.global_position.x, body.global_position.z)
	var a2 := Vector2(a.x, a.z)
	var b2 := Vector2(b.x, b.z)
	var ab: Vector2 = b2 - a2
	var len2: float = ab.length_squared()
	if len2 < 0.0001:
		return false
	var u: float = clampf((c - a2).dot(ab) / len2, 0.0, 1.0)
	return (a2 + ab * u).distance_to(c) < body_avoid_radius


## Comme _clip, mais seulement contre le décor : les ennemis sont ignorés.
## Pour les poings qui frappent : arrêtés par un mur, mais ils doivent
## pouvoir entrer dans un ennemi, sinon leur hitbox ne le toucherait jamais.
func _clip_world(from: Vector3, to: Vector3, radius: float) -> Vector3:
	var ex: Array[RID] = []
	for e in get_tree().get_nodes_in_group("enemy"):
		if e is CollisionObject3D and is_instance_valid(e):
			ex.append((e as CollisionObject3D).get_rid())
	return _clip(from, to, radius, ex)


## Empêche une partie du rig de traverser le décor. Le rayon part de l'ancre
## (toujours dans un espace libre) et va vers la partie ; le premier mur
## rencontré devient la limite, décalée de la marge.
##
## Le rayon est forcé à l'horizontale : sinon il touche le sol dès que la
## partie descend, et la plaque n'importe où.
func _clip(from: Vector3, to: Vector3, radius: float, extra_exclude: Array[RID] = []) -> Vector3:
	if not clip_enabled:
		return to

	var a := from
	var b := to
	b.y = a.y   # test horizontal uniquement

	if a.distance_to(b) < 0.05:
		return to

	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(a, b)
	var ex: Array[RID] = [player.get_rid()]
	ex.append_array(extra_exclude)
	q.exclude = ex
	q.collision_mask = clip_mask

	var hit := space.intersect_ray(q)
	if hit.is_empty():
		return to

	var n: Vector3 = hit.normal
	n.y = 0.0
	if n.length() < 0.01:
		return to

	var clipped: Vector3 = hit.position + n.normalized() * radius
	clipped.y = to.y   # on garde la hauteur d'origine
	return clipped

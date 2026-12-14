class_name ComboMove
extends Resource

## Un coup d'une chaîne du combat (chaîne légère ou chaîne lourde).
##
## Combat joue les coups d'une chaîne l'un après l'autre tant que le joueur
## enchaîne dans la fenêtre. Le rig ne connaît que trois gestes : poing droit
## (1), poing gauche (2) et coup à deux mains (3) ; ce qui différencie un
## jab d'un crochet, c'est la durée, les dégâts et l'impact réglés ici.

## Geste joué par le rig : 1 = poing droit, 2 = poing gauche, 3 = deux mains
@export_range(1, 3) var rig_kind: int = 1
## Durée du coup (s)
@export var duration: float = 0.4
## Part du coup (0 → 1) pendant laquelle les poings frappent
@export var hit_window := Vector2(0.05, 0.95)
## Multiplie les dégâts de base de l'ennemi (damage_per_hit)
@export var damage_mult: float = 1.0
## Remplissage de la jauge d'étourdissement de l'ennemi touché
@export var stun: float = 1.0
## Poussée vers la cible au départ du coup (m/s)
@export var lunge_speed: float = 5.0
## Petit pas en avant quand aucune cible n'est à portée (m/s)
@export var whiff_step: float = 2.2
## Gel franc, son lourd et grandes étincelles au contact
@export var heavy_impact: bool = false
## Secousse caméra au contact
@export var shake: float = 0.15
## Volume du whoosh au départ du coup (dB)
@export var swing_volume_db: float = -8.0
## Balayage : la taupe tourne sur elle-même et frappe tout autour (une fois
## par ennemi), au lieu d'un coup de poing devant elle
@export var sweep: bool = false
## Onde de choc à l'ouverture de la fenêtre de coup : rayon (m), 0 = aucune
@export var shockwave_radius: float = 0.0
## Dégâts de l'onde de choc, en multiple des dégâts de base de l'ennemi
@export var shockwave_damage_mult: float = 1.0


static func make(kind: int, dur: float, window: Vector2, dmg: float, stun_amount: float,
		lunge: float, shake_amount: float, heavy: bool) -> ComboMove:
	var m := ComboMove.new()
	m.rig_kind = kind
	m.duration = dur
	m.hit_window = window
	m.damage_mult = dmg
	m.stun = stun_amount
	m.lunge_speed = lunge
	m.shake = shake_amount
	m.heavy_impact = heavy
	m.swing_volume_db = -4.0 if heavy else -8.0
	return m


## Dégâts sur e : ses dégâts de base multipliés, jamais moins de 1.
static func damage_on(e: Object, mult: float) -> int:
	var base: float = float(e.get("damage_per_hit")) if "damage_per_hit" in e else 1.0
	return maxi(1, int(round(base * mult)))

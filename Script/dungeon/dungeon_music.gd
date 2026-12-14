class_name DungeonMusic
extends RefCounted

## Musique et ambiance sonore du donjon.
##
## Une seule musique pour tout le donjon (music_dungeon). Les couches de
## rythme (music_layer_1..3) tournent en permanence, calées dessus au temps
## près, muettes hors combat : en combat elles entrent une à une (pouls,
## course, assaut), et s'effacent quand la salle est vidée. Contre le boss,
## son thème (version énervée pour la revanche) remplace tout le reste.
##
## Les boucles sont des enfants du donjon : elles s'arrêtent avec la scène.
## Module du Dungeon : ses réglages restent exportés sur lui (groupe
## « Musique »).

const SILENT_DB := -60.0
const LAYERS := ["music_layer_1", "music_layer_2", "music_layer_3"]

var in_combat: bool = false
var _dungeon: Dungeon
var _layers: Array[Node] = []   ## null si le fichier manque
var _layers_tween: Tween = null
var _base: Node = null           ## music_dungeon
var _boss: Node = null           ## thème du boss en cours, null sinon


func _init(dungeon: Dungeon) -> void:
	_dungeon = dungeon


## Vrai pendant qu'un thème de boss joue.
func has_boss() -> bool:
	return is_instance_valid(_boss)


## Monte la musique du donjon (début de partie, fin de cinématique).
func fade_in_explore(duration: float) -> void:
	_fade_node(_base, _dungeon.music_explore_db, duration)


## Coupe les fondus des couches en cours (fin de partie).
func kill_layer_fades() -> void:
	if _layers_tween != null and _layers_tween.is_valid():
		_layers_tween.kill()


## Fond sonore en boucle, en trois couches mixées bas. Enfants du donjon :
## ils s'arrêtent avec la scène, pas de doublon après un rechargement.
## Une couche dont le fichier manque est simplement ignorée.
func start() -> void:
	# Musique et couches démarrent dans la même frame et tournent toujours
	# ensemble (couches muettes hors combat) : elles restent calées au temps près.
	make_native_loop("music_dungeon")
	for key: String in LAYERS:
		make_native_loop(key)
	# Démarre muette : le chargement de la scène (construction des salles,
	# premiers rendus) prend du temps et on en entendait un bout. C'est
	# _enter_first_room qui l'ouvre, ou la laisse muette pour la cinématique.
	_base = Sfx.attach_loop("music_dungeon", _dungeon, SILENT_DB, false)
	for key: String in LAYERS:
		_layers.append(Sfx.attach_loop(key, _dungeon, SILENT_DB, false))

	Sfx.attach_loop("amb_refinery", _dungeon, -4.0, false)
	Sfx.attach_loop("amb_machines", _dungeon, -12.0, false)
	Sfx.attach_loop("amb_insects", _dungeon, -14.0, false)


## Boucle gérée par le flux lui-même (sert aussi au canyon), sans trou entre deux tours : la relance
## par « finished » d'attach_loop ferait dériver les couches les unes des autres.
## begin_sec > 0 : l'intro avant ce point n'est jouée qu'une fois.
static func make_native_loop(key: String, begin_sec: float = 0.0) -> void:
	var s: AudioStreamWAV = Sfx.sounds.get(key) as AudioStreamWAV
	if s == null or s.loop_mode == AudioStreamWAV.LOOP_FORWARD:
		return
	var total: int = int(round(s.get_length() * s.mix_rate))
	s.loop_begin = clampi(int(round(begin_sec * s.mix_rate)), 0, total - 1)
	s.loop_end = total
	s.loop_mode = AudioStreamWAV.LOOP_FORWARD


## Combat : les couches de rythme entrent l'une après l'autre (pouls, course,
## assaut). Salle vidée : elles s'effacent toutes, la musique continue seule.
func set_combat(on: bool) -> void:
	if _dungeon.player != null:
		_dungeon.player.set("in_combat", on)
	if on == in_combat:
		return   # déjà dans le bon état (ex. réapparition dans une salle en combat)
	in_combat = on

	if _layers_tween != null and _layers_tween.is_valid():
		_layers_tween.kill()
	_layers_tween = _dungeon.create_tween().set_parallel(true)

	# Contre le boss, son thème joue seul : les couches restent muettes
	var layers_on: bool = on and not is_instance_valid(_boss)
	var count: int = 0
	for i in _layers.size():
		var p: Node = _layers[i]
		if not is_instance_valid(p):
			continue
		if layers_on:
			var db: float = _dungeon.music_layer_db[i] if i < _dungeon.music_layer_db.size() else -6.0
			var delay: float = _dungeon.music_layer_delay[i] if i < _dungeon.music_layer_delay.size() else 0.0
			_fade_loop(p, db, _dungeon.music_layer_fade_in, delay)
		else:
			_fade_loop(p, SILENT_DB, _dungeon.music_boss_fade_in if on else _dungeon.music_fade_time)
		count += 1
	if count == 0:
		_layers_tween.kill()   # un tween sans étape lève une erreur

	if not on:
		stop_boss()


## Le boss est annoncé : son thème part tout de suite (version énervée pour
## la revanche), la musique du donjon et ses couches s'effacent.
func start_boss(rematch: bool) -> void:
	var key: String = "music_boss_rage" if rematch else "music_boss"
	if not Sfx.sounds.has(key):
		return
	stop_boss()
	make_native_loop(key, _dungeon.music_boss_rage_intro_sec if rematch else _dungeon.music_boss_intro_sec)
	_boss = Sfx.attach_loop(key, _dungeon, SILENT_DB, false)
	_fade_node(_boss, _dungeon.music_boss_db, _dungeon.music_boss_fade_in)
	_fade_node(_base, SILENT_DB, _dungeon.music_boss_fade_in * 2.0)
	if in_combat:
		# Boss arrivé en cours de combat (vague suivante) : on coupe les couches
		in_combat = false
		set_combat(true)


## Fin du combat de boss (victoire, ou sortie de la salle) : le thème
## s'efface puis est libéré, la musique du donjon revient.
func stop_boss() -> void:
	if not is_instance_valid(_boss):
		_boss = null
		return
	var old: Node = _boss
	_boss = null
	_fade_node(old, SILENT_DB, _dungeon.music_fade_time, true)
	_fade_node(_base, _dungeon.music_explore_db, _dungeon.music_fade_time * 1.5)


## Fondu propre à un lecteur : un nouveau fondu remplace le précédent.
func _fade_node(p: Node, to_db: float, duration: float, free_after: bool = false) -> void:
	if not is_instance_valid(p):
		return
	# has_meta d'abord : get_meta(clé, null) lève une erreur si la clé manque
	# (un défaut null compte comme « pas de défaut »).
	if p.has_meta("fade_tween"):
		var prev: Variant = p.get_meta("fade_tween")
		if prev is Tween and (prev as Tween).is_valid():
			(prev as Tween).kill()
	var t := _dungeon.create_tween()
	t.tween_method(set_loop_db.bind(p), float(p.get_meta("base_db", 0.0)), to_db, duration)
	if free_after:
		t.tween_callback(Sfx.stop_loop.bind(p))
	p.set_meta("fade_tween", t)


func _fade_loop(p: Node, to_db: float, duration: float, delay: float = 0.0) -> void:
	var from_db: float = float(p.get_meta("base_db", 0.0))
	_layers_tween.tween_method(set_loop_db.bind(p), from_db, to_db, duration).set_delay(delay)


## Passe par base_db pour que le réglage de volume global reste respecté.
## p en Variant : la boucle a pu être libérée pendant le fondu.
static func set_loop_db(db: float, p: Variant) -> void:
	if is_instance_valid(p):
		p.set_meta("base_db", db)
		p.set("volume_db", Sfx.master_volume_db + db)

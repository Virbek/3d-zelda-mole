extends Node
class_name LevelMusic

## Musique d'un Level : la musique d'exploration tourne en boucle, et en
## combat des couches de rythme calées dessus (music_layer_1..3) entrent une
## à une. Contre un boss, son thème remplace tout le reste.
## Même mixage que le Dungeon ; les fichiers manquants sont ignorés.

const SILENT_DB := -60.0
const LAYERS := ["music_layer_1", "music_layer_2", "music_layer_3"]

var explore_db: float = -6.0
var layer_db: Array[float] = [-5.0, -7.0, -8.0]
var layer_delay: Array[float] = [0.0, 6.0, 12.0]
var layer_fade_in: float = 1.5
var fade_time: float = 2.5
var boss_db: float = -4.0
var boss_fade_in: float = 0.4
var boss_intro_sec: float = 16.0 * 60.0 / 140.0

var player: Node = null
var _base: Node = null
var _layers: Array[Node] = []
var _boss: Node = null
var _in_combat: bool = false
var _tween: Tween = null


## Démarre toutes les boucles en silence (elles restent calées entre elles).
func setup() -> void:
	_native_loop("music_dungeon")
	for key: String in LAYERS:
		_native_loop(key)
	_base = Sfx.attach_loop("music_dungeon", self, SILENT_DB, false)
	for key: String in LAYERS:
		_layers.append(Sfx.attach_loop(key, self, SILENT_DB, false))
	Sfx.attach_loop("amb_refinery", self, -4.0, false)
	Sfx.attach_loop("amb_machines", self, -12.0, false)
	Sfx.attach_loop("amb_insects", self, -14.0, false)


func fade_in(duration: float) -> void:
	_fade(_base, explore_db, duration)


func set_combat(on: bool) -> void:
	if player != null:
		player.set("in_combat", on)
	if on == _in_combat:
		return
	_in_combat = on
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = create_tween().set_parallel(true)
	var layers_on: bool = on and not is_instance_valid(_boss)
	var count: int = 0
	for i in _layers.size():
		var p: Node = _layers[i]
		if not is_instance_valid(p):
			continue
		var from_db: float = float(p.get_meta("base_db", 0.0))
		if layers_on:
			var db: float = layer_db[i] if i < layer_db.size() else -6.0
			var delay: float = layer_delay[i] if i < layer_delay.size() else 0.0
			_tween.tween_method(_set_db.bind(p), from_db, db, layer_fade_in).set_delay(delay)
		else:
			_tween.tween_method(_set_db.bind(p), from_db, SILENT_DB, boss_fade_in if on else fade_time)
		count += 1
	if count == 0:
		_tween.kill()
	if not on:
		stop_boss()


func start_boss() -> void:
	if not Sfx.sounds.has("music_boss"):
		return
	stop_boss()
	_native_loop("music_boss", boss_intro_sec)
	_boss = Sfx.attach_loop("music_boss", self, SILENT_DB, false)
	_fade(_boss, boss_db, boss_fade_in)
	_fade(_base, SILENT_DB, boss_fade_in * 2.0)
	if _in_combat:
		_in_combat = false
		set_combat(true)   # coupe les couches


func stop_boss() -> void:
	if not is_instance_valid(_boss):
		_boss = null
		return
	var old: Node = _boss
	_boss = null
	_fade(old, SILENT_DB, fade_time, true)
	_fade(_base, explore_db, fade_time * 1.5)


func _native_loop(key: String, begin_sec: float = 0.0) -> void:
	var s: AudioStreamWAV = Sfx.sounds.get(key) as AudioStreamWAV
	if s == null or s.loop_mode == AudioStreamWAV.LOOP_FORWARD:
		return
	var total: int = int(round(s.get_length() * s.mix_rate))
	s.loop_begin = clampi(int(round(begin_sec * s.mix_rate)), 0, total - 1)
	s.loop_end = total
	s.loop_mode = AudioStreamWAV.LOOP_FORWARD


func _fade(p: Node, to_db: float, duration: float, free_after: bool = false) -> void:
	if not is_instance_valid(p):
		return
	if p.has_meta("fade_tween"):
		var prev: Variant = p.get_meta("fade_tween")
		if prev is Tween and (prev as Tween).is_valid():
			(prev as Tween).kill()
	var t := create_tween()
	t.tween_method(_set_db.bind(p), float(p.get_meta("base_db", 0.0)), to_db, duration)
	if free_after:
		t.tween_callback(Sfx.stop_loop.bind(p))
	p.set_meta("fade_tween", t)


func _set_db(db: float, p: Variant) -> void:
	if is_instance_valid(p):
		p.set_meta("base_db", db)
		p.set("volume_db", Sfx.master_volume_db + db)

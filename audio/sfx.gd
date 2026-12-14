extends Node

## Gestionnaire de sons. Autoload : Projet → Réglages → Autoloads, nom "Sfx".
##
## Pourquoi un gestionnaire central plutôt qu'un AudioStreamPlayer3D par nœud :
## un ennemi qui meurt appelle queue_free(), ce qui couperait net son propre
## son de mort. Ici les lecteurs vivent dans l'autoload et survivent à
## l'émetteur.
##
## Deux réservoirs : 2D pour l'interface et les actions du joueur (toujours
## au même volume), 3D positionné pour tout ce qui se passe dans le monde.
##
## Usage :
##   Sfx.play("hit_light", position)     — son positionné
##   Sfx.play("hit_tun", position, 0.0, 1.5)  — hauteur imposée (pas de variation)
##   Sfx.play_ui("heal")                 — son non positionné

@export var pool_size: int = 12
@export var master_volume_db: float = -8.0:   ## volume global de tous les sons (−10 dB ≈ perçu deux fois moins fort)
	set = _set_master_volume

## Variation aléatoire de hauteur, pour que dix coups d'affilée ne soient pas
## dix fois exactement le même échantillon — c'est ce qui fatigue l'oreille.
@export var pitch_variation: float = 0.12

## Empêche deux sons identiques de se superposer dans la même frame : sans ça
## un coup qui touche trois ennemis joue trois fois le même impact, ce qui
## sature au lieu de renforcer.
@export var dedup_window: float = 0.04

var sounds: Dictionary = {}

var _pool_3d: Array[AudioStreamPlayer3D] = []
var _pool_2d: Array[AudioStreamPlayer] = []
var _last_played: Dictionary = {}
var _loops: Array[Node] = []      ## boucles en cours, pour suivre le volume global
var _quitting: bool = false      ## fermeture en cours : plus aucun nouveau son


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS   # le hit stop ne coupe pas le son

	for i in pool_size:
		var p3 := AudioStreamPlayer3D.new()
		p3.unit_size = 30.0
		p3.max_distance = 0.0    # 0 = pas de limite
		add_child(p3)
		_pool_3d.append(p3)

		var p2 := AudioStreamPlayer.new()
		add_child(p2)
		_pool_2d.append(p2)

	_load_sounds()
	# La croix de la fenêtre passe par quit_game() (voir _notification)
	get_tree().auto_accept_quit = false


## Les sons vivent dans res://audio/sfx/. Le nom du fichier (sans extension)
## devient sa clé : hit_light.wav → Sfx.play("hit_light").
func _load_sounds() -> void:
	var dir := DirAccess.open("res://audio/sfx")
	if dir == null:
		push_warning("Sfx : dossier res://audio/sfx introuvable")
		return

	dir.list_dir_begin()
	var f := dir.get_next()
	while f != "":
		if not dir.current_is_dir():
			# .import apparaît dans les exports : on garde le nom de base
			var clean := f.trim_suffix(".import")
			if clean.get_extension() in ["wav", "ogg", "mp3"]:
				var key := clean.get_basename()
				var s: AudioStream = load("res://audio/sfx/" + clean)
				if s != null:
					sounds[key] = s
		f = dir.get_next()
	dir.list_dir_end()
	print("Sfx : ", sounds.size(), " sons chargés → ", sounds.keys())


## Son positionné dans le monde. pitch > 0 : hauteur imposée, sans la
## variation aléatoire (notes qui montent dans un combo, par exemple).
func play(key: String, pos: Vector3, volume_db: float = 0.0, pitch: float = 0.0) -> void:
	var stream: AudioStream = _take(key)
	if stream == null:
		return

	var p := _free_3d()
	if p == null:
		return

	p.stream = stream
	p.global_position = pos
	p.volume_db = master_volume_db + volume_db
	p.pitch_scale = pitch if pitch > 0.0 else 1.0 + randf_range(-pitch_variation, pitch_variation)
	p.play()


## Son non positionné : interface, retours du joueur.
func play_ui(key: String, volume_db: float = 0.0) -> void:
	var stream: AudioStream = _take(key)
	if stream == null:
		return

	var p := _free_2d()
	if p == null:
		return

	p.stream = stream
	p.volume_db = master_volume_db + volume_db
	p.pitch_scale = 1.0 + randf_range(-pitch_variation, pitch_variation)
	p.play()


## Récupère le flux et applique la dédup. Renvoie null s'il faut ignorer.
func _take(key: String) -> AudioStream:
	if _quitting or not sounds.has(key):
		return null

	var now: float = Time.get_ticks_msec() / 1000.0
	var last: float = _last_played.get(key, -999.0)
	if now - last < dedup_window:
		return null
	_last_played[key] = now

	return sounds[key]


## Recycle le plus ancien si tout est occupé : mieux vaut couper un son en
## cours que d'en perdre un nouveau, qui correspond à l'action présente.
func _free_3d() -> AudioStreamPlayer3D:
	for p in _pool_3d:
		if not p.playing:
			return p
	return _pool_3d[0] if _pool_3d.size() > 0 else null


func _free_2d() -> AudioStreamPlayer:
	for p in _pool_2d:
		if not p.playing:
			return p
	return _pool_2d[0] if _pool_2d.size() > 0 else null


## Boucle attachée à un nœud (charge du gantelet, bourdonnement, ambiance).
## Elle vit comme enfant de parent et disparaît avec lui : un frelon mort ne
## bourdonne plus, et un rechargement de scène ne laisse pas d'ambiance en
## double. positional = false pour un son d'interface ou d'ambiance.
## Renvoie le lecteur (à passer à stop_loop), ou null si le son n'existe pas.
func attach_loop(key: String, parent: Node, volume_db: float = 0.0, positional: bool = true) -> Node:
	if _quitting or parent == null or not sounds.has(key):
		return null

	var p: Node
	if positional and parent is Node3D:
		var p3 := AudioStreamPlayer3D.new()
		p3.unit_size = 30.0
		p3.max_distance = 0.0
		p3.stream = sounds[key]
		p3.volume_db = master_volume_db + volume_db
		p3.finished.connect(p3.play)   # relance : marche même si le fichier n'est pas importé en boucle
		p = p3
	else:
		var p2 := AudioStreamPlayer.new()
		p2.stream = sounds[key]
		p2.volume_db = master_volume_db + volume_db
		p2.finished.connect(p2.play)
		p = p2

	p.set_meta("base_db", volume_db)
	parent.add_child(p)
	p.call("play")
	_loops.append(p)
	return p


## p en Variant : la boucle a pu mourir avec son parent, et un nœud libéré
## refuse d'entrer dans un paramètre typé Node.
## Fermeture du jeu : on coupe tout ce qui joue encore. Sans ça, les lectures
## en cours (boucles des ennemis, sons du réservoir) restent tenues par le
## serveur audio quand leurs nœuds sont libérés, et Godot signale des fuites.
func _exit_tree() -> void:
	stop_all()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		quit_game()


## Quitter le jeu proprement : on coupe les sons, on laisse au serveur audio
## deux frames pour relâcher les lectures, puis on quitte. Un quit() direct
## pendant qu'un son joue laisse des lectures orphelines (fuites à la sortie).
## À appeler à la place de get_tree().quit().
func quit_game() -> void:
	if _quitting:
		return
	_quitting = true
	stop_all()
	await get_tree().process_frame
	await get_tree().process_frame
	get_tree().quit()


func stop_all() -> void:
	for p in _pool_3d:
		p.stop()
		p.stream = null
	for p in _pool_2d:
		p.stop()
		p.stream = null
	for n: Variant in _loops:
		if is_instance_valid(n):
			n.call("stop")
			n.set("stream", null)
	_loops.clear()


func stop_loop(p: Variant) -> void:
	if p != null and is_instance_valid(p):
		_loops.erase(p)
		p.queue_free()


func _set_master_volume(value: float) -> void:
	master_volume_db = value
	for i in range(_loops.size() - 1, -1, -1):
		var n: Variant = _loops[i]   # Variant : un nœud libéré ne passe pas dans une variable typée Node
		if not is_instance_valid(n):
			_loops.remove_at(i)
			continue
		n.set("volume_db", value + float(n.get_meta("base_db", 0.0)))

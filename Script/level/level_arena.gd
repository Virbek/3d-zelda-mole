extends Node3D
class_name LevelArena

## Le combat d'une zone d'un Level (ou les ennemis « libres », zone 0).
## Créée par le Level, placée au centre de la zone : son origine et
## room_size servent au boss, qui calcule ses ondes et ses chutes de
## rochers à partir de la pièce qui le contient.
##
## Le Level appelle start() quand le joueur entre ; l'arène fait arriver ses
## vagues (même annonce qu'en donjon : le sol tremble, l'ombre tombe) et
## émet cleared quand la dernière est vaincue.

signal cleared(arena: LevelArena)
signal boss_spawned(arena: LevelArena)

var zone_id: int = 0
var zone: LevelZone
var room_size := Vector2(20.0, 16.0)
var player: CharacterBody3D
var scenes: Dictionary = {}     ## type d'ennemi → PackedScene
## [{ "kind": String, "pos": Vector3 (monde), "wave": int }]
var spawns: Array[Dictionary] = []

var is_active: bool = false
var is_cleared: bool = false

const SpawnFxLib := preload("res://Script/fx/spawn_fx.gd")
const TELEGRAPH := 0.8
const EMERGE_TIME := 0.45
const EMERGE_DEPTH := 1.8
const FLY_IN_TIME := 0.55
const FLY_IN_HEIGHT := 7.0
const BOSS_DROP_TIME := 0.5
const BOSS_DROP_HEIGHT := 20.0
const BOSS_LAND_RADIUS := 2.6

var _enemies: Array[Node] = []
var _alive: int = 0
var _wave: int = 0
var _waves: int = 0
var _activation: int = 0


func wave_count() -> int:
	var n: int = 0
	for s in spawns:
		n = maxi(n, int(s["wave"]) + 1)
	return n


## Lance le combat. Renvoie le nombre d'ennemis annoncés.
func start() -> int:
	stop()
	is_active = true
	_activation += 1
	_wave = 0
	_waves = wave_count()
	_spawn_wave(0)
	if _alive == 0:
		_finish()
	return _alive


## Les survivants disparaissent (le combat pourra reprendre à la vague 1).
func stop() -> void:
	is_active = false
	_activation += 1
	for e in _enemies:
		if is_instance_valid(e):
			e.queue_free()
	_enemies.clear()
	_alive = 0


## Ennemis libres (zone 0) : un seul ennemi, qui arrive avec son annonce.
func spawn_one(kind: String, world_pos: Vector3) -> void:
	_spawn(kind, to_local(world_pos))


func _spawn_wave(index: int) -> void:
	_alive = 0
	# Paramètre non typé : un ennemi déjà libéré ne peut pas être converti en Node
	_enemies.assign(_enemies.filter(func(e: Variant) -> bool: return is_instance_valid(e)))
	for s in spawns:
		if int(s["wave"]) == index:
			_spawn(s["kind"], to_local(s["pos"]))


func _spawn(kind: String, local_pos: Vector3) -> void:
	var scene: PackedScene = scenes.get(kind)
	if scene == null:
		push_warning("Level : scène d'ennemi '%s' manquante" % kind)
		return
	_alive += 1
	var token: int = _activation
	var sky: bool = kind == "boss"
	var air: bool = kind == "shooter"
	var warn: float = TELEGRAPH * (1.5 if sky else 1.0)
	if sky:
		boss_spawned.emit(self)
		SpawnFxLib.falling_shadow(self, local_pos, warn + BOSS_DROP_TIME, 1.8)
	elif air:
		SpawnFxLib.falling_shadow(self, local_pos, warn + FLY_IN_TIME, 0.6)
	else:
		SpawnFxLib.ground_rumble(self, local_pos, warn, 0.8)
		Sfx.play("spawn", to_global(local_pos), -6.0)
	await get_tree().create_timer(warn, false).timeout
	if token != _activation or not is_active:
		return

	var e: Node3D = scene.instantiate()
	e.set("player_path", player.get_path())   # lu dans le _ready de l'ennemi
	add_child(e)
	var final: Vector3 = local_pos + Vector3.UP * 0.05
	_enemies.append(e)
	if e.has_signal("died"):
		e.connect(&"died", _on_enemy_died)
	e.process_mode = Node.PROCESS_MODE_DISABLED
	_face_player(e, final)
	var t := create_tween()
	if sky:
		e.position = final + Vector3.UP * BOSS_DROP_HEIGHT
		t.tween_property(e, "position", final, BOSS_DROP_TIME).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		t.tween_callback(_boss_impact.bind(local_pos))
	elif air:
		e.position = final + Vector3.UP * FLY_IN_HEIGHT
		t.tween_property(e, "position", final, FLY_IN_TIME).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	else:
		e.position = final + Vector3.DOWN * EMERGE_DEPTH
		SpawnFxLib.sand_burst(self, local_pos, 0.9)
		Sfx.play("hit_heavy", to_global(local_pos), -4.0)
		t.tween_property(e, "position", final, EMERGE_TIME).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	t.tween_callback(func() -> void:
		if is_instance_valid(e):
			_face_player(e, final)
			e.process_mode = Node.PROCESS_MODE_INHERIT
	)


func _face_player(e: Node3D, local_pos: Vector3) -> void:
	if player == null or not is_instance_valid(player):
		return
	var dir: Vector3 = player.global_position - to_global(local_pos)
	dir.y = 0.0
	if dir.length() < 0.01:
		return
	e.rotation.y = atan2(-dir.x, -dir.z)


func _boss_impact(local_pos: Vector3) -> void:
	if not is_active:
		return
	var world: Vector3 = to_global(local_pos)
	SpawnFxLib.sand_burst(self, local_pos, 2.2, 22, 1.8)
	SpawnFxLib.dust_ring(self, local_pos, 6.0)
	Sfx.play("boss_land", world, 4.0)
	var cam := get_viewport().get_camera_3d()
	if cam != null and cam.get_parent().has_method("shake"):
		cam.get_parent().shake(1.0)
	if player != null and player.has_method("take_damage"):
		var v: Vector3 = player.global_position - world
		v.y = 0.0
		if v.length() <= BOSS_LAND_RADIUS:
			player.take_damage(1, v.normalized() if v.length() > 0.01 else Vector3.BACK)


func _on_enemy_died() -> void:
	_alive -= 1
	if zone_id == 0:
		return   # ennemis libres : pas de vagues, l'arène reste ouverte
	if _alive > 0 or not is_active:
		return
	if _wave + 1 < _waves:
		_next_wave()
	else:
		_finish()


func _next_wave() -> void:
	var token: int = _activation
	var delay: float = zone.wave_delay if zone != null else 1.0
	await get_tree().create_timer(delay, false).timeout
	if token != _activation or not is_active:
		return
	_wave += 1
	_spawn_wave(_wave)
	if _alive == 0:
		# Vague vide : on passe directement à la suite
		_alive = 1
		_on_enemy_died()


func _finish() -> void:
	is_active = false
	is_cleared = true
	_enemies.clear()
	cleared.emit(self)

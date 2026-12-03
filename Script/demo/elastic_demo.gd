extends Node3D

## Démo du prototype « élastique » (voir ElasticHook), à part du jeu.
##
## Reprend TestingScene (taupe, caméra, HUD, lumière) sans son contenu, et
## pose à la place une arène ouverte qui envoie des groupes d'ennemis en
## boucle. La taupe y reçoit l'accroche élastique en plus de son combat
## habituel. Rien n'est modifié dans les autres scènes.

const BASE_SCENE := "res://TestingScene.tscn"
## Contenu de TestingScene qu'on ne garde pas
const DROPPED: PackedStringArray = ["Arena", "FirstRoom", "EnemyMelee", "checkpoint"]

## Chaque vague : x = chargeurs, y = tireurs, z = bombardiers. En boucle.
@export var waves: Array[Vector3i] = [
	Vector3i(4, 0, 0),
	Vector3i(3, 2, 0),
	Vector3i(5, 2, 1),
	Vector3i(6, 3, 1),
]
@export var player_health: int = 8      ## plus large qu'en jeu : on est là pour essayer
@export var room_size := Vector2(34.0, 34.0)


func _ready() -> void:
	var world: Node3D = (load(BASE_SCENE) as PackedScene).instantiate()
	for n: String in DROPPED:
		var child: Node = world.get_node_or_null(n)
		if child != null:
			world.remove_child(child)
			child.free()

	var player := world.get_node("Player") as CharacterBody3D
	player.set("max_health", player_health)
	var hook := ElasticHook.new()
	hook.name = "ElasticHook"
	player.add_child(hook)

	var arena := Node3D.new()
	arena.name = "Arena"
	arena.set_script(load("res://arena.gd"))
	arena.set("player_path", NodePath("../Player"))
	arena.set("charger_scene", load("res://prefab/Enemy/Enemy.tscn"))
	arena.set("shooter_scene", load("res://prefab/Enemy/EnemyShooter.tscn"))
	arena.set("bomber_scene", load("res://prefab/Enemy/EnemyBomber.tscn"))
	arena.set("waves", waves)
	arena.set("room_size", room_size)
	arena.set("pillar_count", 2)
	arena.set("spawn_boss", false)
	arena.set("spawn_min_from_player", 5.0)
	arena.set("wave_delay", 1.0)
	world.add_child(arena)

	add_child(world)
	# Dernière vague finie : on recommence
	arena.connect("arena_cleared", func() -> void: arena.call("reset_encounter"))

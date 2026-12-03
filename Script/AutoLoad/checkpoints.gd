extends Node

## Autoload. Mémorise le dernier checkpoint franchi et gère le fondu noir
## qui masque la relance de la scène — sans lui, on voit un instant le
## joueur à sa position de scène d'origine avant que tout ne se remette
## en place au checkpoint.

@export var fade_out_time: float = 0.35
@export var fade_in_time: float = 0.45
@export var hold_time: float = 0.15   ## reste noir un instant après le reload, le temps que tout s'installe

var position: Vector3 = Vector3.ZERO
var has_checkpoint: bool = false

## Progression de chaque donjon, conservée d'une mort à l'autre (la scène est
## rechargée, cet autoload non). Clé = scène + chemin du donjon ; valeur
## remplie et relue par Dungeon (salles nettoyées, clés, portes ouvertes...).
var dungeon_progress: Dictionary = {}

## Instantané pris à chaque activation d'un checkpoint : progression des
## donjons et inventaire. Une mort (ou « Recommencer au checkpoint ») remet
## tout dans cet état : ce qui a été fait depuis la dernière sauvegarde
## (salles nettoyées, clés, portes, coffres...) est annulé.
var _saved_progress: Dictionary = {}
var _saved_inventory: Dictionary = {}
var _has_save: bool = false
## Vrai pendant le fondu / rechargement : une 2e demande (mort pendant le
## fondu, « Recommencer » du menu pause) rechargerait la scène deux fois.
var _respawning: bool = false

var _overlay: ColorRect


func _ready() -> void:
	_build_overlay()


func _build_overlay() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 100   # au-dessus de tout le reste, HUD compris
	add_child(layer)

	_overlay = ColorRect.new()
	_overlay.color = Color(0.0, 0.0, 0.0, 0.0)
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_overlay)


## Pose le point de réapparition et sauvegarde la situation actuelle.
func set_checkpoint(pos: Vector3) -> void:
	position = pos
	has_checkpoint = true
	_saved_progress = dungeon_progress.duplicate(true)
	_saved_inventory = Inventory.snapshot()
	_has_save = true


## Nouvelle partie (menu principal) : plus de checkpoint, donjons et
## inventaire remis à zéro.
func new_game() -> void:
	position = Vector3.ZERO
	has_checkpoint = false
	dungeon_progress = {}
	Inventory.reset()
	# Sauvegarde « vide » : une mort avant le premier checkpoint remet la
	# partie à zéro au lieu de garder ce qui a été ramassé entre-temps.
	_saved_progress = {}
	_saved_inventory = Inventory.snapshot()
	_has_save = true
	_overlay.color.a = 0.0


## Remet progression et inventaire dans l'état de la dernière sauvegarde.
func _restore_save() -> void:
	if not _has_save:
		return
	dungeon_progress = _saved_progress.duplicate(true)
	Inventory.restore(_saved_inventory)


func respawn() -> void:
	if _respawning:
		return
	_respawning = true
	var fade_out := create_tween()
	fade_out.tween_property(_overlay, "color:a", 1.0, fade_out_time)
	await fade_out.finished

	_restore_save()
	get_tree().reload_current_scene()
	await get_tree().create_timer(hold_time).timeout

	var fade_in := create_tween()
	fade_in.tween_property(_overlay, "color:a", 0.0, fade_in_time)
	_respawning = false
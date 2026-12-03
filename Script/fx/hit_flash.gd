extends RefCounted
class_name HitFlash

## Éclair blanc d'impact : toute la carcasse passe au blanc pur pendant le
## gel d'impact, puis revient à sa couleur (le clignotement rouge habituel
## prend la suite). C'est l'image blanche qui rend le coup « net ».
##
## Fonctionne sur les matériaux du shader toon (paramètre hit_flash) : il
## ramasse ceux de la branche donnée à la création. Les matériaux ajoutés
## plus tard (modèle chargé après coup) demandent un nouveau collect().
##
## Usage : var flash := HitFlash.new(mesh) ; flash.play(self)

const TOON_SHADER_PATH := "res://Shader/toon.gdshader"
const PARAM := &"hit_flash"

var _mats: Array[ShaderMaterial] = []
var _tween: Tween = null


func _init(root: Node = null) -> void:
	if root != null:
		collect(root)


## Ramasse les matériaux toon de root et de tous ses descendants.
func collect(root: Node) -> void:
	_mats.clear()
	var nodes: Array[Node] = [root]
	nodes.append_array(root.find_children("*", "GeometryInstance3D", true, false))
	for n in nodes:
		var gi := n as GeometryInstance3D
		if gi == null:
			continue
		_add(gi.material_override)
		var mi := gi as MeshInstance3D
		if mi != null and mi.mesh != null:
			for s in mi.mesh.get_surface_count():
				_add(mi.get_surface_override_material(s))


func is_empty() -> bool:
	return _mats.is_empty()


## Blanc pur pendant `hold` secondes (temps de jeu : le gel d'impact le
## prolonge, c'est voulu), puis retour en `fade` secondes.
## owner : nœud qui porte le tween (l'ennemi touché).
func play(owner: Node, hold: float = 0.04, fade: float = 0.09) -> void:
	if _mats.is_empty() or owner == null or not owner.is_inside_tree():
		return
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_apply(1.0)
	_tween = owner.create_tween()
	_tween.tween_interval(hold)
	_tween.tween_method(_apply, 1.0, 0.0, fade)


## Coupe l'éclair tout de suite (mort, saisie...).
func stop() -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_apply(0.0)


func _apply(k: float) -> void:
	for m in _mats:
		m.set_shader_parameter(PARAM, k)


func _add(mat: Material) -> void:
	var sm := mat as ShaderMaterial
	if sm == null or sm in _mats:
		return
	if sm.shader != null and sm.shader.resource_path == TOON_SHADER_PATH:
		_mats.append(sm)

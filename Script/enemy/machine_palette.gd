extends RefCounted
class_name MachinePalette

## Rendu commun des machines ennemies (drone, digger, dozer) importées de
## Blender : art_src/blender/machines.py -> Asset/Model/Enemy/machines.glb.
## Chaque matériau Blender porte un nom logique (« rust », « steel »...) et
## reçoit ici son matériau toon. Les taches de saleté (grime, dust, oil)
## n'ont pas de contour : sinon chaque tache serait cerclée de noir.

const MODEL: PackedScene = preload("res://Asset/Model/Enemy/machines.glb")
const EYE := Color("#5fe1ff")   ## cyan : machine active (orange au télégraphe)

const COLORS: Dictionary = {
	"rust": Color("#a8622f"), "rust_dark": Color("#6e3a1e"),
	"steel": Color("#8a8d8f"), "steel_dark": Color("#4a4c4b"), "steel_light": Color("#c7c7cc"),
	"hazard": Color("#e0a23a"), "tread": Color("#2b2622"),
	"wood": Color("#9a6a38"), "wood_dark": Color("#5a3a1e"),
	"grime": Color("#4a3324"), "dust": Color("#c9a46a"), "oil": Color("#221c18"),
}
const NO_OUTLINE: Array[String] = ["grime", "dust", "oil"]


## Sort la machine `node_name` du .glb et l'habille. Remplit `tinted` avec
## [ShaderMaterial, Color] pour tint(). Retourne le matériau des yeux.
static func build(node_name: String, outline: float, tinted: Array) -> Array:
	var part: Node3D = ModelSkin.extract(MODEL, node_name)
	var eye: StandardMaterial3D = ToonBuilder.glow_material(EYE)
	for node: Node in part.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = node as MeshInstance3D
		if mi.mesh == null:
			continue
		for s in mi.mesh.get_surface_count():
			var src: Material = mi.mesh.surface_get_material(s)
			var mat_name: String = src.resource_name if src != null else ""
			if mat_name == "eye":
				mi.set_surface_override_material(s, eye)
				continue
			var color: Color = COLORS.get(mat_name, Color.MAGENTA)
			var w: float = 0.0 if NO_OUTLINE.has(mat_name) else outline
			var mat: Material = ToonBuilder.toon_material(color, w, true)
			mi.set_surface_override_material(s, mat)
			if mat is ShaderMaterial:
				tinted.append([mat, color])
	return [part, eye]


## Reporte la couleur d'alerte (télégraphe, coup, étourdissement) sur toute
## la carcasse, proportionnellement à son écart avec la couleur de repos.
static func tint(tinted: Array, current: Color, base: Color, strength: float) -> void:
	var diff: float = absf(current.r - base.r) + absf(current.g - base.g) + absf(current.b - base.b)
	var w: float = clampf(diff / 0.6, 0.0, 1.0) * strength
	for entry in tinted:
		var mat: ShaderMaterial = entry[0]
		var c: Color = entry[1]
		mat.set_shader_parameter("albedo_color", c.lerp(Color(current, 1.0), w))


static func eye_color(k: float) -> Color:
	return EYE.lerp(ToonBuilder.THREAT, clampf(k, 0.0, 1.0))

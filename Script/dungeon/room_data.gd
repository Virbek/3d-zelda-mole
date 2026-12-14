@tool
extends Resource
class_name RoomData

## Contenu d'une salle de donjon. La forme de la salle (taille, murs, portes)
## est décidée par le Dungeon et sa carte texte ; cette ressource ne décrit
## que ce qui se passe DEDANS. Une même RoomData peut servir à plusieurs
## salles : il suffit d'utiliser le même caractère dans la carte.
##
## Placement précis : `layout` et chaque vague de `waves` sont de petits
## dessins texte (une ligne = une rangée, un caractère = une case de 2 m).
## Une salle de 20 × 16 a donc 10 colonnes × 8 lignes. Le haut du dessin est
## le fond de la salle (nord), le bas est côté caméra. Le plus simple est de
## les dessiner à la souris dans le panneau « Donjon » de l'éditeur.
##
##   layout : P pilier   C coffre   k coffre de fin de combat
##            S borne de recharge (checkpoint)   R piédestal de relique
##            . vide
##   vagues : c chargeur   s tireur   b kamikaze   m corps à corps   B boss

enum KeySource {
	NONE,            ## pas de clé dans cette salle
	ON_CLEAR,        ## un coffre à clé apparaît sur la case « k » quand tous les ennemis sont morts
	CHEST,           ## un coffre contenant une clé est là dès l'arrivée
	CHEST_ON_CLEAR,  ## le coffre n'apparaît qu'une fois la salle vidée
}

@export_group("Vagues")
## Une vague par élément. La suivante arrive quand la précédente est morte.
## Laisse vide pour utiliser les nombres aléatoires du groupe « Ennemis ».
@export_multiline var waves: PackedStringArray = PackedStringArray()
@export var wave_delay: float = 1.0      ## pause entre deux vagues
## Renforts : la vague suivante arrive dès qu'il ne reste plus que ce nombre
## d'ennemis en vie (vérifié à chaque mort). 0 = seulement quand tout est mort.
@export var reinforce_at: int = 2

@export_group("Vagues auto")
## Vagues tirées au hasard à l'entrée, si aucune vague n'est dessinée.
## 0 = pas de vagues auto (les nombres du groupe « Ennemis » servent alors).
@export var auto_waves: int = 0
@export var auto_wave_size: int = 3       ## ennemis dans la première vague
@export var auto_wave_growth: int = 1     ## ennemis en plus à chaque vague
## Lettres tirées au sort pour chaque ennemi (c s b m, comme les vagues
## dessinées). Une lettre répétée sort plus souvent : « mmcs » = moitié
## de corps à corps.
@export var auto_mix: String = "mmcs"

@export_group("Ennemis (placement aléatoire)")
@export var chargers: int = 0
@export var shooters: int = 0
@export var bombers: int = 0
@export var melees: int = 0
@export var boss: bool = false
## Les ennemis reviennent à chaque nouvelle entrée, même si la salle a déjà été vidée.
@export var respawn_enemies: bool = false
@export var spawn_min_from_player: float = 5.0
## Salle de boss déjà gagnée : quand le joueur possède cet objet clé, le boss
## revient pour une revanche (une seule fois). Vide = jamais.
@export var boss_rematch_item: StringName = &"prism"

@export_group("Règles")
## Plus utilisé : toute salle avec des ennemis enferme désormais le joueur.
## Gardé pour ne pas casser les salles déjà enregistrées.
@export var lock_in: bool = false
## Quand et où le coffre de la salle apparaît (le nom date de l'époque où
## les coffres ne contenaient que des clés ; gardé pour les salles enregistrées).
@export var key_source: KeySource = KeySource.NONE
## Ce que contient le coffre. Vide = une petite clé.
@export var chest_item: ItemData
## Objet posé sur le piédestal (case « R »). Vide = le prisme.
@export var pedestal_item: ItemData

@export_group("Disposition")
## Piliers, coffre et clé placés case par case (voir en haut du fichier).
@export_multiline var layout: String = ""
## Piliers en couronne, utilisés seulement si layout ne contient aucun P.
@export var pillar_count: int = 0
@export var pillar_spread: float = 0.3   ## fraction de la salle, depuis le centre
@export var pillar_size: float = 1.2


## Nombre de vagues de la salle : dessinées, sinon auto. 0 = placement
## aléatoire du groupe « Ennemis » (une seule fournée).
func wave_total() -> int:
	if not waves.is_empty():
		return waves.size()
	return maxi(auto_waves, 0)


func enemy_count() -> int:
	return chargers + shooters + bombers + melees + (1 if boss else 0)


## Découpe un dessin texte en cases. Renvoie [{ "ch": String, "col": int,
## "row": int }] pour chaque caractère non vide, plus la taille de la grille.
static func parse_grid(text: String) -> Dictionary:
	var lines: PackedStringArray = text.strip_edges(false, true).split("\n")
	# On ignore les lignes vides du début (pratique dans l'inspecteur)
	while lines.size() > 0 and lines[0].strip_edges() == "":
		lines.remove_at(0)
	var cols: int = 0
	var cells: Array = []
	for r in lines.size():
		var line: String = lines[r].strip_edges(false, true)
		cols = maxi(cols, line.length())
		for c in line.length():
			var ch: String = line[c]
			if ch == "." or ch == " ":
				continue
			cells.append({"ch": ch, "col": c, "row": r})
	return {"cells": cells, "cols": cols, "rows": lines.size()}

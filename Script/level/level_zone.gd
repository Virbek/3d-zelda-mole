@tool
extends Resource
class_name LevelZone

## Une zone de combat d'un Level : un ensemble de cases peintes dans
## l'éditeur (LevelData.zone_cells). Quand le joueur y entre, les grilles
## qui la bordent se ferment et les ennemis posés dedans arrivent, vague
## par vague. Zone vidée = grilles rouvertes et coffres de récompense.

@export var title: String = "Zone"
## Teinte de la zone dans l'éditeur (invisible en jeu).
@export var color := Color(0.9, 0.3, 0.25)
## Pause entre deux vagues, en secondes.
@export var wave_delay: float = 1.0
## Les ennemis reviennent à chaque nouvelle entrée, même une fois la zone vidée.
@export var respawn: bool = false

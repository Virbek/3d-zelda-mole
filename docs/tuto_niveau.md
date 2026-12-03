# Tuto : peindre un niveau d'un seul tenant

Fini les salles de taille fixe : un **Level** est une seule grande carte, que
tu peins case par case **directement dans la vue 3D**. Les murs se posent tout
seuls autour du sol. Le joueur se promène librement, la caméra le suit.

Exemple complet : ouvre `LevelTest.tscn` et clique sur le nœud **Level**.

---

## 0. Activer le plugin (une seule fois)

Il est déjà activé dans le projet. Si l'onglet **Niveau** n'apparaît pas à
droite de l'éditeur : **Projet → Paramètres du projet → Plugins**, coche
« Éditeur de niveau ». Si tu viens de récupérer les fichiers, ferme et rouvre
le projet une fois.

---

## 1. Créer un niveau

Le plus simple : duplique `LevelTest.tscn`, puis donne-lui sa propre carte
(sinon tu modifies celle de l'exemple) : sur le nœud **Level**, dans
l'inspecteur, clic droit sur **Data** → **Rendre unique**, puis enregistre-la
sous `data/levels/mon_niveau.tres` (clic droit → Enregistrer sous).

Pour une scène vide :

1. Ajoute un **Node3D**, nomme-le `Level`, attache-lui `Script/level/level.gd`.
2. Inspecteur : **Player Path**, **Camera Rig Path**, et les **scènes d'ennemis**
   (`Enemy.tscn`, `EnemyShooter.tscn`, `EnemyBomber.tscn`, `EnemyMelee.tscn`,
   `Boss/1Boss.tscn`).
3. Sur le **Hud**, **Dungeon Path** → le nœud Level (compteur de clés).
4. Panneau **Niveau** → **Créer une carte vide**.

---

## 2. Peindre

Sélectionne le nœud **Level**, choisis un outil dans le panneau **Niveau**,
puis dans la vue 3D :

| Geste | Effet |
|---|---|
| **Clic gauche** (glisser) | peindre |
| **Clic droit** (glisser) | effacer avec le même outil |
| **Maj + glisser** | remplir un rectangle (clic droit : vider un rectangle) |
| **Échap** | lâcher l'outil (pour sélectionner autre chose, naviguer) |
| **Ctrl+Z** | annuler le dernier coup de pinceau |

Une case fait **2 m**. Le **Pinceau** (1×1 à 5×5) agit sur le terrain et
les zones ; les objets et ennemis se posent toujours case par case.

Astuce navigation : tant qu'un outil est actif, le clic droit efface au lieu de
la vue libre. Utilise le clic molette pour tourner la vue, ou **Échap** puis
clic droit.

### Terrain

- **Sol terre / sable / métal** : là où on marche (seule la couleur change).
- **Pilier, Caisse, Bidons** : obstacles posés sur du sol.
- **Gomme** : retire le sol (et ce qui est dessus) : la case redevient du vide.

**Les murs sont automatiques** : toute case vide qui touche du sol devient un
mur. Pour faire une salle, peins son sol ; pour un couloir, peins une bande de
2 cases de large (1 case passe, mais c'est étroit).

Vu de la caméra, un mur qui a du sol juste au-dessus (au nord) est dessiné en
**muret** pour ne pas cacher le joueur. Réglable dans le groupe **Murs** du
Level (`Ledge Reach`, `Ledge Height`).

### Objets

| Outil | Rôle |
|---|---|
| **Départ** | où commence le joueur (un seul) |
| **Coffre** | présent dès le début ; contient l'objet choisi dans **Contenu** (défaut : petite clé) |
| **Coffre de fin de combat** | apparaît quand la zone de combat où il est posé est vidée |
| **Borne (checkpoint)** | point de réapparition |
| **Piédestal** | relique (objet choisi dans **Contenu**, défaut : prisme) |
| **Porte à clé** | consomme une clé. Pose-la en travers d'un couloir |
| **Grille de combat** | se ferme pendant le combat de la zone qu'elle touche |

Portes et grilles : les cases voisines du même type forment **une seule porte**.
Dans un couloir de 2 cases, pose 2 cases de porte côte à côte. Le sens de la
porte est déduit tout seul (elle barre le passage là où il y a du sol des deux
côtés).

### Ennemis

Choisis un type, la **Vague** (1, 2, 3…), et clique. Dans la vue 3D, chaque
ennemi est une capsule colorée avec sa lettre et sa vague (`m1`, `s2`…).

- **Dans une zone de combat** : il n'apparaît que quand le combat démarre, avec
  sa vague.
- **Hors zone** : ennemi **libre**. Il apparaît quand le joueur passe à moins de
  16 m (`Roamer Spawn Radius`), sans fermer de grille.

---

## 3. Zones de combat (l'équivalent des anciennes salles de combat)

1. **+** à côté de la liste des zones : une zone est créée et l'outil
   **Peindre la zone** est pris.
2. Peins la zone (elle se teinte de sa couleur dans la vue 3D).
3. Pose des ennemis **dedans**, avec leurs vagues.
4. Pose des **grilles de combat** à chaque entrée, sur la case juste à
   l'extérieur ou juste à l'intérieur de la zone.
5. Optionnel : un **coffre de fin de combat** dans la zone (la clé, ou un objet).

En jeu : le joueur entre dans la zone (une fois sorti de l'embrasure des
grilles) → les grilles se ferment → vague 1 → … → dernière vague vaincue → les
grilles se rouvrent, ralenti de fin de combat, et les coffres de fin de combat
apparaissent.

Réglages de la zone sélectionnée : nom, couleur (éditeur seulement), pause
entre deux vagues, et **les ennemis reviennent à chaque visite**.

---

## 4. Le résumé en bas du panneau

Il compte la taille de la carte, les ennemis, les zones, les coffres à clé et
les portes à clé, et signale les oublis en orange :

- pas de case Départ ;
- plus de portes à clé que de coffres à clé ;
- une zone sans case, sans ennemi, ou **sans grille** (le joueur peut fuir).

Vérifie aussi qu'on peut atteindre chaque clé **sans** passer par la porte
qu'elle ouvre.

---

## Bon à savoir

- **Enregistrer** : Ctrl+S enregistre la scène et la carte (`.tres`).
- **Mort** : la scène est rechargée ; clés, portes ouvertes et zones vidées
  depuis la dernière borne sont conservées, comme dans le donjon.
- **Lampes** : posées automatiquement sur les grands murs qui donnent sur du
  sol, espacées de `Lamp Spacing` mètres. `Lamp Shadows` coupe leurs ombres si
  ça rame.
- **Caméra** : elle suit le joueur, bornée à la carte. Plus besoin de régler les
  `Bounds` par salle.
- `Show Markers` (groupe Éditeur) masque les repères (ennemis, zones) pour voir
  le niveau tel qu'il sera en jeu.
- L'ancien système en salles (`Dungeon`, panneau **Donjon**) marche toujours.
- Pour jouer `LevelTest.tscn` depuis le menu principal : dans
  `Script/ui/main_menu.gd`, remplace `GAME_SCENE` par `"res://LevelTest.tscn"`.

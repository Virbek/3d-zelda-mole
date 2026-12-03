@tool
extends ScrollContainer

## Palette de l'éditeur de niveau : outils, taille du pinceau, zones de
## combat, contenu des coffres, et un résumé de la carte avec ses oublis
## (pas de départ, plus de portes que de clés...).

signal tool_changed

const ITEMS_DIR := "res://data/items/"

## [libellé, couche, valeur, couleur]
const TERRAIN_TOOLS := [
	["Sol terre", "tile", LevelData.Tile.DIRT, Color("#b58a5a")],
	["Sol sable", "tile", LevelData.Tile.SAND, Color("#d9c08f")],
	["Sol métal", "tile", LevelData.Tile.METAL, Color("#9a9a95")],
	["Pilier", "tile", LevelData.Tile.PILLAR, Color("#b0532a")],
	["Caisse", "tile", LevelData.Tile.CRATE, Color("#8a4a28")],
	["Bidons", "tile", LevelData.Tile.BARREL, Color("#c46a2c")],
	["Gomme (vide = mur)", "tile", LevelData.Tile.NONE, Color(1.0, 0.3, 0.25)],
]
const OBJECT_TOOLS := [
	["Départ", "thing", "start", Color(0.3, 1.0, 0.45)],
	["Coffre", "thing", "chest", Color(0.85, 0.55, 0.25)],
	["Coffre de fin de combat", "thing", "reward", Color(1.0, 0.82, 0.2)],
	["Borne (checkpoint)", "thing", "post", Color(0.25, 0.84, 0.88)],
	["Piédestal", "thing", "pedestal", Color(0.85, 0.75, 1.0)],
	["Porte à clé", "thing", "door", Color(0.95, 0.3, 0.15)],
	["Grille de combat", "thing", "gate", Color(0.75, 0.75, 0.8)],
]
const ENEMY_TOOLS := [
	["Corps à corps", "thing", "melee", Color(0.85, 0.35, 0.3)],
	["Chargeur", "thing", "charger", Color(0.62, 0.62, 0.68)],
	["Tireur", "thing", "shooter", Color(0.9, 0.85, 0.3)],
	["Kamikaze", "thing", "bomber", Color(1.0, 0.55, 0.15)],
	["Boss", "thing", "boss", Color(0.4, 0.45, 1.0)],
]

var undo_redo: EditorUndoRedoManager
var level: Level = null

## Outil courant : [libellé, couche, valeur, couleur], vide = aucun.
var tool: Array = []
var brush: int = 1

var _group := ButtonGroup.new()
var _buttons: Array[Button] = []
var _body: VBoxContainer
var _no_level: Label
var _create_btn: Button
var _brush_opt: OptionButton
var _wave: SpinBox
var _item_opt: OptionButton
var _item_paths: Array[String] = []
var _zone_opt: OptionButton
var _zone_name: LineEdit
var _zone_color: ColorPickerButton
var _zone_delay: SpinBox
var _zone_respawn: CheckBox
var _zone_box: VBoxContainer
var _info: RichTextLabel
var _updating: bool = false


func _ready() -> void:
	custom_minimum_size = Vector2(240, 0)
	horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var root := VBoxContainer.new()
	root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(root)

	_no_level = Label.new()
	_no_level.text = "Sélectionne un nœud Level dans la scène pour peindre la carte."
	_no_level.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	root.add_child(_no_level)
	_create_btn = Button.new()
	_create_btn.text = "Créer une carte vide"
	_create_btn.pressed.connect(_create_data)
	root.add_child(_create_btn)

	_body = VBoxContainer.new()
	root.add_child(_body)

	var help := Label.new()
	help.text = "Clic gauche : peindre · Clic droit : effacer\nMaj + glisser : rectangle · Échap : lâcher l'outil"
	help.add_theme_color_override("font_color", Color(0.7, 0.7, 0.7))
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body.add_child(help)

	var none := _tool_button(["Sélection (aucun outil)", "", null, Color.WHITE])
	_body.add_child(none)
	none.button_pressed = true

	var brush_row := HBoxContainer.new()
	var bl := Label.new()
	bl.text = "Pinceau"
	brush_row.add_child(bl)
	_brush_opt = OptionButton.new()
	for n in [1, 2, 3, 5]:
		_brush_opt.add_item("%d × %d" % [n, n], n)
	_brush_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_brush_opt.item_selected.connect(func(i: int) -> void: brush = _brush_opt.get_item_id(i))
	brush_row.add_child(_brush_opt)
	_body.add_child(brush_row)

	_section("Terrain", TERRAIN_TOOLS)
	_section("Objets", OBJECT_TOOLS)
	var item_row := HBoxContainer.new()
	var il := Label.new()
	il.text = "Contenu"
	il.tooltip_text = "Objet des coffres et piédestaux que tu poses ensuite."
	item_row.add_child(il)
	_item_opt = OptionButton.new()
	_item_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	item_row.add_child(_item_opt)
	_body.add_child(item_row)

	_section("Ennemis", ENEMY_TOOLS)
	var wave_row := HBoxContainer.new()
	var wl := Label.new()
	wl.text = "Vague"
	wl.tooltip_text = "Dans une zone de combat, la vague 2 arrive quand la vague 1 est vaincue."
	wave_row.add_child(wl)
	_wave = SpinBox.new()
	_wave.min_value = 1
	_wave.max_value = 9
	_wave.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wave_row.add_child(_wave)
	_body.add_child(wave_row)

	_build_zone_section()

	_body.add_child(HSeparator.new())
	_info = RichTextLabel.new()
	_info.bbcode_enabled = true
	_info.fit_content = true
	_info.scroll_active = false
	_info.custom_minimum_size = Vector2(0, 60)
	_body.add_child(_info)

	_scan_items()
	set_level(level)


func _section(title: String, tools: Array) -> void:
	var l := Label.new()
	l.text = title
	l.add_theme_font_size_override("font_size", 15)
	_body.add_child(HSeparator.new())
	_body.add_child(l)
	var grid := GridContainer.new()
	grid.columns = 2
	for t in tools:
		var b := _tool_button(t)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(b)
	_body.add_child(grid)


func _tool_button(t: Array) -> Button:
	var b := Button.new()
	b.text = t[0]
	b.toggle_mode = true
	b.button_group = _group
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.clip_text = true
	b.tooltip_text = t[0]
	if t[1] != "":
		var sw := Image.create(12, 12, false, Image.FORMAT_RGBA8)
		sw.fill(t[3])
		b.icon = ImageTexture.create_from_image(sw)
	b.toggled.connect(func(on: bool) -> void:
		if on:
			tool = [] if t[1] == "" else t
			tool_changed.emit()
	)
	_buttons.append(b)
	return b


func _build_zone_section() -> void:
	_body.add_child(HSeparator.new())
	var l := Label.new()
	l.text = "Zones de combat"
	l.add_theme_font_size_override("font_size", 15)
	_body.add_child(l)
	var hint := Label.new()
	hint.text = "Peins une zone, mets-y des ennemis et des grilles à ses entrées : elle se ferme quand le joueur y entre."
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_color_override("font_color", Color(0.7, 0.7, 0.7))
	_body.add_child(hint)

	var row := HBoxContainer.new()
	_zone_opt = OptionButton.new()
	_zone_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_zone_opt.item_selected.connect(func(_i: int) -> void: _refresh_zone_fields())
	row.add_child(_zone_opt)
	var add := Button.new()
	add.text = "+"
	add.tooltip_text = "Nouvelle zone"
	add.pressed.connect(_add_zone)
	row.add_child(add)
	var del := Button.new()
	del.text = "−"
	del.tooltip_text = "Supprimer la zone (ses cases n'ont plus de zone)"
	del.pressed.connect(_remove_zone)
	row.add_child(del)
	_body.add_child(row)

	var grid := GridContainer.new()
	grid.columns = 2
	var zp := _tool_button(["Peindre la zone", "zone", 1, Color(0.95, 0.35, 0.3)])
	zp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_child(zp)
	var ze := _tool_button(["Effacer les zones", "zone", 0, Color(0.5, 0.5, 0.5)])
	ze.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_child(ze)
	_body.add_child(grid)

	_zone_box = VBoxContainer.new()
	_body.add_child(_zone_box)
	_zone_name = LineEdit.new()
	_zone_name.placeholder_text = "Nom de la zone"
	_zone_name.text_submitted.connect(func(s: String) -> void: _set_zone_prop("title", s))
	_zone_name.focus_exited.connect(func() -> void: _set_zone_prop("title", _zone_name.text))
	_zone_box.add_child(_zone_name)
	var r2 := HBoxContainer.new()
	_zone_color = ColorPickerButton.new()
	_zone_color.custom_minimum_size = Vector2(40, 0)
	_zone_color.popup_closed.connect(func() -> void: _set_zone_prop("color", _zone_color.color))
	r2.add_child(_zone_color)
	var dl := Label.new()
	dl.text = "Pause entre vagues"
	r2.add_child(dl)
	_zone_delay = SpinBox.new()
	_zone_delay.min_value = 0.0
	_zone_delay.max_value = 10.0
	_zone_delay.step = 0.1
	_zone_delay.suffix = "s"
	_zone_delay.value_changed.connect(func(v: float) -> void: _set_zone_prop("wave_delay", v))
	r2.add_child(_zone_delay)
	_zone_box.add_child(r2)
	_zone_respawn = CheckBox.new()
	_zone_respawn.text = "Les ennemis reviennent à chaque visite"
	_zone_respawn.toggled.connect(func(on: bool) -> void: _set_zone_prop("respawn", on))
	_zone_box.add_child(_zone_respawn)


# ================================================================ ÉTAT

func set_level(l: Level) -> void:
	if level != null and is_instance_valid(level) and level.data != null and level.data.content_changed.is_connected(refresh_info):
		level.data.content_changed.disconnect(refresh_info)
	level = l
	if _body == null:
		return
	var ok: bool = level != null and level.data != null
	_no_level.visible = not ok
	_no_level.text = "Sélectionne un nœud Level dans la scène pour peindre la carte." if level == null else "Ce Level n'a pas encore de carte."
	_create_btn.visible = level != null and level.data == null
	_body.visible = ok
	if ok:
		level.data.content_changed.connect(refresh_info)
		_refresh_zones()
		refresh_info()


func clear_tool() -> void:
	_buttons[0].button_pressed = true


func tool_allows_rect() -> bool:
	return not tool.is_empty() and tool[1] != "thing"


func tool_color() -> Color:
	return tool[3] if not tool.is_empty() else Color.WHITE


func tool_label() -> String:
	return tool[0] if not tool.is_empty() else ""


## Cases couvertes par le pinceau centré sur c (les objets : une seule case).
func brush_cells(c: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var n: int = 1 if (tool.is_empty() or tool[1] == "thing") else brush
	@warning_ignore("integer_division")
	var o: int = (n - 1) / 2
	for y in n:
		for x in n:
			out.append(c + Vector2i(x - o, y - o))
	return out


## Applique l'outil courant sur une case (erase : clic droit).
func apply(data: LevelData, c: Vector2i, erase: bool) -> void:
	if tool.is_empty():
		return
	match tool[1]:
		"tile":
			if erase or int(tool[2]) == LevelData.Tile.NONE:
				data.set_tile(c, LevelData.Tile.NONE)
			else:
				data.set_tile(c, int(tool[2]))
		"thing":
			if erase:
				data.clear_thing(c)
			else:
				data.set_thing(c, tool[2], int(_wave.value) - 1, _selected_item())
		"zone":
			if erase or int(tool[2]) == 0:
				data.set_zone(c, 0)
			else:
				var z: int = _current_zone()
				if z == 0:
					z = data.add_zone()   # première zone créée à la volée
					_refresh_zones.call_deferred()
				data.set_zone(c, z)


func _selected_item() -> ItemData:
	var i: int = _item_opt.selected
	if i <= 0 or i - 1 >= _item_paths.size():
		return null
	return load(_item_paths[i - 1]) as ItemData


func _scan_items() -> void:
	_item_opt.clear()
	_item_paths.clear()
	_item_opt.add_item("Petite clé (défaut)")
	var dir := DirAccess.open(ITEMS_DIR)
	if dir == null:
		return
	for f in dir.get_files():
		if not f.ends_with(".tres"):
			continue
		var item := load(ITEMS_DIR + f) as ItemData
		if item == null:
			continue
		_item_paths.append(ITEMS_DIR + f)
		_item_opt.add_item(item.display_name)


# ================================================================ ZONES

func _current_zone() -> int:
	if _zone_opt.item_count == 0 or _zone_opt.selected < 0:
		return 0
	return _zone_opt.get_item_id(_zone_opt.selected)


func _refresh_zones() -> void:
	if level == null or level.data == null:
		return
	var keep: int = _current_zone()
	_zone_opt.clear()
	for i in level.data.zones.size():
		var z: LevelZone = level.data.zones[i]
		_zone_opt.add_item("%d. %s" % [i + 1, z.title], i + 1)
	if _zone_opt.item_count > 0:
		_zone_opt.select(clampi((keep if keep > 0 else _zone_opt.item_count) - 1, 0, _zone_opt.item_count - 1))
	_refresh_zone_fields()


func _refresh_zone_fields() -> void:
	var z: LevelZone = level.data.zone(_current_zone()) if level != null and level.data != null else null
	_zone_box.visible = z != null
	if z == null:
		return
	_updating = true
	_zone_name.text = z.title
	_zone_color.color = z.color
	_zone_delay.value = z.wave_delay
	_zone_respawn.button_pressed = z.respawn
	_updating = false


func _set_zone_prop(prop: String, value: Variant) -> void:
	if _updating or level == null or level.data == null:
		return
	var z: LevelZone = level.data.zone(_current_zone())
	if z == null or z.get(prop) == value:
		return
	undo_redo.create_action("Niveau : zone (%s)" % prop, UndoRedo.MERGE_ENDS, level)
	undo_redo.add_do_property(z, prop, value)
	undo_redo.add_undo_property(z, prop, z.get(prop))
	undo_redo.add_do_method(level.data, &"notify")
	undo_redo.add_undo_method(level.data, &"notify")
	undo_redo.add_do_method(self, &"_refresh_zones")
	undo_redo.add_undo_method(self, &"_refresh_zones")
	undo_redo.commit_action()


func _add_zone() -> void:
	_state_action("Niveau : nouvelle zone", func() -> void: level.data.add_zone())
	_zone_opt.select(_zone_opt.item_count - 1)
	_refresh_zone_fields()
	# On enchaîne directement sur la peinture de la zone
	for b in _buttons:
		if b.text == "Peindre la zone":
			b.button_pressed = true


func _remove_zone() -> void:
	var z: int = _current_zone()
	if z == 0:
		return
	_state_action("Niveau : supprimer la zone", func() -> void: level.data.remove_zone(z))


## Action annulable qui modifie toute la carte : on garde l'avant / l'après.
func _state_action(title: String, change: Callable) -> void:
	if level == null or level.data == null:
		return
	var before: Dictionary = level.data.get_state()
	change.call()
	var after: Dictionary = level.data.get_state()
	undo_redo.create_action(title, UndoRedo.MERGE_DISABLE, level)
	undo_redo.add_do_method(level.data, &"set_state", after)
	undo_redo.add_undo_method(level.data, &"set_state", before)
	undo_redo.add_do_method(self, &"_refresh_zones")
	undo_redo.add_undo_method(self, &"_refresh_zones")
	undo_redo.commit_action()


func _create_data() -> void:
	if level == null:
		return
	var d := LevelData.new()
	# Petite salle de départ pour ne pas partir d'un écran noir
	for y in range(-3, 3):
		for x in range(-4, 4):
			d.tiles[Vector2i(x, y)] = LevelData.Tile.DIRT
	d.things[Vector2i(0, 1)] = "start"
	undo_redo.create_action("Niveau : créer une carte", UndoRedo.MERGE_DISABLE, level)
	undo_redo.add_do_property(level, &"data", d)
	undo_redo.add_undo_property(level, &"data", null)
	undo_redo.add_do_method(self, &"set_level", level)
	undo_redo.add_undo_method(self, &"set_level", level)
	undo_redo.commit_action()


# ================================================================ RÉSUMÉ

## Compte ce qui est posé et signale les oublis.
func refresh_info() -> void:
	if _info == null or level == null or level.data == null:
		return
	var d: LevelData = level.data
	var counts: Dictionary = {}
	var key_chests: int = 0
	for c: Vector2i in d.things:
		var k: String = d.things[c]
		counts[k] = int(counts.get(k, 0)) + 1
		if k in ["chest", "reward"]:
			var item: ItemData = d.items.get(c)
			if item == null or item.id == &"key":
				key_chests += 1
	var enemies: int = 0
	var roamers: int = 0
	for c: Vector2i in d.things:
		if d.is_enemy(d.things[c]):
			enemies += 1
			if d.zone_of(c) == 0:
				roamers += 1
	var r: Rect2i = d.used_rect()
	var lines: PackedStringArray = []
	lines.append("[b]Carte[/b] %d × %d cases (%d m × %d m)" % [r.size.x, r.size.y, int(r.size.x * d.cell_size), int(r.size.y * d.cell_size)])
	lines.append("%d ennemis (%d libres), %d zones" % [enemies, roamers, d.zones.size()])
	lines.append("%d coffres à clé, %d portes à clé" % [key_chests, _door_count(d, "door")])

	var warn: PackedStringArray = []
	if not counts.has("start"):
		warn.append("Pas de case Départ : le joueur démarre sur la première case trouvée.")
	if _door_count(d, "door") > key_chests:
		warn.append("Plus de portes à clé que de coffres à clé.")
	for i in d.zones.size():
		var z: int = i + 1
		var has_cells: bool = d.zone_cells.values().has(z)
		if not has_cells:
			warn.append("%s : aucune case peinte." % d.zones[i].title)
		elif d.wave_count(z) == 0:
			warn.append("%s : pas d'ennemi dedans." % d.zones[i].title)
		elif not _zone_has_gate(d, z):
			warn.append("%s : pas de grille, le joueur peut s'enfuir." % d.zones[i].title)
	for w in warn:
		lines.append("[color=#f0b040]⚠ %s[/color]" % w)
	_info.text = "\n".join(lines)


## Nombre de portes (cases voisines du même type = une seule porte).
func _door_count(d: LevelData, kind: String) -> int:
	var seen: Dictionary = {}
	var n: int = 0
	for c: Vector2i in d.things:
		if d.things[c] != kind or seen.has(c):
			continue
		n += 1
		var stack: Array[Vector2i] = [c]
		while not stack.is_empty():
			var p: Vector2i = stack.pop_back()
			if seen.has(p) or d.things.get(p, "") != kind:
				continue
			seen[p] = true
			for o: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				stack.append(p + o)
	return n


func _zone_has_gate(d: LevelData, z: int) -> bool:
	for c: Vector2i in d.things:
		if d.things[c] != "gate":
			continue
		for o: Vector2i in [Vector2i.ZERO, Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			if d.zone_of(c + o) == z:
				return true
	return false

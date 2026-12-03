@tool
extends EditorPlugin

## Peinture d'un Level directement dans la vue 3D. La palette (outils,
## zones, taille du pinceau) est un panneau à droite de l'éditeur ; elle
## s'active quand un nœud Level est sélectionné.
##
##   clic gauche (glisser)          peindre avec l'outil choisi
##   clic droit (glisser)           effacer avec l'outil choisi
##   Maj + glisser                  remplir / effacer un rectangle
##   Échap                          lâcher l'outil (retour à la sélection)

const PaletteScript := preload("res://addons/level_editor/palette.gd")

var _palette: Control
var _level: Level = null

var _painting: bool = false
var _erasing: bool = false
var _rect_mode: bool = false
var _rect_start := Vector2i.ZERO
var _last_cell := Vector2i.ZERO
var _hover := Vector2i.ZERO
var _has_hover: bool = false
var _before: Dictionary = {}


func _enter_tree() -> void:
	_palette = PaletteScript.new()
	_palette.name = "Niveau"
	_palette.undo_redo = get_undo_redo()
	_palette.tool_changed.connect(_on_tool_changed)
	add_control_to_dock(DOCK_SLOT_RIGHT_UL, _palette)


func _exit_tree() -> void:
	if _palette != null:
		remove_control_from_docks(_palette)
		_palette.queue_free()
		_palette = null


func _handles(object: Object) -> bool:
	return object is Level


func _edit(object: Object) -> void:
	if _level != null and is_instance_valid(_level):
		_level.hide_cursor()
	_level = object as Level
	_painting = false
	if _palette != null:
		_palette.set_level(_level)


func _make_visible(visible: bool) -> void:
	if not visible:
		if _level != null and is_instance_valid(_level):
			_level.hide_cursor()
		_painting = false
	elif _palette != null:
		# Met la palette au premier plan dans son groupe d'onglets
		var tabs := _palette.get_parent() as TabContainer
		if tabs != null:
			tabs.current_tab = _palette.get_index()


## La carte est enregistrée avec la scène si elle y est intégrée. Si c'est
## un fichier .tres à part, on l'enregistre aussi à chaque Ctrl+S.
func _save_external_data() -> void:
	if _level == null or not is_instance_valid(_level) or _level.data == null:
		return
	var path: String = _level.data.resource_path
	if path != "" and not path.contains("::"):
		ResourceSaver.save(_level.data, path)


func _on_tool_changed() -> void:
	if _level != null and is_instance_valid(_level) and _palette.tool.is_empty():
		_level.hide_cursor()


# ================================================================ SOURIS DANS LA VUE 3D

func _forward_3d_gui_input(camera: Camera3D, event: InputEvent) -> int:
	if _level == null or not is_instance_valid(_level) or _level.data == null:
		return AFTER_GUI_INPUT_PASS
	if _palette.tool.is_empty():
		return AFTER_GUI_INPUT_PASS

	if event is InputEventKey:
		var k := event as InputEventKey
		if k.pressed and k.keycode == KEY_ESCAPE:
			_palette.clear_tool()
			_level.hide_cursor()
			return AFTER_GUI_INPUT_STOP
		return AFTER_GUI_INPUT_PASS

	if event is InputEventMouseMotion:
		var hit: Variant = _pick(camera, (event as InputEventMouseMotion).position)
		if hit == null:
			_has_hover = false
			_level.hide_cursor()
			return AFTER_GUI_INPUT_PASS
		_hover = hit
		_has_hover = true
		if _painting and not _rect_mode:
			_stroke_to(_hover)
		_update_cursor()
		return AFTER_GUI_INPUT_STOP if _painting else AFTER_GUI_INPUT_PASS

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index != MOUSE_BUTTON_LEFT and mb.button_index != MOUSE_BUTTON_RIGHT:
			return AFTER_GUI_INPUT_PASS
		if mb.pressed:
			var hit: Variant = _pick(camera, mb.position)
			if hit == null:
				return AFTER_GUI_INPUT_PASS
			_hover = hit
			_has_hover = true
			_painting = true
			_erasing = mb.button_index == MOUSE_BUTTON_RIGHT
			_rect_mode = mb.shift_pressed and _palette.tool_allows_rect()
			_rect_start = _hover
			_last_cell = _hover
			_before = _level.data.get_state()
			if not _rect_mode:
				_apply_at(_hover)
				_level.data.notify()
			_update_cursor()
			return AFTER_GUI_INPUT_STOP
		elif _painting:
			if _rect_mode:
				var r := _rect(_rect_start, _hover)
				for y in range(r.position.y, r.end.y):
					for x in range(r.position.x, r.end.x):
						_palette.apply(_level.data, Vector2i(x, y), _erasing)
				_level.data.notify()
			_painting = false
			_rect_mode = false
			_commit()
			_update_cursor()
			return AFTER_GUI_INPUT_STOP
	return AFTER_GUI_INPUT_PASS


## Case visée par la souris, sur le plan du sol du Level (null si le rayon
## ne touche pas ce plan).
func _pick(camera: Camera3D, pos: Vector2) -> Variant:
	var from: Vector3 = camera.project_ray_origin(pos)
	var dir: Vector3 = camera.project_ray_normal(pos)
	var plane := Plane(Vector3.UP, _level.global_position.y)
	var hit: Variant = plane.intersects_ray(from, dir)
	if hit == null:
		return null
	return _level.data.world_to_cell(_level.to_local(hit))


func _stroke_to(cell: Vector2i) -> void:
	# Interpolation : un glissé rapide ne saute aucune case
	var d: Vector2i = cell - _last_cell
	var steps: int = maxi(absi(d.x), absi(d.y))
	for i in range(1, steps + 1):
		var t: float = float(i) / float(steps)
		var c := Vector2i(roundi(lerpf(_last_cell.x, cell.x, t)), roundi(lerpf(_last_cell.y, cell.y, t)))
		_apply_at(c)
	_last_cell = cell
	if steps > 0:
		_level.data.notify()


func _apply_at(center: Vector2i) -> void:
	for c in _palette.brush_cells(center):
		_palette.apply(_level.data, c, _erasing)


func _rect(a: Vector2i, b: Vector2i) -> Rect2i:
	var mn := Vector2i(mini(a.x, b.x), mini(a.y, b.y))
	var mx := Vector2i(maxi(a.x, b.x), maxi(a.y, b.y))
	return Rect2i(mn, mx - mn + Vector2i.ONE)


func _update_cursor() -> void:
	if not _has_hover:
		_level.hide_cursor()
		return
	var cells: Array[Vector2i] = []
	if _painting and _rect_mode:
		var r := _rect(_rect_start, _hover)
		for y in range(r.position.y, r.end.y):
			for x in range(r.position.x, r.end.x):
				cells.append(Vector2i(x, y))
	else:
		cells = _palette.brush_cells(_hover)
	var col: Color = Color(1.0, 0.3, 0.25) if (_painting and _erasing) else _palette.tool_color()
	_level.show_cursor(cells, col)


## Un coup de pinceau = une action à annuler (Ctrl+Z).
func _commit() -> void:
	var after: Dictionary = _level.data.get_state()
	if after.hash() == _before.hash():
		return
	var ur := get_undo_redo()
	ur.create_action("Niveau : %s" % _palette.tool_label(), UndoRedo.MERGE_DISABLE, _level)
	ur.add_do_method(_level.data, &"set_state", after)
	ur.add_undo_method(_level.data, &"set_state", _before)
	ur.commit_action(false)
	_palette.refresh_info()

extends CanvasLayer
class_name PoseEditor

## Éditeur d'animations de la taupe, EN JEU, sur la vraie taupe.
## Disponible seulement quand le jeu est lancé depuis l'éditeur Godot.
##
##   F2              ouvrir / fermer (le jeu est figé pendant l'édition)
##   clic + glisser  déplacer un poing (rond jaune = poing de la pose choisie)
##   molette         monter / descendre ce poing
##   Ctrl+S          enregistrer le geste affiché
##
## On choisit d'abord le GESTE (coups, slam, charge, saisie, toupies...).
## Une pose = un instant du geste où l'on dit où sont les poings et comment
## se tient le corps. Entre deux poses, le jeu fait la transition (le menu
## « Transition » dit comment : douce, départ sec, prise d'élan...).
## Ce qui est édité est joué tout de suite par la taupe ; « Enregistrer »
## l'écrit dans data/animations/<geste>.tres, que le jeu charge au lancement.
## Un geste sans fichier garde son mouvement calculé.

const TOGGLE_KEY := KEY_F2
const PATH_SAMPLES := 64
const PICK_RADIUS_PX := 26.0
const COLOR_RIGHT := Color(1.0, 1.0, 1.0)
const COLOR_LEFT := Color(0.75, 0.6, 1.0)
const COLOR_SELECTED := Color(1.0, 0.85, 0.2)
const COLOR_SAME_POSE := Color(1.0, 0.55, 0.15)
const COLOR_PATH := Color(0.35, 0.9, 1.0)
const COLOR_PATH_LEFT := Color(0.7, 0.5, 1.0)
const COLOR_HIT := Color(1.0, 0.35, 0.2)

## Nom affiché et aide de chaque geste (voir Rig.SLOTS)
const SLOT_INFO := {
	&"punch": ["Coups 1 et 2 (poing)",
		"Écrit pour le poing droit (coup 1) ; le coup 2 le joue en miroir avec le gauche."],
	&"slam": ["Coup 3 (frappe des deux mains)",
		"Sert aussi pour l'abeille fracassée. « Impact au sol » : l'instant où ça frappe."],
	&"charge": ["Poing chargé : armement",
		"En boucle : un tour de poing. Il tourne de plus en plus vite avec la charge."],
	&"punch_release": ["Poing chargé : lancer",
		"Le poing droit file seul vers la cible : ici, le corps et la main gauche."],
	&"grab": ["Saisie du bousier",
		"Les bras vont chercher le bousier puis le ramènent contre le torse."],
	&"spin": ["Toupie",
		"Un tour, en boucle, vu depuis le corps qui tourne (il tourne tout seul)."],
	&"whirl": ["Toupie avec le bousier",
		"Un tour, en boucle, vu depuis le corps qui tourne. Le bousier suit les mains."],
}

var _player: CharacterBody3D
var _rig: Node3D
var _combat: Node

var _open: bool = false
var _slot: StringName = &"punch"
var _anim: PoseAnimation = null          ## geste en cours d'édition (joué en direct)
var _work: Dictionary = {}               ## geste → copie de travail
var _backup: Dictionary = {}             ## geste → animation du rig à l'ouverture (ou null)
var _dirty_slots: Dictionary = {}        ## gestes modifiés depuis le dernier enregistrement
var _sel: int = 0
var _hand: float = 1.0                   ## poing édité : 1 = droit, -1 = gauche
var _mirror: float = 1.0                 ## coups : 1 = coup 1, -1 = coup 2 (miroir)
var _t: float = 0.0
var _playing: bool = false
var _slow: bool = false
var _dragging: bool = false
var _refreshing: bool = false
var _saved_process_mode: ProcessMode = PROCESS_MODE_INHERIT

# Rendu 3D
var _path_mesh: ImmediateMesh
var _path_node: MeshInstance3D
var _markers: Array[MeshInstance3D] = []
var _marker_keys: Array[Vector2i] = []   ## marqueur → (pose, main : 1 droite / 0 gauche)

# Interface
var _panel: PanelContainer
var _slot_menu: OptionButton
var _slot_help: Label
var _file_label: Label
var _time_slider: HSlider
var _time_label: Label
var _play_button: Button
var _slow_button: Button
var _mirror_button: Button
var _hand_button: Button
var _use_right: CheckBox
var _use_left: CheckBox
var _key_title: Label
var _hand_title: Label
var _status: Label
var _fields: Dictionary = {}              ## nom → SpinBox
var _hit_row: Control
var _hit_label: Label
var _ease_menu: OptionButton


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 60
	_player = get_parent() as CharacterBody3D
	visible = false


func _input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	if key.keycode == TOGGLE_KEY:
		if _open:
			close()
		else:
			open()
		get_viewport().set_input_as_handled()
	elif _open and key.keycode == KEY_ESCAPE:
		close()
		get_viewport().set_input_as_handled()
	elif _open and key.keycode == KEY_S and key.ctrl_pressed:
		_save()
		get_viewport().set_input_as_handled()


# ---------------------------------------------------------------- OUVERTURE

func open() -> void:
	if _open or _player == null or get_tree().paused:
		return
	if _player.has_method("is_dead") and _player.is_dead():
		return
	_rig = _player.get("rig")
	_combat = _player.get("combat")
	if _rig == null or _combat == null:
		push_warning("PoseEditor : rig ou combat introuvable")
		return
	if _combat.get("is_attacking") or _combat.get("is_spinning") or _combat.get("is_punching"):
		return   # on attend la fin du geste en cours

	_work.clear()
	_backup.clear()
	_dirty_slots.clear()
	for slot: StringName in _rig.call("get_slots"):
		_backup[slot] = _rig.call("get_animation", slot)
	_rig.set("preview_mode", true)

	# Le reste du jeu est figé ; seule la taupe continue de vivre
	get_tree().paused = true
	_saved_process_mode = _player.process_mode
	_player.process_mode = Node.PROCESS_MODE_ALWAYS
	_player.set("controls_enabled", false)
	_player.velocity = Vector3.ZERO

	if _panel == null:
		_build_ui()
		_build_3d()
	_open = true
	visible = true
	_path_node.visible = true
	_switch_slot(_slot)
	_set_status("Glisse le rond jaune à la souris. Molette : hauteur.")


func close() -> void:
	if not _open:
		return
	_open = false
	visible = false
	_path_node.visible = false
	for m in _markers:
		m.visible = false
	# Gestes ouverts mais pas modifiés : on rend au rig ce qu'il avait (un
	# geste sans fichier reprend son mouvement calculé). Les gestes modifiés
	# restent joués en jeu, même non enregistrés : on peut les essayer tout
	# de suite. Ils seront perdus au prochain lancement.
	for slot: StringName in _work:
		if not _dirty_slots.has(slot):
			_rig.call("set_animation", slot, _backup.get(slot))
	_rig.set("preview_mode", false)
	_rig.call("end_preview")
	_player.process_mode = _saved_process_mode
	_player.set("controls_enabled", true)
	get_tree().paused = false


## Affiche un autre geste. Sa copie de travail part de son animation
## enregistrée, ou de son mouvement calculé traduit en poses.
func _switch_slot(slot: StringName) -> void:
	_slot = slot
	if not _work.has(slot):
		var src: PoseAnimation = _backup.get(slot)
		_work[slot] = src.duplicate(true) if src != null else _rig.call("default_animation", slot)
	_anim = _work[slot]
	_rig.call("set_animation", slot, _anim)
	_playing = false
	_mirror = 1.0
	_hand = 1.0 if _anim.use_right or slot == &"punch" else -1.0
	_select(0)


func _is_loop() -> bool:
	return _anim.loop


func _is_punch() -> bool:
	return _slot == &"punch"


## Poings éditables pour ce geste : les coups n'en ont qu'un (le gauche est
## son miroir), le lancer du poing chargé laisse le droit au jeu.
func _hand_allowed(side: float) -> bool:
	if _is_punch():
		return side > 0.0
	if _slot == &"punch_release":
		return side < 0.0
	return true


func _hand_shown(side: float) -> bool:
	return _hand_allowed(side) and (_is_punch() or _anim.animates(side))


# ---------------------------------------------------------------- BOUCLE

func _process(delta: float) -> void:
	if not _open:
		return
	if _playing:
		var dur: float = _duration() * (4.0 if _slow else 1.0)
		_t = fmod(_t + delta / maxf(dur, 0.05), 1.0)
		_refreshing = true
		_time_slider.value = _t
		_refreshing = false
	_time_label.text = ("Position dans le tour : %d %%" if _is_loop() else "Instant du geste : %d %%") % roundi(_t * 100.0)
	# La taupe joue le geste à l'instant _t, exactement comme en jeu
	_rig.call("preview_pose", _slot, _t, _mirror)
	_draw()


## Durée du geste en jeu (un tour pour les boucles), pour la lecture.
func _duration() -> float:
	match _slot:
		&"punch":
			return float(_combat.call("combo_duration", 1))
		&"slam":
			return float(_combat.get("finisher_duration"))
		&"charge":
			return TAU / lerpf(float(_rig.get("charge_spin_min")), float(_rig.get("charge_spin_max")), 0.5)
		&"punch_release":
			return float(_combat.get("punch_out_time")) + float(_combat.get("punch_hold_time")) \
				+ float(_combat.get("punch_back_time"))
		&"grab":
			return float(_combat.get("whirl_grab_time"))
		&"spin":
			return TAU / float(_rig.get("spin_rate"))
		&"whirl":
			return TAU / float(_rig.get("whirl_rate"))
	return 0.5


## Repère des poses à l'instant t (le corps tourne pendant les toupies).
func _frame(t: float) -> Transform3D:
	return _rig.call("pose_frame", _slot, t, _mirror)


func _to_world(local: Vector3, t: float) -> Vector3:
	return _frame(t) * Vector3(local.x * _mirror, local.y, local.z)


func _to_local(world: Vector3, t: float) -> Vector3:
	var l: Vector3 = _frame(t).affine_inverse() * world
	l.x *= _mirror
	return l


func _is_hit(t: float) -> bool:
	if _is_punch():
		return t >= _anim.hit_from
	if _slot == &"slam":
		return t <= _anim.hit_from and t >= _anim.hit_from - 0.15
	return false


func _draw() -> void:
	_path_mesh.clear_surfaces()
	for side: float in [1.0, -1.0]:
		if not _hand_shown(side):
			continue
		_path_mesh.surface_begin(Mesh.PRIMITIVE_LINE_STRIP)
		for i in PATH_SAMPLES + 1:
			var t: float = float(i) / PATH_SAMPLES
			if _is_loop() and i == PATH_SAMPLES:
				t = 0.0   # referme la boucle
			var c: Color = COLOR_PATH if side > 0.0 else COLOR_PATH_LEFT
			_path_mesh.surface_set_color(COLOR_HIT if _is_hit(t) else c)
			_path_mesh.surface_add_vertex(_to_world(_anim.sample_hand(t, side), t))
		_path_mesh.surface_end()

	_marker_keys.clear()
	for i in _anim.key_count():
		for side: float in [1.0, -1.0]:
			if _hand_shown(side):
				_marker_keys.append(Vector2i(i, 1 if side > 0.0 else 0))
	while _markers.size() < _marker_keys.size():
		_markers.append(_make_marker())
	for m in _markers.size():
		var mk: MeshInstance3D = _markers[m]
		mk.visible = m < _marker_keys.size()
		if not mk.visible:
			continue
		var key: Vector2i = _marker_keys[m]
		var side: float = 1.0 if key.y == 1 else -1.0
		var t: float = _anim.times[key.x]
		mk.global_position = _to_world(_anim.hand_track(side)[key.x], t)
		var col: Color = COLOR_RIGHT if side > 0.0 else COLOR_LEFT
		var scale_k: float = 1.0
		if key.x == _sel:
			col = COLOR_SELECTED if side == _hand else COLOR_SAME_POSE
			scale_k = 1.6 if side == _hand else 1.25
		mk.scale = Vector3.ONE * scale_k
		(mk.material_override as StandardMaterial3D).albedo_color = col


# ---------------------------------------------------------------- SOURIS

func _unhandled_input(event: InputEvent) -> void:
	if not _open:
		return
	var cam: Camera3D = get_viewport().get_camera_3d()
	if cam == null:
		return

	var mb := event as InputEventMouseButton
	if mb != null:
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				var hit: int = _pick(cam, mb.position)
				if hit >= 0:
					var key: Vector2i = _marker_keys[hit]
					_hand = 1.0 if key.y == 1 else -1.0
					_select(key.x)
					_dragging = true
					_playing = false
			else:
				_dragging = false
			get_viewport().set_input_as_handled()
		elif mb.pressed and (mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN):
			if _hand_shown(_hand):
				var h: Vector3 = _anim.hand_track(_hand)[_sel]
				h.y += 0.03 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else -0.03
				_anim.set_hand(_sel, _hand, h)
				_changed()
			get_viewport().set_input_as_handled()
		return

	var mm := event as InputEventMouseMotion
	if mm != null and _dragging:
		# Le poing glisse sur un plan horizontal, à sa hauteur actuelle
		var t: float = _anim.times[_sel]
		var cur: Vector3 = _anim.hand_track(_hand)[_sel]
		var world: Vector3 = _to_world(cur, t)
		var plane := Plane(Vector3.UP, world.y)
		var p: Variant = plane.intersects_ray(cam.project_ray_origin(mm.position), cam.project_ray_normal(mm.position))
		if p != null:
			var l: Vector3 = _to_local(p, t)
			_anim.set_hand(_sel, _hand, Vector3(l.x, cur.y, l.z))
			_changed()
		get_viewport().set_input_as_handled()


## Marqueur sous la souris (à l'écran), ou -1.
func _pick(cam: Camera3D, mouse: Vector2) -> int:
	var best: int = -1
	var best_d: float = PICK_RADIUS_PX
	for m in _marker_keys.size():
		var w: Vector3 = _markers[m].global_position
		if cam.is_position_behind(w):
			continue
		var d: float = cam.unproject_position(w).distance_to(mouse)
		if d < best_d:
			best_d = d
			best = m
	return best


# ---------------------------------------------------------------- ACTIONS

func _select(i: int) -> void:
	_sel = clampi(i, 0, _anim.key_count() - 1)
	_t = _anim.times[_sel]
	_refresh_ui()


func _changed() -> void:
	_dirty_slots[_slot] = true
	_refresh_ui()


func _add_key() -> void:
	_select(_anim.add_key_here(_t))
	_changed()
	_set_status("Pose ajoutée à %d %%." % roundi(_t * 100.0))


func _remove_key() -> void:
	if _anim.key_count() <= 2:
		_set_status("Il faut au moins deux poses.")
		return
	_anim.remove_key(_sel)
	_select(mini(_sel, _anim.key_count() - 1))
	_changed()


func _save() -> void:
	var err: Error = _anim.save_slot(_slot)
	if err == OK:
		_dirty_slots.erase(_slot)
		_backup[_slot] = _anim
		_set_status("Enregistré dans %s" % PoseAnimation.path_for(_slot))
	else:
		_set_status("Échec de l'enregistrement (erreur %d)" % err)
	_refresh_ui()


## Repart du mouvement calculé (non enregistré tant qu'on n'enregistre pas).
func _reset_to_default() -> void:
	_work[_slot] = _rig.call("default_animation", _slot)
	_anim = _work[_slot]
	_rig.call("set_animation", _slot, _anim)
	_select(0)
	_changed()
	_set_status("Reparti du mouvement de base (pas encore enregistré).")


func _revert() -> void:
	var src: PoseAnimation = _backup.get(_slot)
	_work[_slot] = src.duplicate(true) if src != null else _rig.call("default_animation", _slot)
	_anim = _work[_slot]
	_rig.call("set_animation", _slot, _anim)
	_dirty_slots.erase(_slot)
	_select(0)
	_set_status("Modifications annulées.")


## Supprime le fichier du geste : le jeu reprend son mouvement calculé.
func _delete_file() -> void:
	var path: String = PoseAnimation.path_for(_slot)
	if not FileAccess.file_exists(path):
		_set_status("Ce geste n'a pas de fichier : il utilise déjà le mouvement calculé.")
		return
	var err: Error = DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	if err != OK:
		_set_status("Impossible de supprimer %s (erreur %d)" % [path, err])
		return
	_backup[_slot] = null
	_work.erase(_slot)
	_dirty_slots.erase(_slot)
	_switch_slot(_slot)
	_set_status("Fichier supprimé : en jeu, ce geste reprend son mouvement calculé.")


func _set_status(text: String) -> void:
	if _status != null:
		_status.text = text


# ---------------------------------------------------------------- INTERFACE

func _refresh_ui() -> void:
	if _panel == null or _anim == null:
		return
	_refreshing = true
	var info: Array = SLOT_INFO.get(_slot, [String(_slot), ""])
	_slot_menu.selected = (_rig.call("get_slots") as Array).find(_slot)
	_slot_help.text = info[1]
	var has_file: bool = FileAccess.file_exists(PoseAnimation.path_for(_slot))
	_file_label.text = ("Fichier : %s" % PoseAnimation.path_for(_slot).get_file()) if has_file \
		else "Pas encore de fichier : en jeu, mouvement calculé."
	_time_slider.value = _t
	_key_title.text = "Pose %d / %d%s" % [_sel + 1, _anim.key_count(), "   (non enregistré)" if _dirty_slots.has(_slot) else ""]

	_mirror_button.visible = _is_punch()
	_mirror_button.text = "Montrer : coup %d" % (1 if _mirror > 0.0 else 2)
	_use_right.visible = not _is_punch() and _hand_allowed(1.0)
	_use_left.visible = not _is_punch()
	_use_left.disabled = not _hand_allowed(-1.0)
	_use_right.button_pressed = _anim.use_right
	_use_left.button_pressed = _anim.use_left
	_hand_button.visible = _hand_allowed(1.0) and _hand_allowed(-1.0)
	_hand_button.text = "Poing édité : %s" % ("droit" if _hand > 0.0 else "gauche")

	var shown: bool = _hand_shown(_hand)
	_hand_title.text = ("Poing %s (m, depuis le buste)" % ("droit" if _hand > 0.0 else "gauche")) if shown \
		else "Poing %s : non animé (coche-le plus haut)" % ("droit" if _hand > 0.0 else "gauche")
	var h: Vector3 = _anim.hand_track(_hand)[_sel]
	var sh: Vector3 = _anim.shifts[_sel]
	for id: String in ["hand_side", "hand_up", "hand_fwd"]:
		(_fields[id] as SpinBox).editable = shown
	_fields["time"].value = _anim.times[_sel] * 100.0
	_fields["hand_side"].value = h.x
	_fields["hand_up"].value = h.y
	_fields["hand_fwd"].value = -h.z
	_fields["yaw"].value = _anim.yaws[_sel]
	_fields["lean"].value = _anim.leans[_sel]
	_fields["roll"].value = _anim.rolls[_sel]
	_fields["shift_side"].value = sh.x
	_fields["shift_up"].value = sh.y
	_fields["shift_fwd"].value = -sh.z
	_fields["hit_from"].value = _anim.hit_from * 100.0
	_hit_row.visible = _is_punch() or _slot == &"slam"
	_hit_label.text = "Le poing frappe à partir de (%)" if _is_punch() else "Impact au sol à (%)"
	_ease_menu.selected = _anim.eases[_sel]
	_play_button.text = "Pause" if _playing else "Lecture"
	_slow_button.text = "Ralenti ×4 : %s" % ("oui" if _slow else "non")
	_refreshing = false


func _on_field(value: float, field: String) -> void:
	if _refreshing:
		return
	var h: Vector3 = _anim.hand_track(_hand)[_sel]
	var sh: Vector3 = _anim.shifts[_sel]
	match field:
		"time":
			_sel = _anim.set_key_time(_sel, value / 100.0)
			_t = _anim.times[_sel]
		"hand_side":
			h.x = value
		"hand_up":
			h.y = value
		"hand_fwd":
			h.z = -value
		"yaw":
			_anim.yaws[_sel] = value
		"lean":
			_anim.leans[_sel] = value
		"roll":
			_anim.rolls[_sel] = value
		"shift_side":
			sh.x = value
		"shift_up":
			sh.y = value
		"shift_fwd":
			sh.z = -value
		"hit_from":
			_anim.hit_from = value / 100.0
	_anim.set_hand(_sel, _hand, h)
	_anim.shifts[_sel] = sh
	_changed()


func _build_ui() -> void:
	_panel = PanelContainer.new()
	_panel.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	_panel.custom_minimum_size = Vector2(340, 0)
	_panel.offset_left = -340
	add_child(_panel)
	var margin := MarginContainer.new()
	for side: String in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 10)
	_panel.add_child(margin)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	margin.add_child(scroll)
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 6)
	scroll.add_child(box)

	var title := Label.new()
	title.text = "Éditeur d'animations"
	title.add_theme_font_size_override("font_size", 18)
	box.add_child(title)
	var help := Label.new()
	help.text = "Clic + glisser : déplacer un poing (blanc = droit, violet = gauche)\nMolette : hauteur du poing\nF2 / Échap : fermer   ·   Ctrl+S : enregistrer\nTrait rouge : le moment où ça frappe"
	help.add_theme_font_size_override("font_size", 12)
	help.modulate = Color(1, 1, 1, 0.75)
	box.add_child(help)

	# --- Geste
	box.add_child(HSeparator.new())
	_section(box, "Geste")
	_slot_menu = OptionButton.new()
	_slot_menu.focus_mode = Control.FOCUS_NONE
	for slot: StringName in _rig.call("get_slots"):
		_slot_menu.add_item((SLOT_INFO.get(slot, [String(slot)]) as Array)[0])
	_slot_menu.item_selected.connect(func(idx: int) -> void:
		if not _refreshing:
			_switch_slot((_rig.call("get_slots") as Array)[idx]))
	box.add_child(_slot_menu)
	_slot_help = _small_label(box)
	_file_label = _small_label(box)
	_file_label.modulate = COLOR_PATH

	# --- Temps
	box.add_child(HSeparator.new())
	_time_label = Label.new()
	box.add_child(_time_label)
	_time_slider = HSlider.new()
	_time_slider.min_value = 0.0
	_time_slider.max_value = 1.0
	_time_slider.step = 0.005
	_time_slider.focus_mode = Control.FOCUS_NONE
	_time_slider.value_changed.connect(func(v: float) -> void:
		if not _refreshing:
			_playing = false
			_t = v
			_refresh_ui())
	box.add_child(_time_slider)
	var row := _row(box)
	_play_button = _button(row, "Lecture", func() -> void:
		_playing = not _playing
		_refresh_ui())
	_slow_button = _button(row, "Ralenti", func() -> void:
		_slow = not _slow
		_refresh_ui())
	row = _row(box)
	_button(row, "◀ Pose", func() -> void: _select(_sel - 1))
	_button(row, "Pose ▶", func() -> void: _select(_sel + 1))
	row = _row(box)
	_button(row, "Ajouter une pose ici", _add_key)
	_button(row, "Supprimer", _remove_key)

	# --- Poings
	box.add_child(HSeparator.new())
	_mirror_button = _button(box, "Montrer : coup 1", func() -> void:
		_mirror = -_mirror
		_refresh_ui())
	row = _row(box)
	_use_right = _check(row, "Poing droit animé", func(on: bool) -> void:
		_anim.use_right = on
		if on:
			_hand = 1.0
		_changed())
	_use_left = _check(row, "Poing gauche animé", func(on: bool) -> void:
		_anim.use_left = on
		if on:
			_hand = -1.0
		_changed())
	_hand_button = _button(box, "Poing édité : droit", func() -> void:
		_hand = -_hand
		_refresh_ui())

	# --- Pose choisie
	box.add_child(HSeparator.new())
	_key_title = Label.new()
	_key_title.add_theme_font_size_override("font_size", 16)
	box.add_child(_key_title)
	_field(box, "time", "Instant (%)", 0.0, 100.0, 0.5)
	_hand_title = Label.new()
	_hand_title.modulate = COLOR_PATH
	box.add_child(_hand_title)
	_field(box, "hand_side", "Vers la droite (coups : vers le côté du poing)", -1.8, 1.8, 0.01)
	_field(box, "hand_up", "Hauteur", -1.2, 1.8, 0.01)
	_field(box, "hand_fwd", "Vers l'avant (négatif = derrière)", -1.8, 3.0, 0.01)
	_section(box, "Corps")
	_field(box, "yaw", "Rotation (°, + = épaule droite / du poing devant)", -180.0, 180.0, 1.0)
	_field(box, "lean", "Inclinaison (°, + = en avant)", -60.0, 60.0, 1.0)
	_field(box, "roll", "Bascule sur le côté (°, + = vers la droite)", -60.0, 60.0, 1.0)
	_field(box, "shift_side", "Décalage vers la droite (m)", -0.8, 0.8, 0.01)
	_field(box, "shift_up", "Décalage en hauteur (m, - = accroupi)", -0.6, 0.6, 0.01)
	_field(box, "shift_fwd", "Décalage vers l'avant (m)", -0.8, 0.8, 0.01)
	var ease_label := Label.new()
	ease_label.text = "Transition vers la pose suivante"
	box.add_child(ease_label)
	_ease_menu = OptionButton.new()
	_ease_menu.focus_mode = Control.FOCUS_NONE
	for n: String in PoseAnimation.EASE_NAMES:
		_ease_menu.add_item(n)
	_ease_menu.item_selected.connect(func(idx: int) -> void:
		if not _refreshing:
			_anim.eases[_sel] = idx
			_changed())
	box.add_child(_ease_menu)

	# --- Geste entier
	box.add_child(HSeparator.new())
	_hit_row = _field(box, "hit_from", "Le poing frappe à partir de (%)", 0.0, 100.0, 1.0)
	_hit_label = _hit_row.get_child(0) as Label
	row = _row(box)
	_button(row, "Enregistrer", _save)
	_button(row, "Annuler les modifs", _revert)
	_button(box, "Repartir du mouvement de base", _reset_to_default)
	_button(box, "Supprimer le fichier (mouvement calculé)", _delete_file)
	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.modulate = COLOR_SELECTED
	box.add_child(_status)


func _row(parent: Control) -> HBoxContainer:
	var r := HBoxContainer.new()
	parent.add_child(r)
	return r


func _section(parent: Control, text: String) -> void:
	var l := Label.new()
	l.text = text
	l.modulate = COLOR_PATH
	parent.add_child(l)


func _small_label(parent: Control) -> Label:
	var l := Label.new()
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", 12)
	parent.add_child(l)
	return l


func _button(parent: Control, text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE   # Espace / Entrée restent au jeu
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


func _check(parent: Control, text: String, cb: Callable) -> CheckBox:
	var c := CheckBox.new()
	c.text = text
	c.focus_mode = Control.FOCUS_NONE
	c.add_theme_font_size_override("font_size", 12)
	c.toggled.connect(func(on: bool) -> void:
		if not _refreshing:
			cb.call(on))
	parent.add_child(c)
	return c


func _field(parent: Control, id: String, text: String, lo: float, hi: float, step: float) -> HBoxContainer:
	var r := HBoxContainer.new()
	parent.add_child(r)
	var l := Label.new()
	l.text = text
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", 12)
	r.add_child(l)
	var sb := SpinBox.new()
	sb.min_value = lo
	sb.max_value = hi
	sb.step = step
	sb.custom_minimum_size.x = 90
	sb.value_changed.connect(_on_field.bind(id))
	r.add_child(sb)
	_fields[id] = sb
	return r


func _build_3d() -> void:
	_path_mesh = ImmediateMesh.new()
	_path_node = MeshInstance3D.new()
	_path_node.mesh = _path_mesh
	_path_node.top_level = true
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	m.no_depth_test = true
	m.render_priority = 20
	_path_node.material_override = m
	_path_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_player.add_child(_path_node)


func _make_marker() -> MeshInstance3D:
	var mk := MeshInstance3D.new()
	var s := SphereMesh.new()
	s.radius = 0.07
	s.height = 0.14
	s.radial_segments = 12
	s.rings = 6
	mk.mesh = s
	mk.top_level = true
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.no_depth_test = true
	m.render_priority = 21
	mk.material_override = m
	mk.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_player.add_child(mk)
	return mk

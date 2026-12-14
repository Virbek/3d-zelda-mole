class_name WaveBanner
extends CanvasLayer

## Bandeau bref en haut de l'écran pendant les combats en vagues :
## « Vague 2/3 », puis « Salle nettoyée ». Créé par script par le Dungeon.
## Il apparaît en glissant, reste un instant, puis s'efface ; un nouveau
## texte remplace aussitôt le précédent.

const FONT_PATH := "res://Font/SairaStencilOne.ttf"
const HOLD_TIME: float = 1.1
const FADE_TIME: float = 0.25
const SLIDE: float = 24.0

var _label: Label
var _tween: Tween


func _ready() -> void:
	layer = 40
	# Le bandeau continue de s'animer pendant le ralenti de fin de combat
	process_mode = Node.PROCESS_MODE_ALWAYS
	_label = Label.new()
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_label.offset_top = 90.0
	_label.add_theme_font_size_override("font_size", 56)
	_label.add_theme_color_override("font_color", Color("#f0c27a"))
	_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_label.add_theme_constant_override("outline_size", 14)
	var font: Font = load(FONT_PATH) as Font
	if font != null:
		_label.add_theme_font_override("font", font)
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.modulate.a = 0.0
	add_child(_label)


func show_text(text: String, color: Color = Color("#f0c27a")) -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_label.text = text
	_label.add_theme_color_override("font_color", color)
	_label.modulate.a = 0.0
	_label.offset_top = 90.0 - SLIDE
	# Temps réel : le ralenti de fin de combat ne doit pas figer le bandeau
	_tween = create_tween().set_ignore_time_scale(true).set_parallel(true)
	_tween.tween_property(_label, "modulate:a", 1.0, FADE_TIME)
	_tween.tween_property(_label, "offset_top", 90.0, FADE_TIME).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_tween.chain().tween_interval(HOLD_TIME)
	_tween.chain().tween_property(_label, "modulate:a", 0.0, FADE_TIME)

extends CanvasLayer

## Autoload: cortina negra reutilizable para muertes, checkpoints y cambios de nivel.

signal faded_out
signal faded_in

const DEFAULT_DURATION := 0.5

var _overlay: ColorRect
var _busy := false
var _auto_fade_in := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 100

	_overlay = ColorRect.new()
	_overlay.name = "FadeOverlay"
	_overlay.color = Color(0, 0, 0, 0)
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_overlay)

	# Fade in automático al empezar cualquier escena que no venga de transition().
	get_tree().scene_changed.connect(_on_scene_changed)


func _on_scene_changed() -> void:
	# Si viene de transition(), esa misma transición ya hará el fade in.
	if _busy:
		return
	_auto_fade_in = true
	_overlay.color.a = 1.0
	await get_tree().process_frame
	await fade_in()
	_auto_fade_in = false


func fade_out(duration: float = DEFAULT_DURATION) -> void:
	var tween := create_tween()
	tween.tween_property(_overlay, "color:a", 1.0, duration).set_ease(Tween.EASE_IN_OUT)
	await tween.finished
	faded_out.emit()


func fade_in(duration: float = DEFAULT_DURATION) -> void:
	var tween := create_tween()
	tween.tween_property(_overlay, "color:a", 0.0, duration).set_ease(Tween.EASE_IN_OUT)
	await tween.finished
	faded_in.emit()


## Fade out, cambia de escena y fade in. Úsalo para terminar un nivel.
func change_scene(path: String, duration: float = DEFAULT_DURATION) -> void:
	var action := func() -> void:
		get_tree().change_scene_to_file(path)
	transition(action, duration)


## Hace fade out, ejecuta la acción (recargar/scene change) y hace fade in
## cuando la nueva escena ya está en pantalla.
func transition(action: Callable, duration: float = DEFAULT_DURATION) -> void:
	if _busy:
		return
	_busy = true

	# Si la escena acaba de cargar y está en el fade in automático, esperamos
	# a que termine para no solapar dos tweens sobre el mismo overlay.
	while _auto_fade_in:
		await get_tree().process_frame

	await fade_out(duration)
	action.call()

	# change_scene_to_file / reload_current_scene se aplican al final del frame.
	await get_tree().process_frame
	await get_tree().process_frame

	# La escena recién cargada vuelve con sus materiales originales: reaplicamos el ocultado.
	GlobalScript.hide_esconder_gancho_feo()

	await fade_in(duration)
	_busy = false

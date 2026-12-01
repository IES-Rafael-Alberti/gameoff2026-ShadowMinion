extends CanvasLayer

## Autoload: cortina negra reutilizable para muertes, checkpoints y cambios de nivel.

signal faded_out
signal faded_in

const DEFAULT_DURATION := 0.5
const LOADING_FADE_DURATION := 0.35
const LOADING_TIMEOUT := 10.0
const LOADING_TEXTURE_PATH := "res://Diseño2D/Loading Screen/LOADING SCREEN 1.png"
const LOADING_TEXTURE_PATHS := {
	"res://lvl_1.tscn": "res://Diseño2D/Loading Screen/LOADING SCREEN 1.png",
	"uid://kmn35hkh80hj": "res://Diseño2D/Loading Screen/LOADING SCREEN 1.png",
	"res://lvl_2.tscn": "res://Diseño2D/Loading Screen/LVL 2 INTRO.png",
	"uid://l4caiv0fjr1j": "res://Diseño2D/Loading Screen/LVL 2 INTRO.png",
	"res://lvl_3_2.tscn": "res://Diseño2D/Loading Screen/LVL 3 INTRO.png",
	"res://lvl_5.tscn": "res://Dise\u00f1o2D/Loading Screen/LVL 5 V2.png",
	"uid://bapu7f1t0iejb": "res://Dise\u00f1o2D/Loading Screen/LVL 5 V2.png",
	"uid://buat41qevfxej": "res://Diseño2D/Loading Screen/LVL 3 INTRO.png",
}

var _overlay: ColorRect
var _loading: TextureRect
var _busy := false
var _auto_fade_in := false
var _loading_waiting_for_input := false
var _loading_dismiss_requested := false
var is_loading := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 100

	_overlay = ColorRect.new()
	_overlay.name = "FadeOverlay"
	_overlay.color = Color(0, 0, 0, 0)
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_overlay)

	# Pantalla de carga: va después del fade para dibujarse por encima.
	_loading = TextureRect.new()
	_loading.name = "LoadingScreen"
	_loading.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_loading.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_loading.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_loading.set_anchors_preset(Control.PRESET_FULL_RECT)
	_loading.visible = false
	add_child(_loading)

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


## Muestra la pantalla de carga con fade in, cambia de escena y espera a que
## el jugador pulse Espacio/Interacción (o a que pasen 10 s) para hacer fade out.
func change_scene_with_loading(path: String, min_display: float = 1.0, fade_before: bool = false) -> void:
	if _busy:
		return
	_busy = true

	# Fundido negro suave antes de mostrar la pantalla de carga (botón Play).
	if fade_before:
		await fade_out(DEFAULT_DURATION)

	# Si la escena acaba de cargar y está en el fade in automático, esperamos
	# a que termine para no solapar la cortina con la pantalla de carga.
	while _auto_fade_in:
		await get_tree().process_frame

	_show_loading(path)
	await _fade_loading(1.0, LOADING_FADE_DURATION)

	var shown_at := Time.get_ticks_msec()
	var started := Time.get_ticks_msec()
	var packed := load(path) as PackedScene

	# Tiempo mínimo en pantalla, para que no aparezca y desaparezca de golpe.
	var elapsed := float(Time.get_ticks_msec() - started) / 1000.0
	var remaining := min_display - elapsed
	if remaining > 0.0:
		await get_tree().create_timer(remaining).timeout

	if packed == null:
		await _hide_loading()
		if fade_before:
			await fade_in(DEFAULT_DURATION)
		_busy = false
		return

	get_tree().change_scene_to_packed(packed)
	await get_tree().process_frame
	await get_tree().process_frame

	# La escena recién cargada vuelve con sus materiales originales: reaplicamos el ocultado.
	GlobalScript.hide_esconder_gancho_feo()

	# Ya estamos en el nivel: Espacio o Interacción cierran la pantalla.
	# Si se agota el tiempo, se cierra sola.
	var timeout_remaining := LOADING_TIMEOUT - float(Time.get_ticks_msec() - shown_at) / 1000.0
	if timeout_remaining > 0.0:
		_loading_dismiss_requested = false
		_loading_waiting_for_input = true
		var timeout := get_tree().create_timer(timeout_remaining)
		while not _loading_dismiss_requested and timeout.time_left > 0.0:
			await get_tree().process_frame
		_loading_waiting_for_input = false

	await _hide_loading()
	if fade_before:
		await fade_in(DEFAULT_DURATION)
	_busy = false


func has_loading_screen(path: String) -> bool:
	return LOADING_TEXTURE_PATHS.has(path)


func _input(event: InputEvent) -> void:
	if not _loading_waiting_for_input:
		return
	var is_space := false
	if event is InputEventKey:
		is_space = event.keycode == KEY_SPACE or event.physical_keycode == KEY_SPACE
	if is_space or event.is_action_pressed("interact"):
		_loading_dismiss_requested = true
		get_viewport().set_input_as_handled()


func _show_loading(path: String) -> void:
	if _loading == null:
		return
	var texture_path: String = LOADING_TEXTURE_PATHS.get(path, LOADING_TEXTURE_PATH)

	# Las PNG nuevas pueden no tener todavía su .import generado por el editor.
	# Las leemos directamente del disco y, si falla, usamos la carga res:// normal.
	var image := Image.new()
	if image.load(ProjectSettings.globalize_path(texture_path)) == OK:
		_loading.texture = ImageTexture.create_from_image(image)
	else:
		var texture := load(texture_path) as Texture2D
		if texture != null:
			_loading.texture = texture

	_loading.modulate.a = 0.0
	_loading.visible = true
	is_loading = true


func _fade_loading(to_alpha: float, duration: float) -> void:
	if _loading == null:
		return
	var tween := create_tween()
	tween.tween_property(_loading, "modulate:a", to_alpha, duration).set_ease(Tween.EASE_IN_OUT)
	await tween.finished


func _hide_loading() -> void:
	if _loading == null:
		return
	if _loading.visible:
		await _fade_loading(0.0, LOADING_FADE_DURATION)
	_loading.visible = false
	is_loading = false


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

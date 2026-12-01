extends AudioStreamPlayer

@export_file("*.mp3") var music_path: String = "res://Music/Ambience.mp3"
@export_file("*.mp3") var mode3d_music_path: String = "res://Assets/SFX/ShiftForm.mp3"

const PAUSE_MUSIC_PATH := "res://Assets/SFX/Menu.mp3"

var mode3d_player: AudioStreamPlayer = null
var _in_3d_mode: bool = false

var _pause_menu_player: AudioStreamPlayer = null
var _main_menu_player: AudioStreamPlayer = null
var _resume_ambient := false
var _ambient_was_paused := false
var _resume_mode3d := false
var _mode3d_was_paused := false
var _main_menu_active := false


func _ready() -> void:
	# En headless no hay dispositivo de audio: crear un playback hace que Godot
	# reporte fugas al cerrar. Cargado en runtime para no retener el resource.
	if DisplayServer.get_name() == "headless":
		return
	stream = ResourceLoader.load(music_path, "AudioStreamMP3", ResourceLoader.CACHE_MODE_IGNORE)
	play()

	mode3d_player = AudioStreamPlayer.new()
	mode3d_player.name = "Mode3DMusic"
	mode3d_player.bus = &"Music"
	# ShiftForm más flojo (0 dB es el volumen original).
	mode3d_player.volume_db = -4.0
	var shift_stream := ResourceLoader.load(
		mode3d_music_path, "AudioStreamMP3", ResourceLoader.CACHE_MODE_IGNORE
	) as AudioStreamMP3
	if shift_stream != null:
		# Cubre todo el modo 3D aunque el clip sea más corto que la duración.
		shift_stream.loop = true
	mode3d_player.stream = shift_stream
	add_child(mode3d_player)


## Entra en 3D: pausa la ambiente, pero todavía no arranca ShiftForm.
## StartShift suena primero; después se llama a start_3d_form_music().
func pause_ambient_for_3d() -> void:
	_in_3d_mode = true
	if DisplayServer.get_name() == "headless":
		return
	if playing:
		stream_paused = true
	if mode3d_player != null:
		mode3d_player.stop()


## Arranca ShiftForm una vez terminado StartShift.
func start_3d_form_music() -> void:
	if not _in_3d_mode:
		return
	if DisplayServer.get_name() == "headless":
		return
	if mode3d_player != null:
		mode3d_player.play()


## Alterna la música del modo 3D: pausa la ambiente y suena ShiftForm.
func set_3d_mode_music(active: bool) -> void:
	if _in_3d_mode == active:
		return
	_in_3d_mode = active
	if DisplayServer.get_name() == "headless":
		return

	if active:
		if playing:
			stream_paused = true
		if mode3d_player != null:
			mode3d_player.play()
	else:
		if mode3d_player != null:
			mode3d_player.stop()
		stream_paused = false
		if not playing:
			play()


## Música exclusiva del menú de pausa: calla la música del juego y suena Menu.mp3 en bucle.
func play_pause_music() -> void:
	if DisplayServer.get_name() == "headless":
		return
	if _pause_menu_player == null:
		_pause_menu_player = AudioStreamPlayer.new()
		_pause_menu_player.name = "PauseMenuMusic"
		_pause_menu_player.bus = &"Music"
		var data := FileAccess.get_file_as_bytes(PAUSE_MUSIC_PATH)
		var stream := AudioStreamMP3.new()
		stream.data = data
		stream.loop = true
		_pause_menu_player.stream = stream
		add_child(_pause_menu_player)
	if _pause_menu_player.playing:
		return

	_resume_ambient = playing and not stream_paused
	_ambient_was_paused = stream_paused
	stream_paused = true

	if mode3d_player != null:
		_resume_mode3d = mode3d_player.playing and not mode3d_player.stream_paused
		_mode3d_was_paused = mode3d_player.stream_paused
		mode3d_player.stream_paused = true

	_pause_menu_player.play()


## Al cerrar el menú se recupera exactamente la música que sonaba antes.
func stop_pause_music() -> void:
	if _pause_menu_player == null:
		return
	_pause_menu_player.stop()

	if _resume_ambient:
		stream_paused = false
	else:
		stream_paused = _ambient_was_paused
	_resume_ambient = false

	if mode3d_player != null:
		if _resume_mode3d:
			mode3d_player.stream_paused = false
		else:
			mode3d_player.stream_paused = _mode3d_was_paused
		_resume_mode3d = false


## Música del menú principal: calla la música del juego y suena Menu.mp3 en bucle.
func play_main_menu_music() -> void:
	if DisplayServer.get_name() == "headless":
		return
	if _main_menu_player == null:
		_main_menu_player = AudioStreamPlayer.new()
		_main_menu_player.name = "MainMenuMusic"
		_main_menu_player.bus = &"Music"
		var data := FileAccess.get_file_as_bytes(PAUSE_MUSIC_PATH)
		var stream := AudioStreamMP3.new()
		stream.data = data
		stream.loop = true
		_main_menu_player.stream = stream
		add_child(_main_menu_player)
	if _main_menu_player.playing:
		_main_menu_active = true
		return

	# Pausa la música del juego mientras suena la del menú.
	if playing:
		stream_paused = true
	if mode3d_player != null and mode3d_player.playing:
		mode3d_player.stream_paused = true

	_main_menu_player.play()
	_main_menu_active = true


## Al salir del menú principal se recupera la música del juego.
func stop_main_menu_music() -> void:
	if _main_menu_player == null:
		_main_menu_active = false
		return
	_main_menu_player.stop()
	_main_menu_active = false

	# Reanuda la música ambiente si estaba sonando.
	stream_paused = false
	if mode3d_player != null:
		mode3d_player.stream_paused = false


func _notification(what: int) -> void:
	if what == NOTIFICATION_EXIT_TREE:
		stop()
		stream = null
		if mode3d_player != null:
			mode3d_player.stop()
			mode3d_player.stream = null
		if _pause_menu_player != null:
			_pause_menu_player.stop()
			_pause_menu_player.stream = null
		if _main_menu_player != null:
			_main_menu_player.stop()
			_main_menu_player.stream = null

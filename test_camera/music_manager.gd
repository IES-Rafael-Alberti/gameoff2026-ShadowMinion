extends AudioStreamPlayer

@export_file("*.mp3") var music_path: String = "res://Music/Ambience.mp3"
@export_file("*.mp3") var mode3d_music_path: String = "res://Assets/SFX/ShiftForm.mp3"

var mode3d_player: AudioStreamPlayer = null
var _in_3d_mode: bool = false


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


func _notification(what: int) -> void:
	if what == NOTIFICATION_EXIT_TREE:
		stop()
		stream = null
		if mode3d_player != null:
			mode3d_player.stop()
			mode3d_player.stream = null

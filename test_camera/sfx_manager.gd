extends Node

## Autoload de SFX de menús y objetos.
## Lee los MP3 directamente para funcionar aunque el editor no haya generado
## todavía los archivos .import.

const CLICK := "Click.mp3"
const MENU_OPEN_CLOSE := "Pausa.mp3"
const LIBRARY := "Libro.mp3"
const PUSH_BOX := "PushThing.mp3"
const GET_OBJECT := "GetObject.mp3"
const TEXT_REEL := "Texto reel.mp3"
const LIBRARY_VOLUME_DB := 6.0

const SFX_DIR := "res://Assets/SFX/"

var _streams := {}
var _players: Array[AudioStreamPlayer] = []

var _typing_player: AudioStreamPlayer = null
var _typing_active := false


func _ready() -> void:
	# Suena también con el juego en pausa (menús).
	process_mode = Node.PROCESS_MODE_ALWAYS
	call_deferred("_connect_dialogic")


const CLICK_VOLUME_DB := -7.0
const MENU_VOLUME_DB := -9.0
const PUSH_BOX_VOLUME_DB := -6.0

func play(sfx_name: String, volume_db: float = 0.0) -> void:
	var stream := _get_stream(sfx_name)
	if stream == null:
		return

	var player := AudioStreamPlayer.new()
	player.stream = stream
	player.bus = &"SFX"
	player.volume_db = volume_db
	add_child(player)
	_players.append(player)
	player.finished.connect(_on_player_finished.bind(player))
	player.play()


func play_click() -> void:
	play(CLICK, CLICK_VOLUME_DB)


func play_menu() -> void:
	play(MENU_OPEN_CLOSE, MENU_VOLUME_DB)


func play_push_box() -> void:
	play(PUSH_BOX, PUSH_BOX_VOLUME_DB)


func play_library() -> void:
	play(LIBRARY, LIBRARY_VOLUME_DB)


func _get_stream(sfx_name: String) -> AudioStreamMP3:
	if _streams.has(sfx_name):
		return _streams[sfx_name] as AudioStreamMP3

	var path := SFX_DIR + sfx_name
	var data := FileAccess.get_file_as_bytes(path)
	if data.is_empty():
		push_warning("SFX no encontrado: %s" % path)
		return null

	var stream := AudioStreamMP3.new()
	stream.data = data
	_streams[sfx_name] = stream
	return stream


func _on_player_finished(player: AudioStreamPlayer) -> void:
	_players.erase(player)
	player.queue_free()


func _connect_dialogic() -> void:
	if not is_instance_valid(Dialogic):
		return

	if Dialogic.has_signal("timeline_started"):
		if not Dialogic.timeline_started.is_connected(_on_timeline_started):
			Dialogic.timeline_started.connect(_on_timeline_started)
		if not Dialogic.timeline_ended.is_connected(_on_timeline_ended):
			Dialogic.timeline_ended.connect(_on_timeline_ended)

	var text_subsystem = Dialogic.get("Text")
	if text_subsystem != null:
		if text_subsystem.has_signal("text_started") and not text_subsystem.text_started.is_connected(_on_dialog_text_started):
			text_subsystem.text_started.connect(_on_dialog_text_started)
		if text_subsystem.has_signal("text_finished") and not text_subsystem.text_finished.is_connected(_on_dialog_text_finished):
			text_subsystem.text_finished.connect(_on_dialog_text_finished)


func _on_timeline_started() -> void:
	pass


func _on_timeline_ended() -> void:
	_stop_typing_sound()


func _on_dialog_text_started(_info: Dictionary) -> void:
	for node in get_tree().get_nodes_in_group("dialogic_type_sounds"):
		if "enabled" in node:
			node.enabled = false
	_play_typing_sound()


func _on_dialog_text_finished(_info: Dictionary) -> void:
	_stop_typing_sound()


func _play_typing_sound() -> void:
	if DisplayServer.get_name() == "headless":
		return
	if _typing_player == null:
		_typing_player = AudioStreamPlayer.new()
		_typing_player.name = "TypingSound"
		_typing_player.bus = &"SFX"
		var stream := _get_stream(TEXT_REEL)
		if stream != null:
			stream.loop = true
			_typing_player.stream = stream
		add_child(_typing_player)
	if _typing_player.stream != null and not _typing_player.playing:
		_typing_player.play()


func _stop_typing_sound() -> void:
	if _typing_player != null and _typing_player.playing:
		_typing_player.stop()

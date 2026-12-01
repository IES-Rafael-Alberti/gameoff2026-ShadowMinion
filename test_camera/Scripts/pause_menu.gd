extends CanvasLayer

@onready var color_rect: TextureRect = $ColorRect
@onready var settings_menu: CanvasLayer = $settings_menu

var _dialogue_active := false
var _screen_filter: CanvasItem = null


# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	# Permite que el menú funcione aunque el juego esté pausado
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	set_paused(false)
	settings_menu.closed.connect(_on_settings_closed)
	Dialogic.timeline_started.connect(_on_dialogic_started)
	Dialogic.timeline_ended.connect(_on_dialogic_ended)


# Called every frame. 'delta' is the elapsed time since the previous frame.
func _input(event: InputEvent) -> void:
	if _dialogue_active:
		return
	if settings_menu.visible:
		return
	if Input.is_action_just_pressed("pause"):
		set_paused(not get_tree().paused)
		#if get_tree().paused:
			#visible = false
			#get_tree().paused = false
		#else:
			#visible = true
			#get_tree().paused = true


func set_paused(is_paused: bool) -> void:
	var state_changed := visible != is_paused
	get_tree().paused = is_paused
	visible = is_paused
	# El filtro de pantalla se oculta mientras el menú está abierto para que
	# ni los menús ni el fondo 3D se vean afectados por el pixelado/dithering.
	var f := _find_screen_filter()
	if f != null:
		f.visible = not is_paused
	if state_changed:
		SfxManager.play(SfxManager.MENU_OPEN_CLOSE)
		if is_paused:
			MusicManager.play_pause_music()
		else:
			MusicManager.stop_pause_music()


func _find_screen_filter() -> CanvasItem:
	if _screen_filter != null and is_instance_valid(_screen_filter):
		return _screen_filter
	var root := get_tree().current_scene
	if root == null:
		return null
	for child in root.get_children():
		if child is CanvasLayer:
			for sub in child.get_children():
				if sub is ColorRect and sub.material is ShaderMaterial:
					var sh: Shader = (sub.material as ShaderMaterial).shader
					if sh != null and ("shaderBueno" in sh.resource_path or "dither" in sh.resource_path):
						_screen_filter = sub
						return _screen_filter
	return null


func _on_resume_pressed() -> void:
	SfxManager.play(SfxManager.CLICK)
	set_paused(false)


func _on_return_to_last_checkpoint_pressed() -> void:
	SfxManager.play(SfxManager.CLICK)
	set_paused(false)
	
	var player = get_tree().get_first_node_in_group("player")
	
	if player and player.has_method("die"):
		player.die(false)


func _on_return_to_title_screen_pressed() -> void:
	SfxManager.play(SfxManager.CLICK)
	set_paused(false) 
	FadeManager.change_scene("res://Scenes/main_menu.tscn")



func _on_options_pressed() -> void:
	SfxManager.play(SfxManager.CLICK)
	color_rect.hide()
	settings_menu.open()

func _on_settings_closed() -> void:
	color_rect.show()


func _on_dialogic_started() -> void:
	_dialogue_active = true


func _on_dialogic_ended() -> void:
	_dialogue_active = false

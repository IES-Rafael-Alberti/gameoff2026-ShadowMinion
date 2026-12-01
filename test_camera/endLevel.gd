extends Node3D

const ENDGAME_IMAGE_PATH := "res://Dise\u00f1o2D/Loading Screen/ENDGAME.png"
const ENDGAME_SECONDS := 4.0

@onready var interactionArea: InteractionArea = $InteractionArea
@onready var lvlManager: Node = $"../LvlManager"

func _ready() -> void:
	interactionArea.interact = Callable(self, "_onInteract")
	
	Dialogic.signal_event.connect(_on_dialogic_signal)
	
func _onInteract():
	if lvlManager.threeDoors:
		await Dialogic.start("lvl5Completed")
		await _show_endgame_image()
		FadeManager.change_scene("res://credits.tscn")
	else:
		await Dialogic.start("lvl5Incompleted")
		print("a estudia")


func _show_endgame_image() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 50
	get_tree().root.add_child(layer)

	var holder := Control.new()
	holder.position = Vector2.ZERO
	holder.size = get_viewport().get_visible_rect().size
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(holder)

	var image := Image.new()
	var rect := TextureRect.new()
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if image.load(ProjectSettings.globalize_path(ENDGAME_IMAGE_PATH)) == OK:
		rect.texture = ImageTexture.create_from_image(image)
	else:
		rect.texture = load(ENDGAME_IMAGE_PATH) as Texture2D
	holder.add_child(rect)

	await get_tree().create_timer(ENDGAME_SECONDS).timeout
	layer.queue_free()

func _on_dialogic_signal(arg: String)->void:
	if arg == "lvl5Cuadro":
		print("hola")
	

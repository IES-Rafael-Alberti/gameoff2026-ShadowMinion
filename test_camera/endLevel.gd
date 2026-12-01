extends Node3D

@onready var interactionArea: InteractionArea = $InteractionArea
@onready var lvlManager: Node = $"../LvlManager"

func _ready() -> void:
	interactionArea.interact = Callable(self, "_onInteract")
	
	Dialogic.signal_event.connect(_on_dialogic_signal)
	
func _onInteract():
	if lvlManager.threeDoors:
		await Dialogic.start("lvl5Completed")
		FadeManager.change_scene("res://credits.tscn")
	else:
		await Dialogic.start("lvl5Incompleted")
		print("a estudia")

func _on_dialogic_signal(arg: String)->void:
	if arg == "lvl5Cuadro":
		print("hola")
	

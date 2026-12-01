extends Node3D

@onready var lvlManager: Node = $"../LvlManager"
@onready var interactionArea: InteractionArea = $InteractionArea

func _ready():
	pass
	
func _physics_process(delta: float) -> void:
	interactionArea.interact = Callable(self, "_onInteract")
	
func _onInteract():
	if lvlManager.coinPicked:
		print("load nextLevel")
		FadeManager.change_scene_with_loading("res://lvl_2.tscn")
	else:
		await Dialogic.start("lvl1Door")

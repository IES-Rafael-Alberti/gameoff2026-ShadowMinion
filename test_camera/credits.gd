extends Control

const MAIN_MENU_PATH := "res://Scenes/main_menu.tscn"
const EXIT_DELAY := 2.0

var _can_exit := false


func _ready() -> void:
	await get_tree().create_timer(EXIT_DELAY).timeout
	_can_exit = true


func _unhandled_input(event: InputEvent) -> void:
	if _can_exit and (event.is_action_pressed("interact") or event.is_action_pressed("ui_accept")):
		_can_exit = false
		FadeManager.change_scene(MAIN_MENU_PATH)

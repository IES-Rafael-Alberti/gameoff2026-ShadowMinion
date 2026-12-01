extends CSGBox3D

@onready var interaction_area = $InteractionArea
@onready var animation_player: AnimationPlayer = $"../../paredes techo y suelo underground/CSGBox3D12/CSGBox3D19/AnimationPlayer"

var ya_activado: bool = false



# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	if interaction_area:
		interaction_area.interact = _player_move_lever


func _remove_door_lever_trigger_if_not_played() -> void:
	for trigger in _find_door_lever_triggers():
		if is_instance_valid(trigger) and not (trigger.get("played") if "played" in trigger else false):
			trigger.queue_free()


func _find_door_lever_triggers() -> Array:
	var result: Array = []
	var root := get_tree().current_scene
	if root == null:
		return result
	_collect_door_lever_triggers(root, result)
	return result


func _collect_door_lever_triggers(node: Node, result: Array) -> void:
	if node != null and str(node.name).begins_with("dialogue_trigger"):
		var d = node.get("dialogo")
		if d != null and str(d).find("d2hi4brks8ac4") != -1:
			result.append(node)
	for c in node.get_children():
		_collect_door_lever_triggers(c, result)



func _player_move_lever() -> void:
	#Si ya se activó, o el cuerpo no es el jugador, ignoramos
	if ya_activado:
		return
	
	ya_activado = true
	
	##Reproducimos la animación
	#if animation_player_palanca:
		#animation_player_palanca.play("mover_palanca")
	
	if animation_player:
		animation_player.play("abrir_puerta")
		Dialogic.start("lvl3_after_lever")
		Dialogic.end_timeline()

	# Si el diálogo de la puerta (lvl3_door_lever) aún no se ha activado,
	# se elimina su dialogue_trigger para que no aparezca después.
	_remove_door_lever_trigger_if_not_played()

	#Desactivar detector para que no vuelva a saltar
	interaction_area.set_deferred("monitoring", false)
	interaction_area.queue_free()

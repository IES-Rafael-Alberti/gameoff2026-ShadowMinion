extends CSGBox3D

@onready var interaction_area = $InteractionArea
var animation_players: Array[AnimationPlayer] = []

var ya_activado: bool = false



# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	if interaction_area:
		interaction_area.interact = _player_move_lever

	# Solo la puerta de la derecha (CSGBox3D15) es la que abre el espejo.
	var node := get_node_or_null("../../paredes techo y suelo underground/CSGBox3D15/CSGBox3D20/AnimationPlayer")
	if node is AnimationPlayer:
		animation_players.append(node)



func _player_move_lever() -> void:
	#Si ya se activó, o el cuerpo no es el jugador, ignoramos
	if ya_activado:
		return
	
	ya_activado = true
	
	##Reproducimos la animación
	#if animation_player_palanca:
		#animation_player_palanca.play("mover_palanca")
	
	if animation_players.is_empty():
		for ap in _find_animation_players(get_tree().current_scene):
			if ap.has_animation("abrir_puerta2") and str(ap.get_path()).contains("CSGBox3D15") and animation_players.find(ap) == -1:
				animation_players.append(ap)
		# Si no encontró la de la derecha, usa la primera disponible.
		if animation_players.is_empty():
			for ap in _find_animation_players(get_tree().current_scene):
				if ap.has_animation("abrir_puerta2") and animation_players.find(ap) == -1:
					animation_players.append(ap)
					break

	if animation_players.is_empty():
		pass
	else:
		for ap in animation_players:
			if ap.has_animation("abrir_puerta2"):
				ap.play("abrir_puerta2")
			elif ap.has_animation("abrir_puerta"):
				ap.play("abrir_puerta")
	
	# Si ya se interactuó con la palanca y el diálogo de la puerta (lvl3_door_lever)
	# no se ha activado todavía, se elimina su dialogue_trigger.
	_remove_door_lever_trigger_if_palanca_done()

	#Desactivar detector para que no vuelva a saltar
	interaction_area.set_deferred("monitoring", false)
	interaction_area.queue_free()

	# Lanzar el diálogo del espejo.
	await Dialogic.start("lvl3_painting_mirror")


func _palanca_interacted() -> bool:
	var palanca := _find_node_by_name(get_tree().current_scene, "palanca")
	if palanca != null and "ya_activado" in palanca:
		return bool(palanca.get("ya_activado"))
	return false


func _remove_door_lever_trigger_if_palanca_done() -> void:
	if not _palanca_interacted():
		return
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


func _find_node_by_name(node: Node, target: String) -> Node:
	if node == null:
		return null
	if str(node.name) == target and "ya_activado" in node:
		return node
	for c in node.get_children():
		var found := _find_node_by_name(c, target)
		if found != null:
			return found
	return null


func _find_animation_players(node: Node) -> Array[AnimationPlayer]:
	var result: Array[AnimationPlayer] = []
	if node is AnimationPlayer:
		result.append(node)
	for child in node.get_children():
		result.append_array(_find_animation_players(child))
	return result

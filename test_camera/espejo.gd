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
	
	#Desactivar detector para que no vuelva a saltar
	interaction_area.set_deferred("monitoring", false)
	interaction_area.queue_free()


func _find_animation_players(node: Node) -> Array[AnimationPlayer]:
	var result: Array[AnimationPlayer] = []
	if node is AnimationPlayer:
		result.append(node)
	for child in node.get_children():
		result.append_array(_find_animation_players(child))
	return result

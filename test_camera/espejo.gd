extends CSGBox3D

@onready var interaction_area = $InteractionArea
var animation_player: AnimationPlayer = null

var ya_activado: bool = false



# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	if interaction_area:
		interaction_area.interact = _player_move_lever

	# La puerta puede estar en cualquiera de los dos CSGBox3D idénticos;
	# probamos ambas rutas por si la escena cambió de nombre.
	for candidate in [
		"../../paredes techo y suelo underground/CSGBox3D13/CSGBox3D20/AnimationPlayer",
		"../../paredes techo y suelo underground/CSGBox3D15/CSGBox3D20/AnimationPlayer",
	]:
		var node := get_node_or_null(candidate)
		if node is AnimationPlayer:
			animation_player = node
			break



func _player_move_lever() -> void:
	#Si ya se activó, o el cuerpo no es el jugador, ignoramos
	if ya_activado:
		return
	
	ya_activado = true
	
	##Reproducimos la animación
	#if animation_player_palanca:
		#animation_player_palanca.play("mover_palanca")
	
	if animation_player == null:
		for ap in _find_animation_players(get_tree().current_scene):
			if ap.has_animation("abrir_puerta2"):
				animation_player = ap
				break

	if animation_player != null:
		if animation_player.has_animation("abrir_puerta2"):
			animation_player.play("abrir_puerta2")
		elif animation_player.has_animation("abrir_puerta"):
			animation_player.play("abrir_puerta")
	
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

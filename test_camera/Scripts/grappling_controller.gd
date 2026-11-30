extends Node3D


@export var ray: RayCast3D
@export var rope: Node3D

#@export var rest_length = 2.0
#@export var stiffness = 10.0
#@export var damping = 1.0

@export_group("Puntería")
@export var max_range = 12.0
@export_range(0.0, 90.0, 1.0) var aim_angle_deg = 60.0
@export var spread_angle_deg = 60.0
#Cuantos rayos lanzar en el abanico
@export var ray_count = 7
#Si está activo, solo puedes enganchar puntos visibles en pantalla
@export var require_on_screen: bool = true
@export_range(0.0, 0.5, 0.01) var screen_margin: float = 0.05
# Grosor del "plano 2D" en Z para tolerar ganchos unos centímetros fuera del plano
@export_range(0.0, 2.0, 0.05) var plane_thickness: float = 0.75
# Paso entre muestras dentro del grosor (los colliders de gancho son muy finos en Z)
@export_range(0.01, 0.5, 0.01) var plane_step: float = 0.1

@export_group("Cuerda")
@export var rope_unit_length = 1.0
@export var rope_tip_margin = 0.08
@export var consecutive_grapple:int = 2
# La cuerda solo se ve mientras GanchoRod mantiene la caña alzada hacia el ancla.
@export_range(0.0, 3.75, 0.01) var rope_show_from: float = 0.18
# Desde aquí la punta empieza a moverse hacia delante y abajo: se oculta
# solo si la lámpara está cerca (distancia vertical desde abajo).
@export_range(0.0, 3.75, 0.01) var rope_hide_from: float = 1.45
@export var rope_tail_hide_max_y_distance: float = 37.0
# Distancia máxima desde el impacto hasta la lámpara a la que anclamos abajo.
@export_range(0.0, 5.0, 0.1) var anchor_snap_distance: float = 2.5

@export_group("Péndulo")
#@export var swing_damping: float = 0.05
#Velocidad tangencial constante con la que recorres el arco
@export var swing_speed: float = 12.0
@export var reel_speed: float = 0.0
@export var min_rope_length = 0.2
# Arco total máximo de balanceo en grados
@export_range(0.0, 360.0, 1.0) var max_total_swing_deg: float = 100.0
@export_range(0.0, 90.0, 1.0) var max_swing_angle_deg: float = 80.0
# Tiempo en alcanzar la velocidad de balanceo completa al enganchar
@export_range(0.01, 1.0, 0.01) var swing_ramp_time: float = 0.18


@onready var player: CharacterBody3D = get_parent() as CharacterBody3D
@onready var rope_mesh: MeshInstance3D = rope.get_node_or_null("MeshInstance3D") as MeshInstance3D if rope != null else null
var sfx_hook: AudioStreamPlayer3D
var hook_anim_seen: bool = false

var rope_mesh_height: float = 1.0
var rope_length: float = 0.0
var launched: bool = false
var target: Vector3 = Vector3.ZERO
var current_grapple:int = 0

#Estado del arco predefinido
var current_angle: float = 0.0 #ángulo respecto a "abajo" del ancla (rad)
var swing_dir: int = 1 # Dirección del barrido
var swept_angle_rad: float = 0.0 #ángulo total recorrido (rad)
# Aceleración suave al empezar el balanceo (0 -> 1)
var swing_ramp: float = 0.0
# La caña ya alcanzó la posición de lanzamiento. Se mantiene aunque el clip
# termina (LOOP_NONE) para que el balanceo no se corte a mitad.
var rod_ready: bool = false
# El balanceo llegó a ejecutarse de verdad. Solo entonces existe inercia al soltar.
var swing_performed: bool = false
# El primer frame del balanceo se reancla desde la posición actual: la caña
# tarda en subir y el jugador puede haberse movido mientras tanto.
var swing_initialized: bool = false
# La caja de la lámpara visible: el ancla se coloca en su cara inferior.
var anchor_box: AABB = AABB()
var anchor_box_valid: bool = false


func _ready() -> void:
	# La cuerda se dibuja en idle, después de que AnimationPlayer haya movido
	# el hueso de la mano. Priority mayor = se procesa después del animador.
	process_priority = 1
	_setup_sfx()
	if rope_mesh == null:
		return
	# El cilindro va centrado en su eje Y y sin el transform desplazado que
	# hacía que el hilo se deslizara y se estirara al escalar el nodo padre.
	rope_mesh.transform = Transform3D.IDENTITY
	var cyl := rope_mesh.mesh as CylinderMesh
	if cyl != null and cyl.height > 0.0:
		rope_mesh_height = cyl.height
	elif rope_mesh.mesh != null:
		rope_mesh_height = maxf(rope_mesh.mesh.get_aabb().size.y, 0.001)


func _setup_sfx() -> void:
	sfx_hook = AudioStreamPlayer3D.new()
	sfx_hook.name = "SFXHook"
	sfx_hook.stream = load("res://Assets/SFX/RodHook.mp3")
	sfx_hook.max_distance = 40.0
	sfx_hook.bus = &"SFX"
	# Gancho más flojo que el resto (0 dB es el volumen original).
	sfx_hook.volume_db = -4.0
	add_child(sfx_hook)


func _play_hook_sfx() -> void:
	if sfx_hook == null or sfx_hook.stream == null:
		return
	if DisplayServer.get_name() == "headless":
		return
	sfx_hook.play()


func _stop_hook_sfx() -> void:
	if sfx_hook != null and sfx_hook.playing:
		sfx_hook.stop()


func _physics_process(delta: float) -> void:
	#Desactiva el gancho si no hay jugador o si se activa el modo 3D
	
	if not player or player.movement3DActivated or player.is_in_dialogue or player.stunned_left > 0.0:
		if launched:
			retract()
		return
	
	if player.is_on_floor():
		current_grapple = consecutive_grapple
		
	_update_ray_direction()
	
	if Input.is_action_just_pressed("grapple"):
		#print("gancho usado")
		launch()
	if Input.is_action_just_released("grapple"):
		#print("gancho soltado")
		retract()
	
	if launched:
		# El balanceo no empieza hasta que la caña está arriba, en la mano.
		# Así el hilo aparece a la vez que el movimiento, sin que el jugador
		# se mueva antes de que la caña esté en posición de enganchar.
		if _rod_in_position():
			handle_grapple(delta)


func _process(_delta: float) -> void:
	# Se dibuja en idle para seguir a la punta de la caña ya animada.
	update_rope()


# True cuando la animación del gancho ya ha colocado la caña en la mano.
func _rod_in_position() -> bool:
	if rod_ready:
		return true
	var anim_player := player.get("animation_player") as AnimationPlayer
	if anim_player == null or not anim_player.is_playing():
		return false
	if anim_player.current_animation == &"player_anims/GanchoRod" and anim_player.current_animation_position >= 0.18:
		rod_ready = true
		return true
	return false


func _is_grappleable(col: Object) -> bool:
	# El grupo puede estar en el collider, en el Area3D, o en el contenedor "ganchos"
	var node := col as Node
	while node != null:
		if node.is_in_group("grappleable"):
			return true
		node = node.get_parent()
	return false


func _is_on_screen(point: Vector3) -> bool:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return true
	# Delante de la cámara
	if (point - cam.global_position).dot(-cam.global_transform.basis.z) <= 0.0:
		return false
	# Dentro del rectángulo de pantalla (con un pequeño margen)
	var screen_pos := cam.unproject_position(point)
	var rect := get_viewport().get_visible_rect()
	var mx := rect.size.x * screen_margin
	var my := rect.size.y * screen_margin
	return (
		screen_pos.x >= -mx and screen_pos.x <= rect.size.x + mx
		and screen_pos.y >= -my and screen_pos.y <= rect.size.y + my
	)

func launch():
	if ray == null or current_grapple <= 0:
		return
		
	var facing_val = player.get("facing")
	var facing = int(facing_val) if facing_val != null else 1
	if facing == 0: facing = 1
	
	var space_state = get_world_3d().direct_space_state
	var start = ray.global_position
	
	# Mejor candidato encontrado
	var best_target := Vector3.ZERO
	var best_distance := INF
	var found_target := false
	
	var offsets := []
	for i in range(ray_count):
		offsets.append((i - (ray_count - 1) / 2.0) * (spread_angle_deg / max(1.0, float(ray_count - 1))))
	
	# El modo 2D juega en XY, pero los ganchos pueden estar unos centímetros
	# fuera del plano Z del jugador. Muestreamos el grosor en pasos cortos:
	# con solo tres rayos separados 0.75 podían caer en el hueco entre
	# muestras y no tocar un gancho. No cambia el abanico, el alcance ni el filtro.
	var z_offsets: Array[float] = []
	var z_steps := int(round(plane_thickness / maxf(plane_step, 0.01)))
	for s in range(-z_steps, z_steps + 1):
		z_offsets.append(float(s) * plane_step)

	for angle_offset in offsets:
		var a: float = deg_to_rad(aim_angle_deg + angle_offset)
		var world_dir: Vector3 = Vector3(cos(a) * float(facing), sin(a), 0.0).normalized()

		for z_off in z_offsets:
			var ray_start: Vector3 = start + Vector3(0.0, 0.0, z_off)
			var ray_end: Vector3 = ray_start + (world_dir * max_range)
			var excluded: Array[RID] = [player.get_rid()]

			for j in range(20):
				var query := PhysicsRayQueryParameters3D.create(ray_start, ray_end)
				query.exclude = excluded
				query.collide_with_bodies = true
				query.collide_with_areas = true
				query.hit_from_inside = true

				var result = space_state.intersect_ray(query)
				if result.is_empty():
					break

				var col = result.collider
				if col == null:
					break

				if _is_grappleable(col):
					var point: Vector3 = result.position
					# Dejamos el enganche en el plano del jugador para que
					# el péndulo no se tuerza por la diferencia de Z.
					point.z = player.global_position.z

					var d: float = player.global_position.distance_to(point)

					if d > max_range:
						break
					if require_on_screen and not _is_on_screen(point):
						break

					if d < best_distance:
						best_distance = d
						best_target = point
						found_target = true

					break

				if col is CollisionObject3D:
					excluded.append(col.get_rid())
				else:
					break
	
	# Ningún rayo encontró un gancho
	if not found_target:
		return
	
	# Enganchamos SIEMPRE al más cercano, pero el ancla va en la cara inferior
	# de la lámpara: si el rayo toca el lateral, el gancho no debe colgarse ahí.
	anchor_box_valid = false
	anchor_box = _find_anchor_box(best_target)
	if anchor_box_valid:
		var bottom := anchor_box.get_center()
		bottom.y = anchor_box.position.y
		# La Z del ancla es la de la lámpara, no la del jugador: así el hilo
		# termina sobre la malla visible y no flota delante de ella.
		bottom.z = anchor_box.get_center().z
		target = bottom
	else:
		target = best_target
	rope_length = maxf(player.global_position.distance_to(target), min_rope_length)
	
	var offset = player.global_position - target
	current_angle = atan2(offset.x, -offset.y)
	
	swing_dir = facing
	swept_angle_rad = 0.0
	swing_ramp = 0.0
	rod_ready = false
	swing_performed = false
	swing_initialized = false
	if rope_mesh != null:
		rope_mesh.visible = true
	launched = true
	current_grapple -= 1
	hook_anim_seen = false
	_play_hook_sfx()
	
	ray.target_position = ray.to_local(target)
	ray.force_raycast_update()
	
	print("GANCHO MAS CERCANO: ", target, " distancia=", best_distance)

	
func retract()->void:
	if launched and player and player.velocity.y > 0.0:
		#Suaviza el impulso hacia arriba al soltar para un salto más parabólico
		player.velocity.y *= 0.4
	launched = false
	rod_ready = false
	anchor_box_valid = false
	_stop_hook_sfx()
	if rope_mesh != null:
		rope_mesh.visible = true
	rope.visible = false

func handle_grapple(delta: float):
	if rope_length <= 0.0:
		return
	
	if not swing_initialized:
		# La caña tarda en subir: durante ese tiempo el jugador conserva su
		# velocidad y puede estar en otro sitio. Recalculamos desde ahí para
		# que el primer frame no lo teletransporte a la posición del lanzamiento.
		# NO tocamos swing_dir: el balanceo sigue yendo hacia "facing".
		var offset: Vector3 = player.global_position - target
		current_angle = atan2(offset.x, -offset.y)
		rope_length = maxf(offset.length(), min_rope_length)
		swing_initialized = true
	
	if reel_speed > 0.0 and Input.is_action_pressed("grapple"):
		rope_length = maxf(rope_length - reel_speed * delta, min_rope_length)
	
	# Rampa de entrada: el balanceo arranca suave en lugar de dar un tirón.
	swing_ramp = minf(swing_ramp + delta / maxf(swing_ramp_time, 0.01), 1.0)
	swing_performed = true
	var angular_speed = swing_speed / maxf(rope_length, 0.001)
	var angle_step = swing_dir * angular_speed * delta * swing_ramp
	current_angle += angle_step
	swept_angle_rad += abs(angle_step)
	
	#No subir por encima del ancla
	var limit := deg_to_rad(max_swing_angle_deg)
	if current_angle > limit:
		current_angle = limit
		swing_dir = -1
	elif current_angle < -limit:
		current_angle = -limit
		swing_dir = 1
	
	var new_offset: Vector3 = Vector3(sin(current_angle), -cos(current_angle), 0.0) * rope_length
	var desired: Vector3 = target + new_offset
	var tangent: Vector3 = Vector3(cos(current_angle), sin(current_angle), 0.0) * swing_dir
	
	player.velocity = tangent * swing_speed * swing_ramp
	
	# Safeguard: el gancho nunca debe disparar hacia abajo. Solo recortamos
	# el tramo descendente; dirección, velocidad horizontal, ángulo y rebote
	# siguen siendo exactamente los del balanceo original.
	if desired.y < player.global_position.y:
		desired.y = player.global_position.y
	if player.velocity.y < 0.0:
		player.velocity.y = 0.0
	
	#No atravesar colisiones
	var space_state := get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(player.global_position, desired)
	query.exclude = [player.get_rid()]
	var hit := space_state.intersect_ray(query)
	if not hit.is_empty():
		retract()
		return
	
	player.global_position = desired
	
	if rad_to_deg(swept_angle_rad) >= max_total_swing_deg:
		retract()

func update_rope():
	if rope == null:
		return
	if player == null:
		rope.visible = false
		return
	
	# La caña no siempre está apuntando al ancla. Solo se ve hilo mientras
	# GanchoRod la tiene alzada: antes está por colocar y después la lanza
	# hacia delante, así que en esos frames no debe verse la cuerda.
	if not launched:
		_stop_hook_sfx()
		rope.visible = false
		return
	var anim_player := player.get("animation_player") as AnimationPlayer
	var gancho_playing := anim_player != null and anim_player.is_playing() and anim_player.current_animation == &"player_anims/GanchoRod"
	var gancho_current := anim_player != null and anim_player.current_animation == &"player_anims/GanchoRod"
	if gancho_playing:
		hook_anim_seen = true
	if hook_anim_seen and not gancho_current:
		# GanchoRod terminó o cambió: corta el sonido.
		_stop_hook_sfx()
		rope.visible = false
		return
	if hook_anim_seen and gancho_current and not gancho_playing:
		# GanchoRod llegó al final (no loop): corta el sonido.
		_stop_hook_sfx()
		rope.visible = false
		return
	if not hook_anim_seen:
		# Aún no ha empezado GanchoRod: el sonido debe sonar, la cuerda no.
		rope.visible = false
		return
	var clip_pos := anim_player.current_animation_position
	# Cerca de la lámpara el vaivén final se ve mal y cortamos el hilo;
	# más lejos, el mismo movimiento se ve natural y lo mantenemos.
	var y_distance := absf(target.y - player.global_position.y)
	var hide_tail := y_distance <= rope_tail_hide_max_y_distance + 0.1
	if clip_pos < rope_show_from:
		# La caña aún se está colocando: la cuerda no se ve, pero el sonido
		# del gancho debe seguir sonando desde que se lanza.
		rope.visible = false
		return
	if hide_tail and clip_pos >= rope_hide_from:
		# Cuerda desaparecida al final de la animación: corta el sonido.
		_stop_hook_sfx()
		rope.visible = false
		return
	
	rope.visible = true
	
	# El cable sale de la punta de la caña, no del centro del jugador.
	var tip: Node3D = player.get("rod_tip") as Node3D
	var origin: Vector3 = tip.global_position if tip != null else player.global_position
	# El juego es 2D: la punta real oscila en Z con la animación, pero el hilo
	# debe quedarse en el plano del jugador y del ancla. Solo aplanamos Z;
	# la posición XY de la punta y toda la física del balanceo siguen igual.
	origin.z = target.z
	var to_target: Vector3 = target - origin
	var dist: float = to_target.length()
	if dist < 0.001:
		return
	var dir: Vector3 = to_target / dist
	# La punta se queda un pelín antes del ancla. Sin recortes ni ocultados:
	# el hilo va de la caña al ancla como en los commits 3 y 10.
	var visual_length: float = maxf(dist - rope_tip_margin, 0.001)
	
	# Eje Y de la malla alineado con el hilo. X/Z solo giran: el radio no se estira.
	var up := Vector3.UP
	if absf(dir.dot(up)) > 0.999:
		up = Vector3.BACK
	var x_axis: Vector3 = up.cross(dir).normalized()
	var z_axis: Vector3 = x_axis.cross(dir).normalized()
	var y_axis: Vector3 = dir * (visual_length / maxf(rope_mesh_height, 0.001))
	var basis := Basis(x_axis, y_axis, z_axis)
	
	# El cilindro está centrado en su malla: va desde la caña hasta el ancla.
	rope.global_transform = Transform3D(basis, origin + dir * (visual_length * 0.5))

	
func _find_anchor_box(point: Vector3) -> AABB:
	var best_box := AABB()
	var best_dist := INF
	var stack: Array[Node] = [get_tree().current_scene]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		if node is MeshInstance3D and node.mesh != null and String(node.name).begins_with("Lampara"):
			var box: AABB = node.global_transform * node.mesh.get_aabb()
			if box.grow(0.05).has_point(point):
				anchor_box_valid = true
				return box
			var closest := Vector3(
				clampf(point.x, box.position.x, box.end.x),
				clampf(point.y, box.position.y, box.end.y),
				clampf(point.z, box.position.z, box.end.z)
			)
			var d: float = point.distance_to(closest)
			if d < best_dist:
				best_dist = d
				best_box = box
		for child in node.get_children():
			stack.append(child)
	if best_dist <= anchor_snap_distance:
		anchor_box_valid = true
		return best_box
	anchor_box_valid = false
	return AABB()

	
func _update_ray_direction()->void:
	if ray == null:
		return
	var facing = 1
	var value = player.get("facing")
	if value != null:
		facing = int(value)
	var a = deg_to_rad(aim_angle_deg)
	var world_dir = Vector3(cos(a) * float(facing), sin(a), 0.0).normalized()
	#target_position va en espacio local del RayCast3D
	var local_dir = ray.global_transform.basis.inverse() * world_dir
	ray.target_position = local_dir.normalized() * max_range

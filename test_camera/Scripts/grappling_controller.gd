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
# Ocultar el hilo desde que la caña empieza a estirarlo (clip a 1,96 s).
@export var rope_hide_stretch_from: float = 1.96
# Cerca del ancla el hilo queda como un muñón: se oculta con histéresis.
@export_range(0.05, 0.5, 0.01) var rope_hide_short_below: float = 0.12
@export_range(0.1, 1.0, 0.01) var rope_hide_short_above: float = 0.35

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
# El hilo ya se ocultó por el estirón final. Se mantiene aunque el clip pare.
var rope_hidden_for_stretch: bool = false
# El hilo está oculto por quedar demasiado corto cerca del ancla.
var rope_hidden_for_proximity: bool = false
# La caja del collider está dentro de la lámpara visible: guardamos la caja
# de la malla para dibujar el hilo hasta su superficie (solo visual).
var anchor_box: AABB = AABB()
var anchor_box_valid: bool = false


func _ready() -> void:
	# La cuerda se dibuja en idle, después de que AnimationPlayer haya movido
	# el hueso de la mano. Priority mayor = se procesa después del animador.
	process_priority = 1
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
	
	# Enganchamos SIEMPRE al más cercano
	target = best_target
	# El collider invisible está dentro de la malla: recordamos la lámpara
	# visible para que el hilo parezca enganchar en su cara exterior.
	anchor_box_valid = false
	anchor_box = _find_anchor_box(target)
	rope_length = maxf(best_distance, min_rope_length)
	
	var offset = player.global_position - target
	current_angle = atan2(offset.x, -offset.y)
	
	swing_dir = facing
	swept_angle_rad = 0.0
	swing_ramp = 0.0
	rod_ready = false
	swing_performed = false
	swing_initialized = false
	rope_hidden_for_stretch = false
	rope_hidden_for_proximity = false
	if rope_mesh != null:
		rope_mesh.visible = true
	launched = true
	current_grapple -= 1
	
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
	rope_hidden_for_stretch = false
	rope_hidden_for_proximity = false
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
	
	# El hilo sale con la caña y se mantiene hasta que se suelta el gancho.
	if not launched or not _rod_in_position():
		rope.visible = false
		return
	
	rope.visible = true
	
	# Desde que la caña empieza a adelantarse (t≈1,96 s) el hilo se estira y
	# se menea. Apagamos solo la malla; el nodo rope sigue intacto y el flag
	# aguanta aunque el AnimationPlayer deje de sonar al terminar el clip.
	var anim_player := player.get("animation_player") as AnimationPlayer
	if anim_player != null and anim_player.current_animation == &"player_anims/GanchoRod":
		if anim_player.current_animation_position >= rope_hide_stretch_from:
			rope_hidden_for_stretch = true
	if rope_mesh != null:
		rope_mesh.visible = not rope_hidden_for_stretch
	
	# El cable sale de la punta de la caña, no del centro del jugador.
	var tip: Node3D = player.get("rod_tip") as Node3D
	var origin: Vector3 = tip.global_position if tip != null else player.global_position
	# El juego es 2D: la punta real oscila en Z con la animación, pero el hilo
	# debe quedarse en el plano del jugador y del ancla. Solo aplanamos Z;
	# la posición XY de la punta y toda la física del balanceo siguen igual.
	origin.z = target.z
	# Si la punta ya está dentro de la lámpara, el recorte no puede funcionar:
	# ocultamos el hilo para que no se vea atravesando la malla.
	if anchor_box_valid and anchor_box.grow(0.02).has_point(origin):
		rope_hidden_for_proximity = true
		if rope_mesh != null:
			rope_mesh.visible = false
		return
	var to_target: Vector3 = target - origin
	var dist: float = to_target.length()
	if dist < 0.001:
		return
	var dir: Vector3 = to_target / dist
	# La punta se queda un pelín antes del impacto para no atravesar la superficie.
	var visual_length: float = maxf(dist - rope_tip_margin, 0.001)
	# El ancla real está dentro de la malla: recortamos el hilo en la cara
	# visible. Solo cambia la malla; la física sigue usando target sin tocarla.
	if anchor_box_valid:
		var t: float = _box_entry(origin, dir, anchor_box)
		if t > 0.0 and t < dist:
			visual_length = maxf(t - 0.02, 0.001)
	
	# Muy cerca del ancla el hilo se ve como un muñón. Histéresis para que
	# no parpadee al cruzar el umbral. Solo ocultamos la malla: la física
	# del balanceo y el origen en la punta de la caña siguen igual.
	if visual_length < rope_hide_short_below:
		rope_hidden_for_proximity = true
	elif visual_length > rope_hide_short_above:
		rope_hidden_for_proximity = false
	if rope_hidden_for_proximity:
		if rope_mesh != null:
			rope_mesh.visible = false
		return
	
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
	var stack: Array[Node] = [get_tree().current_scene]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		if node is MeshInstance3D and node.mesh != null and String(node.name).begins_with("Lampara"):
			var box: AABB = node.global_transform * node.mesh.get_aabb()
			if box.grow(0.05).has_point(point):
				anchor_box_valid = true
				return box
		for child in node.get_children():
			stack.append(child)
	return AABB()


# Distancia desde "from" hasta la cara de entrada de la caja, siguiendo "dir".
func _box_entry(from: Vector3, dir: Vector3, box: AABB) -> float:
	var tmin: float = -INF
	var tmax: float = INF
	for axis in range(3):
		var o: float = from[axis]
		var d: float = dir[axis]
		var lo: float = box.position[axis]
		var hi: float = box.end[axis]
		if absf(d) < 0.000001:
			if o < lo or o > hi:
				return -1.0
			continue
		var t1: float = (lo - o) / d
		var t2: float = (hi - o) / d
		if t1 > t2:
			var tmp: float = t1
			t1 = t2
			t2 = tmp
		tmin = maxf(tmin, t1)
		tmax = minf(tmax, t2)
		if tmin > tmax:
			return -1.0
	if tmax < 0.0:
		return -1.0
	return maxf(tmin, 0.0)
	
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

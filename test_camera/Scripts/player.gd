class_name Player extends CharacterBody3D

@export_group("Speeds")
## Normal speed.
@export var base_speed : float = 7.0
## Speed of jump.
@export var jump_velocity : float = 5.5
## How fast do we run?
@export var sprint_speed : float = 10.0
# Dash
@export var dash : float = 70.0
var tween: Tween
@export var dash_velocity : float = 0.0
#Fuerza de frenado en el aire al pulsar la dirección contraria tras soltar el gancho
#Al menor el número, mayor tarda en frenar
@export var air_brake_accel: float = 25.0
#Aceleración normal en el aire para moverte o girar
@export var air_control_accel: float = 50.0
# Inercia exclusiva al soltar el gancho (no afecta al plataformeo normal).
# Solo una parte del impulso del balanceo se conserva al soltar.
@export var grapple_release_scale: float = 0.9
@export var grapple_release_drag: float = 6.0
@export_range(0.0, 1.0, 0.05) var ghost_alpha: float = 0.6
## Alto en el mundo del PNG que se muestra dentro de las InteractionArea.
@export_range(0.1, 3.0, 0.1) var interact_prompt_height: float = 1.4
#@export_group("Balanceo")
## Aceleración horizontal que aplicas con izquierda/derecha mientras estás enganchado
@export var grapple_air_accel : float = 10.0
## Aceleración cuando empujnas en contra. Más baja para no frenar de golpe
@export var grapple_brake_accel : float = 4.0
##Velocidad horizontal máxima mientras empujas el balanceo
@export var grapple_max_speed : float = 22.0


var move_speed : float = 0.0
var movement3DActivated = true
var jumpCount = 1

var original_position = Vector3.ZERO
var facing:int = 1

# Yaw del jugador en mundo. Se usa para convertir el yaw deseado del modelo
# a yaw local, así funciona con cualquier rotación de la raíz del nivel.
func _player_yaw() -> float:
	return global_transform.basis.get_euler().y

# Sentido de la "derecha" de la cámara 2D sobre el eje X del mundo.
# lvl 2/3 -> +1. lvl 4 (cámara 2D girada 180°) -> -1.
func _screen_x_axis() -> float:
	if _2d_camera == null:
		return 1.0
	var axis := _2d_camera.global_basis.x.x
	return 1.0 if is_zero_approx(axis) else signf(axis)


var is_dead: bool = false
var is_in_dialogue: bool = false
var dialogue_idle_pending: bool = false
var dialogue_idle_timer: Timer = null
var _dialogue_active_last_frame: bool = false
var current_animation: StringName = &""
var jump_replay_pending: bool = false
const CHARACTER_MODEL: PackedScene = preload("res://Assets/Anims/Neutral Idle.fbx")
var ghost_animation_player: AnimationPlayer = null
var ghost_current_animation: StringName = &""
var was_grappling: bool = false
var just_released_grapple: bool = false
# Inercia post-balanceo: se activa SOLO al soltar el gancho y muere al tocar suelo.
var grapple_release_inertia: bool = false
var grapple_release_velocity: Vector3 = Vector3.ZERO
var saved_2d_z: float = 0.0
# Mientras estás en el laberinto, los triggers controlan la cámara: E no hace nada
var in_maze: bool = false

# Cambio de dimensión: cooldown y aturdimiento con la animación Shift
@export var mode_switch_cooldown: float = 3.0
## Cuánto dura el modo 3D manual antes de volver solo a 2D.
@export var mode_3d_duration: float = 17.0
## StartShift se corta a los X segundos y entonces entra ShiftForm.
@export var shift_start_seconds: float = 2.6
@export var mode_switch_stun_min: float = 0.5
@export var shift_playback_speed: float = 4.0
@export var gancho_rod_playback_speed: float = 2.0
# Desde este instante del clip GanchoRod la mano se queda arriba (no baja al final)
@export var gancho_rod_freeze_tail_from: float = 2.13
# La punta de la caña siempre por encima y por delante del personaje.
@export_range(0.0, 60.0, 1.0) var rod_min_forward_deg: float = 10.0
@export_range(0.0, 90.0, 1.0) var rod_max_forward_deg: float = 40.0
@export var rod_stop_aim_from: float = 1.8
@export var rod_aim_speed: float = 10.0
var mode_switch_cooldown_left: float = 0.0
# Tiempo restante del modo 3D manual (0 = sin temporizador).
var mode_3d_time_left: float = 0.0
var stunned_left: float = 0.0
var rod_tip: Marker3D = null
var rod_pivot: Node3D = null
# Durante la cola del clip la caña queda totalmente quieta (sin slerp).
var rod_tail_held: bool = false
var rod_tail_quat: Quaternion = Quaternion.IDENTITY
var shift_animation_player: AnimationPlayer = null


@onready var camera_manager: Node = $"../CameraManager"
@onready var collider: CollisionShape3D = $Collider
@onready var _2d_camera: PhantomCamera3D = $"../CameraManager/2DCamera"
@onready var outsideCamera: PhantomCamera3D = $"../CameraManager/OutsideCamera"
@onready var insideCamera: PhantomCamera3D = $"../CameraManager/InsideCamera"

@onready var mesh: Node3D = $Mesh
@onready var mesh_ghost: Node3D = $MeshGhost
@onready var animation_player: AnimationPlayer = $AnimationPlayer

var sfx_jump: AudioStreamPlayer3D
var sfx_death: AudioStreamPlayer3D
var sfx_step: AudioStreamPlayer3D
var sfx_shift_start: AudioStreamPlayer3D
# Espera a que termine StartShift antes de arrancar ShiftForm.
var mode3d_music_timer: Timer = null
var interact_prompt: Sprite3D = null
var _step_timer: float = 0.0
const STEP_INTERVAL: float = 0.42

var cameras3D = [outsideCamera, insideCamera]
var active3DCamera = outsideCamera

var fixedZ: float

var debugMode = false

func _physics_process(delta: float) -> void:
	# Mientras la pantalla de carga esté visible, el jugador no se mueve.
	if FadeManager.is_loading:
		velocity.x = 0.0
		velocity.z = 0.0
		if not is_on_floor():
			velocity += get_gravity() * delta
		move_and_slide()
		return

	mode_switch_cooldown_left = maxf(0.0, mode_switch_cooldown_left - delta)
	stunned_left = maxf(0.0, stunned_left - delta)
	if stunned_left <= 0.0 and shift_animation_player != null and shift_animation_player.is_playing():
		shift_animation_player.stop()
	# Detectamos cambios de is_in_dialogue aunque vengan de otro script (p. ej. main.gd).
	if is_in_dialogue != _dialogue_active_last_frame:
		_set_dialogue_state(is_in_dialogue)
	_dialogue_active_last_frame = is_in_dialogue

	if is_in_dialogue:
		grapple_release_inertia = false
		grapple_release_velocity = Vector3.ZERO
		# Solo frenamos lo horizontal; la gravedad sigue para caer al suelo
		velocity.x = move_toward(velocity.x, 0.0, move_speed)
		velocity.z = move_toward(velocity.z, 0.0, move_speed)
		if not is_on_floor():
			velocity += get_gravity() * delta
		else:
			velocity.y = minf(velocity.y, 0.0)
		move_and_slide()
		# En el aire durante el diálogo, mostrar la caída en vez de la pose de salto congelada.
		if not is_on_floor():
			var fall_id := StringName("player_anims/Falling")
			if not movement3DActivated and animation_player != null and animation_player.current_animation != fall_id and animation_player.has_animation(fall_id):
				animation_player.play(fall_id, 0.15)
				current_animation = fall_id
			elif movement3DActivated and ghost_animation_player != null and ghost_animation_player.current_animation != fall_id and ghost_animation_player.has_animation(fall_id):
				ghost_animation_player.play(fall_id, 0.15)
				ghost_current_animation = fall_id
		# Si no había animación sonando, no hay animation_finished que esperar
		if dialogue_idle_pending and is_on_floor():
			var anim: AnimationPlayer = ghost_animation_player if movement3DActivated else animation_player
			if anim == null or not anim.is_playing():
				_force_dialogue_idle()
		return
		
	# Modo 3D manual: al agotarse el tiempo vuelve solo a 2D.
	# En el laberinto manda el trigger, así que no se toca.
	if mode_3d_time_left > 0.0 and movement3DActivated and not in_maze:
		mode_3d_time_left = maxf(0.0, mode_3d_time_left - delta)
		if mode_3d_time_left <= 0.0:
			changeMovementController(true)

	changeMovementController()
	if movement3DActivated:
		grapple_release_inertia = false
	
	var grapple_node = get_node_or_null("GrapplingController")
	var is_grappling: bool = grapple_node != null and grapple_node.launched
	
	#Detecta el momento al soltar el gancho
	if was_grappling and not is_grappling:
		just_released_grapple = true
		# Capturamos la velocidad del balanceo antes de que movement2D la frene.
		# Solo si el gancho llegó a balancear, en 2D. Ni el plataformeo ni el
		# modo 3D ven este estado.
		if not movement3DActivated and grapple_node != null and bool(grapple_node.get("swing_performed")):
			# "Delante" lo marca el modelo, no la tangente del péndulo: al
			# terminar el arco el balanceo ya vuelve hacia atrás.
			var front := 1.0
			if mesh != null:
				front = 1.0 if -mesh.global_transform.basis.z.x >= 0.0 else -1.0
			elif not is_zero_approx(float(facing)):
				front = signf(float(facing))
			# Inercia hacia delante, sin superar la velocidad de carrera.
			var speed := minf(absf(velocity.x) * grapple_release_scale, base_speed * 0.9)
			grapple_release_velocity = velocity
			grapple_release_velocity.x = front * speed
			grapple_release_inertia = speed > 0.1
	
	#Si toca el suelo, se acaba la inercia del gancho
	if is_on_floor():
		just_released_grapple = false
		grapple_release_inertia = false
		grapple_release_velocity = Vector3.ZERO
	
	was_grappling = is_grappling
	
	if not is_on_floor():
		if not is_grappling:
			velocity += get_gravity() * delta
			#Si caemos del borde sin saltar, se elimina un salto
			if jumpCount > 1:
				jumpCount = 1
	else:
		jumpCount = 1 if movement3DActivated else (2 if GlobalScript.double_jump_unlocked else 1)
	
	if stunned_left <= 0.0 and Input.is_action_just_pressed("Jump"):
		if debugMode:
			velocity.y = jump_velocity
			jump_replay_pending = true
			_play_sfx(sfx_jump)
		else:
			if movement3DActivated:
				if is_on_floor():
					velocity.y = jump_velocity
					jump_replay_pending = true
					_play_sfx(sfx_jump)
			else:
				if jumpCount > 0:
					jumpCount -=1
					velocity.y = jump_velocity
					# Recuperamos el control aéreo, pero conservamos velocity.x:
					# el impulso del gancho se hereda al salto.
					grapple_release_inertia = false
					jump_replay_pending = true
					_play_sfx(sfx_jump)
	
	if Input.is_action_just_pressed("Debug"):
		if debugMode:
			debugMode = false
		else:
			debugMode = true
			
	if Input.is_action_pressed("Sprint"):
			move_speed = sprint_speed
	else:
		move_speed = base_speed
		
	if movement3DActivated:
		movement3D()
	else:
		movement2D(delta)
		

	
	accion_dash()
	
	move_and_slide()
	
	_update_animation(delta, is_grappling)
	_update_swing_pose(delta, is_grappling)
	_update_step_sfx(delta)


# Gira SOLAMENTE la caña (nunca el cuerpo) hacia la lámpara, sin dejar que
# la punta pase por detrás del personaje. El pivote está entre la mano y la malla.
func _update_swing_pose(delta: float, is_grappling: bool) -> void:
	if rod_pivot == null or rod_tip == null or mesh == null:
		return
	var parent_node := rod_pivot.get_parent() as Node3D
	if parent_node == null:
		return
	# Eje Z del mundo expresado en el espacio del padre del pivote.
	var axis: Vector3 = (parent_node.global_transform.basis.inverse() * Vector3(0.0, 0.0, 1.0)).normalized()

	if not is_grappling or movement3DActivated:
		rod_tail_held = false
	elif rod_tail_held:
		# Cola del clip: bloqueo exacto, sin slerp. La punta no se mueve ni un
		# milímetro respecto al cuerpo, así la cuerda no se menea al final.
		rod_pivot.quaternion = rod_tail_quat
		return

	var clip_pos := -1.0
	if animation_player != null and animation_player.current_animation == &"player_anims/GanchoRod":
		clip_pos = animation_player.current_animation_position
	if is_grappling and not movement3DActivated and clip_pos >= gancho_rod_freeze_tail_from:
		rod_tail_quat = rod_pivot.quaternion.normalized()
		rod_tail_held = true
		rod_pivot.quaternion = rod_tail_quat
		return

	var current_angle: float = _pivot_angle(axis)
	var target_angle := 0.0
	# Dejamos de apuntar antes del congelado para que la caña ya esté en su
	# pose natural cuando se bloquea; así no hay desplazamiento final.
	if is_grappling and not movement3DActivated and clip_pos < rod_stop_aim_from:
		var gc := get_node_or_null("GrapplingController")
		if gc != null and gc.launched:
			var pivot_pos: Vector3 = rod_pivot.global_position
			var cur := Vector2(rod_tip.global_position.x - pivot_pos.x, rod_tip.global_position.y - pivot_pos.y)
			var want := Vector2(gc.target.x - pivot_pos.x, gc.target.y - pivot_pos.y)
			if cur.length_squared() > 0.0001 and want.length_squared() > 0.0001:
				# "Delante" lo marca el modelo, no la variable facing: durante el
				# balanceo esa variable puede quedar desincronizada del mesh.
				var front: float = 1.0 if -mesh.global_transform.basis.z.x >= 0.0 else -1.0
				# Ángulo hacia la lámpara medido desde "arriba" y limitado al
				# cuadrante delantero: nunca se gira la caña hacia atrás.
				var aim: float = atan2(want.x * front, maxf(want.y, 0.0))
				aim = clampf(aim, deg_to_rad(rod_min_forward_deg), deg_to_rad(rod_max_forward_deg))
				var want_world := Vector2(sin(aim) * front, cos(aim))
				target_angle = clampf(current_angle + cur.angle_to(want_world),
					-deg_to_rad(rod_max_forward_deg), deg_to_rad(rod_max_forward_deg))
	var target_q := Quaternion(axis, target_angle)
	rod_pivot.quaternion = rod_pivot.quaternion.slerp(target_q, clampf(delta * rod_aim_speed, 0.0, 1.0))


# Ángulo actual del pivote alrededor del eje Z del mundo.
func _pivot_angle(axis: Vector3) -> float:
	var q: Quaternion = rod_pivot.quaternion
	var half: float = acos(clampf(absf(q.w), -1.0, 1.0))
	return 2.0 * half * signf(q.x * axis.x + q.y * axis.y + q.z * axis.z)


# El yaw se calcula en mundo y se convierte a local con _player_yaw(),
# así funciona aunque la raíz del nivel tenga otra rotación.
# basic movement for 3D enviroment
func movement3D() -> void:
	var input_dir := Vector2.ZERO if stunned_left > 0.0 else Input.get_vector("Left", "Right", "Forward", "Back")
	# Volvemos al basis LOCAL: es el que hacía que W/A/S/D funcionara en lvl 2 y 3.
	var move_dir := (transform.basis * Vector3(input_dir.x, 0, input_dir.y)).normalized()
	if move_dir:
		velocity.x = move_dir.x * move_speed
		velocity.z = move_dir.z * move_speed
		
		if mesh_ghost != null:
			# Usamos la INPUT, no el vector de movimiento: así W/S/A/D conservan
			# su animación aunque gires la raíz del nivel.
			# El FBX mira al revés, por eso sumamos PI:
			# W -> 0 (arriba), S -> PI (abajo), D -> -PI/2 (derecha), A -> PI/2 (izquierda).
			var desired_yaw := atan2(input_dir.x, input_dir.y) + PI
			mesh_ghost.rotation.y = desired_yaw - _player_yaw()
	else:
		velocity.x = move_toward(velocity.x, 0, move_speed)
		velocity.z = move_toward(velocity.z, 0, move_speed)
		
func movement2D(delta: float) ->void:
	global_position.z = fixedZ
	var input_dir := 0.0 if stunned_left > 0.0 else Input.get_axis("Left", "Right")
	#var move_dir := (transform.basis * Vector3(input_dir.x, 0, input_dir.y)).normalized()
	if not is_zero_approx(input_dir):
		facing = 1 if input_dir > 0.0 else -1
		
	#Busca si el nodo del gancho está en uso
	var grapple_node = get_node_or_null("GrapplingController")
	var is_grappling:bool = grapple_node != null and grapple_node.launched
	
	if is_grappling:
		#Sin control durante el balanceo: el gancho define la trayectoria
		velocity.z = 0.0
		return
	
	#var input_dir := Input.get_axis("Left", "Right")
	# Convertimos la entrada a eje X del mundo según la vista de la cámara 2D.
	# En lvl 4 la cámara mira al revés, así que "derecha" es -X.
	var world_input := input_dir * _screen_x_axis()
	
	if not is_zero_approx(input_dir):
		# facing queda en coordenadas de mundo (+1 = +X, -1 = -X).
		facing = 1 if world_input > 0.0 else -1
		
		# facing 1 = +X, facing -1 = -X.
		if mesh != null:
			# En mundo: +X = -90°, -X = +90°.
			var desired_yaw := -float(facing) * PI / 2.0
			mesh.rotation.y = desired_yaw - _player_yaw()
	
	if grapple_release_inertia:
		# Inercia exclusiva del gancho: el impulso restante se mantiene si no
		# pulsas nada, pero izquierda/derecha recuperan el control en el aire.
		grapple_release_velocity.x = move_toward(
			grapple_release_velocity.x, 0.0, grapple_release_drag * delta)
		if is_zero_approx(input_dir):
			velocity.x = grapple_release_velocity.x
		else:
			var target_speed := world_input * (move_speed + dash_velocity)
			var accel := air_control_accel
			if signf(world_input) != signf(velocity.x):
				accel = air_brake_accel
			velocity.x = move_toward(velocity.x, target_speed, accel * delta)
		velocity.z = 0.0
		return
		
	if not is_zero_approx(input_dir):
		if is_on_floor():
			#En el suelo, el movimiento es instantáneo
			velocity.x = world_input * (move_speed + dash_velocity)
		else:
			#En el aire
			var target_speed = world_input * (move_speed + dash_velocity)
			#Si venimos del gancho y pulsamos la dirección contraria al movimiento
			if just_released_grapple and not is_zero_approx(velocity.x) and signf(world_input) != signf(velocity.x):
				# Frenado, se reduce la velocidad actual hasta 0
				velocity.x = move_toward(velocity.x, 0.0, air_brake_accel * delta)
				#Si ya hemos frenado casi del todo, quitamos el estado para que pueda girar con normalidad
				if absf(velocity.x) < 0.1:
					just_released_grapple = false
			else:
				#Control aéreo normal
				velocity.x = move_toward(velocity.x, target_speed, air_control_accel)
	# frenada
	else:
		velocity.x = move_toward(velocity.x, 0, move_speed)
	velocity.z = 0.0
		

# alternate the movement of the player for 2D and 3D and the camera view
func changeMovementController(force: bool = false) -> void:
	
	# Dentro del maze la cámara y el modo 3D los fijan los triggers
	if in_maze:
		return

	# Cooldown entre cambios de dimensión (3 s por defecto).
	# force = true lo usa el temporizador de 10 s para volver a 2D.
	if not force and mode_switch_cooldown_left > 0.0:
		return

	if not force and not Input.is_action_just_pressed("ChangePerpective"):
		return

	# El cambio 2D -> 3D solo se permite con los pies en el suelo.
	# Volver de 3D a 2D sí se puede hacer en el aire.
	if not movement3DActivated and not is_on_floor():
		return
		
	if camera_manager and camera_manager.has_method("updateCamera"):
		camera_manager.updateCamera()

	var entering_3d: bool = not movement3DActivated
		
	if movement3DActivated:
		movement3DActivated = false
		mode_3d_time_left = 0.0
		if mode3d_music_timer != null:
			mode3d_music_timer.stop()
		_stop_sfx(sfx_shift_start)
		MusicManager.set_3d_mode_music(false)
		
		global_position = original_position
		
		#Borra toda velocidad 3D para no salir del plano 2D
		velocity = Vector3.ZERO
		
		ghost_current_animation = &""
		
		#Recupera el modelo 3D y lo mete como hijo de player
		if mesh: 
			var parent_scene = get_tree().current_scene
			mesh.reparent(self)
			#Se alinea de nuevo con el centro del personaje
			mesh.position = Vector3.ZERO
			var desired_yaw := -float(facing) * PI / 2.0
			mesh.rotation = Vector3(0.0, desired_yaw - _player_yaw(), 0.0)
			mesh.visible = true
		if mesh_ghost:
			mesh_ghost.visible = false
	else:
		movement3DActivated = true
		# La cuenta atrás empieza con el cambio 2D -> 3D.
		mode_3d_time_left = mode_3d_duration
		# Pausa la música ambiente; ShiftForm entra al acabar StartShift.
		MusicManager.pause_ambient_for_3d()
		original_position = global_position
		if animation_player:
			animation_player.stop()
		current_animation = &""
		#Dejamos el modelo 2D estático en el mundo
		if mesh:
			var parent_scene = get_tree().current_scene
			#Sacamos el mesh del parent y lo colgamos de la raíz de la escena
			mesh.reparent(parent_scene, true)
			mesh.visible = true
		if mesh_ghost:
			mesh_ghost.visible = true
			
	GlobalScript.set_3d_mode(movement3DActivated)

	# Aturdimiento: Shift se reproduce sobre el cuerpo 2D, aunque el mesh se
	# haya reparentado a la raíz de la escena al pasar a 3D.
	mode_switch_cooldown_left = mode_switch_cooldown
	current_animation = &""
	# Solo al cambiar 2D -> 3D, junto con la animación Shift.
	if entering_3d:
		_play_sfx(sfx_shift_start)
		_schedule_shift_form_music()
	if shift_animation_player != null and shift_animation_player.has_animation(&"player_anims/Shift"):
		var speed := maxf(shift_playback_speed, 0.01)
		var clip := shift_animation_player.get_animation(&"player_anims/Shift")
		# Al volver a 2D la animación de mareo se repite en bucle hasta
		# que termine el tiempo de aturdimiento (2 s más).
		clip.loop_mode = (Animation.LOOP_LINEAR if not entering_3d else Animation.LOOP_NONE)
		shift_animation_player.play(&"player_anims/Shift", 0.0, speed)
		stunned_left = clip.length / speed
	else:
		stunned_left = mode_switch_stun_min

	# Al volver a 2D el mareo dura 1 s más.
	if not entering_3d:
		stunned_left += 1.0

func _ready() -> void:
	
	fixedZ = global_position.z
	
	#Conectamos las señales de dialogic para congelar al jugador
	Dialogic.timeline_started.connect(_on_dialogic_started)
	Dialogic.timeline_ended.connect(_on_dialogic_ended)

	# Temporizador para esperar a que acabe el ciclo de la animación en curso.
	# Los clips en bucle (Running/Falling/Gancho) NO emiten animation_finished.
	dialogue_idle_timer = Timer.new()
	dialogue_idle_timer.name = "DialogueIdleTimer"
	dialogue_idle_timer.one_shot = true
	dialogue_idle_timer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(dialogue_idle_timer)
	dialogue_idle_timer.timeout.connect(_on_dialogue_idle_timer_timeout)
	_dialogue_active_last_frame = is_in_dialogue
	
	#Comprobamos si venimos de un cambio de nivel
	if GlobalScript.use_next_spawn:
		global_position = GlobalScript.next_spawn_pos
		GlobalScript.use_next_spawn = false
	
	#Si no, usamos el checkpoint como siempre
	elif GlobalScript.checkpoint_pos != Vector3(-999, -999, -999):
		global_position = GlobalScript.checkpoint_pos
		
	movement3DActivated = false
	mode_3d_time_left = 0.0
	original_position = global_position

	# Al cargar/reiniciar el nivel siempre se vuelve a la música ambiente.
	MusicManager.set_3d_mode_music(false)
	if mode3d_music_timer != null:
		mode3d_music_timer.stop()
	
	if mesh: 
		mesh.visible = true
	if mesh_ghost:
		mesh_ghost.visible = false
		
	GlobalScript.set_3d_mode(false)
	
	_setup_animations()
	_setup_ghost_model()
	_setup_rod()
	_setup_shift_player()
	_setup_sfx()
	_setup_mode3d_music_timer()
	_setup_interact_prompt()
	_setup_double_jump_unlock()
	
	# Seguro: si Falling termina antes de tocar suelo, se reinicia desde el frame 0.
	if animation_player != null:
		animation_player.animation_finished.connect(_on_animation_finished)
	if ghost_animation_player != null:
		ghost_animation_player.animation_finished.connect(_on_ghost_animation_finished)
		
func _setup_animations() -> void:
	if animation_player == null:
		return
	var lib := animation_player.get_animation_library("player_anims")
	if lib == null:
		return
	# Por si al reimportar los FBX se regeneran los .res con rutas "Armature/...",
	# las dejamos como "Skeleton3D:..." que es lo que tiene el modelo del jugador
	for anim_name in lib.get_animation_list():
		var clip := lib.get_animation(anim_name)
		for i in clip.get_track_count():
			var p := String(clip.track_get_path(i))
			var fixed := p.replace("Armature_001/", "").replace("Armature/", "")
			if fixed != p:
				clip.track_set_path(i, NodePath(fixed))
	var looping: Array[StringName] = [&"Neutral Idle", &"Running", &"Gancho", &"Falling"]
	for anim_name in looping:
		if lib.has_animation(anim_name):
			lib.get_animation(anim_name).loop_mode = 1
	# El salto se reproduce una sola vez; al terminar pasa a Falling
	if lib.has_animation(&"Jumping"):
		lib.get_animation(&"Jumping").loop_mode = 0

	# GanchoRod: animación de la caña (es la correcta, no Gancho)
	var rod_fbx := load("res://Assets/Anims/GanchoRod.fbx") as PackedScene
	if rod_fbx != null:
		var inst := rod_fbx.instantiate()
		var src := _first_animation_player(inst)
		if src != null and src.has_animation(&"Scene"):
			var clip := src.get_animation(&"Scene").duplicate(true) as Animation
			# Rutas relativas al esqueleto del jugador. La caña cuelga ahora de
			# un pivote para poder girarla sin mover al personaje.
			for i in clip.get_track_count():
				var p := String(clip.track_get_path(i)).replace("Armature/", "")
				p = p.replace("Skeleton3D/Cube_061/Cube_061", "Skeleton3D/Cube_061/RodPivot/Cube_061")
				clip.track_set_path(i, NodePath(p))
			# Congelamos la cadera en su posición inicial: el clip deja de
			# arrastrar al personaje ("efecto viento") y solo anima los brazos.
			for i in clip.get_track_count():
				var p := String(clip.track_get_path(i))
				if p.contains("mixamorig_Hips") and clip.track_get_type(i) == 1:
					var base_pos := Vector3.ZERO
					if clip.track_get_key_count(i) > 0:
						base_pos = clip.track_get_key_value(i, 0) as Vector3
					for k in clip.track_get_key_count(i):
						clip.track_set_key_value(i, k, base_pos)
			# La caña se escala a 0 en t=2.21: quitamos SOLO esa pista para
			# que siga visible y se mueva con la mano durante el balanceo.
			for i in range(clip.get_track_count() - 1, -1, -1):
				var p := String(clip.track_get_path(i))
				if p.contains("Cube_061") and clip.track_get_type(i) == 3:
					clip.remove_track(i)
			# El clip conserva duración y pistas, pero desde 2.13s la mano/caña
			# se quedan arriba: se quitan las claves del tramo final y se deja
			# una clave final con la misma pose para que no haya movimiento.
			for i in clip.get_track_count():
				var key_count := clip.track_get_key_count(i)
				if key_count == 0:
					continue
				var ref_k := -1
				for k in key_count:
					if clip.track_get_key_time(i, k) <= gancho_rod_freeze_tail_from:
						ref_k = k
					else:
						break
				if ref_k < 0:
					ref_k = 0
				var ref_value: Variant = clip.track_get_key_value(i, ref_k)
				for k in range(key_count - 1, ref_k, -1):
					clip.track_remove_key(i, k)
				if clip.track_get_key_count(i) > 0 and clip.track_get_key_time(i, clip.track_get_key_count(i) - 1) < clip.length:
					clip.track_insert_key(i, clip.length, ref_value)
			# Si se repitiera, volvería a aparecer el movimiento de mano abajo.
			clip.loop_mode = Animation.LOOP_NONE
			lib.add_animation(&"GanchoRod", clip)
		inst.free()

	# Shift: animación de "aturdido" al cambiar de dimensión
	var shift_fbx := load("res://Assets/Anims/Shift.fbx") as PackedScene
	if shift_fbx != null:
		var inst2 := shift_fbx.instantiate()
		var src2 := _first_animation_player(inst2)
		if src2 != null and src2.has_animation(&"mixamo_com"):
			var clip2 := src2.get_animation(&"mixamo_com").duplicate(true) as Animation
			clip2.loop_mode = 0
			lib.add_animation(&"Shift", clip2)
		inst2.free()

func _first_animation_player(node: Node) -> AnimationPlayer:
	if node is AnimationPlayer:
		return node
	for c in node.get_children():
		var found := _first_animation_player(c)
		if found != null:
			return found
	return null


func _first_skeleton(node: Node) -> Skeleton3D:
	if node is Skeleton3D:
		return node
	for c in node.get_children():
		var found := _first_skeleton(c)
		if found != null:
			return found
	return null


func _setup_rod() -> void:
	if mesh == null or rod_tip != null:
		return
	var skeleton := _first_skeleton(mesh)
	if skeleton == null:
		return
	var rod_scene := load("res://Assets/Anims/GanchoRod.fbx") as PackedScene
	if rod_scene == null:
		return
	var inst := rod_scene.instantiate()
	# Se usa la malla del propio FBX animado: trae la transformación correcta
	# respecto al hueso mixamorig_RightForeArm. caña.fbx tiene un offset de ~-50
	# en Z que, al reparentarlo, deja la caña girando lejos de la mano.
	var rod_mesh := inst.get_node_or_null("Armature/Skeleton3D/Cube_061/Cube_061") as MeshInstance3D
	if rod_mesh == null:
		inst.free()
		return
	var attach := BoneAttachment3D.new()
	attach.name = "Cube_061"
	attach.bone_name = "mixamorig_RightForeArm"
	skeleton.add_child(attach)
	# Pivote entre el hueso y la malla: permite girar solo la caña.
	var pivot := Node3D.new()
	pivot.name = "RodPivot"
	attach.add_child(pivot)
	rod_mesh.owner = null
	rod_mesh.reparent(pivot, false)
	var marker := Marker3D.new()
	marker.name = "RodTip"
	rod_mesh.add_child(marker)
	if rod_mesh.mesh != null:
		var aabb := rod_mesh.mesh.get_aabb()
		var cx := aabb.position.x + aabb.size.x * 0.5
		var cy := aabb.position.y + aabb.size.y * 0.5
		var end_a := Vector3(cx, cy, aabb.position.z)
		var end_b := Vector3(cx, cy, aabb.position.z + aabb.size.z)
		# La punta es el extremo más alejado del hueso al que va enganchada
		marker.position = end_b if (rod_mesh.transform * end_b).length() > (rod_mesh.transform * end_a).length() else end_a
	rod_tip = marker
	rod_pivot = pivot
	# La caña solo se ve mientras se reproduce la animación de gancho.
	pivot.visible = false
	var scene_owner := skeleton.owner
	attach.owner = scene_owner
	pivot.owner = scene_owner
	rod_mesh.owner = scene_owner
	marker.owner = scene_owner
	inst.free()


func _setup_shift_player() -> void:
	if mesh == null or animation_player == null or shift_animation_player != null:
		return
	var model := mesh.get_node_or_null("Neutral Idle")
	if model == null:
		return
	shift_animation_player = AnimationPlayer.new()
	shift_animation_player.name = "ShiftAnimationPlayer"
	mesh.add_child(shift_animation_player)
	shift_animation_player.root_node = shift_animation_player.get_path_to(model)
	var lib := animation_player.get_animation_library("player_anims")
	if lib != null:
		shift_animation_player.add_animation_library("player_anims", lib.duplicate(true))


func _setup_ghost_model() -> void:
	if mesh_ghost == null or animation_player == null:
		return
	if mesh_ghost.get_child_count() > 0:
		return  # Ya hay un modelo dentro (por si lo pusiste a mano en la escena)
	
	# Copia del personaje dentro del ghost
	var model := CHARACTER_MODEL.instantiate() as Node3D
	model.name = "Neutral Idle"
	mesh_ghost.add_child(model)
	
	# Copia exacta del transform del modelo normal:
	# escala 0.13, offset en Y y giro del FBX.
	var source_model := mesh.get_node_or_null("Neutral Idle") as Node3D
	if source_model == null and mesh.get_child_count() > 0:
		source_model = mesh.get_child(0) as Node3D
	if source_model != null:
		model.transform = source_model.transform
	
	_make_ghost_transparent(model, ghost_alpha)
	
	# Su propio AnimationPlayer, apuntando a ese modelo
	ghost_animation_player = AnimationPlayer.new()
	ghost_animation_player.name = "GhostAnimationPlayer"
	mesh_ghost.add_child(ghost_animation_player)
	ghost_animation_player.root_node = ghost_animation_player.get_path_to(model)
	
	# La MISMA librería (los 5 clips ya están normalizados por _setup_animations)
	var lib := animation_player.get_animation_library("player_anims")
	if lib != null:
		ghost_animation_player.add_animation_library("player_anims", lib.duplicate(true))

func _ghost_material(mat: BaseMaterial3D, alpha: float) -> BaseMaterial3D:
	# Duplicamos para no tocar el material del modelo original
	var copy := mat.duplicate(true) as BaseMaterial3D
	copy.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	copy.albedo_color.a = alpha
	copy.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_ALWAYS
	return copy


func _make_ghost_transparent(node: Node, alpha: float) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		
		# Si tuviera un material global puesto a mano
		var override := mi.material_override as BaseMaterial3D
		if override != null:
			mi.material_override = _ghost_material(override, alpha)
		
		# Materiales por superficie (los del FBX)
		if mi.mesh != null:
			for i in mi.mesh.get_surface_count():
				var mat := mi.get_surface_override_material(i) as BaseMaterial3D
				if mat == null:
					mat = mi.mesh.surface_get_material(i) as BaseMaterial3D
				if mat != null:
					mi.set_surface_override_material(i, _ghost_material(mat, alpha))
		
		# Evitamos que projete una sombra sólida
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	
	# El esqueleto tiene mallas dentro, así que recorremos los hijos
	for child in node.get_children():
		_make_ghost_transparent(child, alpha)


func _on_animation_finished(anim_name: StringName) -> void:
	if is_dead:
		return
	if is_in_dialogue:
		if is_on_floor():
			_force_dialogue_idle()
		else:
			_schedule_dialogue_idle()
		return
	if is_on_floor():
		return
	if anim_name == StringName("player_anims/Falling"):
		animation_player.play(anim_name, 0.0)


func _on_ghost_animation_finished(anim_name: StringName) -> void:
	if is_dead or ghost_animation_player == null:
		return
	if is_in_dialogue:
		if is_on_floor():
			_force_dialogue_idle()
		else:
			_schedule_dialogue_idle()
		return
	if is_on_floor():
		return
	if anim_name == StringName("player_anims/Falling"):
		ghost_animation_player.play(anim_name, 0.0)


func _update_animation(delta: float, is_grappling: bool) -> void:
	if is_dead or is_in_dialogue or stunned_left > 0.0:
		return
	if animation_player == null:
		return
	
	# Cada salto (incluido el doble) reinicia Jumping desde el frame 0.
	var force_replay := false
	if jump_replay_pending:
		jump_replay_pending = false
		force_replay = true
	
	var speed := Vector2(velocity.x, velocity.z).length()
	var anim_name: StringName
	if not movement3DActivated and is_grappling:
		anim_name = &"GanchoRod"
	elif not is_on_floor() and (force_replay or velocity.y > 0.0):
		# Subiendo: Jumping. En el doble salto velocity.y vuelve a ser positivo,
		# así que este bloque se repite correctamente.
		anim_name = &"Jumping"
	elif not is_on_floor():
		# Bajando: Falling, tanto tras el primer salto como tras el doble.
		anim_name = &"Falling"
	elif speed > 0.5:
		anim_name = &"Running"
	else:
		anim_name = &"Neutral Idle"
	
	# La caña aparece solo durante la animación de gancho.
	if rod_pivot != null:
		rod_pivot.visible = (anim_name == &"GanchoRod")

	var anim_id := StringName("player_anims/" + String(anim_name))
	if not animation_player.has_animation(anim_id):
		return
	
	if not movement3DActivated:
		# Modo 2D: se anima el mesh que sigue al jugador.
		# GanchoRod va más rápido para que el balanceo empiece antes.
		var anim_speed := gancho_rod_playback_speed if anim_name == &"GanchoRod" else 1.0
		if force_replay:
			animation_player.play(anim_id, 0.0, anim_speed)
			current_animation = anim_id
		elif anim_id != current_animation:
			animation_player.play(anim_id, 0.15, anim_speed)
			current_animation = anim_id
	else:
		# Modo 3D: se anima el ghost. Aquí no existe el gancho.
		if ghost_animation_player != null and anim_name != &"Gancho":
			if force_replay:
				ghost_animation_player.play(anim_id, 0.0)
				ghost_current_animation = anim_id
			elif anim_id != ghost_current_animation:
				ghost_animation_player.play(anim_id, 0.15)
				ghost_current_animation = anim_id


func accion_dash():
	if stunned_left > 0.0:
		return
	if Input.is_action_just_pressed("Dash"):
		grapple_release_inertia = false
		dash_velocity = dash
		if tween:
			tween.stop()
		tween = create_tween()
		tween.tween_property(self, "dash_velocity", 0, 0.2).set_ease(Tween.EASE_OUT)


func _setup_double_jump_unlock() -> void:
	if GlobalScript.double_jump_unlocked:
		return
	var area := get_tree().current_scene.get_node_or_null("unlock_double_jump/Area3D") as Area3D
	if area != null and not area.body_entered.is_connected(_on_unlock_double_jump_entered):
		area.body_entered.connect(_on_unlock_double_jump_entered)


func _on_unlock_double_jump_entered(body: Node3D) -> void:
	if body != self or GlobalScript.double_jump_unlocked:
		return
	GlobalScript.double_jump_unlocked = true
	Dialogic.start("lvl2_unlock_double_jump")


func _setup_interact_prompt() -> void:
	if interact_prompt != null:
		return
	var tex := load("res://Diseño2D/Botones de Interacción/E PNG INTERACCION.png") as Texture2D
	if tex == null:
		return
	interact_prompt = Sprite3D.new()
	interact_prompt.name = "InteractPrompt"
	interact_prompt.texture = tex
	# Siempre mira a la cámara y se dibuja por encima del escenario.
	interact_prompt.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	interact_prompt.no_depth_test = true
	# Alto en el mundo configurable, manteniendo la proporción del PNG.
	interact_prompt.pixel_size = interact_prompt_height / maxf(float(tex.get_height()), 1.0)
	interact_prompt.visible = false
	add_child(interact_prompt)


func _process(_delta: float) -> void:
	if interact_prompt == null:
		return
	# InteractorManager solo mantiene las áreas que contienen de verdad al jugador.
	var areas: Array = InteractorManager.activeAreas
	var show_prompt := areas.size() > 0 and not is_dead and not is_in_dialogue and InteractorManager.canInteract
	interact_prompt.visible = show_prompt
	if show_prompt:
		# El PNG se coloca dentro de la InteractionArea más cercana,
		# no encima del jugador.
		interact_prompt.global_position = _interaction_area_center(areas[0])


func _interaction_area_center(area: Node3D) -> Vector3:
	# Usar el centro de la CollisionShape3D, no el origen del Area3D
	# (en lvl_3_2 los nodos están muy desplazados respecto a su shape).
	for child in area.get_children():
		if child is CollisionShape3D and child.shape != null:
			return (child as Node3D).global_position
	return area.global_position


func _setup_sfx() -> void:
	sfx_jump = _create_sfx_player("SFXJump", "res://Assets/SFX/Jump.mp3")
	sfx_death = _create_sfx_player("SFXDeath", "res://Assets/SFX/Death.mp3")
	sfx_step = _create_sfx_player("SFXStep", "res://Assets/SFX/FisherStep.mp3")
	sfx_shift_start = _create_sfx_player("SFXShiftStart", "res://Assets/SFX/StartShift.mp3")
	# El cambio de cámara aleja mucho el listener 3D: que suene siempre a
	# volumen completo, sin atenuarse por distancia.
	sfx_shift_start.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
	# Salto y StartShift más flojos (0 dB es el volumen original).
	sfx_jump.volume_db = -3.0
	sfx_shift_start.volume_db = -3.0


func _setup_mode3d_music_timer() -> void:
	if mode3d_music_timer != null:
		return
	mode3d_music_timer = Timer.new()
	mode3d_music_timer.name = "Mode3DMusicTimer"
	mode3d_music_timer.one_shot = true
	mode3d_music_timer.timeout.connect(_on_mode3d_music_timer_timeout)
	add_child(mode3d_music_timer)


# StartShift suena primero; a los 2.6 s se corta y arranca ShiftForm.
func _schedule_shift_form_music() -> void:
	if mode3d_music_timer == null:
		_stop_sfx(sfx_shift_start)
		MusicManager.start_3d_form_music()
		return
	mode3d_music_timer.start(maxf(shift_start_seconds, 0.05))


func _on_mode3d_music_timer_timeout() -> void:
	# Corta StartShift a los 2.6 s y entra ShiftForm.
	_stop_sfx(sfx_shift_start)
	if movement3DActivated and not in_maze:
		MusicManager.start_3d_form_music()


func _create_sfx_player(node_name: String, path: String) -> AudioStreamPlayer3D:
	var p := AudioStreamPlayer3D.new()
	p.name = node_name
	p.stream = load(path)
	p.max_distance = 30.0
	p.bus = &"SFX"
	add_child(p)
	return p


func _play_sfx(player_node: AudioStreamPlayer3D) -> void:
	if player_node == null or player_node.stream == null:
		return
	if DisplayServer.get_name() == "headless":
		return
	player_node.play()


func _stop_sfx(player_node: AudioStreamPlayer3D) -> void:
	if player_node != null and player_node.playing:
		player_node.stop()


func _update_step_sfx(delta: float) -> void:
	if is_dead or stunned_left > 0.0 or not is_on_floor():
		_step_timer = 0.0
		_stop_sfx(sfx_step)
		return
	var speed := Vector2(velocity.x, velocity.z).length()
	if speed < 0.5:
		_step_timer = 0.0
		_stop_sfx(sfx_step)
		return
	_step_timer -= delta
	if _step_timer <= 0.0:
		_play_sfx(sfx_step)
		var interval := STEP_INTERVAL
		if move_speed >= sprint_speed:
			interval = STEP_INTERVAL * 0.75
		_step_timer = interval

func die(play_death_sfx: bool = true)->void:
	if is_dead:
		return
	is_dead = true
	_stop_sfx(sfx_step)
	if interact_prompt != null:
		interact_prompt.visible = false
	if play_death_sfx:
		_play_sfx(sfx_death)
	
	#Detén al jugador para que no siga interactuando
	set_physics_process(false)
	set_process(false)
	velocity = Vector3.ZERO
	
	#Desactiva la colisión para que no dispare más body_entered
	if collider:
		collider.set_deferred("disabled", true)
		
	# Espera un frame para que terminen las señales de este frame
	await get_tree().process_frame
	
	#Recarga la escena con fade a negro y fade de vuelta
	FadeManager.transition(_reload_current_scene)


func _reload_current_scene() -> void:
	get_tree().reload_current_scene()

#func _on_area_3d_body_entered(body: Node3D) -> void:
	#if active3DCamera == outsideCamera:
		#outsideCamera.priority = 0
		#active3DCamera = insideCamera
	#else:
		#insideCamera.priority = 0
		#active3DCamera = outsideCamera

	#active3DCamera.priority = 1
	
func _getMovement3DActive():
	return movement3DActivated
	
func _on_dialogic_started() -> void:
	_set_dialogue_state(true)


func _on_dialogic_ended() -> void:
	_set_dialogue_state(false)


# Punto único de entrada. También lo llama _physics_process si otro script
# (main.gd, por ejemplo) escribe is_in_dialogue directamente.
func _set_dialogue_state(active: bool) -> void:
	if is_in_dialogue == active:
		return

	is_in_dialogue = active
	if active:
		# Si estaba subiendo (salto), corta la subida y deja que caiga.
		if not is_on_floor():
			velocity.y = minf(velocity.y, 0.0)
		dialogue_idle_pending = true
		# Frenamos solo lo horizontal; velocity.y se conserva para caer al suelo.
		velocity.x = 0
		velocity.z = 0
		_schedule_dialogue_idle()
	else:
		dialogue_idle_pending = false
		current_animation = &""
		ghost_current_animation = &""
		if dialogue_idle_timer != null:
			dialogue_idle_timer.stop()


# Running/Falling/Gancho son loops y nunca emiten animation_finished.
# Esperamos a que acabe el ciclo que ya estaba sonando y entonces pasamos a idle.
func _schedule_dialogue_idle() -> void:
	if not is_in_dialogue or not dialogue_idle_pending:
		return
	if dialogue_idle_timer == null:
		_force_dialogue_idle()
		return

	dialogue_idle_timer.stop()

	var anim: AnimationPlayer = ghost_animation_player if movement3DActivated else animation_player
	if anim == null or not anim.is_playing() or anim.current_animation == StringName():
		_force_dialogue_idle()
		return

	var clip: Animation = anim.get_animation(anim.current_animation)
	if clip == null:
		_force_dialogue_idle()
		return

	# Lo que queda del ciclo actual (mínimo un frame para no cortarlo).
	var remaining := maxf(clip.length - anim.current_animation_position, 0.03)
	dialogue_idle_timer.start(remaining)


func _on_dialogue_idle_timer_timeout() -> void:
	if not is_in_dialogue or not dialogue_idle_pending:
		return
	if not is_on_floor():
		# Seguimos cayendo; al aterrizar se fuerza el idle en el próximo ciclo.
		_schedule_dialogue_idle()
		return
	_force_dialogue_idle()


func _force_dialogue_idle() -> void:
	if not is_in_dialogue or not is_on_floor():
		return

	var idle_id := StringName("player_anims/Neutral Idle")
	if not movement3DActivated:
		if animation_player != null:
			animation_player.play(idle_id, 0.15)
			current_animation = idle_id
	else:
		if ghost_animation_player != null:
			ghost_animation_player.play(idle_id, 0.15)
			ghost_current_animation = idle_id

	dialogue_idle_pending = false
	if dialogue_idle_timer != null:
		dialogue_idle_timer.stop()
	

func enter_maze_3d() -> void:
	in_maze = true
	# En el laberinto el 3D lo controla el trigger, no el temporizador.
	mode_3d_time_left = 0.0
	if mode3d_music_timer != null:
		mode3d_music_timer.stop()
	_stop_sfx(sfx_shift_start)
	MusicManager.set_3d_mode_music(true)

	# El trigger manda: aunque ya estuvieras en 3D por la E, va la cámara del maze
	if camera_manager and camera_manager.has_method("set_inside_3d_camera"):
		camera_manager.set_inside_3d_camera()

	if movement3DActivated:
		# Ya veníamos en 3D: recupera el plano 2D que guardó la E
		saved_2d_z = original_position.z
		return

	# Guardamos la Z actual del plano 2D
	saved_2d_z = global_position.z

	movement3DActivated = true

	if animation_player:
		animation_player.stop()
	current_animation = &""

	if mesh:
		var parent_scene = get_tree().current_scene
		mesh.reparent(parent_scene, true)
		mesh.visible = true
	if mesh_ghost:
		mesh_ghost.visible = true

	GlobalScript.set_3d_mode(true)

func exit_maze_2d() -> void:
	if not movement3DActivated: return
	
	in_maze = false
	
	movement3DActivated = false
	mode_3d_time_left = 0.0
	if mode3d_music_timer != null:
		mode3d_music_timer.stop()
	_stop_sfx(sfx_shift_start)
	MusicManager.set_3d_mode_music(false)
	
	# Usamos la Z que guardamos al entrar al laberinto
	var new_pos = global_position
	new_pos.z = saved_2d_z 
	global_position = new_pos
	original_position = new_pos # Actualizamos la referencia
	
	velocity = Vector3.ZERO
	ghost_current_animation = &""
	
	if mesh:
		var parent_scene = get_tree().current_scene
		mesh.reparent(self)
		mesh.position = Vector3.ZERO
		var desired_yaw := -float(facing) * PI / 2.0
		mesh.rotation = Vector3(0.0, desired_yaw - _player_yaw(), 0.0)
		mesh.visible = true
	if mesh_ghost:
		mesh_ghost.visible = false
		
	if camera_manager and camera_manager.has_method("set_2d_camera"):
		camera_manager.set_2d_camera()
		
	GlobalScript.set_3d_mode(false)

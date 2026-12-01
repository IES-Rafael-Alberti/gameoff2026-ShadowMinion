extends Node3D

@export_file("*.dtl") var dialogo: String
var played = false

@onready var area_3d: Area3D = $Area3D


func _on_area_3d_body_entered(body: Node3D) -> void:
	if body.is_in_group("player") and played == false:
		if dialogo.is_empty():
			push_warning("No se ha asignado un timeline de Dialogic.")
			return
		# Si ya se reprodujo en una vida anterior (incluso tras morir y
		# volver al checkpoint), no se vuelve a lanzar.
		if GlobalScript.is_dialog_played(dialogo):
			played = true
			return
		played = true
		GlobalScript.mark_dialog_played(dialogo)
		Dialogic.start(dialogo)
		await Dialogic.timeline_ended


func _ready() -> void:
	await get_tree().physics_frame
	await get_tree().physics_frame
	# Persistencia entre muertes/reapariciones: si ya se vio, no se dispara.
	if GlobalScript.is_dialog_played(dialogo):
		played = true
		return
	for body in area_3d.get_overlapping_bodies():
		_on_area_3d_body_entered(body)

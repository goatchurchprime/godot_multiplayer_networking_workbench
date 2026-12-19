extends SceneTree

# Redirect the workbench's user://logrec.dat before exercising the recording UI.
func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if FileAccess.file_exists("user://logrec.dat"):
		push_error("Run in a fresh XDG_DATA_HOME to preserve the existing recording")
		quit(1)
		return
	var main := (load("res://Main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await process_frame
	var pc := main.get_node("NetworkGateway/VBox/PlayerConnections")
	var player: Node = pc.LocalPlayer
	player.mousedraggingplayer = false
	player.position = Vector2(15, 90)
	player.get_node("Label").text = "Recorded"
	await create_timer(0.1).timeout
	pc._on_log_rec_toggled(true)
	await create_timer(0.2).timeout
	player.position = Vector2(100, 160)
	player.get_node("Label").text = "Renamed"
	await create_timer(0.8).timeout
	pc._on_log_rec_toggled(false)
	player.position = Vector2.ZERO
	player.get_node("Label").text = "Live"
	await create_timer(0.1).timeout
	var controls := main.get_node("NetworkGateway/VBox/DoppelgangerPanel/hbox/VBox_enable")
	controls.get_node("chooselogrec").select(1)
	controls.get_node("DoppelgangerEnable").button_pressed = true
	var replay: Node = pc.LocalPlayerFrame.doppelgangernode
	assert(replay.playername() == "Recorded" and replay.position == Vector2(15, 249))
	player.get_node("Label").text = "Live2"
	await create_timer(0.7).timeout
	assert(replay.playername() == "Renamed" and replay.position == Vector2(100, 179))
	await create_timer(0.65).timeout
	assert(pc.LocalPlayerFrame.doppelgangernode == null)
	print("PASS recorded setup, motion, rename and replay completion")
	main.queue_free()
	await process_frame
	quit()

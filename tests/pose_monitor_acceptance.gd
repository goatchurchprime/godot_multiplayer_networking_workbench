extends SceneTree


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var main := (load("res://Main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await process_frame
	var gateway := main.get_node("NetworkGateway")
	gateway.show()
	var pc: Node = gateway.PlayerConnections
	var monitor: Node = pc._pose_monitor
	var rate := monitor.get_node("Rate/Slider") as HSlider
	var outgoing := monitor.get_node("Outgoing") as Label
	var incoming := monitor.get_node("Incoming") as Label
	assert(rate.value == 30 and is_equal_approx(pc.LocalPlayerFrame.minframeseconds, 1.0 / 30.0))
	gateway.DoppelgangerPanel.get_node("hbox/VBox_netdrop/netdroppc").text = "0"
	gateway.DoppelgangerPanel.get_node("hbox/VBox_netdelay/netdelayadd").text = "0"
	await pc._on_Doppelganger_toggled(true)
	var mirror: Node = pc.LocalPlayerFrame.doppelgangernode
	pc.PlayerList.select(mirror.get_index())
	pc._on_PlayerList_item_selected(mirror.get_index())
	rate.value = 10
	assert(is_equal_approx(pc.LocalPlayerFrame.minframeseconds, 0.1))
	var start := Time.get_ticks_usec()
	while Time.get_ticks_usec() - start < 2300000:
		await process_frame
	print(outgoing.text, " / ", incoming.text, " / panel ", gateway.get_global_rect())
	assert(outgoing.text.contains("TX 0.0 kbit/s") and not outgoing.text.contains(" 0 B/pose"))
	assert(incoming.text.contains("RTT —") and incoming.text.contains("RTC queue —"))
	assert(monitor._incoming_hz.to_float() >= 8 and monitor._incoming_hz.to_float() <= 12)
	assert(monitor._pending.is_empty())
	var receiver := mirror.get_node("PlayerFrame")
	assert(receiver._headroom_ms > 0 and receiver._headroom_ms < 250)
	pc.updateplayerlist()
	assert(pc.PlayerList.selected == mirror.get_index())
	assert(is_equal_approx(receiver.laglatency, 0.2))
	rate.value = 60
	assert(is_equal_approx(pc.LocalPlayerFrame.minframeseconds, 1.0 / 60.0))
	gateway.hide()
	assert(monitor._samples == 0)
	await create_timer(0.2).timeout
	assert(monitor._samples == 0)
	gateway.show()
	pc._on_Doppelganger_toggled(false)
	await create_timer(0.2).timeout
	assert(incoming.text.begins_with("Select"))
	main.queue_free()
	await process_frame
	print("PASS manual rate, doppelganger metrics and panel visibility")
	quit()

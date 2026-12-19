extends SceneTree

# Run host <port> and then join <port> in separate headless workbench instances.
func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var host := args[0] == "host"
	var port := int(args[1])
	var main := (load("res://Main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await process_frame
	var gateway := main.get_node("NetworkGateway")
	gateway.initialstatenormal(gateway.NETWORK_PROTOCOL.ENET, gateway.NETWORK_OPTIONS.NETWORK_OFF)
	var pc: Node = gateway.PlayerConnections
	pc.ensure_multiplayersignals_connected()
	var local: Node = pc.LocalPlayer
	local.mousedraggingplayer = false
	local.get_node("Label").text = "Host" if host else "Guest"
	local.position = Vector2(100, 120)
	var frame: Node = pc.LocalPlayerFrame
	await pc._on_Doppelganger_toggled(true)
	if frame.doppelgangernode.position != Vector2(100, 219):
		return _fail("Initial mirrored pose")
	var peer := ENetMultiplayerPeer.new()
	if host:
		peer.set_bind_ip("127.0.0.1")
		if peer.create_server(port) != OK:
			return _fail("Server bind")
		main.multiplayer.multiplayer_peer = peer
		pc._connected_to_server()
		print("READY host")
	else:
		# The demo creates a standalone card on startup. The host supplies it on join.
		for card in main.get_node("SubViewportContainer/SubViewport/SyncObjects/SpawnedObjects").get_children():
			card.free()
		await process_frame
		pc.premature_peerconnections = []
		if peer.create_client("127.0.0.1", port) != OK:
			return _fail("Client start")
		main.multiplayer.multiplayer_peer = peer
	var deadline := Time.get_ticks_msec() + 7000
	while pc.RemotePlayers.is_empty() and Time.get_ticks_msec() < deadline:
		await process_frame
	if pc.RemotePlayers.is_empty():
		return _fail("Join timeout")
	var other: Node = pc.RemotePlayers[0]
	var name_on_join := "Guest" if host else "Host"
	if other.playername() != name_on_join or other.position != Vector2(100, 100 if host else 120):
		return _fail("Join snapshot %s %s" % [other.playername(), other.position])
	var header: Dictionary = other.get_node("PlayerFrame")._recording_setup()
	if header.avatarconfiguration.playername != name_on_join or header.snapshotpose.data.position != other.position:
		return _fail("Remote recording header does not match sender")
	gateway.show()
	pc.PlayerList.select(other.get_index())
	pc._on_PlayerList_item_selected(other.get_index())
	var monitor: Node = pc._pose_monitor
	monitor.get_node("Rate/Slider").value = 15 if host else 25
	await create_timer(0.3).timeout
	var target := Vector2(321, 100) if host else Vector2(123, 150)
	local.position = target
	local.get_node("Label").text += "2"
	frame.datafornewconnectedplayer(false)
	await create_timer(2.1).timeout
	if other.position != (Vector2(123, 150) if host else Vector2(321, 100)):
		return _fail("Wrong remote position " + str(other.position))
	if frame.doppelgangernode.position != Vector2(target.x, 339 - target.y):
		return _fail("Wrong live mirror position")
	if other.playername() != name_on_join + "2" or frame.doppelgangernode.playername() != local.playername():
		return _fail("Configuration change lost")
	print(monitor.get_node("Outgoing").text, " / ", monitor.get_node("Incoming").text)
	if monitor._last_reply == 0 or monitor._rtt_ms <= 0:
		return _fail("Missing round trip")
	if absf(monitor._incoming_hz.to_float() - (25 if host else 15)) > 3.0:
		return _fail("RX rate did not follow the other player's slider")
	if monitor.get_node("Outgoing").text.contains("TX 0.0"):
		return _fail("Missing transmitted payload")
	gateway.hide()
	if not monitor._pending.is_empty() or monitor._last_reply != 0:
		return _fail("Hidden monitor retained a probe")
	print("PASS ", args[0], " late join, live motion, rename and doppelganger")
	await create_timer(0.6 if host else 0.1).timeout
	peer.close()
	main.queue_free()
	await process_frame
	quit()


func _fail(message: String) -> void:
	push_error(message)
	quit(1)

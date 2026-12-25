extends Control

## PlayerConnections 
##
## This object receives and manages all networked multiplayer connections and 
## disconnections

@onready var NetworkGateway = find_parent("NetworkGateway")

const PlayerFrameLocalScenePath = "res://addons/player-networking/PlayerFrameLocal.tscn"
const PlayerFrameRemoteScenePath = "res://addons/player-networking/PlayerFrameRemote.tscn"

var LocalPlayer = null
var LocalPlayerFrame = null

var premature_peerconnections = null
var uninitialized_peerconnections = [ ]
var RemotePlayers = [ ]
var peerconnections_possiblymissingaudioheaders = [ ]

@onready var PlayersNode = NetworkGateway.get_node_or_null(NetworkGateway.playersnodepath)
@onready var _pose_monitor = $VBox/PoseMonitor
@onready var PlayerList = $VBox/HBox/PlayerList

var multiplayersignalsconnected = false
func ensure_multiplayersignals_connected():
	if not multiplayersignalsconnected:
		# Signals received on behalf of any other player in the network 
		# including the server.  These are are sent by a new player to 
		# all other players and by all other players to the new player
		multiplayer.peer_connected.connect(_peer_connected)
		multiplayer.peer_disconnected.connect(_peer_disconnected)

		# signals generated only in the client.  These functions are 
		# mamnually called at the startup of the server code code simplicity
		multiplayer.connected_to_server.connect(_connected_to_server)
		multiplayer.connection_failed.connect(_connection_failed)
		multiplayer.server_disconnected.connect(_server_disconnected)
		multiplayersignalsconnected = true

func _ready():
	assert (PlayerList.item_count == 1)
	if PlayerList.selected == -1:
		PlayerList.selected = 0

	if PlayersNode.get_child_count() == 1 and NetworkGateway.localplayerscene:
		print("Overwriting PlayersNode.get_child(0) with ", NetworkGateway.localplayerscene)
		PlayersNode.get_child(0).free()
	if PlayersNode.get_child_count() == 0:
		PlayersNode.add_child(load(NetworkGateway.localplayerscene).instantiate())
	#assert (PlayersNode.get_child_count() == 1) 

	LocalPlayer = PlayersNode.get_child(0)
	if not LocalPlayer.has_node("PlayerFrame"):
		LocalPlayer.add_child(load(PlayerFrameLocalScenePath).instantiate())
	LocalPlayerFrame = LocalPlayer.get_node("PlayerFrame")
	assert (LocalPlayerFrame.scene_file_path == PlayerFrameLocalScenePath)

	LocalPlayerFrame.PlayerConnections = self
	LocalPlayer.PF_initlocalplayer()
	LocalPlayerFrame.setlocalframenetworkidandname(0)

	var mic = $VBox/RecordingFeature/TwoVoipMic
	mic.transmit_audio_packet.connect(_transmit_audio_packet_from_twovoip)
	mic.transmit_control_packet.connect(_transmit_control_packet_from_twovoip)
	mic.clock_synchronization_finished.connect(_on_twovoip_clock_synchronization_finished)


func _transmit_audio_packet_from_twovoip(packet: PackedByteArray):
	LocalPlayerFrame.transmittwovoippacket(packet, "", true)


func _transmit_control_packet_from_twovoip(packet: PackedByteArray, recipient: String):
	LocalPlayerFrame.transmittwovoippacket(packet, recipient, false)


func _on_twovoip_clock_synchronization_finished(success: bool, missing_peers: Array[String]):
	if success:
		connectionlog("TwoVoIP clock synchronized\n")
	else:
		connectionlog("TwoVoIP clock missing: %s\n" % ", ".join(missing_peers))


func get_peer_timing(peer_id: int) -> Dictionary:
	return $VBox/RecordingFeature/TwoVoipMic.get_peer_timing(str(peer_id))


static func playernamefromnetworkid(id):
	return "R%d" % id

var prevtxt = ""
func clearconnectionlog():
	$VBox/ConnectionLog.text = ""
	prevtxt = ""

func connectionlog(txt):
	if not txt.ends_with("\n"):
		if txt == prevtxt:
			$VBox/ConnectionLog.text += "."
		else:
			if prevtxt != "":
				$VBox/ConnectionLog.text += "\n"
			$VBox/ConnectionLog.text += txt
			prevtxt = txt
	else:
		$VBox/ConnectionLog.text += txt
		prevtxt = ""
	var cl = $VBox/ConnectionLog.get_line_count()
	$VBox/ConnectionLog.set_caret_line(cl)

func _connected_to_server():
	var serverisself = multiplayer.is_server()
	print("_server(self) connect" if serverisself else "_server connect")
	LocalPlayerFrame.setlocalframenetworkidandname(multiplayer.get_unique_id())
	assert (LocalPlayerFrame.networkID >= 1)
	$VBox/RecordingFeature/TwoVoipMic.transport_connected(str(LocalPlayerFrame.networkID))

	connectionlog("_connected_to_server(%d)\n" % LocalPlayerFrame.networkID)
	LocalPlayerFrame.bawaitingspawninfofromserver = not serverisself
	NetworkGateway.change_connectedplayerscount(1, "connected_to_server")
	assert (NetworkGateway.Dconnectedplayerscount == 1)

	if premature_peerconnections != null:
		var lpremature_peerconnections = premature_peerconnections
		premature_peerconnections = null
		for id in lpremature_peerconnections:
			_peer_connected(id)

	updateplayerlist()
	if NetworkGateway.ProtocolOptions.selected == NetworkGateway.NETWORK_PROTOCOL.WEBRTC_MQTTSIGNAL:
		NetworkGateway.MQTTsignalling.StatusWebRTC.text = "connected"

func _connection_failed():
	connectionlog("_connection failed\n")
	if NetworkGateway.ProtocolOptions.selected == NetworkGateway.NETWORK_PROTOCOL.WEBRTC_MQTTSIGNAL:
		NetworkGateway.MQTTsignalling.StatusWebRTC.text = "failed"
	NetworkGateway.setnetworkoff()

func _server_disconnected():
	$VBox/RecordingFeature/TwoVoipMic.transport_disconnected()
	premature_peerconnections = null
	if (multiplayer.multiplayer_peer is OfflineMultiplayerPeer):
		#NetworkGateway.change_connectedplayerscount(-1, "disconnect_server_offlinepeer")
		assert (NetworkGateway.Dconnectedplayerscount == 0, NetworkGateway.Dconnectedplayerscount)
		return
	connectionlog("_server_disconnected\n")
	# multiplayer.is_server() is erroneously true here on a genuine trigger of _server_disconnected)
	print("_server disconnected  selfname=", LocalPlayer.get_name(), " Disserver=", multiplayer.is_server())
	var ns = NetworkGateway.NetworkOptions.selected
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	for remoteplayer in RemotePlayers.duplicate():
		_peer_disconnected(remoteplayer.get_node("PlayerFrame").networkID)
	assert (len(RemotePlayers) == 0)
	for id in uninitialized_peerconnections.duplicate():
		_peer_disconnected(id)
	assert (len(uninitialized_peerconnections) == 0)
	LocalPlayerFrame.setlocalframenetworkidandname(0)
	NetworkGateway.change_connectedplayerscount(-1, "disconnect_server_normal")
	assert (NetworkGateway.Dconnectedplayerscount == 0)
	updateplayerlist()
	if NetworkGateway.ProtocolOptions.selected == NetworkGateway.NETWORK_PROTOCOL.ENET:
		NetworkGateway.ENetMultiplayer.get_node("HBox/Servermode/StartENetmultiplayer").set_pressed_no_signal(false)
		NetworkGateway.ENetMultiplayer.get_node("HBox/Clientmode/StartENetmultiplayer").set_pressed_no_signal(false)
	if NetworkGateway.ProtocolOptions.selected == NetworkGateway.NETWORK_PROTOCOL.WEBRTC_MQTTSIGNAL:
		NetworkGateway.selectandtrigger_networkoption(NetworkGateway.NETWORK_OPTIONS_MQTT_WEBRTC.NETWORK_OFF)
	else:
		NetworkGateway.selectandtrigger_networkoption(NetworkGateway.NETWORK_OPTIONS.NETWORK_OFF)
		
func updateplayerlist():
	var selected_id = PlayerList.get_item_metadata(PlayerList.selected) if PlayerList.selected >= 0 else null
	PlayerList.clear()
	for player in PlayersNode.get_children():
		if player.has_node("PlayerFrame"):
			PlayerList.add_item(("*" if player == LocalPlayer else "") + ("&" if player.get_node("PlayerFrame").networkID == 1 else "") + (player.playername() if player.has_method("playername") else player.get_name()))
			var id = player.get_node("PlayerFrame").networkID
			PlayerList.set_item_metadata(PlayerList.item_count - 1, id)
			if selected_id == id:
				PlayerList.selected = PlayerList.get_item_count() - 1
	if PlayerList.selected >= 0:
		_on_PlayerList_item_selected(PlayerList.selected)

func _peer_connected(id):
	if premature_peerconnections != null:
		premature_peerconnections.push_back(id)
		connectionlog("_deferred_peer_connected(%d)\n" % id)
		return
		
	assert (LocalPlayerFrame.networkID >= 1)
	assert (NetworkGateway.Dconnectedplayerscount >= 1)
	NetworkGateway.change_connectedplayerscount(1, "peer_connected")
	connectionlog("_peer_connected(%d)\n" % id)

	assert (not uninitialized_peerconnections.has(id))
	uninitialized_peerconnections.push_back(id)
	peerconnections_possiblymissingaudioheaders.push_back(id)
	print("adding peerconnections_possiblymissingaudioheaders ", id)

	if multiplayer.is_server():
		rpc_id(id, "RPC_spawninfoforclientfromserver", LocalPlayer.PF_spawninfo_fornewplayer())

	if not LocalPlayerFrame.bawaitingspawninfofromserver:
		var avatardata = LocalPlayerFrame.datafornewconnectedplayer(false)
		rpc_id(id, "RPC_createremoteplayer", avatardata)

func _peer_disconnected(id):
	$VBox/RecordingFeature/TwoVoipMic.unregister_peer(str(id))
	if NetworkGateway.Dconnectedplayerscount == 0 and multiplayer.get_unique_id() == 1:
		printerr("_peer_disconnected already called by _server_disconnected")
		return
		
	peerconnections_possiblymissingaudioheaders.erase(id)

	if uninitialized_peerconnections.has(id):
		uninitialized_peerconnections.erase(id)
		return

	connectionlog("_remove playerid %d\n" % id)
	print("_peer_disconnected localid=", multiplayer.get_unique_id(), " playerid=", id, " cplayserscount=", NetworkGateway.Dconnectedplayerscount)
	NetworkGateway.change_connectedplayerscount(-1, "peer_disconnect")
	assert (NetworkGateway.Dconnectedplayerscount >= 1)
	var remoteplayernodename = playernamefromnetworkid(id)
	var remoteplayer = PlayersNode.get_node(remoteplayernodename)
	assert (RemotePlayers.has(remoteplayer))
	RemotePlayers.erase(remoteplayer)
	if remoteplayernodename != null:
		removeremoteplayer(remoteplayernodename)
	updateplayerlist()

const doppelganger_networkID = -10
func _on_Doppelganger_toggled(button_pressed):
	var DoppelgangerPanel = get_node("../DoppelgangerPanel")
	if button_pressed:
		var rlogrecfile = null
		print(DoppelgangerPanel.get_node("hbox/VBox_enable/chooselogrec").selected)
		if DoppelgangerPanel.get_node("hbox/VBox_enable/chooselogrec").selected == 1:
			rlogrecfile = FileAccess.open("user://logrec.dat", FileAccess.READ)
		DoppelgangerPanel.seteditable(false)
		if rlogrecfile == null:
			LocalPlayerFrame.NetworkGatewayForDoppelganger = NetworkGateway
			var avatardata = LocalPlayerFrame.datafornewconnectedplayer(true)
			var doppelgangerdelay = NetworkGateway.getrandomdoppelgangerdelay(true)
			await get_tree().create_timer(doppelgangerdelay*0.001).timeout
			LocalPlayerFrame.doppelgangernode = createnewremoteplayernode(avatardata, doppelganger_networkID, "Doppelganger")
			# Other peers may have advanced the encoder during the simulated delay.
			LocalPlayerFrame._force_keyframe = true
		else:
			var avatardata = rlogrecfile.get_var()
			if not avatardata is Dictionary or not avatardata.has("snapshotpose"):
				push_warning("Choose a pose recording made with this workbench version")
				DoppelgangerPanel.seteditable(true)
				DoppelgangerPanel.get_node("hbox/VBox_enable/DoppelgangerEnable").set_pressed_no_signal(false)
				return
			LocalPlayerFrame.doppelgangernode = createnewremoteplayernode(avatardata, doppelganger_networkID, "Logrecreplay")
			var df = LocalPlayerFrame.doppelgangernode.get_node("PlayerFrame")
			df.doppelgangerrecfile = rlogrecfile
			df.doppelgangernextrec = df.doppelgangerrecfile.get_var()
			df.doppelgangerrectimeoffset = avatardata.t - Time.get_ticks_msec()*0.001
			df.NetworkGatewayForDoppelgangerReplay = NetworkGateway

	else:
		DoppelgangerPanel.seteditable(true)
		var df = LocalPlayerFrame.doppelgangernode.get_node("PlayerFrame")
		if df.doppelgangerrecfile != null:
			df.doppelgangerrecfile.close()
			df.doppelgangerrecfile = null
			df.doppelgangernextrec = null
			df.NetworkGatewayForDoppelgangerReplay = null
		removeremoteplayer(LocalPlayerFrame.doppelgangernode.get_name())
		LocalPlayerFrame.doppelgangernode = null
		LocalPlayerFrame.NetworkGatewayForDoppelganger = null

	updateplayerlist()

@rpc("any_peer", "call_remote", "reliable", 0)
func RPC_createremoteplayer(avatardata):
	var senderid = multiplayer.get_remote_sender_id()
	assert (senderid == avatardata["Dnetworkid"])
	connectionlog("createremoteplayer(%d)\n" % senderid)
	assert (uninitialized_peerconnections.has(senderid))
	uninitialized_peerconnections.erase(senderid)
	var playernodename = playernamefromnetworkid(senderid)
	assert (playernodename == avatardata["Dplayernodename"])
	var remoteplayer = createnewremoteplayernode(avatardata, senderid, playernodename)
	remoteplayer.get_node("PlayerFrame").set_multiplayer_authority(senderid)
	RemotePlayers.push_back(remoteplayer)
	updateplayerlist()

@rpc("any_peer", "call_remote", "reliable", 0)
func RPC_spawninfoforclientfromserver(sfd):
	var rpcsenderid = multiplayer.get_remote_sender_id()
	assert (rpcsenderid == 1)
	assert (LocalPlayerFrame.bawaitingspawninfofromserver)
	LocalPlayer.PF_spawninfo_receivedfromserver(sfd, self)

func spawninfoforclientprocessed():
	LocalPlayerFrame.bawaitingspawninfofromserver = false
	var avatardata = LocalPlayerFrame.datafornewconnectedplayer(false)
	rpc("RPC_createremoteplayer", avatardata)


@rpc("any_peer", "call_remote", "reliable", 0)
func RPC_networkedavatarpose(frame: Dictionary):
	var rpcsenderid = multiplayer.get_remote_sender_id()
	if uninitialized_peerconnections.has(rpcsenderid) or (premature_peerconnections != null and premature_peerconnections.has(rpcsenderid)): 
		return
	var remoteplayernodename = playernamefromnetworkid(rpcsenderid)
	var remoteplayer = PlayersNode.get_node(remoteplayernodename)
	remoteplayer.get_node("PlayerFrame").networkedavatarpose(frame)

# Echo the sender's monotonic time. Neither peer needs a clock offset for RTT.
@rpc("any_peer", "call_remote", "unreliable", 0)
func RPC_pose_probe(sent_usec: int, reply: bool) -> void:
	var peer_id := multiplayer.get_remote_sender_id()
	if reply:
		_pose_monitor._reply(peer_id, sent_usec)
	elif peer_id in multiplayer.get_peers():
		rpc_id(peer_id, "RPC_pose_probe", sent_usec, true)


@rpc("any_peer", "call_remote", "unreliable", 0) 
func RPC_incomingaudiopacket(packet):
	var rpcsenderid = multiplayer.get_remote_sender_id()
	var arrival_time_usec := Time.get_ticks_usec()
	if uninitialized_peerconnections.has(rpcsenderid) or (premature_peerconnections != null and premature_peerconnections.has(rpcsenderid)): 
		return
	if $VBox/RecordingFeature/TwoVoipMic.receive_control_packet(
			str(rpcsenderid), packet, arrival_time_usec):
		return
	var remoteplayernodename = playernamefromnetworkid(rpcsenderid)
	var remoteplayer = PlayersNode.get_node(remoteplayernodename)
	var remoteplayerframe = remoteplayer.get_node("PlayerFrame")
	remoteplayerframe.incomingaudiopacket(packet)

	if reflectaudiopacketto != -1 and reflectaudiopacketto == rpcsenderid:
		var reflectedaudiopacket = [
			Time.get_ticks_msec()*0.001,
			remoteplayerframe.audiostreamopuschunked.queue_length_frames(),
			packet
		]
		rpc_id(reflectaudiopacketto, "RPC_reflectedaudiopacket", reflectedaudiopacket)


@rpc("any_peer", "call_remote", "reliable", 0)
func RPC_networkedavatarsetup(avatardata: Dictionary):
	var rpcsenderid = multiplayer.get_remote_sender_id()
	if uninitialized_peerconnections.has(rpcsenderid) \
			or (premature_peerconnections != null \
			and premature_peerconnections.has(rpcsenderid)):
		return
	if int(avatardata.get("Dnetworkid", -1)) != rpcsenderid:
		return
	var remoteplayernodename = playernamefromnetworkid(rpcsenderid)
	applyremoteavatarsetup(avatardata, rpcsenderid, remoteplayernodename)


# Resolve before comparing scene paths as well as before the first load.
# A fallback can use the same pose stream without changing the sender's setup.
func _resolved_setup(setup: Dictionary) -> Dictionary:
	if not PlayersNode.has_method("resolve_remote_avatar_scene"):
		return setup
	var path: String = setup["avatarsceneresource"]
	var resolved: String = PlayersNode.resolve_remote_avatar_scene(path)
	if resolved == path:
		return setup
	var local := setup.duplicate()
	local["avatarsceneresource"] = resolved
	return local


# The frame owns the pending setup, so disconnecting or replacing that
# instance automatically drops it. Never retain replay or mirror frames.
func _remember_fallback(frame: Node, advertised: Dictionary, resolved: Dictionary) -> void:
	if frame.networkID < 1:
		return
	if advertised.avatarsceneresource != resolved.avatarsceneresource:
		frame._fallback_setup = advertised.duplicate()
	else:
		frame._fallback_setup = {}


func retry_remote_avatar_scene(path: String) -> void:
	# Replacement changes RemotePlayers. One download may satisfy several peers.
	for player in RemotePlayers.duplicate():
		if not is_instance_valid(player) or not RemotePlayers.has(player):
			continue
		var frame := (player as Node).get_node("PlayerFrame")
		var pending: Dictionary = frame._fallback_setup
		if pending.is_empty() or pending.avatarsceneresource != path:
			continue
		applyremoteavatarsetup(pending, frame.networkID, player.name)


func applyremoteavatarsetup(avatardata: Dictionary, remote_network_id: int,
		playernodename: String) -> Node:
	var advertised := avatardata
	avatardata = _resolved_setup(avatardata)
	var remoteplayer = PlayersNode.get_node_or_null(playernodename)
	if remoteplayer != null \
			and remoteplayer.scene_file_path == avatardata.get("avatarsceneresource", ""):
		var old_name = remoteplayer.playername() if remoteplayer.has_method("playername") else null
		var frame = remoteplayer.get_node("PlayerFrame")
		var before: int = frame.avatarsetuprevision
		frame.networkedavatarsetup(avatardata)
		if frame.avatarsetuprevision > before:
			_remember_fallback(frame, advertised, avatardata)
		if old_name != null and remoteplayer.playername() != old_name:
			updateplayerlist()
		return remoteplayer

	var was_remote_player = remoteplayer != null and RemotePlayers.has(remoteplayer)
	var replay_state = {}
	if remoteplayer != null:
		var old_frame = remoteplayer.get_node("PlayerFrame")
		if old_frame.logrecfile != null:
			old_frame.logrecfile.store_var({
				"t": Time.get_ticks_msec() * 0.001,
				"as": avatardata,
			})
		replay_state = {
			"file": old_frame.doppelgangerrecfile,
			"next": old_frame.doppelgangernextrec,
			"offset": old_frame.doppelgangerrectimeoffset,
			"gateway": old_frame.NetworkGatewayForDoppelgangerReplay,
			"record": old_frame.logrecfile,
		}
		RemotePlayers.erase(remoteplayer)
		$VBox/RecordingFeature/TwoVoipMic.unregister_peer(str(remote_network_id))
		PlayersNode.remove_child(remoteplayer)
		remoteplayer.queue_free()

	remoteplayer = _create_resolved_player(
		avatardata, remote_network_id, playernodename, advertised
	)
	if remote_network_id >= 1:
		remoteplayer.get_node("PlayerFrame").set_multiplayer_authority(
			remote_network_id
		)
	if was_remote_player:
		RemotePlayers.push_back(remoteplayer)
	if not replay_state.is_empty():
		var new_frame = remoteplayer.get_node("PlayerFrame")
		new_frame.doppelgangerrecfile = replay_state["file"]
		new_frame.doppelgangernextrec = replay_state["next"]
		new_frame.doppelgangerrectimeoffset = replay_state["offset"]
		new_frame.NetworkGatewayForDoppelgangerReplay = replay_state["gateway"]
		new_frame.logrecfile = replay_state["record"]
		if new_frame.logrecfile != null:
			playerbeingrecorded = remoteplayer
	if remote_network_id == doppelganger_networkID and LocalPlayerFrame != null:
		LocalPlayerFrame.doppelgangernode = remoteplayer
	updateplayerlist()
	return remoteplayer


func replace_local_avatar(avatar_scene_resource: String) -> Node:
	var packed_scene := load(avatar_scene_resource) as PackedScene
	assert(packed_scene != null)
	var old_player: Node = LocalPlayer
	var old_frame = LocalPlayerFrame
	var player_name: String = old_player.get_name()
	var frame_state := {
		"network_id": old_frame.networkID,
		"pose_interval": old_frame.minframeseconds,
		"awaiting_spawn": old_frame.bawaitingspawninfofromserver,
		"record": old_frame.logrecfile,
		"doppelganger": old_frame.doppelgangernode,
		"doppelganger_gateway": old_frame.NetworkGatewayForDoppelganger,
	}
	old_frame.logrecfile = null
	PlayersNode.remove_child(old_player)
	old_player.queue_free()

	var new_player := packed_scene.instantiate()
	new_player.set_name(player_name)
	PlayersNode.add_child(new_player)
	if not new_player.has_node("PlayerFrame"):
		new_player.add_child(load(PlayerFrameLocalScenePath).instantiate())
	var new_frame = new_player.get_node("PlayerFrame")
	assert(new_frame.scene_file_path == PlayerFrameLocalScenePath)
	new_frame.PlayerConnections = self
	new_frame.minframeseconds = frame_state["pose_interval"]
	new_frame.networkID = frame_state["network_id"]
	new_frame.bawaitingspawninfofromserver = frame_state["awaiting_spawn"]
	new_frame.logrecfile = frame_state["record"]
	if new_frame.logrecfile != null:
		playerbeingrecorded = new_player
	new_frame.doppelgangernode = frame_state["doppelganger"]
	new_frame.NetworkGatewayForDoppelganger = frame_state["doppelganger_gateway"]
	new_frame.waitforavatarsetup()
	LocalPlayer = new_player
	LocalPlayerFrame = new_frame
	new_player.PF_initlocalplayer()
	updateplayerlist()
	return new_player
	
func createnewremoteplayernode(avatardata, networkID, playernodename):
	return _create_resolved_player(_resolved_setup(avatardata), networkID, playernodename, avatardata)


func _create_resolved_player(avatardata, networkID, playernodename, advertised):
	assert (not PlayersNode.has_node(playernodename))
	var remoteplayer = load(avatardata["avatarsceneresource"]).instantiate()
	if not remoteplayer.has_node("PlayerFrame"):
		remoteplayer.add_child(load(PlayerFrameRemoteScenePath).instantiate())
	var rpf = remoteplayer.get_node("PlayerFrame")
	assert (rpf.scene_file_path == PlayerFrameRemoteScenePath)
	remoteplayer.set_name(playernodename)
	rpf.networkID = networkID
	rpf.PlayerConnections = self
	PlayersNode.add_child(remoteplayer)
	_remember_fallback(rpf, advertised, avatardata)
	rpf.startupremoteplayer(avatardata)
	$VBox/RecordingFeature/TwoVoipMic.register_peer(
			str(networkID), rpf.get_node("TwoVoipSpeaker"))
	print("Adding remoteplayer: ", playernodename)
	return remoteplayer
	
func removeremoteplayer(playernodename):
	var remoteplayer = PlayersNode.get_node_or_null(String(playernodename))
	if remoteplayer != null:
		PlayersNode.remove_child(remoteplayer)
		remoteplayer.queue_free()
		print("Removing remoteplayer: ", playernodename)
	else:
		print("** remoteplayer already removed: ", playernodename)
	

func _on_PlayerList_item_selected(index):
	var player = PlayersNode.get_child(index)
	$VBox/HBox/PlayerLagSlider.set_value_no_signal(0.0 if player == LocalPlayer else player.get_node("PlayerFrame").laglatency)
	
func _on_PlayerLagSlider_value_changed(value):
	var player = PlayersNode.get_child(PlayerList.selected)
	if player != LocalPlayer:
		player.get_node("PlayerFrame").laglatency = value


var playerbeingrecorded = null
func _on_log_rec_toggled(toggled_on):
	if toggled_on:
		assert (playerbeingrecorded == null and PlayerList.selected >= 0)
		playerbeingrecorded = PlayersNode.get_child(PlayerList.selected)
		var logrecfile = FileAccess.open("user://logrec.dat", FileAccess.WRITE)
		print("logging to: ", logrecfile.get_path_absolute())
		
		var pf = playerbeingrecorded.get_node("PlayerFrame")
		var avatardata = pf.datafornewconnectedplayer(false) if pf == LocalPlayerFrame else pf._recording_setup()
		avatardata["t"] = Time.get_ticks_msec()*0.001
		logrecfile.store_var(avatardata)
		pf.logrecfile = logrecfile
	else:
		if playerbeingrecorded != null:
			var pf = playerbeingrecorded.get_node("PlayerFrame")
			assert (pf.logrecfile != null)
			pf.logrecfile.store_var({ "t":Time.get_ticks_msec()*0.001, "END":true })
			pf.logrecfile.close()
			pf.logrecfile = null
			playerbeingrecorded = null

var logremoteaudiofile = null
var reflectaudiopacketto = -1
var reflectorsenderid = -1
@rpc("any_peer", "call_remote", "reliable", 0) 
func RPC_reflectaudiopacketto(id):
	reflectaudiopacketto = id
@rpc("any_peer", "call_remote", "reliable", 0) 
func RPC_reflectedaudiopacket(reflectaudiopacket):
	var rpcsenderid = multiplayer.get_remote_sender_id()
	if reflectorsenderid == -1:
		reflectorsenderid = rpcsenderid
	if logremoteaudiofile != null and reflectorsenderid == rpcsenderid:
		prints("audpacket", reflectaudiopacket[0], reflectaudiopacket[1])
		logremoteaudiofile.store_var(reflectaudiopacket)

func _on_log_aud_toggled(toggled_on):
	if toggled_on:
		logremoteaudiofile = FileAccess.open("user://logaudremote.dat", FileAccess.WRITE)
		reflectorsenderid = -1
		print("logging audio to: ", logremoteaudiofile.get_path_absolute())
		rpc("RPC_reflectaudiopacketto", LocalPlayerFrame.networkID)
	elif logremoteaudiofile != null:
		print("end logging audio to: ", logremoteaudiofile.get_path_absolute())
		rpc("RPC_reflectaudiopacketto", -1)
		logremoteaudiofile.close()
		logremoteaudiofile = null
		

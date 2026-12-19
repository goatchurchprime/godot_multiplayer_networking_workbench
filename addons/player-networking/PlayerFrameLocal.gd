extends Node

var doppelgangernode = null
var NetworkGatewayForDoppelganger = null
var PlayerConnections = null

var networkID = 0   # 0:unconnected, 1:server, >1:connected as client
var logrecfile = null

var minframeseconds = 1.0 / 30.0
var _next_sample_time := 0.0
var _sequence := 0
var _force_keyframe := true
var bawaitingspawninfofromserver = false
var avatarsetuppending = false


func setlocalframenetworkidandname(lnetworkID):
	networkID = lnetworkID
	get_parent().set_name(PlayerConnections.playernamefromnetworkid(networkID)) 


func _packet(timestamp: float, force_keyframe: bool) -> Dictionary:
	var player := get_parent()
	var data: Variant = player.PF_capturepose()
	if player.has_method("PF_encodepose"):
		data = player.PF_encodepose(data, force_keyframe)
	_sequence += 1
	return {"timestamp": timestamp, "sequence": _sequence, "data": data}


func datafornewconnectedplayer(bfordoppelganger):
	return _make_setup(bfordoppelganger, _getavatarconfiguration(false))


func _make_setup(bfordoppelganger: bool, avatarconfiguration: Variant) -> Dictionary:
	var avatardata = { "avatarsceneresource":get_parent().scene_file_path
					 }
	avatardata["avatarsetuprevision"] = Time.get_ticks_usec()
	# A private join snapshot may change encoder state. Re-seed all peers together.
	_force_keyframe = true
	avatardata["snapshotpose"] = _packet(Time.get_ticks_usec() * 0.000001, true)
	if avatarconfiguration != null:
		avatardata["avatarconfiguration"] = avatarconfiguration
	if bfordoppelganger:
		avatardata.snapshotpose.timestamp += NetworkGatewayForDoppelganger.DoppelgangerPanel.getnetoffset()
	else:
		avatardata["Dplayernodename"] = get_parent().get_name()
		avatardata["Dnetworkid"] = networkID
	return avatardata


func _getavatarconfiguration(only_if_updated: bool) -> Variant:
	if not get_parent().has_method("PF_getavatarconfiguration"):
		return null
	var configuration = get_parent().PF_getavatarconfiguration(only_if_updated)
	if configuration != null and not configuration is Dictionary:
		push_error("PF_getavatarconfiguration must return a Dictionary or null")
		return null
	return configuration


func resendavatarsetup() -> void:
	_send_avatar_setup(_getavatarconfiguration(false))


func _send_avatar_setup(configuration: Variant) -> void:
	if configuration == null:
		return
	var avatardata = _make_setup(false, configuration)
	if not bawaitingspawninfofromserver and networkID >= 1:
		PlayerConnections.rpc("RPC_networkedavatarsetup", avatardata)
	if doppelgangernode != null and NetworkGatewayForDoppelganger != null:
		var doppelgangerdata = _make_setup(true, configuration)
		doppelgangernode = PlayerConnections.applyremoteavatarsetup(
			doppelgangerdata,
			PlayerConnections.doppelganger_networkID,
			doppelgangernode.get_name()
		)
	if logrecfile != null:
		logrecfile.store_var({
			"t": Time.get_ticks_msec() * 0.001,
			"as": avatardata,
		})
	avatarsetuppending = false


func waitforavatarsetup() -> void:
	avatarsetuppending = true


# Retain fractional frame time (e.g. at 72 Hz). Skip missed slots after a stall.
func _sample_due(now: float) -> bool:
	if minframeseconds <= 0.0:
		return true
	if now + 0.000001 < _next_sample_time:
		return false
	_next_sample_time += minframeseconds
	if _next_sample_time <= now:
		_next_sample_time = now + minframeseconds
	return true


func _process(delta):
	get_parent().PF_processlocalavatarposition(delta)

	var tstamp := Time.get_ticks_usec() * 0.000001
	if not _sample_due(tstamp):
		return
	_send_avatar_setup(_getavatarconfiguration(true))
	if avatarsetuppending or bawaitingspawninfofromserver:
		return
	var mirror = doppelgangernode if NetworkGatewayForDoppelganger != null else null
	if networkID < 1 and mirror == null and logrecfile == null:
		return

	var frame := _packet(Time.get_ticks_usec() * 0.000001, _force_keyframe)
	_force_keyframe = false
	var sent := false
	if networkID >= 1:
		sent = PlayerConnections.rpc("RPC_networkedavatarpose", frame) == OK
	if PlayerConnections != null and PlayerConnections.is_visible_in_tree():
		PlayerConnections._pose_monitor._sample(frame, multiplayer.get_peers().size() if sent else 0)
	if logrecfile != null:
		logrecfile.store_var({"t": frame.timestamp, "pose": frame})

	if mirror != null:
		var delay = NetworkGatewayForDoppelganger.getrandomdoppelgangerdelay()
		if delay >= 0.0:
			var copy := frame.duplicate(true)
			copy.timestamp += NetworkGatewayForDoppelganger.DoppelgangerPanel.getnetoffset()
			await get_tree().create_timer(delay * 0.001).timeout
			if is_instance_valid(mirror) and mirror == doppelgangernode:
				mirror.get_node("PlayerFrame").networkedavatarpose(copy)


func transmittwovoippacket(packet: PackedByteArray, recipient: String = "",
		mirror_to_doppelganger := false):
	if networkID >= 1:
		if recipient.is_empty():
			PlayerConnections.rpc("RPC_incomingaudiopacket", packet)
		else:
			PlayerConnections.rpc_id(int(recipient), "RPC_incomingaudiopacket", packet)

	if mirror_to_doppelganger and doppelgangernode != null \
			and NetworkGatewayForDoppelganger != null:
		var doppelnetoffset = NetworkGatewayForDoppelganger.DoppelgangerPanel.getnetoffset()
		var doppelgangerdelay = NetworkGatewayForDoppelganger.getrandomdoppelgangerdelay()
		if doppelgangerdelay != -1.0:
			await get_tree().create_timer(doppelgangerdelay*0.001).timeout
			if doppelgangernode != null:
				doppelgangernode.get_node("PlayerFrame").incomingaudiopacket(packet)
		else:
			print("dropaudioframe")
	if mirror_to_doppelganger and logrecfile != null:
		logrecfile.store_var({"t":Time.get_ticks_msec()*0.001, "au":packet})

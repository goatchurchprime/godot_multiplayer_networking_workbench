extends Node

var PlayerConnections = null
var mintimestampoffset: float = 0.0
var laglatency = 0.2  # this needs to stay above almost all the arrivaldelay values
var initialframestate = 0
var using_twovoip_clock := false

var networkID = 0   # 1:server, >1:connected as client
var logrecfile = null

var doppelgangerrecfile = null
var doppelgangerrectimeoffset = 0
var doppelgangernextrec = null
var NetworkGatewayForDoppelgangerReplay = null

var avatarsetuprevision = -1

# Five seconds on the lag slider at 60 Hz, plus headroom for jitter.
const _MAX_POSES := 384
var _received_count := 0
var _headroom_ms := 0.0
var _poses: Array[Dictionary] = []
var _initial_pose: Variant
var _configuration := {}
var _latest_source := {}
var _fallback_setup := {}
var _last_played_time := -INF


func startupremoteplayer(avatardata):
	get_parent().visible = false
	avatarsetuprevision = int(avatardata.get("avatarsetuprevision", 0))
	_applyavatarconfiguration(avatardata.get("avatarconfiguration", {}))
	var snapshot: Dictionary = avatardata.snapshotpose
	_receive_pose(snapshot)
	if not _poses.is_empty():
		get_parent().PF_applypose(_poses[0].pose)


func networkedavatarsetup(avatardata: Dictionary) -> void:
	var revision = int(avatardata.get("avatarsetuprevision", 0))
	if revision <= avatarsetuprevision:
		return
	if avatardata.get("avatarsceneresource", "") != get_parent().scene_file_path:
		push_error("A different avatar scene must be replaced by PlayerConnections")
		return
	avatarsetuprevision = revision
	_applyavatarconfiguration(avatardata.get("avatarconfiguration", {}))
	if logrecfile != null:
		logrecfile.store_var({
			"t": Time.get_ticks_msec() * 0.001,
			"as": avatardata,
		})


func _applyavatarconfiguration(configuration: Dictionary) -> void:
	_configuration = configuration.duplicate(true)
	if configuration.is_empty():
		return
	if not get_parent().has_method("PF_applyavatarconfiguration"):
		return
	get_parent().PF_applyavatarconfiguration(configuration.duplicate(true))

func findaudioplayer():
	return get_parent().find_child("AudioStreamPlayer")


func _receive_pose(frame: Dictionary) -> bool:
	if typeof(frame.get("timestamp")) != TYPE_FLOAT or not is_finite(frame.timestamp) \
			or typeof(frame.get("sequence")) != TYPE_INT or frame.get("data") == null:
		return false
	var time: float = frame.timestamp
	if time <= _last_played_time:
		return false
	var index := _poses.size()
	while index > 0 and _poses[index - 1].time > time:
		index -= 1
	if index > 0 and _poses[index - 1].time == time:
		return false

	var player := get_parent()
	var pose: Variant = frame.data
	if player.has_method("PF_decodepose"):
		pose = player.PF_decodepose(pose)
		if pose == null:
			return false
	# A recording may start between keyframes. Retain the latest complete source
	# pose before any doppelganger placement, along with its original clock.
	var source := {"timestamp": time, "sequence": frame.sequence, "data": pose}
	if _latest_source.is_empty() or time > _latest_source.timestamp:
		_latest_source = source
		# A fallback decoder may discard model-specific channels. Keep the
		# newest accepted, independently decodable packet for scene promotion.
		if not _fallback_setup.is_empty() and time > _fallback_setup.snapshotpose.timestamp:
			_fallback_setup.snapshotpose = frame
	if logrecfile != null:
		logrecfile.store_var({"t": Time.get_ticks_usec() * 0.000001, "pose": _record_packet(source)})
	if _initial_pose == null:
		_initial_pose = pose
	if PlayerConnections != null and networkID == PlayerConnections.doppelganger_networkID \
			and player.has_method("PF_doppelgangerpose"):
		pose = player.PF_doppelgangerpose(pose, _initial_pose)
	_poses.insert(index, {"time": time, "pose": pose})
	if _poses.size() > _MAX_POSES:
		_poses.pop_front()
	return true


func _record_packet(source: Dictionary) -> Dictionary:
	# The receiver has its own encoder. Never rely on a baseline that predates the log.
	var packet := source.duplicate()
	if get_parent().has_method("PF_encodepose"):
		packet.data = get_parent().PF_encodepose(source.data, true)
	return packet


func _recording_setup() -> Dictionary:
	return {
		"avatarsceneresource": get_parent().scene_file_path,
		"avatarsetuprevision": avatarsetuprevision,
		"avatarconfiguration": _configuration,
		"snapshotpose": _record_packet(_latest_source),
	}


func networkedavatarpose(frame: Dictionary) -> void:
	if not _receive_pose(frame):
		return
	_received_count += 1
	var timestampoffset: float = Time.get_ticks_usec() * 0.000001 - frame.timestamp
	var peer_timing: Dictionary = PlayerConnections.get_peer_timing(networkID) \
			if PlayerConnections != null else {}
	if not peer_timing.is_empty():
		mintimestampoffset = timeline_offset_seconds(timestampoffset, peer_timing)
		if not using_twovoip_clock:
			print("Using TwoVoIP clock for player %d: %+.3f ms" % [
					networkID, mintimestampoffset * 1000.0])
		using_twovoip_clock = true
		initialframestate = 2
	elif not using_twovoip_clock and (initialframestate == 0 or timestampoffset < mintimestampoffset):
		mintimestampoffset = timestampoffset
		print("new mintimeoffset ", timestampoffset)
		initialframestate = 1


func _play_pose(time: float) -> void:
	if _poses.is_empty():
		return
	# Clock refinements and lag increases can pause playback, never rewind it.
	time = maxf(time, _last_played_time)
	_headroom_ms = (_poses.back().time - time) * 1000.0
	_last_played_time = minf(time, _poses.back().time)
	while _poses.size() > 1 and _poses[1].time <= time:
		_poses.pop_front()
	var a := _poses[0]
	var player := get_parent()
	if _poses.size() == 1 or time <= a.time:
		player.PF_applypose(a.pose)
	else:
		var b := _poses[1]
		var t: float = (time - a.time) / (b.time - a.time)
		player.PF_applypose(player.PF_interpolatepose(a.pose, b.pose, t))


static func timeline_offset_seconds(arrival_offset_seconds: float,
		peer_timing: Dictionary) -> float:
	if peer_timing.is_empty():
		return arrival_offset_seconds
	return int(peer_timing.local_minus_peer_usec) / 1000000.0


func _process(delta):
	var Ttime := Time.get_ticks_usec() * 0.000001
	while doppelgangernextrec != null and doppelgangerrectimeoffset + Ttime >= doppelgangernextrec.t:
		if doppelgangernextrec.has("pose"):
			networkedavatarpose(doppelgangernextrec.pose)
			doppelgangernextrec = doppelgangerrecfile.get_var()
		elif doppelgangernextrec.has("as"):
			var setupdata: Dictionary = doppelgangernextrec["as"]
			doppelgangernextrec = doppelgangerrecfile.get_var()
			PlayerConnections.applyremoteavatarsetup(
				setupdata, networkID, get_parent().get_name()
			)
			return
		elif doppelgangernextrec.has("au"):
			incomingaudiopacket(doppelgangernextrec["au"])
			doppelgangernextrec = doppelgangerrecfile.get_var()
		else:
			# Let the queue play its last frames before removing the replay player.
			if Ttime + doppelgangerrectimeoffset < doppelgangernextrec.t + laglatency:
				break
			assert (doppelgangernextrec.has("END"))
			doppelgangernextrec = null
			NetworkGatewayForDoppelgangerReplay.DoppelgangerPanel.get_node("hbox/VBox_enable/DoppelgangerEnable").button_pressed = false
			return

	if initialframestate != 0:
		_play_pose(Ttime - mintimestampoffset - laglatency)


func incomingaudiopacket(packet):
	if logrecfile != null:
		logrecfile.store_var({"t":Time.get_ticks_msec()*0.001, "au":packet})
	$TwoVoipSpeaker.receive_audio_packet(packet)
	

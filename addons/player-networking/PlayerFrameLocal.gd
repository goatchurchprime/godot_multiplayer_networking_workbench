extends Node

var doppelgangernode = null
var NetworkGatewayForDoppelganger = null
var PlayerConnections = null

var networkID = 0   # 0:unconnected, 1:server, >1:connected as client
var logrecfile = null

var PlayerAnimation : AnimationPlayer = null
var templateanimation : Animation = null
var currentrecordinganimation : Animation = null
var currentrecordinganimationT0 = 0.0
const animationtimerunoff = 5.0

var DframereportCount = 0
var Dcumulativebytes = 0
var Dframebytesprev = 0

var heartbeatfullframeseconds = 5.0
var minframeseconds = 1.0 / 30.0
var _next_sample_time := 0.0
const _ROTATION_DOT_LIMIT := cos(deg_to_rad(2.0) * 0.5)
var timestampprev = 0.0

var bawaitingspawninfofromserver = false
var avatarsetuppending = false

func setupanimationtrackrecorder():
	var ad = snapshotallanimatedtracks()
	var currentrecordinganimationlibrary = PlayerAnimation.get_animation_library("playeral")
	currentrecordinganimation = templateanimation.duplicate()
	currentrecordinganimationT0 = ad[NCONSTANTS.CFI_TIMESTAMP]
	currentrecordinganimation.length = animationtimerunoff
	currentrecordinganimationlibrary.add_animation("recordanim1", currentrecordinganimation)
	for i in range(currentrecordinganimation.get_track_count()):
		currentrecordinganimation.track_insert_key(i, 0, ad[NCONSTANTS.CFI_ANIMTRACKS + i])

	
func _ready():
	PlayerAnimation = get_node("../PlayerAnimation")
	var currentrecordinganimationlibrary = PlayerAnimation.get_animation_library("playeral")
	templateanimation = currentrecordinganimationlibrary.get_animation("trackstemplate")
	call_deferred("setupanimationtrackrecorder")

func setlocalframenetworkidandname(lnetworkID):
	networkID = lnetworkID
	get_parent().set_name(PlayerConnections.playernamefromnetworkid(networkID)) 

func trackpropertysignificantlychanged(v, v0):
	var ty = typeof(v)
	assert (ty == typeof(v0))
	if ty == TYPE_QUATERNION:
		# Unit quaternions encode half the angle, and q and -q are equivalent.
		return absf(v0.dot(v)) < _ROTATION_DOT_LIMIT
	elif ty == TYPE_VECTOR3:
		var dv = v0 - v
		return (dv.length() > 0.002)
	elif ty == TYPE_VECTOR2:
		var dv = v0 - v
		return (dv.length() > 0.02)
	elif ty == TYPE_INT:
		return (v0 != v)
	elif ty == TYPE_BOOL:
		return (v0 != v)
	elif ty == TYPE_FLOAT:
		return (abs(v0 - v) > 0.001)
	elif ty == TYPE_STRING:
		return (v0 != v)
	else:
		print("Unknown type ", ty)
	return true


static func getnodepropertynamefortrack(anim : Animation, animparent : Node, i: int):
	var nodepath = anim.track_get_path(i)
	var tt = anim.track_get_type(i)
	var res = nodepath.get_concatenated_names()
	var cc = nodepath.get_concatenated_subnames()
	if cc:
		res += ":"+cc
	if tt == Animation.TYPE_POSITION_3D:
		res += ":position"
	if tt == Animation.TYPE_ROTATION_3D:
		res += ":rotation"
	if tt == Animation.TYPE_SCALE_3D:
		res += ":scale"
	return res
	
static func getnodepropertyvaluefortrack(anim : Animation, animparent : Node, i: int):
	var nodepath = anim.track_get_path(i)
	var tt = anim.track_get_type(i)
	var noderesource = animparent.get_node_and_resource(nodepath)
	if noderesource[0] == null:
		var skelnode : Skeleton3D = animparent.get_node(NodePath(nodepath.get_concatenated_names()))
		var j = skelnode.find_bone(nodepath.get_concatenated_subnames())
		if tt == Animation.TYPE_POSITION_3D:
			return skelnode.get_bone_pose_position(j)
		if tt == Animation.TYPE_ROTATION_3D:
			return skelnode.get_bone_pose_rotation(j)
		if tt == Animation.TYPE_SCALE_3D:
			return skelnode.get_bone_pose_scale(j)
		assert (false)
		return null
	assert (noderesource[1] == null)
	if tt == Animation.TYPE_VALUE:
		return noderesource[0].get_indexed(noderesource[2])
	assert (noderesource[2] == ^"")
	if tt == Animation.TYPE_POSITION_3D:
		return noderesource[0].position
	if tt == Animation.TYPE_ROTATION_3D:
		return noderesource[0].quaternion
	if tt == Animation.TYPE_SCALE_3D:
		return noderesource[0].scale
	assert (false)
	return null
	

func snapshotallanimatedtracks():
	var ad = { }
	for i in range(templateanimation.get_track_count()):
		var propertyval = getnodepropertyvaluefortrack(templateanimation, PlayerAnimation.get_parent(), i)
		ad[NCONSTANTS.CFI_ANIMTRACKS + i] = propertyval
	ad[NCONSTANTS.CFI_TIMESTAMP] = Time.get_ticks_msec()*0.001
	#print(templateanimation.get_track_count(), ad)
	return ad
	
func recordthinnedanimation(t, brecordalltracks):
	var ad = { }
	for i in range(currentrecordinganimation.get_track_count()):
		var propertyval = getnodepropertyvaluefortrack(currentrecordinganimation, PlayerAnimation.get_parent(), i)
		var binsertkey = brecordalltracks
		if not brecordalltracks:
			var kn = currentrecordinganimation.track_get_key_count(i)
			var prevpropertyval = currentrecordinganimation.track_get_key_value(i, kn-1)
			binsertkey = trackpropertysignificantlychanged(propertyval, prevpropertyval)
		if binsertkey:
			currentrecordinganimation.track_insert_key(i, t, propertyval)
			ad[NCONSTANTS.CFI_ANIMTRACKS + i] = propertyval
	currentrecordinganimation.length = t + animationtimerunoff
	return ad

func datafornewconnectedplayer(bfordoppelganger):
	return _make_setup(bfordoppelganger, _getavatarconfiguration(false))


func _make_setup(bfordoppelganger: bool, avatarconfiguration: Variant) -> Dictionary:
	var avatardata = { "avatarsceneresource":get_parent().scene_file_path
					 }
	avatardata["avatarsetuprevision"] = Time.get_ticks_usec()
	avatardata["snapshottracks"] = snapshotallanimatedtracks()
	if avatarconfiguration != null:
		avatardata["avatarconfiguration"] = avatarconfiguration
	if bfordoppelganger:
		var doppelnetoffset = NetworkGatewayForDoppelganger.DoppelgangerPanel.getnetoffset()
		if get_parent().has_method("PF_changethinnedframedatafordoppelganger"):
			get_parent().PF_changethinnedframedatafordoppelganger(
				avatardata["snapshottracks"], doppelnetoffset)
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
	if doppelgangernode != null:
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
	if avatarsetuppending:
		return

	if currentrecordinganimation == null:
		return
	# All tracks share the same sample times, including compensating joint rotations.
	var vd = recordthinnedanimation(tstamp - currentrecordinganimationT0, true)
	if len(vd) == 0:
		return
		
	vd[NCONSTANTS.CFI_TIMESTAMPPREV] = timestampprev
	vd[NCONSTANTS.CFI_TIMESTAMP] = tstamp
	timestampprev = tstamp	

	Dcumulativebytes += len(var_to_bytes(vd))
	DframereportCount += 1
	if DframereportCount == 10:
		if Dcumulativebytes != Dframebytesprev:
			print("Frame bytes: ", Dcumulativebytes)
			Dframebytesprev = Dcumulativebytes
		Dcumulativebytes= 0
		DframereportCount = 0

	if bawaitingspawninfofromserver:
		return

	if networkID >= 1:
		PlayerConnections.rpc("RPC_networkedavatarthinnedframedata", vd)
		
	if doppelgangernode != null and NetworkGatewayForDoppelganger != null:
		var doppelnetoffset = NetworkGatewayForDoppelganger.DoppelgangerPanel.getnetoffset()
		if get_parent().has_method("PF_changethinnedframedatafordoppelganger"):
			get_parent().PF_changethinnedframedatafordoppelganger(vd, doppelnetoffset)
		var doppelgangerdelay = NetworkGatewayForDoppelganger.getrandomdoppelgangerdelay()
		if doppelgangerdelay != -1.0:
			await get_tree().create_timer(doppelgangerdelay*0.001).timeout
			if doppelgangernode != null:
				doppelgangernode.get_node("PlayerFrame").networkedavatarthinnedframedata(vd)

	if logrecfile != null:
		logrecfile.store_var({"t":Time.get_ticks_msec()*0.001, "vd":vd})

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

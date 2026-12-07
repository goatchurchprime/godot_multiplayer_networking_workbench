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

var PlayerAnimation : AnimationPlayer = null
var currentplayeranimation : Animation = null
var currentplayeranimationlibrary : AnimationLibrary = null
var currentplayeranimationT0 = 0.0
const animationtimerunoff = 5.0
var avatarsetuprevision = -1

func Dclearcachesig():
	pass # print("Dclearcachesig ", Time.get_ticks_msec())
func Dmixer_updated():
	print("Dmixerupdated ", Time.get_ticks_msec())

func setupanimationtracks(vd):
	PlayerAnimation = get_node_or_null("../PlayerAnimation")
	if PlayerAnimation == null or not PlayerAnimation.is_class("AnimationMixer"):
		printerr("PlayerScene must have PlayerAnimation:AnimationMixer")
	currentplayeranimationlibrary = PlayerAnimation.get_animation_library("playeral")
	if currentplayeranimationlibrary == null:
		printerr("PlayerScene.PlayerAnimation must have animation library 'playeral'")
	if not currentplayeranimationlibrary.resource_local_to_scene:  # Avoids crash, see below
		printerr("PlayerScene.PlayerAnimation library 'playeral' must be local to scene")
		assert (false)
		
	var templateanimation : Animation = currentplayeranimationlibrary.get_animation("trackstemplate")
	if templateanimation == null:
		printerr("PlayerScene.PlayerAnimation library 'playeral' must have 'trackstemplate' animation")
	currentplayeranimation = templateanimation.duplicate()
	currentplayeranimationT0 = vd[NCONSTANTS.CFI_TIMESTAMP]
	currentplayeranimation.length = animationtimerunoff

	for i in range(currentplayeranimation.get_track_count()):
		currentplayeranimation.track_insert_key(i, 0, vd[NCONSTANTS.CFI_ANIMTRACKS + i])

	#var animname = "anim%d" % networkID
	var animname = "anim1"  # THIS CRASHES when 3 connections (2 animations same name)
	# See https://github.com/godotengine/godot/issues/98565

	currentplayeranimationlibrary.add_animation(animname, currentplayeranimation)
	PlayerAnimation.play("playeral/"+animname)
	PlayerAnimation.pause()
	PlayerAnimation.caches_cleared.connect(Dclearcachesig)
	PlayerAnimation.mixer_updated.connect(Dmixer_updated)

func startupremoteplayer(avatardata):
	get_parent().visible = false
	avatarsetuprevision = int(avatardata.get("avatarsetuprevision", 0))
	_applyavatarconfiguration(avatardata.get("avatarconfiguration", {}))
	setupanimationtracks(avatardata["snapshottracks"])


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
	if configuration.is_empty():
		return
	if not get_parent().has_method("PF_applyavatarconfiguration"):
		return
	get_parent().PF_applyavatarconfiguration(configuration.duplicate(true))

func findaudioplayer():
	return get_parent().find_child("AudioStreamPlayer")

static func Dsetnodepropertyvaluefortrack(anim: Animation, animparent: Node, i: int, v):
	var nodepath = anim.track_get_path(i)
	var tt = anim.track_get_type(i)
	var noderesource = animparent.get_node_and_resource(nodepath)
	var propertynames = { Animation.TYPE_POSITION_3D: &"position",
			Animation.TYPE_ROTATION_3D: &"quaternion", Animation.TYPE_SCALE_3D: &"scale" }
	if noderesource[0] == null:
		var skelnode: Skeleton3D = animparent.get_node(NodePath(nodepath.get_concatenated_names()))
		var j = skelnode.find_bone(nodepath.get_concatenated_subnames())
		var setters = { Animation.TYPE_POSITION_3D: &"set_bone_pose_position",
				Animation.TYPE_ROTATION_3D: &"set_bone_pose_rotation",
				Animation.TYPE_SCALE_3D: &"set_bone_pose_scale" }
		assert(setters.has(tt))
		skelnode.call(setters[tt], j, v)
		return
	assert(noderesource[1] == null)
	if tt == Animation.TYPE_VALUE:
		noderesource[0].set_indexed(noderesource[2], v)
		return
	assert(noderesource[2] == ^"")
	assert(propertynames.has(tt))
	noderesource[0].set(propertynames[tt], v)

func networkedavatarthinnedframedata(vd):
		# we could make this tolerate out of order values
	if logrecfile != null:
		logrecfile.store_var({"t":Time.get_ticks_msec()*0.001, "vd":vd})
	
	vd[NCONSTANTS.CFI_TIMESTAMP_RECIEVED] = Time.get_ticks_msec()*0.001
	var timestampoffset = vd[NCONSTANTS.CFI_TIMESTAMP_RECIEVED] - vd[NCONSTANTS.CFI_TIMESTAMP]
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
	vd[NCONSTANTS.CFI_ARRIVALDELAY] = vd[NCONSTANTS.CFI_TIMESTAMP_RECIEVED] - mintimestampoffset - vd[NCONSTANTS.CFI_TIMESTAMPPREV]

	#assert (currentplayeranimation != null)
	if currentplayeranimation != null:
		for k in vd:
			if k >= NCONSTANTS.CFI_ANIMTRACKS:
				var i = k - NCONSTANTS.CFI_ANIMTRACKS
				var kt = vd[NCONSTANTS.CFI_TIMESTAMP] - currentplayeranimationT0
				currentplayeranimation.track_insert_key(i, kt, vd[k])
				#Dsetnodepropertyvaluefortrack(currentplayeranimation, get_parent(), i, vd[k])

				#print(" Dinsertkey ")
				if kt + animationtimerunoff > currentplayeranimation.length:
					currentplayeranimation.length = kt + animationtimerunoff
					currentplayeranimationlibrary.animation_changed.emit(PlayerAnimation.assigned_animation)
						# due to bug https://github.com/godotengine/godot/issues/124548

var Dframecount = 0
var Dmaxarrivaldelay = 0


static func timeline_offset_seconds(arrival_offset_seconds: float,
		peer_timing: Dictionary) -> float:
	if peer_timing.is_empty():
		return arrival_offset_seconds
	return int(peer_timing.local_minus_peer_usec) / 1000000.0


func _process(delta):
	var Ttime = Time.get_ticks_msec()*0.001
	if doppelgangerrecfile != null and doppelgangernextrec != null:
		if doppelgangerrectimeoffset + Ttime > doppelgangernextrec.t:
			if doppelgangernextrec.has("vd"):
				networkedavatarthinnedframedata(doppelgangernextrec["vd"])
				doppelgangernextrec = doppelgangerrecfile.get_var()
			elif doppelgangernextrec.has("as"):
				var setupdata: Dictionary = doppelgangernextrec["as"]
				doppelgangernextrec = doppelgangerrecfile.get_var()
				PlayerConnections.applyremoteavatarsetup(
					setupdata, networkID, get_parent().get_name()
				)
				return
			elif doppelgangernextrec.has("au"):
				$TwoVoipSpeaker.incomingaudiopacket(doppelgangernextrec["au"])
				doppelgangernextrec = doppelgangerrecfile.get_var()
			else:
				assert (doppelgangernextrec.has("END"))
				doppelgangernextrec = null
				NetworkGatewayForDoppelgangerReplay.DoppelgangerPanel.get_node("hbox/VBox_enable/DoppelgangerEnable").button_pressed = false
				
	if currentplayeranimation != null:
		var t = Ttime - mintimestampoffset - laglatency
		var kt = t - currentplayeranimationT0
		#if kt < 10:
		PlayerAnimation.seek(kt, true)

func incomingaudiopacket(packet):
	if logrecfile != null:
		logrecfile.store_var({"t":Time.get_ticks_msec()*0.001, "au":packet})
	$TwoVoipSpeaker.receive_audio_packet(packet)
	

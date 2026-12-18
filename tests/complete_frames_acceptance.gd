extends SceneTree

const Local = preload("res://addons/player-networking/PlayerFrameLocal.gd")
const Remote = preload("res://addons/player-networking/PlayerFrameRemote.gd")
const FIRST = NCONSTANTS.CFI_ANIMTRACKS

class Avatar extends Node3D:
	func PF_processlocalavatarposition(_delta: float) -> void:
		pass


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	for fps in [60, 72, 90, 120]:
		var sender := Local.new()
		var samples := 0
		for frame in fps * 10:
			if sender._sample_due(10.0 + roundf(frame * 1e6 / fps) / 1e6):
				samples += 1
		assert(samples == 300)
		assert(sender._sample_due(25.0))
		assert(not sender._sample_due(25.001))
		for angle in [1.99, 2.01]:
			var q := Quaternion(Vector3.UP, deg_to_rad(angle))
			for rotation in [q, -q]:
				assert(sender.trackpropertysignificantlychanged(rotation, Quaternion.IDENTITY) == (angle > 2.0))
		sender.free()

	var avatar := Avatar.new()
	var player := AnimationPlayer.new()
	player.name = "PlayerAnimation"
	avatar.add_child(player)
	var template := Animation.new()
	for kind in [Animation.TYPE_POSITION_3D, Animation.TYPE_ROTATION_3D]:
		template.track_set_path(template.add_track(kind), ^".")
	var library := AnimationLibrary.new()
	library.add_animation("trackstemplate", template)
	player.add_animation_library("playeral", library)
	var frame := Local.new()
	frame.set_process(false)
	avatar.add_child(frame)
	root.add_child(avatar)
	await process_frame
	await process_frame
	frame.set_process(false)
	frame.minframeseconds = 0.0

	# Read the actual packets, including a sub-threshold rotation and a still frame.
	var log_file := FileAccess.create_temp(FileAccess.READ_WRITE)
	frame.logrecfile = log_file
	avatar.rotation.x = deg_to_rad(0.25)
	frame._process(0.016)
	await process_frame
	frame._process(0.016)
	log_file.seek(0)
	var receiver := Remote.new()
	receiver.using_twovoip_clock = true
	var anim := template.duplicate() as Animation
	anim.length = 10.0
	receiver.currentplayeranimation = anim
	for i in 2:
		var packet: Dictionary = log_file.get_var().vd
		assert(packet[FIRST] == avatar.position)
		assert(packet[FIRST + 1].is_equal_approx(avatar.quaternion))
		if i == 0:
			receiver.currentplayeranimationT0 = packet[NCONSTANTS.CFI_TIMESTAMP]
		receiver.networkedavatarthinnedframedata(packet)
		assert(anim.track_get_key_count(0) == i + 1)
		assert(anim.track_get_key_count(1) == i + 1)
		assert(anim.track_get_key_time(0, i) == anim.track_get_key_time(1, i))
	receiver.free()
	avatar.free()
	print("PASS complete animation frames")
	quit()

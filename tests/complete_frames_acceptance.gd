extends SceneTree

const Local = preload("res://addons/player-networking/PlayerFrameLocal.gd")
const Remote = preload("res://addons/player-networking/PlayerFrameRemote.gd")


# A stateful test codec. Pass full values so this checks the boundary without compression.
class Avatar extends Node2D:
	var encoded := 0
	var decoded := 0

	func PF_processlocalavatarposition(_delta: float) -> void:
		pass

	func PF_capturepose() -> Vector2:
		return position

	func PF_encodepose(pose: Vector2, force_keyframe := false) -> Array:
		encoded += 1
		return [pose, force_keyframe, encoded]

	func PF_decodepose(packet: Array) -> Variant:
		if packet.is_empty():
			return null
		decoded += 1
		return packet[0]

	func PF_interpolatepose(a: Vector2, b: Vector2, t: float) -> Vector2:
		return a.lerp(b, t)

	func PF_applypose(pose: Vector2) -> void:
		position = pose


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
		sender.free()

	var avatar := Avatar.new()
	var local := Local.new()
	avatar.add_child(local)
	root.add_child(avatar)
	local.set_process(false)
	local.minframeseconds = 0.0
	avatar.position = Vector2(1, 2)
	var setup: Dictionary = local.datafornewconnectedplayer(false)
	assert(setup.snapshotpose.data == [avatar.position, true, 1])
	var log_file := FileAccess.create_temp(FileAccess.READ_WRITE)
	local.logrecfile = log_file
	local._process(0.016)
	local._process(0.016)
	var join: Dictionary = local.datafornewconnectedplayer(false)
	local._process(0.016)
	log_file.seek(0)
	var first: Dictionary = log_file.get_var().pose
	var second: Dictionary = log_file.get_var().pose
	var third: Dictionary = log_file.get_var().pose
	assert(first.data[1] and not second.data[1] and join.snapshotpose.data[1] and third.data[1])
	assert(first.sequence < second.sequence and second.sequence < join.snapshotpose.sequence)
	assert(join.snapshotpose.sequence < third.sequence)
	var remote := Avatar.new()
	var receiver := Remote.new()
	remote.add_child(receiver)
	root.add_child(remote)
	receiver.set_process(false)
	setup.snapshotpose.timestamp = 1.0
	receiver.startupremoteplayer(setup)
	assert(remote.position == avatar.position and remote.decoded == 1)
	for n in [3, 2, 2]:
		receiver.networkedavatarpose({"timestamp": float(n), "sequence": n, "data": [Vector2(n, 2)]})
	receiver.networkedavatarpose({"timestamp": 4.0, "sequence": 4, "data": []})
	assert(remote.decoded == 3 and receiver._poses.size() == 3)
	var recording := receiver._recording_setup()
	assert(recording.snapshotpose.data == [Vector2(3, 2), true, 1])
	assert(recording.snapshotpose.timestamp == 3.0)
	receiver._play_pose(0.5)
	assert(remote.position == Vector2(1, 2))
	receiver._play_pose(2.25)
	assert(remote.position == Vector2(2.25, 2))
	receiver.networkedavatarpose({"timestamp": 2.1, "sequence": 5, "data": [Vector2(100, 2)]})
	receiver._play_pose(2.0)
	assert(remote.position == Vector2(2.25, 2))
	receiver._play_pose(10.0)
	assert(remote.position == Vector2(3, 2))
	for n in range(4, 501):
		receiver.networkedavatarpose({"timestamp": float(n), "sequence": n, "data": [Vector2(n, 2)]})
	assert(receiver._poses.size() == receiver._MAX_POSES)
	receiver._play_pose(499.5)
	assert(remote.position == Vector2(499.5, 2))
	for path in ["res://controlplayer.tscn", "res://addons/player-networking/FallbackControlplayer.tscn"]:
		var demo = load(path).instantiate()
		var a = demo.PF_capturepose()
		a.position = Vector2.ZERO
		a.volume = 0.0
		a.visible = true
		var b = {"position": Vector2(30, 40), "volume": 1.0, "visible": false}
		demo.PF_applypose(demo.PF_interpolatepose(a, b, 0.5))
		assert(demo.position == Vector2(15, 20) and demo.visible)
		assert(demo.get_node("SpeakingBar").scale.x == 0.5)
		demo.PF_applypose(b)
		assert(not demo.visible)
		demo.free()
	avatar.free()
	remote.free()
	print("PASS pose sampling, codec, late join, ordered bounded playback and 2D players")
	quit()

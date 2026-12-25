extends SceneTree

const PlayerFrameLocal = preload("res://addons/player-networking/PlayerFrameLocal.gd")
const PlayerFrameRemote = preload("res://addons/player-networking/PlayerFrameRemote.gd")
const PlayerConnections = preload("res://addons/player-networking/PlayerConnections.gd")


class RetryProbe extends PlayerConnections:
	var retries := []
	func applyremoteavatarsetup(setup: Dictionary, peer_id: int, node_name: String) -> Node:
		retries.append([peer_id, node_name, setup.snapshotpose.sequence])
		return null


class ResolvingPlayers extends Node:
	func resolve_remote_avatar_scene(path: String) -> String:
		return "fallback" if path == "missing" else path


class MockAvatar extends Node3D:
	var configuration := {
		"schema_version": 1,
		"playername": "Alice",
		"body_scale": 1.25,
		"bone_positions": {"LeftIndexProximal": Vector3(0.0, 0.9, 0.0)},
	}
	var applied_configurations: Array[Dictionary] = []

	func PF_capturepose() -> Vector3:
		return position

	func PF_applypose(pose: Vector3) -> void:
		position = pose

	func PF_interpolatepose(a: Vector3, b: Vector3, t: float) -> Vector3:
		return a.lerp(b, t)

	var changed := true
	var reads: Array[bool] = []

	func PF_getavatarconfiguration(only_if_updated: bool) -> Variant:
		reads.append(only_if_updated)
		if only_if_updated:
			if not changed:
				return null
			changed = false
		return configuration.duplicate(true)

	func PF_applyavatarconfiguration(value: Dictionary) -> void:
		applied_configurations.append(value.duplicate(true))

	func PF_processlocalavatarposition(_delta: float) -> void:
		pass


var failures: Array[String] = []


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	_check(PlayerConnections != null, "PlayerConnections API parses")
	var pc := RetryProbe.new()
	var setup_probe := {"avatarsceneresource": "missing", "snapshotpose": {"sequence": 3}}
	pc.PlayersNode = Node.new()
	_check(pc._resolved_setup(setup_probe) == setup_probe, "unchanged without a resolver")
	pc.PlayersNode.free()
	pc.PlayersNode = ResolvingPlayers.new()
	var resolved := pc._resolved_setup(setup_probe)
	_check(resolved.avatarsceneresource == "fallback" and setup_probe.avatarsceneresource == "missing"
			and resolved.snapshotpose == setup_probe.snapshotpose, "resolve locally without mutating setup")
	var fallback_frame := PlayerFrameRemote.new()
	fallback_frame.networkID = 7
	fallback_frame.name = "PlayerFrame"
	var body := _make_avatar("Fallback")
	body.add_child(fallback_frame)
	root.add_child(body)
	setup_probe.snapshotpose = {"timestamp": 1.0, "sequence": 3, "data": Vector3.ZERO}
	pc._remember_fallback(fallback_frame, setup_probe, resolved)
	fallback_frame._receive_pose({"timestamp": 3.0, "sequence": 5, "data": Vector3.RIGHT})
	fallback_frame._receive_pose({"timestamp": 2.0, "sequence": 4, "data": Vector3.UP})
	_check(fallback_frame._fallback_setup.snapshotpose.sequence == 5 and setup_probe.snapshotpose.sequence == 3,
			"fallback keeps the newest packet without overwriting advertised data")
	pc.RemotePlayers.append(body)
	pc.retry_remote_avatar_scene("other")
	pc.retry_remote_avatar_scene("missing")
	pc.RemotePlayers.clear()
	pc.retry_remote_avatar_scene("missing")
	_check(pc.retries == [[7, "Fallback", 5]], "retry targets only live matching peers with latest pose")
	pc._remember_fallback(fallback_frame, resolved, resolved)
	_check(fallback_frame._fallback_setup.is_empty(), "switch to installed scene cancels retry")
	body.free()
	pc.PlayersNode.free()
	pc.free()
	var local_avatar := _make_avatar("LocalAvatar")
	root.add_child(local_avatar)
	var local_frame := PlayerFrameLocal.new()
	local_frame.name = "PlayerFrame"
	local_avatar.add_child(local_frame)
	await process_frame
	await process_frame

	local_frame.set_process(false)
	local_frame.minframeseconds = 0.0
	local_avatar.reads.clear()
	local_avatar.changed = true
	var setup: Dictionary = local_frame.datafornewconnectedplayer(false)
	_check(setup.has("avatarsceneresource"), "setup identifies the avatar scene")
	_check(setup.has("avatarsetuprevision"), "setup has an ordering revision")
	_check(setup.has("avatarconfiguration"), "setup contains fixed avatar dimensions")
	_check(setup.snapshotpose.data == local_avatar.position, "setup contains the current pose")
	_check(setup.avatarconfiguration == local_avatar.configuration,
			"setup preserves the avatar configuration")

	_check(local_avatar.changed and local_avatar.reads == [false], "join preserves pending change")
	local_frame.waitforavatarsetup()
	local_frame._process(0.016)
	_check(not local_frame.avatarsetuppending and local_avatar.reads == [false, true],
			"runtime broadcast consumes only one snapshot")
	local_frame._process(0.016)
	_check(local_avatar.reads == [false, true, true] and not local_avatar.changed,
			"idle poll reads once without building a snapshot")
	_check(local_frame.datafornewconnectedplayer(false).avatarconfiguration == local_avatar.configuration,
			"late join gets full state after the broadcast")

	var remote_avatar := _make_avatar("RemoteAvatar")
	root.add_child(remote_avatar)
	var remote_frame := PlayerFrameRemote.new()
	remote_frame.name = "PlayerFrame"
	remote_avatar.add_child(remote_frame)
	remote_frame.startupremoteplayer(setup)
	_check(remote_avatar.applied_configurations.size() == 1,
			"remote applies configuration during startup")
	_check(remote_avatar.applied_configurations[0] == local_avatar.configuration,
			"remote receives the exact fixed dimensions")

	var stale_setup := setup.duplicate(true)
	stale_setup.avatarsetuprevision = int(setup.avatarsetuprevision) - 1
	stale_setup.avatarconfiguration.body_scale = 0.5
	remote_frame.networkedavatarsetup(stale_setup)
	_check(remote_avatar.applied_configurations.size() == 1,
			"remote ignores an older setup")

	var changed_setup := setup.duplicate(true)
	changed_setup.avatarsetuprevision = int(setup.avatarsetuprevision) + 1
	changed_setup.avatarconfiguration.body_scale = 0.5
	remote_frame.networkedavatarsetup(changed_setup)
	_check(remote_avatar.applied_configurations.size() == 2,
			"remote applies a newer runtime setup")
	_check(remote_avatar.applied_configurations[1].body_scale == 0.5,
			"runtime setup carries the changed scale")

	for path in ["res://controlplayer.tscn", "res://addons/player-networking/FallbackControlplayer.tscn"]:
		var demo = load(path).instantiate()
		demo.get_node("Label").text = "Alice"
		_check(demo.PF_getavatarconfiguration(true).playername == "Alice", "initial name")
		_check(demo.PF_getavatarconfiguration(true) == null, "unchanged name is quiet")
		demo.get_node("Label").text = "Beth"
		var join = demo.PF_getavatarconfiguration(false)
		_check(join.playername == "Beth" and demo.PF_getavatarconfiguration(true) == join,
				"name change survives a simultaneous join")
		demo.PF_applyavatarconfiguration({"playername": "Cath"})
		_check(demo.playername() == "Cath", "name applied to label")
		demo.free()
	local_avatar.queue_free()
	remote_avatar.queue_free()
	_finish()


func _make_avatar(avatar_name: String) -> MockAvatar:
	var avatar := MockAvatar.new()
	avatar.name = avatar_name
	return avatar


func _check(condition: bool, description: String) -> void:
	if condition:
		print("PASS ", description)
	else:
		failures.append(description)
		printerr("FAIL ", description)


func _finish() -> void:
	if failures.is_empty():
		print("PASS avatar setup acceptance")
	else:
		printerr("%d avatar setup failure(s)" % failures.size())
	quit(failures.size())

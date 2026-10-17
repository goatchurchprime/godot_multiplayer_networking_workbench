extends SceneTree

const ClockSync = preload("res://addons/twovoip/voiphelper/two_voip_clock_sync.gd")
const PlayerFrameRemote = preload("res://addons/player-networking/PlayerFrameRemote.gd")

class MockSpeaker extends Node:
	var estimate := {}

	func set_source_clock_estimate(offset_usec: int, lower_usec: int,
			upper_usec: int, round_trip_usec: int, reason: String,
			unix_offset_usec: int, unix_valid: bool) -> void:
		estimate = {
			"local_minus_peer_usec": offset_usec,
			"lower_bound_usec": lower_usec,
			"upper_bound_usec": upper_usec,
			"round_trip_usec": round_trip_usec,
			"reason": reason,
			"unix_local_minus_peer_usec": unix_offset_usec,
			"unix_offset_valid": unix_valid,
		}


var failures: Array[String] = []


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	var clock_a = ClockSync.new()
	var clock_b = ClockSync.new()
	var speaker_a := MockSpeaker.new()
	var speaker_b := MockSpeaker.new()
	root.add_child(clock_a)
	root.add_child(clock_b)
	root.add_child(speaker_a)
	root.add_child(speaker_b)

	clock_a.register_peer("2", speaker_b)
	clock_b.register_peer("1", speaker_a)
	clock_a.transmit_packet.connect(
			func(packet, _recipient): clock_b.receive_packet("1", packet))
	clock_b.transmit_packet.connect(
			func(packet, _recipient): clock_a.receive_packet("2", packet))
	clock_a.transport_connected("1")
	clock_b.transport_connected("2")

	await _wait_for(func(): return clock_a.has_estimate("2") \
			and clock_b.has_estimate("1"), 2.0, "opaque clock packets produce estimates")
	_check(not speaker_a.estimate.is_empty() and not speaker_b.estimate.is_empty(),
			"TwoVoIP applies estimates to registered speakers")

	var estimate: Dictionary = clock_a.get_estimate("2")
	var aligned_offset := PlayerFrameRemote.timeline_offset_seconds(0.250, estimate)
	_check(is_equal_approx(aligned_offset,
			int(estimate.local_minus_peer_usec) / 1000000.0),
			"avatar timing uses the TwoVoIP peer offset")
	_check(PlayerFrameRemote.timeline_offset_seconds(0.250, {}) == 0.250,
			"avatar timing retains its arrival-based fallback")

	clock_a.transport_disconnected()
	clock_b.transport_disconnected()
	clock_a.queue_free()
	clock_b.queue_free()
	speaker_a.queue_free()
	speaker_b.queue_free()
	_finish()


func _wait_for(predicate: Callable, timeout_seconds: float, description: String) -> void:
	var deadline := Time.get_ticks_msec() + int(timeout_seconds * 1000.0)
	while not predicate.call() and Time.get_ticks_msec() < deadline:
		await process_frame
	if not predicate.call():
		_fail("timeout: " + description)


func _check(condition: bool, description: String) -> void:
	if condition:
		print("PASS ", description)
	else:
		_fail(description)


func _fail(message: String) -> void:
	failures.append(message)
	printerr("FAIL ", message)


func _finish() -> void:
	if failures.is_empty():
		print("PASS TwoVoIP workbench clock acceptance")
	else:
		printerr("%d TwoVoIP workbench failure(s)" % failures.size())
	quit(failures.size())

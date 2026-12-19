extends VBoxContainer

# The controls measure one outgoing pose stream and one selected receiver.
@onready var _connections = get_node("../..")
@onready var _rate: HSlider = $Rate/Slider

var _start_usec := 0
var _refresh_usec := 0
var _samples := 0
var _bytes := 0
var _tx_bytes := 0

var _selected: Node
var _received_start := 0
var _received_count := 0
var _incoming_hz := "—"
var _peer_id := 0
var _next_probe := 0
var _last_reply := 0
var _rtt_ms := 0.0
var _pending: Array[int] = []


func _ready() -> void:
	_rate.value_changed.connect(_set_rate)
	visibility_changed.connect(_reset_measurements)


func _set_rate(hz: float) -> void:
	$Rate/Target.text = "%d Hz" % int(hz)
	# Keep the elapsed part of the sample interval when dragging the slider.
	var sender = _connections.LocalPlayerFrame
	var now := Time.get_ticks_usec() * 0.000001
	var remaining := 0.0
	if sender.minframeseconds > 0.0:
		remaining = clampf((sender._next_sample_time - now) / sender.minframeseconds, 0.0, 1.0)
	sender.minframeseconds = 1.0 / hz
	sender._next_sample_time = now + remaining / hz


func _reset_measurements() -> void:
	_start_usec = Time.get_ticks_usec()
	_samples = 0
	_bytes = 0
	_tx_bytes = 0
	_selected = null
	_peer_id = 0
	_pending.clear()
	_last_reply = 0
	_refresh_usec = 0
	$Outgoing.text = "Measuring local pose stream…"
	$Incoming.text = "Select a peer or doppelganger for playback measurements"


func _sample(frame: Dictionary, recipients: int) -> void:
	var size_bytes := var_to_bytes(frame).size()
	_samples += 1
	_bytes += size_bytes
	_tx_bytes += size_bytes * recipients


func _process(_delta: float) -> void:
	if not is_visible_in_tree():
		return
	var now := Time.get_ticks_usec()
	if now < _refresh_usec:
		return
	_refresh_usec = now + 100000
	if _start_usec == 0:
		_start_usec = now
	var seconds := (now - _start_usec) * 0.000001
	if seconds >= 1.0:
		$Outgoing.text = "Local   %.1f Hz     %.0f B/pose     %.1f kbit/s per stream     TX %.1f kbit/s" % [
			_samples / seconds, float(_bytes) / maxi(1, _samples),
			_bytes * 0.008 / seconds, _tx_bytes * 0.008 / seconds]
		_start_usec = now
		_samples = 0
		_bytes = 0
		_tx_bytes = 0

	var index: int = _connections.PlayerList.selected
	var frame: Node = null
	if index >= 0 and index < _connections.PlayersNode.get_child_count():
		frame = _connections.PlayersNode.get_child(index).get_node_or_null("PlayerFrame")
	if frame == _connections.LocalPlayerFrame:
		frame = null
	if frame != _selected or (_peer_id != 0 and not is_instance_valid(_selected)):
		_selected = frame
		_peer_id = frame.networkID if frame != null else 0
		_received_start = now
		_received_count = frame._received_count if frame != null else 0
		_incoming_hz = "—"
		_last_reply = 0
		_pending.clear()
	if frame == null:
		$Incoming.text = "Select a peer or doppelganger for playback measurements"
		return

	if now - _received_start >= 1000000:
		_incoming_hz = "%.1f Hz" % ((frame._received_count - _received_count) * 1e6 / (now - _received_start))
		_received_start = now
		_received_count = frame._received_count
	var headroom := "—"
	if frame.initialframestate != 0 and not frame._poses.is_empty():
		headroom = "%+.0f ms" % frame._headroom_ms
	var queue := "—"
	var rtt := "—"
	if _peer_id > 0 and _peer_id in multiplayer.get_peers():
		var buffered := _buffered_bytes(multiplayer.multiplayer_peer, _peer_id)
		if buffered >= 0:
			queue = "%d B" % buffered
		if now >= _next_probe:
			_next_probe = now + 1000000
			_pending.append(now)
			if _pending.size() > 3:
				_pending.pop_front()
			_connections.rpc_id(_peer_id, "RPC_pose_probe", now, false)
		if _last_reply > 0 and now - _last_reply <= 3000000:
			rtt = "%.1f ms" % _rtt_ms
	$Incoming.text = "Selected   RX %s     Headroom %s     RTT %s     RTC queue %s" % [
		_incoming_hz, headroom, rtt, queue]


func _reply(peer_id: int, sent_usec: int) -> void:
	if peer_id != _peer_id or not _pending.has(sent_usec) or not is_visible_in_tree():
		return
	_last_reply = Time.get_ticks_usec()
	_rtt_ms = (_last_reply - sent_usec) * 0.001
	while not _pending.is_empty() and _pending.front() <= sent_usec:
		_pending.pop_front()


static func _buffered_bytes(transport: MultiplayerPeer, peer_id: int) -> int:
	if not transport is WebRTCMultiplayerPeer or not transport.has_peer(peer_id):
		return -1
	var peer: Dictionary = transport.get_peer(peer_id)
	if not peer.connected:
		return -1
	var total := 0
	for channel in peer.channels:
		total += channel.get_buffered_amount()
	return total

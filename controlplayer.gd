extends Area2D

var minmouseposition = Vector2(300 - 1800/2, 400 - 1500/2)
var maxmouseposition = Vector2(300 + 1800/2, 400 + 1500/2)

# The PF_functions are called by the PlayerConnections object and the 
# PlayerFrame node which is a child of this player node and handles 
# the rpc calls between the players in the network

# This same class is used for the local player and the remote players, 
# so the send and receive data functions can be seen here in pairs

# Startup initialization of ourself (before a connection has been made)
var possibleusernames = ["Alice", "Beth", "Cath", "Dan", "Earl", "Fred", "George", "Harry", "Ivan", "John", "Kevin", "Larry", "Martin", "Oliver", "Peter", "Quentin", "Robert", "Samuel", "Thomas", "Ulrik", "Victor", "Wayne", "Xavier", "Youngs", "Zephir"]
func PF_initlocalplayer():
	randomize()
	position.y += randi()%300
	modulate = Color.YELLOW
	$Label.text = possibleusernames[randi()%len(possibleusernames)]

func PF_spawninfo_fornewplayer():
	var pos = position
	pos.y -= 20
	while true:
		for player in get_parent().get_children():
			if player != self:
				if abs(player.position.y - pos.y) < 10 and abs(player.position.x - pos.x) < 500:
					pos.y = player.position.y - 20
					continue
		break
	return { "position": pos }

func PF_spawninfo_receivedfromserver(sfd, PlayerConnection):
	position = sfd["position"]
	PlayerConnection.spawninfoforclientprocessed()

var mousedraggingplayer = true
func _input(event):
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if not event.pressed and get_node("../../SyncObjects").currentmousetoy == null:
			print(event)
			mousedraggingplayer = not mousedraggingplayer
		
func PF_processlocalavatarposition(delta):
	if get_window().has_focus():
		var quickoptions = get_node("../../../../QuickOptions")
		if quickoptions.subviewpointcontainerhasmouse and mousedraggingplayer:
			global_position = get_global_mouse_position().clamp(minmouseposition, maxmouseposition)
		$SpeakingBar.scale.x = quickoptions.microphonevolume()

func playername():
	return $Label.text 

var _last_sent_name: Variant = null

func PF_getavatarconfiguration(only_if_updated: bool) -> Variant:
	var current: String = $Label.text
	if only_if_updated:
		if current == _last_sent_name:
			return null
		_last_sent_name = current
	return {"playername": current}

func PF_applyavatarconfiguration(configuration: Dictionary) -> void:
	$Label.text = configuration["playername"]


func PF_capturepose() -> Dictionary:
	return {"position": position, "volume": $SpeakingBar.scale.x, "visible": visible}


func PF_interpolatepose(a: Dictionary, b: Dictionary, t: float) -> Dictionary:
	return {
		"position": a.position.lerp(b.position, t),
		"volume": lerpf(a.volume, b.volume, t),
		"visible": a.visible if t < 1.0 else b.visible,
	}


func PF_applypose(pose: Dictionary) -> void:
	position = pose.position
	$SpeakingBar.scale.x = pose.volume
	visible = pose.visible


func PF_doppelgangerpose(pose: Dictionary, _initial_pose: Dictionary) -> Dictionary:
	var mirrored := pose.duplicate()
	mirrored.position.y = 339 - pose.position.y
	return mirrored

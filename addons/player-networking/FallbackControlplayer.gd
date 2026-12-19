extends Control

var possibleusernames = ["Alice", "Beth", "Cath", "Dan", "Earl", "Fred", "George", "Harry", "Ivan", "John", "Kevin", "Larry", "Martin", "Oliver", "Peter", "Quentin", "Robert", "Samuel", "Thomas", "Ulrik", "Victor", "Wayne", "Xavier", "Youngs", "Zephir"]
func PF_initlocalplayer():
	randomize()
	$Label.text = possibleusernames[randi()%len(possibleusernames)]

func PF_spawninfo_fornewplayer():
	return { "position": position - Vector2(0,20*get_parent().get_child_count()) }

func PF_spawninfo_receivedfromserver(sfd, PlayerConnection):
	position = sfd["position"]
	PlayerConnection.spawninfoforclientprocessed()

func PF_processlocalavatarposition(delta):
	pass
	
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

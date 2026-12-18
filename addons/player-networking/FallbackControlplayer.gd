extends Control

var possibleusernames = ["Alice", "Beth", "Cath", "Dan", "Earl", "Fred", "George", "Harry", "Ivan", "John", "Kevin", "Larry", "Martin", "Oliver", "Peter", "Quentin", "Robert", "Samuel", "Thomas", "Ulrik", "Victor", "Wayne", "Xavier", "Youngs", "Zephir"]
func PF_initlocalplayer():
	randomize()
	$Label.text = possibleusernames[randi()%len(possibleusernames)]

func PF_spawninfo_fornewplayer():
	return { NCONSTANTS.CFI_ANIMTRACKS+0: position - Vector2(0,20*get_parent().get_child_count()) }

func PF_spawninfo_receivedfromserver(sfd, PlayerConnection):
	position = sfd[NCONSTANTS.CFI_ANIMTRACKS+0]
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

static func PF_changethinnedframedatafordoppelganger(fd, doppelnetoffset):
	fd[NCONSTANTS.CFI_TIMESTAMP] += doppelnetoffset
	if fd.has(NCONSTANTS.CFI_TIMESTAMPPREV):
		fd[NCONSTANTS.CFI_TIMESTAMPPREV] += doppelnetoffset
	if fd.has(NCONSTANTS.CFI_ANIMTRACKS+0):
		fd[NCONSTANTS.CFI_ANIMTRACKS+0].y = 339 - fd[NCONSTANTS.CFI_ANIMTRACKS+0].y
	

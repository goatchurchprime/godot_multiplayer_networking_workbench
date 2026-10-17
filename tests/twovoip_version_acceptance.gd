extends SceneTree

const Compatibility = preload(
		"res://addons/player-networking/PlayerNetworkingCompatibility.gd")

var failures: Array[String] = []


func _init() -> void:
	_check(Compatibility.twovoip_compatibility_error("7.0.0", "7.0.0").is_empty(),
			"minimum supported version")
	_check(Compatibility.twovoip_compatibility_error("7.12.3", "7.12.3").is_empty(),
			"newer compatible minor version")
	_check(not Compatibility.twovoip_compatibility_error("7.0.0", "7.0.1").is_empty(),
			"script/native mismatch")
	_check(not Compatibility.twovoip_compatibility_error("6.9.9", "6.9.9").is_empty(),
			"version below supported range")
	_check(not Compatibility.twovoip_compatibility_error("8.0.0", "8.0.0").is_empty(),
			"next breaking major version")
	_check(not Compatibility.twovoip_compatibility_error("development", "development").is_empty(),
			"malformed version")
	_check(Compatibility.runtime_twovoip_error().is_empty(),
			"installed TwoVoIP script and native binary")

	if failures.is_empty():
		print("PASS player-networking/TwoVoIP compatibility acceptance")
	else:
		printerr("%d compatibility failure(s)" % failures.size())
	quit(failures.size())


func _check(condition: bool, description: String) -> void:
	if condition:
		print("PASS ", description)
	else:
		failures.append(description)
		printerr("FAIL ", description)

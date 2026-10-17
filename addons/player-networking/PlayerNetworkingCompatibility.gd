extends RefCounted

## Dependency contract owned by player-networking, not by TwoVoIP.
## TwoVoIP separately verifies that its GDScript and native binary match.

const VERSION := "2.0-development"
const MINIMUM_TWOVOIP_VERSION := "7.0.0"
const NEXT_BREAKING_TWOVOIP_VERSION := "8.0.0"


static func runtime_twovoip_error() -> String:
	if not ClassDB.class_exists("TwovoipOpusEncoder"):
		return "player-networking %s requires TwoVoIP, but its native binary did not load" % VERSION
	return twovoip_compatibility_error(TwoVoip.VERSION, TwoVoip.get_version_info())


static func twovoip_compatibility_error(script_version: String, native_version: String) -> String:
	if script_version != native_version:
		return "TwoVoIP script/native mismatch: script %s, binary %s" % [
			script_version, native_version]

	var found := _parse_version(script_version)
	var minimum := _parse_version(MINIMUM_TWOVOIP_VERSION)
	var next_breaking := _parse_version(NEXT_BREAKING_TWOVOIP_VERSION)
	if found.is_empty():
		return "player-networking %s cannot parse TwoVoIP version '%s'" % [
			VERSION, script_version]
	if _compare_versions(found, minimum) < 0 or _compare_versions(found, next_breaking) >= 0:
		return "player-networking %s requires TwoVoIP >= %s and < %s; found %s" % [
			VERSION, MINIMUM_TWOVOIP_VERSION, NEXT_BREAKING_TWOVOIP_VERSION,
			script_version]
	return ""


static func _parse_version(version: String) -> PackedInt32Array:
	var fields := version.split(".")
	if fields.size() != 3:
		return PackedInt32Array()
	var parsed := PackedInt32Array()
	for field in fields:
		if not field.is_valid_int() or int(field) < 0:
			return PackedInt32Array()
		parsed.append(int(field))
	return parsed


static func _compare_versions(left: PackedInt32Array, right: PackedInt32Array) -> int:
	for index in range(3):
		if left[index] < right[index]:
			return -1
		if left[index] > right[index]:
			return 1
	return 0

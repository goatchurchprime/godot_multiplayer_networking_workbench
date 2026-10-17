@tool
extends "res://addons/gd-plug/plug.gd"

func _plugging():
	# MQTT and TwoVoIP are live sibling checkouts linked into addons/.  They are
	# deliberately not managed here: gd-plug updates must not replace those links.
	plug("goatchurchprime/godot-webrtc-addon", {"branch":"v1.1.0"})

# res://addons/gaze-playtest/plugin.gd
@tool
extends EditorPlugin

var _gaze_playtest_sdk = null

const _sdk_path = "res://addons/gaze-playtest/gaze-playtest.gd"
const _sdk_name = "Gaze Playtest SDK"

func _enter_tree() -> void:
	_gaze_playtest_sdk = preload(_sdk_path).new()
	_gaze_playtest_sdk.name = _sdk_name
	add_autoload_singleton(_sdk_name, _sdk_path)
	
	print("Gaze Playtest SDK Loaded")
	
func _exit_tree() -> void:
	remove_autoload_singleton(_sdk_name)
	if (_gaze_playtest_sdk):
		_gaze_playtest_sdk.queue_free()
		
	print("Gaze Playtest SDK Destroyed")

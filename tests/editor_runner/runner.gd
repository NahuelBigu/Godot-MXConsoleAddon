@tool
extends EditorPlugin
var suite: RefCounted

func _enter_tree() -> void:
	if "--mx-regression" in OS.get_cmdline_user_args():
		call_deferred("_run_suite")

func _run_suite() -> void:
	get_tree().create_timer(30).timeout.connect(func(): get_tree().quit(1))
	await get_tree().process_frame
	suite = load("res://tests/bridge_regression.gd").new()
	await suite.run(get_tree())



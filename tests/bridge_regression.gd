extends RefCounted
var tree: SceneTree
var root: Window

const BridgeService := preload("res://addons/mx_creative_console/core/mx_bridge_service.gd")
const Bridge := preload("res://addons/mx_creative_console/core/mx_bridge.gd")
const Gesture := preload("res://addons/mx_creative_console/core/mx_gesture_undo.gd")
const TransformProvider := preload("res://addons/mx_creative_console/providers/node_transform_provider.gd")
var failed := false

func check(value: bool, message: String) -> void:
	if not value:
		failed = true
		push_error(message)

func run(scene_tree: SceneTree) -> void:
	tree = scene_tree
	root = tree.root
	await _run()

func _run() -> void:
	check(load("res://addons/mx_creative_console/plugin.gd").can_instantiate(), "Plugin must parse")
	var service := BridgeService.new()
	var event := {"id": "mx.transform.position_x", "kind": "set_float",
		"value": 1.0, "relative": true, "session": service.session_id, "context_token": "test"}
	check(service._append_events_from_body("invalid") == 400, "Invalid JSON rejected")
	check(service.compatibility_warning.is_empty(), "No compatibility warning by default")
	check(service._append_events_from_body(JSON.stringify({"schema": 1, "events": [event]})) == 400, "Old schema rejected")
	check(service.compatibility_warning.contains("Logi plugin (GodotMxBridge) is outdated"), "Old plugin warning set")
	check(not service.compatibility_warning.containsn("github"), "Warning points to the official stores")
	var newer := BridgeService.new()
	newer._append_events_from_body(JSON.stringify({"schema": 3, "events": [event]}))
	check(newer.compatibility_warning.contains("Godot Asset Store"), "Newer plugin warning set")
	newer.free()
	check(service._append_events_from_body(JSON.stringify({"schema": 2, "events": [event]})) == 204, "Valid batch accepted")
	check(service.take_pending_events().size() == 1, "Pending events delivered")
	var wrong := event.duplicate()
	wrong.session = "old"
	check(service._append_events_from_body(JSON.stringify({"schema": 2, "events": [wrong]})) == 409, "Old session rejected")
	var batch: Array = []
	for i in range(64):
		batch.append(event)
	for i in range(8):
		check(service._append_events_from_body(JSON.stringify({"schema": 2, "events": batch})) == 204, "Queue capacity")
	check(service._append_events_from_body(JSON.stringify({"schema": 2, "events": [event]})) == 429, "Queue overflow rejected")
	check(service.take_pending_events().size() == 64, "Bounded drain")
	service.free()
	print("PASS: HTTP validation, session and queue bounds")

	var node := Node3D.new()
	root.add_child(node)
	var context := {"selected_nodes": [node], "scene_path": "test"}
	var token := Bridge.context_identity(context)
	var replacement := Node3D.new()
	root.add_child(replacement)
	check(token != Bridge.context_identity({"selected_nodes": [replacement], "scene_path": "test"}), "Replaced node identity")
	replacement.free()

	var manager := EditorInterface.get_editor_undo_redo()
	var provider := TransformProvider.new()
	var relative := {"id": "mx.transform.position_x", "kind": "set_float", "value": 1.0, "relative": true}
	for i in range(10):
		check(provider.apply_event(relative, context, null, manager), "Transform apply")
		check(is_equal_approx(node.position.x, float(i + 1)), "Movement must be immediate")
	var history := manager.get_history_undo_redo(manager.get_object_history_id(node))
	check(history.undo(), "Gesture undo exists")
	check(is_zero_approx(node.position.x), "One undo restores initial position")
	check(history.redo(), "Gesture redo exists")
	check(is_equal_approx(node.position.x, 10.0), "Redo restores endpoint")
	# Undo/redo is an external boundary, even without a pause.
	provider.apply_event(relative, context, null, manager)
	check(history.undo(), "New gesture undo")
	check(is_equal_approx(node.position.x, 10.0), "New gesture did not merge previous")
	provider.apply_event({"id": relative.id, "kind": "set_float", "value": 0.0}, context, null, manager)
	provider.apply_event(relative, context, null, manager)
	history.undo()
	check(is_zero_approx(node.position.x), "Reset is a gesture barrier")
	var node2 := Node2D.new()
	root.add_child(node2)
	var ctx2 := {"selected_nodes": [node2]}
	Gesture.reset()
	for i in range(4):
		provider.apply_event(relative, ctx2, null, manager)
	var hist2 := manager.get_history_undo_redo(manager.get_object_history_id(node2))
	hist2.undo()
	check(is_zero_approx(node2.position.x), "Node2D gesture undo")
	hist2.redo()
	check(is_equal_approx(node2.position.x, 4.0), "Node2D redo")
	await tree.create_timer(0.3).timeout
	provider.apply_event(relative, ctx2, null, manager)
	hist2.undo()
	check(is_equal_approx(node2.position.x, 4.0), "Pause separates gestures: actual=%s" % node2.position.x)
	node2.free()
	manager.clear_history()
	node.free()
	print("PASS: continuous transform, gesture undo, redo and reset barrier")
	# Exercise the actual editor addon's HTTP listener and provider dispatch.
	var fixture := Node3D.new()
	fixture.name = "MXNetworkFixture"
	root.add_child(fixture)
	EditorInterface.get_selection().clear()
	EditorInterface.get_selection().add_node(fixture)
	await tree.create_timer(0.5).timeout
	var http := HTTPRequest.new()
	http.timeout = 2
	root.add_child(http)
	check(http.request("http://127.0.0.1:17421/context") == OK, "HTTP GET starts")
	var response: Array = await http.request_completed
	check(response[1] == 200, "Real HTTP context response")
	var envelope: Dictionary = JSON.parse_string((response[3] as PackedByteArray).get_string_from_utf8())
	check(int(envelope.get("schema", 0)) == 3, "Real bridge protocol")
	var input := {"id": "mx.transform.position_x", "kind": "set_float", "relative": true,
		"value": 2.0, "session": envelope.get("session"), "context_token": envelope.get("context_token"), "gesture": "network"}
	var body := JSON.stringify({"schema": 2, "events": [input, input, input]})
	http.request("http://127.0.0.1:17421/events", ["Content-Type: application/json"], HTTPClient.METHOD_POST, body)
	response = await http.request_completed
	check(response[1] == 204, "Real HTTP batch accepted")
	await tree.create_timer(0.15).timeout
	check(is_equal_approx(fixture.position.x, 6.0), "HTTP events applied by actual addon")
	var other := Node3D.new()
	root.add_child(other)
	EditorInterface.get_selection().clear()
	EditorInterface.get_selection().add_node(other)
	http.request("http://127.0.0.1:17421/events", ["Content-Type: application/json"], HTTPClient.METHOD_POST, body)
	response = await http.request_completed
	await tree.create_timer(0.15).timeout
	check(is_zero_approx(other.position.x), "Stale target must not move new selection")
	EditorInterface.get_selection().clear()
	fixture.free()
	other.free()
	http.queue_free()
	print("PASS: real HTTP GET/POST, editor dispatch and stale-selection protection")
	tree.quit.call_deferred(1 if failed else 0)







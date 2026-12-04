extends Node
## Autoload registered by the MX Creative Console addon (name: MXInputRuntime).
## Receives InputMap actions from the editor over the debugger channel and injects them into the running game
## as [InputEventAction]s, so [method Input.is_action_pressed], [code]_input[/code] and friends see them like real input.
## Inert outside debug runs from the editor (no debugger → nothing is registered).

const CAPTURE := "mx_input"
## A tap stays pressed this long so [method Input.is_action_just_pressed] and per-frame polling both see it.
const TAP_SECONDS := 0.12

## Live performance metrics are pushed to the editor at this rate (console LCD "Performance" key).
const PERF_INTERVAL := 0.5

var _held: Dictionary = {}
var _perf_timer: Timer


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if not EngineDebugger.is_active():
		return
	if not EngineDebugger.has_capture(CAPTURE):
		EngineDebugger.register_message_capture(CAPTURE, _on_message)
	_perf_timer = Timer.new()
	_perf_timer.wait_time = PERF_INTERVAL
	_perf_timer.ignore_time_scale = true
	_perf_timer.process_mode = Node.PROCESS_MODE_ALWAYS
	_perf_timer.timeout.connect(_send_perf)
	add_child(_perf_timer)
	_perf_timer.start()


## Order must match mx_input_debugger_plugin.gd PERF_KEYS.
func _send_perf() -> void:
	var mb := 1.0 / (1024.0 * 1024.0)
	EngineDebugger.send_message(CAPTURE + ":perf", [
		Performance.get_monitor(Performance.TIME_FPS),
		Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
		Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
		Performance.get_monitor(Performance.MEMORY_STATIC) * mb,
		Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) * mb,
		Performance.get_monitor(Performance.OBJECT_COUNT),
		Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
		Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT),
		Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
		Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME),
		Performance.get_monitor(Performance.PHYSICS_2D_ACTIVE_OBJECTS),
		Performance.get_monitor(Performance.PHYSICS_3D_ACTIVE_OBJECTS),
	])


func _exit_tree() -> void:
	if EngineDebugger.is_active() and EngineDebugger.has_capture(CAPTURE):
		EngineDebugger.unregister_message_capture(CAPTURE)


func _on_message(message: String, data: Array) -> bool:
	var msg := message.trim_prefix(CAPTURE + ":")
	match msg:
		"tap":
			if data.size() >= 1:
				_tap(StringName(str(data[0])))
			return true
		"press":
			if data.size() >= 1:
				_send(StringName(str(data[0])), true)
			return true
		"release":
			if data.size() >= 1:
				_send(StringName(str(data[0])), false)
			return true
		"release_all":
			for a in _held.keys():
				_send(a, false)
			return true
	return false


func _tap(action: StringName) -> void:
	_send(action, true)
	# Process-always timer that ignores time scale, so taps still work while the game is slowed down.
	get_tree().create_timer(TAP_SECONDS, true, false, true).timeout.connect(_send.bind(action, false))


func _send(action: StringName, pressed: bool) -> void:
	if not InputMap.has_action(action):
		push_warning("[MX Creative Console] Unknown input action: %s" % action)
		return
	if pressed:
		_held[action] = true
	else:
		_held.erase(action)
	var ev := InputEventAction.new()
	ev.action = action
	ev.pressed = pressed
	ev.strength = 1.0 if pressed else 0.0
	Input.parse_input_event(ev)
	_ack(action, pressed)


## Acknowledge with the state the game sees once the event is flushed (parsed input is applied next frame).
func _ack(action: StringName, pressed: bool) -> void:
	await get_tree().process_frame
	EngineDebugger.send_message(CAPTURE + ":ack", [String(action), pressed, Input.is_action_pressed(action)])

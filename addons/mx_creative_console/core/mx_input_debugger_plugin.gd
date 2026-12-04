@tool
extends EditorDebuggerPlugin
## Editor half of the InputMap "gamepad": forwards actions to the running game through the debugger session.
## The game half is the [code]MXInputRuntime[/code] autoload (runtime/mx_input_runtime.gd).

const CAPTURE := "mx_input"


func _has_capture(capture: String) -> bool:
	return capture == CAPTURE


## Last acknowledgement from the game: "<action> sent=<0|1> game=<0|1>" (game = Input.is_action_pressed after injection).
var last_ack := ""


## Keys of the "mx_input:perf" array sent by the game (same order as mx_input_runtime.gd _send_perf).
const PERF_KEYS: PackedStringArray = [
	"fps", "process_ms", "physics_ms", "mem_static_mb", "mem_video_mb",
	"objects", "nodes", "orphans", "draw_calls", "primitives", "render_objects",
	"phys2d_active", "phys3d_active",
]
## Metrics older than this are considered stale (game stopped / frozen at a breakpoint).
const PERF_STALE_MSEC := 2000

## Latest metrics from the running game (keys = PERF_KEYS) and when they arrived.
var last_perf: Dictionary = {}
var last_perf_msec := -100000
## Increments on every perf message (lets the editor poll detect "new data" cheaply).
var perf_seq := 0


## Fresh metrics, or an empty dictionary when the game is not reporting.
func get_live_perf() -> Dictionary:
	if last_perf.is_empty() or Time.get_ticks_msec() - last_perf_msec > PERF_STALE_MSEC:
		return {}
	return last_perf


func _capture(message: String, data: Array, _session_id: int) -> bool:
	if message == CAPTURE + ":perf":
		var d := {}
		for i in mini(data.size(), PERF_KEYS.size()):
			d[PERF_KEYS[i]] = float(data[i])
		last_perf = d
		last_perf_msec = Time.get_ticks_msec()
		perf_seq += 1
		return true
	if message == CAPTURE + ":ack" and data.size() >= 3:
		last_ack = "%s sent=%d game=%d" % [str(data[0]), int(bool(data[1])), int(bool(data[2]))]
		return true
	return false


## Sends [code]mx_input:<message>[/code] to every active session. Returns how many sessions received it.
func send(message: String, data: Array = []) -> int:
	var sent := 0
	for s in get_sessions():
		var session := s as EditorDebuggerSession
		if session != null and session.is_active():
			session.send_message(CAPTURE + ":" + message, data)
			sent += 1
	return sent


func has_active_session() -> bool:
	for s in get_sessions():
		var session := s as EditorDebuggerSession
		if session != null and session.is_active():
			return true
	return false

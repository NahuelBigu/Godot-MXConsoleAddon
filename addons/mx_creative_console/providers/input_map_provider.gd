extends MXOptionProvider
## InputMap "gamepad": lists the project's input actions and fires them into the running game.
## Events: [code]mx.input.action[/code] (trigger, fields [code]action[/code] + [code]mode[/code] = tap|press|release)
## and [code]mx.input.release_all[/code]. Delivery goes through [code]mx_input_debugger_plugin.gd[/code].

const ID_ACTION := "mx.input.action"
const ID_RELEASE_ALL := "mx.input.release_all"
const AUTOLOAD_NAME := "MXInputRuntime"
const AUTOLOAD_PATH := "res://addons/mx_creative_console/runtime/mx_input_runtime.gd"

## Built-in actions worth having on a gamepad (the rest of ui_* are text-editing actions).
const UI_ACTIONS := [
	"ui_accept", "ui_cancel", "ui_select", "ui_left", "ui_right", "ui_up", "ui_down",
	"ui_focus_next", "ui_focus_prev", "ui_page_up", "ui_page_down", "ui_home", "ui_end",
]
const MAX_ACTIONS := 128
const CACHE_MS := 1500

## Set by plugin.gd ([EditorDebuggerPlugin] with a [code]send(message, data)[/code] method).
## Stored in Engine meta too: a script hot-reload resets static vars, which used to silently cut the
## gamepad / performance channel until the project was reloaded.
const _DBG_META := &"mx_input_debugger_plugin"
static var debugger_plugin: Object:
	set(value):
		Engine.set_meta(_DBG_META, value)
	get:
		if not Engine.has_meta(_DBG_META):
			return null
		var o: Variant = Engine.get_meta(_DBG_META)
		return o if is_instance_valid(o) else null

static var _cache: Array = []
static var _cache_at := -100000


func _init() -> void:
	priority = 15


## Project actions first (project.godot order), then the useful built-in ui_* actions.
static func list_actions() -> Array:
	var now := Time.get_ticks_msec()
	if now - _cache_at < CACHE_MS:
		return _cache
	var custom: Array = []
	var builtin: Array = []
	for p in ProjectSettings.get_property_list():
		var key := str(p.get("name", ""))
		if not key.begins_with("input/"):
			continue
		var action := key.substr(6)
		if action.begins_with("ui_") or action.begins_with("spatial_editor/"):
			if action in UI_ACTIONS:
				builtin.append(action)
		else:
			custom.append(action)
	builtin.sort_custom(func(a, b) -> bool: return UI_ACTIONS.find(a) < UI_ACTIONS.find(b))
	var out := custom + builtin
	if out.size() > MAX_ACTIONS:
		out.resize(MAX_ACTIONS)
	_cache = out
	_cache_at = now
	return out


static func invalidate() -> void:
	_cache_at = -100000


static func runtime_ready() -> bool:
	return ProjectSettings.has_setting("autoload/" + AUTOLOAD_NAME)


static func last_ack() -> String:
	return str(debugger_plugin.get("last_ack")) if debugger_plugin != null else ""


## Live performance metrics reported by the running game (empty when not reporting).
static func live_perf() -> Dictionary:
	if debugger_plugin == null or not debugger_plugin.has_method("get_live_perf"):
		return {}
	return debugger_plugin.call("get_live_perf") as Dictionary


## Bumps on every metrics message; the editor poll uses it to republish the snapshot.
static func perf_seq() -> int:
	return int(debugger_plugin.get("perf_seq")) if debugger_plugin != null else 0


static func extend_context() -> Dictionary:
	return {"input_actions": list_actions(), "input_runtime_ready": runtime_ready()}


func build_options(_context: Dictionary) -> Array:
	return []


func apply_event(
	event: Dictionary,
	context: Dictionary,
	_editor: EditorInterface,
	_undo: EditorUndoRedoManager,
) -> bool:
	var id := str(event.get("id", ""))
	if id != ID_ACTION and id != ID_RELEASE_ALL:
		return false
	if debugger_plugin == null:
		push_warning("[MX Creative Console] Input gamepad: debugger plugin not registered.")
		return true
	if not bool(context.get("is_playing", false)):
		return true
	if id == ID_RELEASE_ALL:
		debugger_plugin.call("send", "release_all", [])
		return true
	var action := str(event.get("action", ""))
	var mode := str(event.get("mode", "tap"))
	if action.is_empty() or not (action in list_actions()):
		return true
	if mode not in ["tap", "press", "release"]:
		mode = "tap"
	debugger_plugin.call("send", mode, [action])
	return true

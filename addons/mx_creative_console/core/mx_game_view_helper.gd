class_name MXGameViewHelper
extends RefCounted
## Drives the editor Game tab process controls (Suspend toggle + speed preset menu).
## Those controls talk to the running game through the debugger session, so — unlike
## [member Engine.time_scale] in the editor process — they reach separate-window runs too.

## Same presets and order as the Game tab speed menu (item id == index).
const SPEEDS: Array[float] = [0.0625, 0.125, 0.25, 0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0, 4.0, 8.0, 16.0]
const LABELS: Array[String] = ["1/16", "1/8", "1/4", "1/2", "3/4", "1.0", "1.25", "1.5", "1.75", "2.0", "4.0", "8.0", "16.0"]
const DEFAULT_INDEX := 5

static var _speed_ref: WeakRef
static var _suspend_ref: WeakRef


## Speed preset [MenuButton] of the Game tab (13 items, first one "1/16×").
static func speed_button(editor: EditorInterface) -> MenuButton:
	if _speed_ref != null:
		var cached: Variant = _speed_ref.get_ref()
		if is_instance_valid(cached):
			return cached
	_speed_ref = null
	_suspend_ref = null
	var views := editor.get_base_control().find_children("*", "GameView", true, false)
	for gv in views:
		for n in gv.find_children("*", "MenuButton", true, false):
			var mb := n as MenuButton
			var pm := mb.get_popup()
			if pm.item_count == SPEEDS.size() and pm.get_item_text(0).begins_with("1/16"):
				_speed_ref = weakref(mb)
				return mb
	return null


## Suspend toggle: the toggle button that shares the Game tab "process" toolbar group with the speed menu.
static func suspend_button(editor: EditorInterface) -> Button:
	if _suspend_ref != null:
		var cached: Variant = _suspend_ref.get_ref()
		if is_instance_valid(cached):
			return cached
	var sb := speed_button(editor)
	if sb == null or sb.get_parent() == null:
		return null
	for c in sb.get_parent().get_children():
		if c is Button and not (c is MenuButton) and (c as Button).toggle_mode:
			_suspend_ref = weakref(c)
			return c
	return null


## True when a debug session is attached (the Game tab enables its controls only then).
static func is_live(editor: EditorInterface) -> bool:
	var sb := speed_button(editor)
	return sb != null and not sb.disabled


## Speed of the running game: the Game tab preset while a session is live, else the editor's Engine.time_scale.
static func runtime_time_scale(editor: EditorInterface) -> float:
	if is_live(editor):
		return get_speed(editor)
	return Engine.time_scale


static func get_speed_index(editor: EditorInterface) -> int:
	var sb := speed_button(editor)
	if sb == null:
		return -1
	var t := sb.text.replace("×", "").strip_edges()
	var i := LABELS.find(t)
	return i if i >= 0 else DEFAULT_INDEX


static func get_speed(editor: EditorInterface) -> float:
	var i := get_speed_index(editor)
	return SPEEDS[i] if i >= 0 else -1.0


## Applies a preset exactly like picking it in the Game tab menu. Returns false when the Game tab is unavailable.
static func set_speed_index(editor: EditorInterface, index: int) -> bool:
	var sb := speed_button(editor)
	if sb == null or sb.disabled:
		return false
	sb.get_popup().id_pressed.emit(clampi(index, 0, SPEEDS.size() - 1))
	return true


static func step_speed(editor: EditorInterface, steps: int) -> bool:
	var i := get_speed_index(editor)
	if i < 0:
		return false
	return set_speed_index(editor, i + steps)


static func set_speed_closest(editor: EditorInterface, value: float) -> bool:
	var best := 0
	for i in range(1, SPEEDS.size()):
		if absf(SPEEDS[i] - value) < absf(SPEEDS[best] - value):
			best = i
	return set_speed_index(editor, best)


static func get_suspended(editor: EditorInterface) -> bool:
	var b := suspend_button(editor)
	return b != null and b.button_pressed


## Suspends / resumes the running game (SceneTree-level pause). Returns false if the Game tab control is unavailable.
static func set_suspended(editor: EditorInterface, value: bool) -> bool:
	var b := suspend_button(editor)
	if b == null or b.disabled:
		return false
	if b.button_pressed != value:
		b.button_pressed = value  # emits toggled → GameView sends scene:suspend_changed
	return true

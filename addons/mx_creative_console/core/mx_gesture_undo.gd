extends RefCounted
## Each commit moves immediately; MERGE_ENDS retains only the gesture's initial/final state.
static var _key := ""
static var _last_ms := 0
static var _history_id := -999
static var _version := -1
static var _manager_id := 0
static var _committing := false

static func begin(manager: EditorUndoRedoManager, event: Dictionary, target: Object, label: String) -> void:
	var now := Time.get_ticks_msec()
	var history_id := manager.get_object_history_id(target)
	var history := manager.get_history_undo_redo(history_id)
	if history and not history.version_changed.is_connected(_on_history_changed):
		history.version_changed.connect(_on_history_changed)
	var version := history.get_version() if history else -1
	var key := "%s:%s:%s:%s" % [target.get_instance_id(), event.get("id", ""),
		event.get("context_token", ""), event.get("gesture", "")]
	var continuous := bool(event.get("relative", false)) or not str(event.get("gesture", "")).is_empty()
	var merge := (continuous and _key == key and now - _last_ms < 250
		and _manager_id == manager.get_instance_id() and _history_id == history_id and _version == version)
	manager.create_action(label, UndoRedo.MERGE_ENDS if merge else UndoRedo.MERGE_DISABLE, target)
	_key = key if continuous else ""
	_last_ms = now
	_history_id = history_id
	_manager_id = manager.get_instance_id()

static func commit(manager: EditorUndoRedoManager) -> void:
	_committing = true
	manager.commit_action()
	_committing = false
	var history := manager.get_history_undo_redo(_history_id)
	_version = history.get_version() if history else -1

static func reset() -> void:
	_key = ""
	_version = -1

static func _on_history_changed() -> void:
	if not _committing:
		reset()

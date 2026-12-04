extends MXOptionProvider
class_name MXTileMapProvider
## TileMap / TileMapLayer provider.
##
## v2: instead of replaying keyboard shortcuts (which only reach the TileMap plugin when the 2D canvas has
## focus and is in Select mode) and guessing buttons by icon, this reads and drives the **real TileMap editor
## toolbar** of the bottom panel. The toolbar differs per tab:
##
##   Tiles / Patterns : [Select Paint Line Rect Bucket] [Picker Eraser (rot/flip) Contiguous Random Scatter]
##   Terrains         : [Paint Line Rect Bucket]        [Picker Eraser Contiguous]
##
## The editor keeps one set of controls per plugin and hides (visible=false) the ones of inactive tabs, so we
## only consider boxes whose own [member CanvasItem.visible] is true. Layout (Godot 4.6/4.7):
##   TileMapLayerEditor > GridContainer > FlowContainer(toolbar) > [PanelContainer>TabBar, tools, settings,
##   (sep), tools, settings, Control, layer box (OptionButton, prev, next), ...]
## If the UI cannot be found, actions fall back to the editor shortcuts.

const GRP := "TileMap"

const ID_SELECT := "mx.tilemap.tool_select"
const ID_PAINT := "mx.tilemap.tool_paint"
const ID_LINE := "mx.tilemap.tool_line"
const ID_RECT := "mx.tilemap.tool_rect"
const ID_BUCKET := "mx.tilemap.tool_bucket"
const ID_PICKER := "mx.tilemap.tool_picker"
const ID_ERASER := "mx.tilemap.tool_eraser"
const ID_TOGGLE_RANDOM_TILE := "mx.tilemap.toggle_random_tile"
const ID_ROTATE := "mx.tilemap.rotate"
const ID_ROT_L := "mx.tilemap.rotate_left"
const ID_ROT_R := "mx.tilemap.rotate_right"
const ID_FLIP_H := "mx.tilemap.flip_h"
const ID_FLIP_V := "mx.tilemap.flip_v"
const ID_PREV_LAYER := "mx.tilemap.prev_layer"
const ID_NEXT_LAYER := "mx.tilemap.next_layer"
const ID_TILE_SCROLL := "mx.tilemap.tile_scroll"
const ID_RANDOM_SCATTER := "mx.tilemap.random_scatter"

## Editor shortcut paths (Editor Settings > Shortcuts) used only as fallback.
const ES_TILEMAP_SELECTION_TOOL := "tiles_editor/selection_tool"
const ES_TILEMAP_PAINT_TOOL := "tiles_editor/paint_tool"
const ES_TILEMAP_LINE_TOOL := "tiles_editor/line_tool"
const ES_TILEMAP_RECT_TOOL := "tiles_editor/rect_tool"
const ES_TILEMAP_BUCKET_TOOL := "tiles_editor/bucket_tool"
const ES_TILEMAP_PICKER := "tiles_editor/picker"
const ES_TILEMAP_ERASER := "tiles_editor/eraser"
const ES_TILEMAP_FLIP_TILE_HORIZONTAL := "tiles_editor/flip_tile_horizontal"
const ES_TILEMAP_FLIP_TILE_VERTICAL := "tiles_editor/flip_tile_vertical"
const ES_TILEMAP_ROTATE_TILE_LEFT := "tiles_editor/rotate_tile_left"
const ES_TILEMAP_ROTATE_TILE_RIGHT := "tiles_editor/rotate_tile_right"
const ES_TILEMAP_SELECT_PREVIOUS_LAYER := "tiles_editor/select_previous_layer"
const ES_TILEMAP_SELECT_NEXT_LAYER := "tiles_editor/select_next_layer"

const _TOOLS_5 := ["select", "paint", "line", "rect", "bucket"]
const _TOOLS_4 := ["paint", "line", "rect", "bucket"]
const _EXCLUSIVE := ["select", "paint", "line", "rect", "bucket"]

## Cached [code]TileMapLayerEditor[/code] node (searching the whole editor tree every poll would be wasteful).
static var _ed_cache: Node = null


func _init() -> void:
	priority = 18


# ───────────────────────────── layer resolution ─────────────────────────────

static func resolve_tilemap_layer(editor: EditorInterface, selected_nodes: Array) -> TileMapLayer:
	var layer := _first_tilemap_layer(selected_nodes)
	if layer != null:
		return layer
	var root := editor.get_edited_scene_root()
	if root == null:
		return null
	return _find_first_tilemap_layer_depth_first(root)


static func _find_first_tilemap_layer_depth_first(n: Node) -> TileMapLayer:
	if n is TileMapLayer:
		return n
	if n is TileMap:
		var layers := _collect_tilemap_layers(n as TileMap)
		if not layers.is_empty():
			return layers[0]
	for c in n.get_children(true):
		var f := _find_first_tilemap_layer_depth_first(c)
		if f != null:
			return f
	return null


static func _first_tilemap_layer(nodes: Array) -> TileMapLayer:
	for n in nodes:
		if n is TileMapLayer:
			return n
		if n is TileMap:
			var layers := _collect_tilemap_layers(n as TileMap)
			if not layers.is_empty():
				return layers[0]
	return null


## Legacy [TileMap] layers are *internal* children (include_internal=true).
static func _collect_tilemap_layers(tm: TileMap) -> Array[TileMapLayer]:
	var out: Array[TileMapLayer] = []
	for c in tm.get_children(true):
		if c is TileMapLayer:
			out.append(c as TileMapLayer)
	return out


static func screen_allows_tilemap(main_screen: String) -> bool:
	var s := main_screen.strip_edges()
	if s.is_empty():
		return true
	var sl := s.to_lower()
	if sl.contains("script") or sl.contains("código"):
		return false
	if sl == "game" or sl.contains("juego"):
		return false
	if sl.contains("3d") and not sl.contains("2d"):
		return false
	return true


static func extend_context(editor: EditorInterface, main_screen: String, selected_nodes: Array, full_ui_poll: bool = true) -> Dictionary:
	if not screen_allows_tilemap(main_screen):
		return {"has_tilemap": false, "tilemap_snapshot": null}
	var layer := resolve_tilemap_layer(editor, selected_nodes)
	if layer == null:
		return {"has_tilemap": false, "tilemap_snapshot": null}
	var snap = null
	if full_ui_poll:
		snap = _build_snapshot(layer, editor)
	return {"has_tilemap": true, "tilemap_snapshot": snap}


# ───────────────────────────── editor UI discovery ──────────────────────────

static func _find_by_class(n: Node, cls: String) -> Node:
	if n.get_class() == cls:
		return n
	for c in n.get_children():
		var f := _find_by_class(c, cls)
		if f != null:
			return f
	return null


static func _find_first_of_type_tabbar(n: Node) -> TabBar:
	if n is TabBar:
		return n as TabBar
	for c in n.get_children():
		var f := _find_first_of_type_tabbar(c)
		if f != null:
			return f
	return null


static func _tm_editor(editor: EditorInterface) -> Node:
	if _ed_cache != null and is_instance_valid(_ed_cache) and _ed_cache.is_inside_tree():
		return _ed_cache
	_ed_cache = null
	var base := editor.get_base_control()
	if base == null:
		return null
	_ed_cache = _find_by_class(base, "TileMapLayerEditor")
	return _ed_cache


static func _direct_buttons(box: Node) -> Array[Button]:
	var out: Array[Button] = []
	for c in box.get_children():
		if c is Button and not (c is CheckBox) and not (c is OptionButton) and not (c is MenuButton):
			out.append(c as Button)
	return out


static func _is_tool_row(box: Node) -> bool:
	var btns := _direct_buttons(box)
	if btns.size() != 4 and btns.size() != 5:
		return false
	var g: ButtonGroup = btns[0].button_group
	if g == null:
		return false
	for b in btns:
		if not b.toggle_mode or b.button_group != g:
			return false
	return true


static func _first_spinbox(n: Node) -> SpinBox:
	if n is SpinBox:
		return n as SpinBox
	for c in n.get_children():
		var f := _first_spinbox(c)
		if f != null:
			return f
	return null


## Reads the live toolbar of the ACTIVE tab. Empty dictionary when the editor UI is not found.
## Keys: tab (int), tabs (int), tools:{key:Button}, tool_keys, picker, eraser, random, rot_l, rot_r, flip_h,
## flip_v, scatter (SpinBox), layer_option, layer_prev, layer_next, tabbar, root.
static func _read_ui(editor: EditorInterface) -> Dictionary:
	var root := _tm_editor(editor)
	if root == null:
		return {}
	var tabbar := _find_first_of_type_tabbar(root)
	if tabbar == null:
		return {}
	var flow: Node = tabbar.get_parent()
	while flow != null and not (flow is FlowContainer):
		flow = flow.get_parent()
	if flow == null:
		return {}
	var ui := {"root": root, "tabbar": tabbar, "tab": tabbar.current_tab, "tabs": tabbar.tab_count}
	var tools_row: Node = null
	var settings: Node = null
	for c in flow.get_children():
		if not (c is BoxContainer):
			continue
		var box := c as BoxContainer
		# Layer box: contains the OptionButton + prev/next buttons.
		var opt: OptionButton = null
		for cc in box.get_children():
			if cc is OptionButton:
				opt = cc as OptionButton
		if opt != null:
			var lb := _direct_buttons(box)
			ui["layer_option"] = opt
			if lb.size() >= 2:
				ui["layer_prev"] = lb[0]
				ui["layer_next"] = lb[1]
			continue
		if not box.visible:
			continue
		if tools_row == null and _is_tool_row(box):
			tools_row = box
		elif tools_row != null and settings == null:
			settings = box
	if tools_row == null:
		return {}
	var tb := _direct_buttons(tools_row)
	var keys: Array = _TOOLS_5 if tb.size() == 5 else _TOOLS_4
	var tools := {}
	for i in tb.size():
		tools[keys[i]] = tb[i]
	ui["tools"] = tools
	ui["terrains"] = tb.size() == 4
	if settings != null:
		var sb := _direct_buttons(settings)
		# Order created by the engine: Picker, Eraser, [Random tile — Tiles/Patterns only].
		if sb.size() > 0:
			ui["picker"] = sb[0]
		if sb.size() > 1:
			ui["eraser"] = sb[1]
		if sb.size() > 2 and sb[2].toggle_mode:
			ui["random"] = sb[2]
		for c in settings.get_children():
			if c is BoxContainer:
				var tbtn := _direct_buttons(c)
				if tbtn.size() == 4 and not tbtn[0].toggle_mode:
					ui["rot_l"] = tbtn[0]
					ui["rot_r"] = tbtn[1]
					ui["flip_h"] = tbtn[2]
					ui["flip_v"] = tbtn[3]
		var sp := _first_spinbox(settings)
		if sp != null:
			ui["scatter"] = sp
	return ui


static func _usable(b: BaseButton) -> bool:
	return b != null and is_instance_valid(b) and not b.disabled and b.visible


## Emulates a real click on [param b] (toggled + pressed, same order as the engine).
static func _click(b: BaseButton) -> bool:
	if not _usable(b):
		return false
	if b.toggle_mode:
		if b.button_group != null:
			b.button_pressed = true
		else:
			b.button_pressed = not b.button_pressed
	b.pressed.emit()
	return true


# ───────────────────────────── snapshot ─────────────────────────────────────

static func _toolbar_from_ui(ui: Dictionary) -> Dictionary:
	var out := {}
	for k in _EXCLUSIVE:
		out[k] = false
	out["picker"] = false
	out["eraser"] = false
	out["random_tile"] = false
	var av := {}
	for k in ["select", "paint", "line", "rect", "bucket", "picker", "eraser", "random_tile",
			"rotate_left", "rotate_right", "flip_h", "flip_v", "scatter"]:
		av["avail_" + k] = false
	if not ui.is_empty():
		var tools: Dictionary = ui["tools"]
		for k in tools.keys():
			var b: Button = tools[k]
			out[k] = b.button_pressed
			av["avail_" + k] = not b.disabled
		var picker: Button = ui.get("picker")
		var eraser: Button = ui.get("eraser")
		var rnd: Button = ui.get("random")
		# In Select mode the engine hides picker/eraser/random: they are not usable then.
		if picker != null:
			out["picker"] = picker.button_pressed and picker.visible
			av["avail_picker"] = picker.visible and not picker.disabled
		if eraser != null:
			out["eraser"] = eraser.button_pressed and eraser.visible
			av["avail_eraser"] = eraser.visible and not eraser.disabled
		if rnd != null:
			out["random_tile"] = rnd.button_pressed and rnd.visible
			av["avail_random_tile"] = rnd.visible and not rnd.disabled
		for pair in [["rot_l", "rotate_left"], ["rot_r", "rotate_right"], ["flip_h", "flip_h"], ["flip_v", "flip_v"]]:
			var tb: Button = ui.get(pair[0])
			av["avail_" + pair[1]] = tb != null and not tb.disabled and tb.visible
		av["avail_scatter"] = ui.has("scatter") and ui.has("random") and bool(out["random_tile"])
		av["tab_patterns"] = int(ui["tab"]) == 1 and not bool(ui["terrains"])
		av["tab_terrains"] = bool(ui["terrains"])
	else:
		av["tab_patterns"] = false
		av["tab_terrains"] = false
	out.merge(av)
	return out


static func _build_snapshot(layer: TileMapLayer, editor: EditorInterface) -> Dictionary:
	var ui := _read_ui(editor)
	var toolbar := _toolbar_from_ui(ui)
	var active := "unknown"
	for k in _EXCLUSIVE:
		if bool(toolbar.get(k, false)):
			active = k
			break
	if active == "unknown" and ui.is_empty():
		active = _detect_active_tool_via_shortcuts(editor)

	# Layers: the editor's own layer selector is the source of truth (works for legacy TileMap, where the
	# layers are internal children and `get_children()` without include_internal returns nothing).
	var names: Array = []
	var idx := 0
	var opt: OptionButton = ui.get("layer_option")
	var parent := layer.get_parent()
	if opt != null and opt.visible and opt.item_count > 0:
		for i in opt.item_count:
			names.append(opt.get_item_text(i))
		idx = clampi(opt.selected, 0, opt.item_count - 1)
	else:
		var layers: Array[TileMapLayer] = []
		if parent is TileMap:
			layers = _collect_tilemap_layers(parent as TileMap)
		elif parent:
			for c in parent.get_children():
				if c is TileMapLayer:
					layers.append(c)
		for L in layers:
			names.append(L.name)
		idx = maxi(0, layers.find(layer))

	var sp: SpinBox = ui.get("scatter")
	return {
		"path": str(layer.get_path()),
		"tilemap_path": str(parent.get_path()) if parent else "",
		"current_layer": idx,
		"layer_count": names.size(),
		"layer_names": names,
		"active_tool": active,
		"toolbar": toolbar,
		"random_scatter": float(sp.value) if sp != null else 0.0,
		"tab": int(ui.get("tab", -1)),
		"native_ui": not ui.is_empty(),
	}


## Last-resort tool detection by comparing pressed buttons' shortcuts with Editor Settings shortcuts.
static func _detect_active_tool_via_shortcuts(editor: EditorInterface) -> String:
	var es := editor.get_editor_settings()
	var map := {
		"select": ES_TILEMAP_SELECTION_TOOL, "paint": ES_TILEMAP_PAINT_TOOL, "line": ES_TILEMAP_LINE_TOOL,
		"rect": ES_TILEMAP_RECT_TOOL, "bucket": ES_TILEMAP_BUCKET_TOOL,
	}
	var buttons: Array[BaseButton] = []
	_collect_base_buttons(editor.get_base_control(), buttons)
	for btn in buttons:
		if not btn.button_pressed or btn.shortcut == null or not btn.is_visible_in_tree():
			continue
		for k in map:
			if es.has_shortcut(map[k]) and _shortcuts_equal(btn.shortcut, es.get_shortcut(map[k])):
				return k
	return "unknown"


static func _collect_base_buttons(n: Node, out: Array[BaseButton]) -> void:
	for c in n.get_children():
		_collect_base_buttons(c, out)
	if n is BaseButton:
		out.append(n as BaseButton)


static func _shortcuts_equal(a: Shortcut, b: Shortcut) -> bool:
	if a == null or b == null or a.events.size() != b.events.size():
		return false
	for i in a.events.size():
		var e1: InputEvent = a.events[i]
		var e2: InputEvent = b.events[i]
		if e1 is InputEventKey and e2 is InputEventKey:
			var k1 := e1 as InputEventKey
			var k2 := e2 as InputEventKey
			if k1.keycode != k2.keycode or k1.physical_keycode != k2.physical_keycode \
					or k1.ctrl_pressed != k2.ctrl_pressed or k1.alt_pressed != k2.alt_pressed \
					or k1.shift_pressed != k2.shift_pressed or k1.meta_pressed != k2.meta_pressed:
				return false
		else:
			return false
	return true


# ───────────────────────────── actions ──────────────────────────────────────

static func execute_editor_shortcut(editor: EditorInterface, editor_setting_path: String) -> bool:
	return MXEditorShortcutHelper.execute(editor, editor_setting_path)


## Clicks the real toolbar button; falls back to the editor shortcut if the UI is not reachable.
static func _do_tool(editor: EditorInterface, ui_key: String, shortcut_path: String) -> bool:
	var ui := _read_ui(editor)
	if not ui.is_empty():
		var b: BaseButton = null
		if (ui["tools"] as Dictionary).has(ui_key):
			b = (ui["tools"] as Dictionary)[ui_key]
		elif ui.has(ui_key):
			b = ui[ui_key]
		if b != null:
			return _click(b)
		# Tool does not exist in this tab (e.g. Select in Terrains, Random tile in Terrains).
		return false
	return execute_editor_shortcut(editor, shortcut_path)


static func toggle_place_random_tile(editor: EditorInterface) -> bool:
	var ui := _read_ui(editor)
	return _click(ui.get("random")) if not ui.is_empty() else false


static func adjust_random_scatter(editor: EditorInterface, delta_steps: int) -> bool:
	if delta_steps == 0:
		return true
	var ui := _read_ui(editor)
	var spin: SpinBox = ui.get("scatter")
	if spin == null:
		return false
	var step_f: float = maxf(float(spin.step), 0.001)
	spin.value = clampf(spin.value + step_f * 15.0 * float(delta_steps), spin.min_value, spin.max_value)
	return true


static func _find_nodes_of_class(n: Node, cls: String, out: Array) -> void:
	if n.get_class() == cls:
		out.append(n)
	for c in n.get_children():
		_find_nodes_of_class(c, cls, out)


## Dial "tile scroll". Per tab:
##  - Terrains: selects the next/previous terrain in the terrains tree.
##  - Patterns: selects the next/previous pattern in the patterns list.
##  - Tiles: mouse wheel over the tile atlas view.
static func inject_tile_palette_wheel(editor: EditorInterface, steps: int) -> void:
	if steps == 0:
		return
	var ui := _read_ui(editor)
	var root: Node = ui.get("root")
	var tab := int(ui.get("tab", 0))
	if root != null and bool(ui.get("terrains", false)):
		var trees: Array = []
		_find_nodes_of_class(root, "Tree", trees)
		for t in trees:
			var tree := t as Tree
			if tree.is_visible_in_tree():
				_step_tree_selection(tree, steps)
				return
	elif root != null and tab == 1:
		var lists: Array = []
		_find_nodes_of_class(root, "ItemList", lists)
		for l in lists:
			var il := l as ItemList
			if il.is_visible_in_tree() and il.item_count > 0:
				var cur := 0
				var sel := il.get_selected_items()
				if sel.size() > 0:
					cur = sel[0]
				var nxt := clampi(cur + steps, 0, il.item_count - 1)
				il.select(nxt)
				il.ensure_current_is_visible()
				il.item_selected.emit(nxt)
				return
	# Tiles tab: wheel over the atlas view (zoom/scroll of palette), centred on the real widget.
	var pos: Vector2
	var atlas: Array = []
	if root != null:
		_find_nodes_of_class(root, "TileAtlasView", atlas)
	var target: Control = null
	for a in atlas:
		if (a as Control).is_visible_in_tree():
			target = a
			break
	var base := editor.get_base_control()
	if target != null:
		pos = target.get_global_rect().get_center()
	else:
		var rect := base.get_global_rect()
		pos = Vector2(rect.position.x + rect.size.x * 0.5, rect.position.y + rect.size.y * 0.78)
	var sign := 1 if steps > 0 else -1
	for _i in mini(absi(steps), 16):
		var ev := InputEventMouseButton.new()
		ev.global_position = pos
		ev.position = pos
		ev.button_index = MOUSE_BUTTON_WHEEL_UP if sign > 0 else MOUSE_BUTTON_WHEEL_DOWN
		ev.factor = 1.0
		ev.pressed = true
		ev.device = -1
		Input.parse_input_event(ev)


static func _step_tree_selection(tree: Tree, steps: int) -> void:
	var item := tree.get_selected()
	if item == null:
		item = tree.get_root()
		if item == null:
			return
		item = item.get_first_child() if tree.hide_root else item
		if item == null:
			return
		item.select(0)
		return
	var n := absi(steps)
	for _i in n:
		var nx: TreeItem = item.get_next_in_tree() if steps > 0 else item.get_prev_in_tree()
		if nx == null or nx == tree.get_root():
			break
		item = nx
	item.select(0)
	tree.scroll_to_item(item)


static func _step_layer(editor: EditorInterface, forward: bool) -> bool:
	var ui := _read_ui(editor)
	if not ui.is_empty():
		var b: BaseButton = ui.get("layer_next") if forward else ui.get("layer_prev")
		if b != null and _usable(b):
			return _click(b)
		return false
	return execute_editor_shortcut(editor, ES_TILEMAP_SELECT_NEXT_LAYER if forward else ES_TILEMAP_SELECT_PREVIOUS_LAYER)


# ───────────────────────────── options / events ─────────────────────────────

func build_options(context: Dictionary) -> Array:
	if not context.get("has_tilemap", false):
		return []
	return [
		MXOption.trigger(ID_PAINT, "Paint", GRP),
		MXOption.trigger(ID_LINE, "Line", GRP),
		MXOption.trigger(ID_RECT, "Rectangle", GRP),
		MXOption.trigger(ID_BUCKET, "Bucket", GRP),
		MXOption.trigger(ID_PICKER, "Picker", GRP),
		MXOption.trigger(ID_ERASER, "Eraser", GRP),
		MXOption.trigger(ID_TOGGLE_RANDOM_TILE, "Random tile", GRP),
		MXOption.trigger(ID_ROT_L, "Rotate left", GRP),
		MXOption.trigger(ID_ROT_R, "Rotate right", GRP),
		MXOption.trigger(ID_ROTATE, "Rotate (right)", GRP),
		MXOption.trigger(ID_FLIP_H, "Flip H", GRP),
		MXOption.trigger(ID_FLIP_V, "Flip V", GRP),
		MXOption.trigger(ID_PREV_LAYER, "Prev layer", GRP),
		MXOption.trigger(ID_NEXT_LAYER, "Next layer", GRP),
	]


func apply_event(
	event: Dictionary,
	context: Dictionary,
	editor: EditorInterface,
	_undo: EditorUndoRedoManager,
) -> bool:
	var id := str(event.get("id", ""))
	if not id.begins_with("mx.tilemap."):
		return false
	var main_ms := str(context.get("main_screen", ""))
	if not (bool(context.get("has_tilemap", false)) or screen_allows_tilemap(main_ms)):
		return false
	var kind := str(event.get("kind", ""))
	if id == ID_TILE_SCROLL:
		if kind == "set_float" or kind == "set_int":
			inject_tile_palette_wheel(editor, int(round(float(event.get("value", 0.0)))))
			return true
		return false
	if id == ID_RANDOM_SCATTER:
		if kind == "set_float" or kind == "set_int":
			return adjust_random_scatter(editor, int(round(float(event.get("value", 0.0)))))
		return false
	if kind == "trigger":
		return _tilemap_apply_trigger_event(id, editor)
	return false


static func _tilemap_apply_trigger_event(id: String, editor: EditorInterface) -> bool:
	match id:
		ID_SELECT:
			return _do_tool(editor, "select", ES_TILEMAP_SELECTION_TOOL)
		ID_PAINT:
			return _do_tool(editor, "paint", ES_TILEMAP_PAINT_TOOL)
		ID_LINE:
			return _do_tool(editor, "line", ES_TILEMAP_LINE_TOOL)
		ID_RECT:
			return _do_tool(editor, "rect", ES_TILEMAP_RECT_TOOL)
		ID_BUCKET:
			return _do_tool(editor, "bucket", ES_TILEMAP_BUCKET_TOOL)
		ID_PICKER:
			return _do_tool(editor, "picker", ES_TILEMAP_PICKER)
		ID_ERASER:
			return _do_tool(editor, "eraser", ES_TILEMAP_ERASER)
		ID_TOGGLE_RANDOM_TILE:
			return toggle_place_random_tile(editor)
		ID_ROT_L:
			return _do_tool(editor, "rot_l", ES_TILEMAP_ROTATE_TILE_LEFT)
		ID_ROT_R, ID_ROTATE:
			return _do_tool(editor, "rot_r", ES_TILEMAP_ROTATE_TILE_RIGHT)
		ID_FLIP_H:
			return _do_tool(editor, "flip_h", ES_TILEMAP_FLIP_TILE_HORIZONTAL)
		ID_FLIP_V:
			return _do_tool(editor, "flip_v", ES_TILEMAP_FLIP_TILE_VERTICAL)
		ID_PREV_LAYER:
			return _step_layer(editor, false)
		ID_NEXT_LAYER:
			return _step_layer(editor, true)
		_:
			return false

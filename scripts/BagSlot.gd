class_name BagSlot extends Panel

# Bag slot — click-to-select + drag/drop rebind + hover feedback. Subscribes
# directly to Inventory.selection_changed for its own style swap so HUD
# doesn't have to coordinate per-slot styling.
#
# Click vs drag distinction: track _did_drag flag — true when Godot calls
# _get_drag_data (i.e., the drag system kicked in). On mouse release with
# no drag and minimal pointer movement (<4 px), treat as a click.

const HOVER_STYLE := preload("res://assets/ui/styles/bag_slot_hover.tres")
const SELECTED_STYLE := preload("res://assets/ui/styles/bag_slot_selected.tres")
const CLICK_THRESHOLD := 4.0  # pixels — pointer movement below this counts as click

var slot_index: int = -1
var _normal_style: StyleBox
var _press_pos: Vector2
var _did_drag := false


func _ready() -> void:
	if name.begins_with("Slot"):
		slot_index = int(name.trim_prefix("Slot")) - 1
	_normal_style = get_theme_stylebox("panel")
	mouse_entered.connect(_on_mouse_entered)
	mouse_exited.connect(_on_mouse_exited)
	Inventory.selection_changed.connect(_on_selection_changed)
	# Prime visual on first frame in case selection is non-default at load.
	_apply_style_for_selection(Inventory.selected_index)


func _on_mouse_entered() -> void:
	if Inventory.is_slot_locked(slot_index):
		return
	if Inventory.selected_index == slot_index:
		return  # selected wins — don't show hover
	add_theme_stylebox_override("panel", HOVER_STYLE)


func _on_mouse_exited() -> void:
	# Restore selected or normal depending on current selection state.
	_apply_style_for_selection(Inventory.selected_index)


func _on_selection_changed(idx: int, _item_id: String) -> void:
	_apply_style_for_selection(idx)


func _apply_style_for_selection(idx: int) -> void:
	if idx == slot_index:
		add_theme_stylebox_override("panel", SELECTED_STYLE)
	elif _normal_style != null:
		add_theme_stylebox_override("panel", _normal_style)


func _gui_input(event: InputEvent) -> void:
	if Inventory.is_slot_locked(slot_index):
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_press_pos = event.position
			_did_drag = false
		elif not _did_drag and event.position.distance_to(_press_pos) < CLICK_THRESHOLD:
			Inventory.toggle_selection(slot_index)


func _get_drag_data(at_position: Vector2) -> Variant:
	_did_drag = true
	if slot_index < 0:
		return null
	var s = Inventory.slot_at(slot_index)
	if s == null or s.item_id == "":
		return null
	var def: ItemDef = ItemRegistry.get_def(s.item_id)
	if def != null and def.sprite != null:
		var preview := TextureRect.new()
		preview.texture = def.sprite
		preview.custom_minimum_size = Vector2(32, 32)
		preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		preview.modulate = Color(1, 1, 1, 0.85)
		set_drag_preview(preview)
	return {"source_slot": slot_index, "item_id": s.item_id}


func _can_drop_data(at_position: Vector2, data: Variant) -> bool:
	if not (data is Dictionary) or not data.has("source_slot"):
		return false
	if Inventory.is_slot_locked(slot_index):
		return false
	return data["source_slot"] != slot_index


func _drop_data(at_position: Vector2, data: Variant) -> void:
	Inventory.swap_slots(data["source_slot"], slot_index)

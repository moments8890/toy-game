class_name BagSlot extends Panel

# Bag slot — drag/drop source + target for inventory item rebinding, plus
# hover feedback. Attached to all 16 slots; locked slots' drag/drop hooks
# self-reject and hover is suppressed.
#
# The slot reads its own slot_index from its node name ("Slot1" → 0). All
# binding mutation goes through Inventory.swap_slots so the autoload stays
# the single source of truth. Selection (click vs drag) lands in Task 25.

const HOVER_STYLE := preload("res://assets/ui/styles/bag_slot_hover.tres")

var slot_index: int = -1
var _normal_style: StyleBox  # cached on _ready, restored on mouse_exited


func _ready() -> void:
	if name.begins_with("Slot"):
		slot_index = int(name.trim_prefix("Slot")) - 1
	_normal_style = get_theme_stylebox("panel")
	mouse_entered.connect(_on_mouse_entered)
	mouse_exited.connect(_on_mouse_exited)


func _on_mouse_entered() -> void:
	# Locked slots stay inert — no hover affordance.
	if Inventory.is_slot_locked(slot_index):
		return
	add_theme_stylebox_override("panel", HOVER_STYLE)


func _on_mouse_exited() -> void:
	if _normal_style != null:
		add_theme_stylebox_override("panel", _normal_style)


# Drag source: return null if slot is empty (nothing to drag), else a payload
# describing what's being dragged. Setting drag_preview gives a ghost icon
# that follows the cursor.
func _get_drag_data(at_position: Vector2) -> Variant:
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


# Drop target: accept iff payload is a bag-slot drag, target is unlocked,
# and source != target (avoid no-op self-drop animations).
func _can_drop_data(at_position: Vector2, data: Variant) -> bool:
	if not (data is Dictionary) or not data.has("source_slot"):
		return false
	if Inventory.is_slot_locked(slot_index):
		return false
	return data["source_slot"] != slot_index


func _drop_data(at_position: Vector2, data: Variant) -> void:
	Inventory.swap_slots(data["source_slot"], slot_index)

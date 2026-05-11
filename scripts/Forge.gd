extends Node2D

# Forge — interactable furniture entity (FORGE_DESIGN §2 Step 4). A
# Node2D you click to open ForgeUI. Lives in the world as a fixed
# scene node in v1; when the manor placement system lands it migrates
# to a placeable instance with no script changes (each forge already
# owns its own state — there's no global singleton).
#
# v1 trigger: left-click anywhere on the Area2D. Face-and-act lands
# later via a separate `interact` input action; the signal contract
# (interact_requested) stays the same so both paths plug into HUD
# the same way.

signal interact_requested(forge: Node2D)


func _ready() -> void:
	add_to_group("forge")
	$Area2D.input_event.connect(_on_area_input_event)


func _on_area_input_event(viewport: Node, event: InputEvent, _shape_idx: int) -> void:
	if not (event is InputEventMouseButton):
		return
	if event.button_index != MOUSE_BUTTON_LEFT:
		return
	if not event.pressed:
		return
	interact_requested.emit(self)
	# Stop the click from also reaching Player._unhandled_input — otherwise
	# clicking the forge triggers a phantom tool-swing toward the forge cell.
	viewport.set_input_as_handled()

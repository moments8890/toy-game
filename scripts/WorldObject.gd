@tool
extends Node2D
class_name WorldObject

# Base for all world entities (trees, fruit trees, houses, decorations).
# Anchors a single Texture2D so the bottom-center aligns with this node's
# origin, then exposes Area2D click events through `on_interact(tool)`.
# Subclasses override `on_interact` to implement chop / harvest / enter etc.

signal interacted(tool: String)

@export var texture: Texture2D:
	set(value):
		texture = value
		_refresh_sprite()

# Opt-in physics blocker. Subclasses set a shape (e.g. RectangleShape2D 32x16
# for a tree trunk); leaving null means the entity is purely decorative.
@export var solid_shape: Shape2D:
	set(value):
		solid_shape = value
		_refresh_solid()

# Offset of the solid shape from the entity's feet (this node's origin).
# Positive y → below feet; usually negative-y to sit above ground line.
@export var solid_offset: Vector2 = Vector2.ZERO:
	set(value):
		solid_offset = value
		_refresh_solid()

# Opt-in click hitbox override. When null (default), the click area auto-sizes
# to the full texture. Set per-variant (e.g. trunk-only for trees) to make the
# canopy non-clickable.
@export var click_shape: Shape2D:
	set(value):
		click_shape = value
		_refresh_sprite()

@export var click_offset: Vector2 = Vector2.ZERO:
	set(value):
		click_offset = value
		_refresh_sprite()

@onready var _sprite: Sprite2D = $Sprite2D
@onready var _area: Area2D = $Area2D
@onready var _collision: CollisionShape2D = $Area2D/CollisionShape2D
@onready var _solid_collision: CollisionShape2D = $StaticBody2D/CollisionShape2D


func _ready() -> void:
	_refresh_sprite()
	_refresh_solid()
	if Engine.is_editor_hint():
		return
	_area.input_event.connect(_on_area_input)


func _on_area_input(_viewport: Node, event: InputEvent, _shape_idx: int) -> void:
	if not (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT):
		return
	var tool := _current_tool()
	on_interact(tool)
	interacted.emit(tool)
	get_viewport().set_input_as_handled()


func _current_tool() -> String:
	var player := get_tree().get_first_node_in_group("player")
	if player != null and player.has_method("current_tool"):
		return player.current_tool()
	return ""


# Subclasses override this.
func on_interact(_tool: String) -> void:
	pass


func _refresh_sprite() -> void:
	if not is_inside_tree():
		return
	_sprite.texture = texture
	if texture == null:
		return
	var size := texture.get_size()
	_sprite.offset = Vector2(0, -size.y * 0.5)
	if _collision == null:
		return
	if click_shape != null:
		# Per-variant override: assign by reference, never mutated here.
		_collision.shape = click_shape
		_collision.position = click_offset
	else:
		# Auto-size: build a fresh shape so we never mutate a SubResource that
		# might be shared with other instances through scene instancing.
		var fresh := RectangleShape2D.new()
		fresh.size = size
		_collision.shape = fresh
		_collision.position = Vector2(0, -size.y * 0.5)


func _refresh_solid() -> void:
	if not is_inside_tree() or _solid_collision == null:
		return
	_solid_collision.shape = solid_shape
	_solid_collision.position = solid_offset
	_solid_collision.disabled = (solid_shape == null)

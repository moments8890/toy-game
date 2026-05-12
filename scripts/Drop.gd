class_name Drop extends Node2D

# Single drop entity sitting on the ground waiting for pickup.
# Lifecycle (DROP_SYSTEM.md §2):
#   1. Spawn arc (0.35s, +14px pop and settle) on _ready via tween
#   2. Idle hover (1.5s sine bob, ±2px) until pickup or expiry
#   3. Last 10s of life: alpha-blink at ~3 Hz layered on top of hover
#   4. At PICKUP_LIFETIME: drop is freed, no credit (haul lost)
#
# Pickup paths:
#   - Walk-over: Area2D body_entered fires when Player (CharacterBody2D)
#     enters the drop's collision area
#   - Left-click on the drop sprite: Area2D input_event fires
#
# Owner gating: Drop.owner_id must match player.player_id for pickup
# to succeed. v1 SP always uses 0 — but the field is wired so MP
# retrofit is just setting it correctly per-producer.

# Visual constants (kept here — not balance-tuned, just animation polish).
const SPAWN_ARC_DURATION := 0.35
const SPAWN_ARC_HEIGHT := 14.0
const HOVER_AMPLITUDE := 2.0
const HOVER_PERIOD := 1.5
const BLINK_HZ := 3.0
const PICKUP_RADIUS := 12.0
# Lifetime + blink window read from Tuning so tests + JSON can override
# without touching code: Tuning.drop_pickup_lifetime / .drop_blink_last_seconds.

var item_def: ItemDef
var owner_id: int = 0
var spawn_time_ms: int = 0          # ms since engine start at spawn
var spawn_pos: Vector2              # ground anchor — bob/arc add to this

@onready var sprite: Sprite2D = $Sprite2D
@onready var area: Area2D = $Area2D


func _ready() -> void:
	add_to_group("drop")
	spawn_time_ms = Time.get_ticks_msec()
	spawn_pos = position
	if item_def != null and item_def.sprite != null:
		sprite.texture = item_def.sprite

	# Spawn arc tween — pop up SPAWN_ARC_HEIGHT then settle, in
	# half-durations so the arc symmetric.
	var tween := create_tween()
	tween.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	tween.tween_property(sprite, "position:y", -SPAWN_ARC_HEIGHT, SPAWN_ARC_DURATION * 0.5)
	tween.tween_property(sprite, "position:y", 0.0, SPAWN_ARC_DURATION * 0.5).set_ease(Tween.EASE_IN)

	area.body_entered.connect(_on_body_entered)
	area.input_event.connect(_on_area_input)


func _process(_delta: float) -> void:
	var elapsed_ms := Time.get_ticks_msec() - spawn_time_ms
	var elapsed := elapsed_ms / 1000.0
	var lifetime: float = Tuning.drop_pickup_lifetime
	var blink_window: float = Tuning.drop_blink_last_seconds

	# Free at lifetime end (pickup window closed → haul lost).
	if elapsed >= lifetime:
		queue_free()
		return

	# Idle hover — only kick in after spawn arc finishes so the two
	# y-modulations don't fight each other.
	if elapsed > SPAWN_ARC_DURATION:
		var hover_t := elapsed - SPAWN_ARC_DURATION
		var phase := hover_t * TAU / HOVER_PERIOD
		sprite.position.y = sin(phase) * HOVER_AMPLITUDE - HOVER_AMPLITUDE

	# Expiry blink — alpha pulses in the last blink_window seconds.
	var remaining := lifetime - elapsed
	if remaining < blink_window:
		var pulse := 0.5 + 0.5 * cos(elapsed * TAU * BLINK_HZ)
		sprite.modulate.a = lerp(0.3, 1.0, pulse)
	else:
		sprite.modulate.a = 1.0


# Walk-over pickup. body_entered fires on every body the Area2D
# overlaps; gate on player group + owner match.
func _on_body_entered(body: Node) -> void:
	if not body.is_in_group("player"):
		return
	if "player_id" in body and body.player_id != owner_id:
		return
	_picked_up_by(body)


# Click-to-pickup. Area2D.input_event fires for any input over the
# area; gate to left mouse press.
func _on_area_input(_viewport: Node, event: InputEvent, _shape_idx: int) -> void:
	if not (event is InputEventMouseButton):
		return
	if not (event.pressed and event.button_index == MOUSE_BUTTON_LEFT):
		return
	var player := get_tree().get_first_node_in_group("player")
	if player == null:
		return
	if "player_id" in player and player.player_id != owner_id:
		return
	_picked_up_by(player)


func _picked_up_by(player: Node) -> void:
	if item_def == null:
		queue_free()
		return
	if not player.has_method("add_to_inventory"):
		queue_free()
		return
	# Conditional despawn: if bag is full, leave the drop on the ground
	# so the player can come back after clearing space.
	var credited: bool = player.add_to_inventory(item_def.id, 1)
	if credited:
		queue_free()

class_name Clicker
extends Object

# Clicker — script-driven mouse clicks at a world position. Bridges the
# gap between InputEvent simulation and Viewport.physics_object_picking:
# instead of waiting for the engine's cursor → picking → input_event
# pipeline to fire, we run the same point query picking does internally
# and emit input_event on every matching Area2D directly.
#
# Used by:
#   - e2e tests (drive real clicks without an OS cursor or windowed mode)
#   - tutorials / scripted demos (auto-click a target after a hint)
#   - NPC / AI behavior (interact with world entities programmatically)
#
# Honest gap: this does not exercise the engine's actual picking dispatch
# — it skips that and emits the signal manually. So a bug in Godot's
# picking machinery wouldn't surface here. The pre-conditions picking
# relies on (collision shape, layer, input_pickable) ARE exercised by
# the same intersect_point call.


# Click at a world position. Finds every input_pickable Area2D whose
# collision shape contains world_pos, then fires each one's input_event
# signal with a synthesized left-press. Returns true if at least one
# Area2D was hit.
static func click_world(world_pos: Vector2, button: int = MOUSE_BUTTON_LEFT) -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return false
	var viewport := tree.root
	var world := viewport.world_2d
	if world == null:
		return false

	var query := PhysicsPointQueryParameters2D.new()
	query.position = world_pos
	query.collide_with_areas = true
	query.collide_with_bodies = false
	var hits: Array = world.direct_space_state.intersect_point(query)

	var press := InputEventMouseButton.new()
	press.button_index = button
	press.pressed = true
	press.position = world_pos
	press.global_position = world_pos

	var fired := false
	for hit in hits:
		var collider: Object = hit.get("collider")
		if not (collider is Area2D):
			continue
		var area := collider as Area2D
		if not area.input_pickable:
			continue
		# shape_idx = 0: real picking would pass the index of the shape
		# under the cursor; current Forge handler ignores it. Pass 0
		# until a consumer needs the precise shape.
		area.input_event.emit(viewport, press, 0)
		fired = true
	return fired


# Convenience: click at a Node2D's global_position. Useful for tests
# that want to click "the forge" without knowing the camera transform.
static func click_node(node: Node2D, button: int = MOUSE_BUTTON_LEFT) -> bool:
	return click_world(node.global_position, button)

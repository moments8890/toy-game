extends Node

# Single funnel for "actor uses tool on target". Owns the energy spend
# and emits one event stream so HUD / achievements / audio / telemetry
# don't need to subscribe to every tile class independently.
#
# Targets must expose `can_use_tool(tool_id) -> bool` and
# `use_tool(tool_id, owner_id) -> bool`. They are pure state mutators —
# they MUST NOT touch Stats, because this mediator already does.
#
# Actor is optional; pass null for headless tests. `actor.player_id`
# tags drop ownership when present, defaults to 0 otherwise.

signal tool_used(actor_id: int, tool_id: String, target: Object)
signal tool_blocked(actor_id: int, tool_id: String, target: Object, reason: String)

const REASON_INVALID_TARGET := "invalid_target"
const REASON_INSUFFICIENT_ENERGY := "insufficient_energy"


func try_use(actor: Node, tool_id: String, target: Object) -> bool:
	var actor_id := _actor_id(actor)
	if target == null or not target.has_method("can_use_tool") or not target.has_method("use_tool"):
		tool_blocked.emit(actor_id, tool_id, target, REASON_INVALID_TARGET)
		return false
	if not target.can_use_tool(tool_id):
		tool_blocked.emit(actor_id, tool_id, target, REASON_INVALID_TARGET)
		return false
	if not Stats.try_spend_for(tool_id):
		Log.system("太累了 (%d/%d)" % [Stats.energy, Stats.max_energy])
		tool_blocked.emit(actor_id, tool_id, target, REASON_INSUFFICIENT_ENERGY)
		return false
	var ok: bool = target.use_tool(tool_id, actor_id)
	if ok:
		tool_used.emit(actor_id, tool_id, target)
	return ok


func _actor_id(actor: Node) -> int:
	if actor != null and "player_id" in actor:
		return actor.player_id
	return 0

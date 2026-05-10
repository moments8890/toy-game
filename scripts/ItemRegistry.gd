extends Node

# ItemRegistry — autoload. Single source of truth for item metadata.
# Scans assets/items/ for `.tres` ItemDef resources at startup.
# Producers and consumers look items up by id string.
#
# Per DROP_SYSTEM.md §2 "Item model": items are typed Resources, not
# strings. The registry centralizes ItemDef lookups so any system can
# resolve "rock" → its sprite, display name, stack size, sell price.

const ITEMS_DIR := "res://assets/items/"

var defs: Dictionary = {}  # id (String) → ItemDef


func _ready() -> void:
	_scan_items_dir()


func _scan_items_dir() -> void:
	var dir := DirAccess.open(ITEMS_DIR)
	if dir == null:
		push_warning("ItemRegistry: %s not found" % ITEMS_DIR)
		return
	dir.list_dir_begin()
	var name := dir.get_next()
	while name != "":
		if not dir.current_is_dir() and name.ends_with(".tres"):
			var path := ITEMS_DIR + name
			var def: ItemDef = load(path)
			if def != null and def.id != "":
				defs[def.id] = def
			else:
				push_warning("ItemRegistry: failed to load %s" % path)
		name = dir.get_next()
	dir.list_dir_end()
	if defs.is_empty():
		push_warning("ItemRegistry: 0 items loaded — drops will resolve to null")


func get_def(id: String) -> ItemDef:
	return defs.get(id, null)


func has_id(id: String) -> bool:
	return defs.has(id)


func all_ids() -> Array:
	return defs.keys()

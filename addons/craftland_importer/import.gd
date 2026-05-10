extends SceneTree

# Reads assets/craftland/catalog.json and emits:
#   res://assets/craftland/craftland_tileset.tres   — Godot TileSet with 2 atlas sources
#   res://scripts/CraftlandIds.gd                   — Vector2i constants per semantic name
#
# Run from project root:
#   godot --headless --script addons/craftland_importer/import.gd
#
# Filters to entries where sheet ∈ {main, crops}. Buildings/animals/town/crafting
# are intentionally skipped (per current scope — see docs/ASSET_PIPELINE.md).
#
# Tile sizing: source sheets are 48×48 native, but the project grid is 32×32, so
# TileSet.tile_size = 32 and texture_region_size = 48 — Godot scales at render time.

const CATALOG_PATH := "res://assets/craftland/catalog.json"
const TILESET_OUT := "res://assets/craftland/craftland_tileset.tres"
const IDS_OUT := "res://scripts/CraftlandIds.gd"

const TILE_SIZE_RENDERED := 32
const TILE_SIZE_SOURCE := 48

const ALLOWED_SHEETS := ["main", "crops"]
const SHEET_PATHS := {
	"main": "res://assets/craftland/CL_MainLev.png",
	"crops": "res://assets/craftland/CL_Crops_Mining.png",
}
const SOURCE_IDS := { "main": 0, "crops": 1 }

# Categories that contain actual tile entries (row + col). autotileGroups is
# structural metadata for the AI map compiler, not a tile, so we skip it.
const TILE_CATEGORIES := ["terrain", "farming", "trees", "objects", "buildings", "animals"]
# Of those, the ones we emit Id constants for (matches our import scope).
const ID_CATEGORIES := ["terrain", "farming", "trees", "objects"]


func _initialize() -> void:
	var catalog := _load_catalog()
	if catalog.is_empty():
		_die("Catalog empty or failed to load")
		return

	var tileset := _build_tileset(catalog)
	var err := ResourceSaver.save(tileset, TILESET_OUT)
	if err != OK:
		_die("ResourceSaver.save failed (%d) for %s" % [err, TILESET_OUT])
		return
	print("✓ wrote %s" % TILESET_OUT)

	var ids_text := _build_ids(catalog)
	var f := FileAccess.open(IDS_OUT, FileAccess.WRITE)
	if f == null:
		_die("Could not open %s for write" % IDS_OUT)
		return
	f.store_string(ids_text)
	f.close()
	print("✓ wrote %s" % IDS_OUT)

	# Self-test: reload the saved resource to catch silent corruption
	var reloaded: TileSet = load(TILESET_OUT)
	if reloaded == null or reloaded.get_source_count() != 2:
		_die("Self-test failed: %s did not reload cleanly" % TILESET_OUT)
		return
	print("✓ self-test ok (%d sources, %d + %d tiles)" % [
		reloaded.get_source_count(),
		(reloaded.get_source(SOURCE_IDS.main) as TileSetAtlasSource).get_tiles_count(),
		(reloaded.get_source(SOURCE_IDS.crops) as TileSetAtlasSource).get_tiles_count(),
	])
	quit(0)


func _die(msg: String) -> void:
	push_error(msg)
	printerr(msg)
	quit(1)


func _load_catalog() -> Dictionary:
	var f := FileAccess.open(CATALOG_PATH, FileAccess.READ)
	if f == null:
		return {}
	var raw := f.get_as_text()
	f.close()
	var json := JSON.new()
	if json.parse(raw) != OK:
		push_error("catalog.json parse error: %s" % json.get_error_message())
		return {}
	var data: Variant = json.data
	if data is Dictionary:
		return data
	return {}


func _build_tileset(catalog: Dictionary) -> TileSet:
	var ts := TileSet.new()
	ts.tile_size = Vector2i(TILE_SIZE_RENDERED, TILE_SIZE_RENDERED)

	var sources := {}
	for sheet in ALLOWED_SHEETS:
		var src := TileSetAtlasSource.new()
		var tex: Texture2D = load(SHEET_PATHS[sheet])
		if tex == null:
			_die("Failed to load %s" % SHEET_PATHS[sheet])
			return ts
		src.texture = tex
		src.texture_region_size = Vector2i(TILE_SIZE_SOURCE, TILE_SIZE_SOURCE)
		src.use_texture_padding = false
		sources[sheet] = src
		ts.add_source(src, SOURCE_IDS[sheet])

	var tile_count := 0
	for category in TILE_CATEGORIES:
		if not catalog.has(category):
			continue
		var entries: Variant = catalog[category]
		if not (entries is Dictionary):
			continue
		for name in entries.keys():
			if name.begins_with("_"):
				continue
			var entry: Variant = entries[name]
			if not (entry is Dictionary) or not entry.has("sheet"):
				continue
			var sheet: String = entry["sheet"]
			if not (sheet in ALLOWED_SHEETS):
				continue
			var src: TileSetAtlasSource = sources[sheet]
			var col: int = int(entry.get("col", 0))
			var row: int = int(entry.get("row", 0))
			var width: int = int(entry.get("width", 1))
			var height: int = int(entry.get("height", 1))
			var frames: int = int(entry.get("frames", 1))
			var coords := Vector2i(col, row)
			# Skip if any cell this tile would cover is already taken (handles multi-tile collisions)
			var conflict := false
			for dx in range(width):
				for dy in range(height):
					if src.get_tile_at_coords(coords + Vector2i(dx, dy)) != Vector2i(-1, -1):
						conflict = true
						break
				if conflict:
					break
			if conflict:
				push_warning("Skipping %s (%s, %sx%s on %s) — overlaps existing tile" % [name, coords, width, height, sheet])
				continue
			# Bounds-check against texture
			var grid := Vector2i(src.texture.get_width() / TILE_SIZE_SOURCE, src.texture.get_height() / TILE_SIZE_SOURCE)
			if col + width > grid.x or row + height > grid.y:
				push_warning("Skipping %s (%s) — out of bounds for %s grid %s" % [name, coords, sheet, grid])
				continue
			src.create_tile(coords, Vector2i(width, height))
			if frames > 1:
				src.set_tile_animation_frames_count(coords, frames)
			tile_count += 1
	print("  built %d tiles across %d sources" % [tile_count, sources.size()])
	return ts


func _build_ids(catalog: Dictionary) -> String:
	var lines: Array[String] = []
	lines.append("# AUTO-GENERATED by addons/craftland_importer/import.gd")
	lines.append("# Re-run: godot --headless --script addons/craftland_importer/import.gd")
	lines.append("# Source: assets/craftland/catalog.json")
	lines.append("")
	lines.append("class_name CraftlandIds")
	lines.append("")
	lines.append("# Source IDs in craftland_tileset.tres")
	lines.append("const SOURCE_MAIN := 0")
	lines.append("const SOURCE_CROPS := 1")

	for category in ID_CATEGORIES:
		if not catalog.has(category):
			continue
		var entries: Variant = catalog[category]
		if not (entries is Dictionary):
			continue
		var section_emitted := false
		for name in entries.keys():
			if name.begins_with("_"):
				continue
			var entry: Variant = entries[name]
			if not (entry is Dictionary) or not entry.has("sheet"):
				continue
			if not (entry["sheet"] in ALLOWED_SHEETS):
				continue
			if not section_emitted:
				lines.append("")
				lines.append("# === %s ===" % category)
				section_emitted = true
			var col: int = int(entry.get("col", 0))
			var row: int = int(entry.get("row", 0))
			var const_name := _to_const_name(name)
			lines.append("const %s := Vector2i(%d, %d)  # sheet=%s" % [const_name, col, row, entry["sheet"]])
	lines.append("")
	return "\n".join(lines)


func _to_const_name(name: String) -> String:
	return name.to_upper().replace("-", "_")

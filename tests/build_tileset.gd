extends SceneTree

# Static tileset builder. Reads assets/craftland/catalog.json (the lmzy-web
# format: pixel coords on a 48-grid, flat {name -> {x,y,w,h,sheet}} dict) and
# bakes referenced atlas tiles into craftland_tileset.tres. Idempotent.
#
# Format: catalog entries are 48px-aligned pixel coords; our atlas is also a
# uniform grid (one cell == one atlas coord), so (x,y) // 48 = atlas coord and
# (w,h) // 48 = size_in_atlas — independent of our PNG's pixel size.
#
# Run: godot --path . --headless --script res://tests/build_tileset.gd

const TILESET_PATH := "res://assets/craftland/craftland_tileset.tres"
const CATALOG_PATH := "res://assets/craftland/catalog.json"
const CATALOG_TILE_SIZE := 48

# Map the catalog's sheet path -> (in-repo path, atlas source id).
# Only CL_Crops_Mining: MainLev's terrain config is hand-managed (per-cell
# bitmask + variants) and should not be touched by the catalog build.
const SHEET_REGISTRY := {
	"terrain/CL_Crops_Mining.png": {"path": "assets/craftland/CL_Crops_Mining.png", "source_id": 10},
}


func _init() -> void:
	var catalog: Dictionary = _load_catalog()
	if catalog.is_empty():
		quit(1)
		return

	var tileset: TileSet = load(TILESET_PATH) as TileSet
	if tileset == null:
		push_error("could not load tileset at %s" % TILESET_PATH)
		quit(1)
		return

	var totals := {"created": 0, "existed": 0, "overlap": 0, "skipped_unregistered_sheet": 0}

	for name in catalog.keys():
		var entry: Dictionary = catalog[name]
		var sheet: String = entry.get("sheet", "")
		if not SHEET_REGISTRY.has(sheet):
			totals["skipped_unregistered_sheet"] += 1
			continue
		var sheet_info: Dictionary = SHEET_REGISTRY[sheet]
		var source_id: int = sheet_info["source_id"]

		var coord := Vector2i(int(entry["x"]) / CATALOG_TILE_SIZE, int(entry["y"]) / CATALOG_TILE_SIZE)
		var size := Vector2i(int(entry["w"]) / CATALOG_TILE_SIZE, int(entry["h"]) / CATALOG_TILE_SIZE)

		var src := _ensure_atlas_source(tileset, source_id, sheet_info["path"])
		if src == null:
			continue

		if src.has_tile(coord):
			totals["existed"] += 1
			continue
		if _region_has_existing_tile(src, coord, size):
			totals["overlap"] += 1
			continue
		src.create_tile(coord, size)
		totals["created"] += 1

	print("summary: created=%d, existed=%d, overlap-skipped=%d, mainlev-skipped=%d" % [
		totals["created"], totals["existed"], totals["overlap"], totals["skipped_unregistered_sheet"]])

	var err := ResourceSaver.save(tileset, TILESET_PATH)
	if err != OK:
		push_error("save failed: %d" % err)
		quit(1)
		return
	print("saved %s" % TILESET_PATH)
	quit()


func _load_catalog() -> Dictionary:
	var f := FileAccess.open(CATALOG_PATH, FileAccess.READ)
	if f == null:
		push_error("could not open %s" % CATALOG_PATH)
		return {}
	var json := JSON.new()
	if json.parse(f.get_as_text()) != OK:
		push_error("catalog parse: %s (line %d)" % [json.get_error_message(), json.get_error_line()])
		return {}
	var data = json.data
	if typeof(data) != TYPE_DICTIONARY:
		push_error("catalog root must be an object")
		return {}
	return data


func _region_has_existing_tile(src: TileSetAtlasSource, origin: Vector2i, size: Vector2i) -> bool:
	for i in src.get_tiles_count():
		var existing_origin := src.get_tile_id(i)
		var existing_size := src.get_tile_size_in_atlas(existing_origin)
		if _rects_overlap(origin, size, existing_origin, existing_size):
			return true
	return false


func _rects_overlap(a_origin: Vector2i, a_size: Vector2i, b_origin: Vector2i, b_size: Vector2i) -> bool:
	return a_origin.x < b_origin.x + b_size.x \
		and b_origin.x < a_origin.x + a_size.x \
		and a_origin.y < b_origin.y + b_size.y \
		and b_origin.y < a_origin.y + a_size.y


func _ensure_atlas_source(tileset: TileSet, source_id: int, sheet_path: String) -> TileSetAtlasSource:
	if tileset.has_source(source_id):
		return tileset.get_source(source_id) as TileSetAtlasSource
	var res_path := "res://" + sheet_path
	if not ResourceLoader.exists(res_path):
		push_error("texture not found: %s" % res_path)
		return null
	var src := TileSetAtlasSource.new()
	src.texture = load(res_path) as Texture2D
	src.texture_region_size = Vector2i(32, 32)
	tileset.add_source(src, source_id)
	print("added atlas source %d -> %s" % [source_id, sheet_path])
	return src

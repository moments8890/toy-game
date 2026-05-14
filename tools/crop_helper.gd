@tool
extends Node2D

# Visual crop helper. Open tools/crop_helper.tscn as a scene tab,
# drag a source PNG into Source in the Inspector, adjust the region (tile
# coords), check "Save Now" to write the crop to Output Path.
#
# The 2D viewport shows the source with a yellow rectangle marking the
# selected region. The region is in tile units, so set tile_size = 32 for
# 32px sheets.

@export var source: Texture2D:
	set(v):
		source = v
		queue_redraw()

@export var tile_size: int = 32:
	set(v):
		tile_size = maxi(1, v)
		queue_redraw()

@export_group("Region (tile coords, end exclusive)")
@export var col_start: int = 0:
	set(v): col_start = maxi(0, v); queue_redraw()
@export var row_start: int = 0:
	set(v): row_start = maxi(0, v); queue_redraw()
@export var col_end: int = 10:
	set(v): col_end = maxi(col_start + 1, v); queue_redraw()
@export var row_end: int = 11:
	set(v): row_end = maxi(row_start + 1, v); queue_redraw()

@export_group("Output")
@export_file("*.png") var output_path: String = "res://assets/entities/buildings/new.png"
@export var save_now: bool = false:
	set(v):
		# Toggle-style button: writes the crop when flipped to true, then resets.
		if v:
			_save()
			save_now = false


func _draw() -> void:
	if source == null:
		_draw_placeholder()
		return
	draw_texture(source, Vector2.ZERO)

	var rect := _rect_px()
	draw_rect(rect, Color(1.0, 0.9, 0.2, 0.20), true)
	draw_rect(rect, Color(1.0, 0.9, 0.2, 1.0), false, 2.0)

	# Corner markers
	var s := 6.0
	for corner in [rect.position, rect.end, Vector2(rect.end.x, rect.position.y), Vector2(rect.position.x, rect.end.y)]:
		draw_rect(Rect2(corner - Vector2(s, s) * 0.5, Vector2(s, s)), Color.YELLOW, true)


func _draw_placeholder() -> void:
	var font := ThemeDB.fallback_font
	draw_string(font, Vector2(20, 40),
		"crop_helper: drop a Texture2D into Source in the Inspector.",
		HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color.WHITE)


func _rect_px() -> Rect2:
	return Rect2(
		col_start * tile_size,
		row_start * tile_size,
		(col_end - col_start) * tile_size,
		(row_end - row_start) * tile_size,
	)


func _save() -> void:
	if source == null:
		push_error("crop_helper: source not set")
		return
	if output_path == "":
		push_error("crop_helper: output_path empty")
		return

	var img := source.get_image()
	if img == null:
		push_error("crop_helper: source has no Image (try re-importing the texture)")
		return

	var rect := Rect2i(_rect_px())
	# Clamp to source bounds
	var src_rect := Rect2i(0, 0, img.get_width(), img.get_height())
	if not src_rect.encloses(rect):
		push_warning("crop_helper: region exceeds source bounds (%s vs %s); clipping" % [rect, src_rect])
		rect = rect.intersection(src_rect)
		if rect.size.x <= 0 or rect.size.y <= 0:
			push_error("crop_helper: clipped region is empty")
			return

	var crop := img.get_region(rect)
	var abs_path := ProjectSettings.globalize_path(output_path)
	var err := crop.save_png(abs_path)
	if err != OK:
		push_error("crop_helper: save_png failed (%s) → %s" % [err, abs_path])
		return

	print("crop_helper: saved %s  %dx%d" % [output_path, rect.size.x, rect.size.y])

	if Engine.is_editor_hint():
		EditorInterface.get_resource_filesystem().scan()

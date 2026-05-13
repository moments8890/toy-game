extends CanvasLayer

# MHXY-style settings dialog. ALT+S toggles, Esc/scrim/Cancel closes, Apply
# routes through Settings.apply() which persists + resizes the OS window.
# Lives as a child of the Settings autoload so it's always present without
# requiring scene wiring in HUD/Manor/Main.

@onready var scrim: ColorRect = $Scrim
@onready var resolution_picker: OptionButton = $Panel/VB/ResolutionRow/Picker
@onready var fullscreen_check: CheckButton = $Panel/VB/FullscreenRow/Check
@onready var apply_btn: Button = $Panel/VB/ButtonsRow/ApplyBtn
@onready var cancel_btn: Button = $Panel/VB/ButtonsRow/CancelBtn


func _ready() -> void:
	visible = false
	for i in Settings.RESOLUTIONS.size():
		var r: Vector2i = Settings.RESOLUTIONS[i]
		resolution_picker.add_item("%d × %d" % [r.x, r.y], i)
	apply_btn.pressed.connect(_on_apply)
	cancel_btn.pressed.connect(_close)
	scrim.gui_input.connect(_on_scrim_input)


func toggle() -> void:
	if visible:
		_close()
	else:
		_open()


func _open() -> void:
	var idx: int = Settings.RESOLUTIONS.find(Settings.resolution)
	resolution_picker.select(maxi(idx, 0))
	fullscreen_check.button_pressed = Settings.fullscreen
	visible = true


func _close() -> void:
	visible = false


func _on_apply() -> void:
	var idx: int = resolution_picker.get_selected_id()
	var res: Vector2i = Settings.RESOLUTIONS[idx] if idx >= 0 and idx < Settings.RESOLUTIONS.size() else Settings.resolution
	Settings.apply(res, fullscreen_check.button_pressed)
	_close()


func _on_scrim_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		_close()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_settings"):
		toggle()
		get_viewport().set_input_as_handled()
		return
	if visible and event.is_action_pressed("ui_cancel"):
		_close()
		get_viewport().set_input_as_handled()

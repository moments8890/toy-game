extends Control

# Character sheet overlay — centered panel layered above the HUD.
# Hidden by default; opens on C / avatar-click / character-button, closes
# on Esc / scrim-click / close button. No pause — world keeps ticking.
#
# v1 wires energy (体力) and gold (金币) to live data via Stats signals;
# level/exp/title/skills are stubbed for design-reference. When a backing
# system lands, swap the corresponding stub read for the autoload read —
# one line per row.

const STUB_LEVEL := 1
const STUB_EXP := 0
const STUB_EXP_MAX := 100
const STUB_NICKNAME := "—"
const STUB_TITLE := "—"

# Skill list — id is structural (for future Skills autoload), glyph is the
# v1 placeholder, name is the displayed Chinese label. Order matches the
# 2×3 grid (left col top→bottom, right col top→bottom).
const SKILLS := [
	{"id": "planting",   "glyph": "❀", "name": "种植"},
	{"id": "raising",    "glyph": "☘", "name": "养殖"},
	{"id": "mining",     "glyph": "⛏", "name": "开采"},
	{"id": "processing", "glyph": "✂", "name": "加工"},
	{"id": "crafting",   "glyph": "⚙", "name": "制造"},
	{"id": "building",   "glyph": "⌂", "name": "建设"},
]

const SkillRowScene := preload("res://scenes/ui/SkillRow.tscn")

@onready var nickname_value: Label = $Panel/VB/IdentityHB/IdentityVB/NicknameRow/Value
@onready var level_value: Label = $Panel/VB/IdentityHB/IdentityVB/LevelExpRow/LevelBadge/L
@onready var exp_bar: ProgressBar = $Panel/VB/IdentityHB/IdentityVB/LevelExpRow/ExpBar
@onready var exp_value: Label = $Panel/VB/IdentityHB/IdentityVB/LevelExpRow/ExpValue
@onready var gold_value: Label = $Panel/VB/IdentityHB/IdentityVB/GoldRow/Value
@onready var energy_bar: ProgressBar = $Panel/VB/IdentityHB/IdentityVB/EnergyRow/EnergyBar
@onready var energy_value: Label = $Panel/VB/IdentityHB/IdentityVB/EnergyRow/EnergyValue
@onready var title_value: Label = $Panel/VB/IdentityHB/IdentityVB/TitleRow/Value
@onready var skills_grid: GridContainer = $Panel/VB/SkillsGrid
@onready var close_btn: Button = $Panel/VB/HeaderRow/CloseBtn
@onready var scrim: ColorRect = $Scrim


func _ready() -> void:
	visible = false
	_render_stubs()
	_populate_skills()
	Stats.energy_changed.connect(_on_energy_changed)
	_on_energy_changed(Stats.energy, Stats.max_energy)
	Stats.gold_changed.connect(_on_gold_changed)
	_on_gold_changed(Stats.gold)
	close_btn.pressed.connect(_on_close_pressed)
	scrim.gui_input.connect(_on_scrim_input)


func toggle() -> void:
	visible = not visible


func _render_stubs() -> void:
	nickname_value.text = STUB_NICKNAME
	level_value.text = "%d" % STUB_LEVEL
	exp_bar.max_value = float(STUB_EXP_MAX)
	exp_bar.value = float(STUB_EXP)
	exp_value.text = "%d/%d" % [STUB_EXP, STUB_EXP_MAX]
	title_value.text = STUB_TITLE


func _populate_skills() -> void:
	for skill in SKILLS:
		var row: SkillRow = SkillRowScene.instantiate()
		skills_grid.add_child(row)
		# Stub: every skill at Lv 0 / 0% until a Skills autoload lands.
		row.configure(skill["id"], skill["glyph"], skill["name"], 0, 0.0)


func _on_energy_changed(value: int, max_value: int) -> void:
	energy_bar.max_value = float(max_value)
	energy_bar.value = float(value)
	energy_value.text = "%d/%d" % [value, max_value]


func _on_gold_changed(value: int) -> void:
	gold_value.text = "%dg" % value


func _on_close_pressed() -> void:
	visible = false


func _on_scrim_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		visible = false


# C toggles the sheet (open or close); Esc only closes when it's visible.
# Built-in action `ui_cancel` covers Esc. Consume both so they don't
# propagate (e.g. to a future pause menu).
func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_character_sheet"):
		toggle()
		accept_event()
		return
	if visible and event.is_action_pressed("ui_cancel"):
		visible = false
		accept_event()

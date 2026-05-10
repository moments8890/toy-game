# Character Sheet Overlay Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build a centered overlay panel that shows player identity (avatar, nickname, level/EXP, energy, gold, title) and a 6-row skill grid, openable from `C` key / avatar click / character button, closeable from `Esc` / scrim click / close button. Energy is wired to live `Stats` data; everything else is a stub the UI exposes for future systems.

**Architecture:** The sheet is a child scene of `HUD.tscn`, hidden by default. `CharacterSheet.gd` owns toggle + stub render + energy wiring. Each skill row is a separate `SkillRow.tscn` so swapping a glyph Label for a TextureRect (when icons land) is one edit propagating to all six rows. All visual styling lives in external `.tres` StyleBoxes under `assets/ui/styles/` so converting StyleBoxFlat → StyleBoxTexture later requires zero scene/code changes.

**Tech Stack:** Godot 4.4 (GL Compatibility), GDScript, scene-based UI with Control nodes + Containers, `.tres` resources for theming. Custom test runner at `tests/run_tests.gd` (not GUT) — tests are inline lambdas returning `""` for success or an error string.

**Spec:** `docs/superpowers/specs/2026-05-10-character-sheet-design.md`

---

## File structure

**New scenes / scripts:**
- `scenes/CharacterSheet.tscn` — overlay scene (Scrim + Panel)
- `scripts/CharacterSheet.gd` — controller (toggle, stub render, energy wiring, input handling)
- `scenes/SkillRow.tscn` — single-skill widget instanced 6× into the grid
- `scripts/SkillRow.gd` — `configure(id, glyph, name, level, percent)` setter

**New style resources (all `assets/ui/styles/`):**
- `character_sheet_panel.tres` — main panel background
- `character_sheet_avatar.tres` — round avatar frame
- `character_sheet_level_badge.tres` — "Lv N" chip
- `character_sheet_close_btn.tres` — close button
- `progress_bar_bg.tres` — generic ProgressBar background (reusable)
- `progress_bar_fill.tres` — generic ProgressBar fill (reusable)

**Modified:**
- `scenes/HUD.tscn` — instance `CharacterSheet` as child of CanvasLayer
- `scripts/HUD.gd` — `_on_action("char")` body becomes `$CharacterSheet.toggle()`
- `project.godot` — add `toggle_character_sheet` input action (KEY_C)
- `tests/run_tests.gd` — add `_run_character_sheet_tests()` block + call from `_ready()`

---

## Conventions for this plan

**Run a single test category** during development:

```bash
./run-tests.sh
```

This runs the whole suite. There's no per-category flag yet; the run is fast (~2s headless), so just run the whole suite after each task.

**Test-isolation pattern** (how `_run` already works in `run_tests.gd`):
- Cleans `drop` group and resets `Stats.energy = max_energy` before each test
- Tests should `queue_free()` any nodes they instantiate
- Tests run headlessly via `godot --headless`; UI nodes work but don't render

**Commit messages** follow the project's existing lowercase conventional style (e.g., `feat(hud):`, `test(energy):`). Each task ends with a single commit.

**StyleBox authoring**: write `.tres` files as plain text (StyleBoxFlat with sane defaults). The Godot editor isn't required to author them; the format matches existing `assets/ui/styles/log_tab_*.tres`.

---

### Task 1: Create reusable StyleBox resources

Create the six `.tres` files. These are plain StyleBoxFlat with placeholder colors matching the existing HUD palette (warm dark + gold border). They exist so subsequent tasks can `ExtResource` them without inline SubResources.

**Files:**
- Create: `assets/ui/styles/character_sheet_panel.tres`
- Create: `assets/ui/styles/character_sheet_avatar.tres`
- Create: `assets/ui/styles/character_sheet_level_badge.tres`
- Create: `assets/ui/styles/character_sheet_close_btn.tres`
- Create: `assets/ui/styles/progress_bar_bg.tres`
- Create: `assets/ui/styles/progress_bar_fill.tres`

- [ ] **Step 1: Write `character_sheet_panel.tres`**

```
[gd_resource type="StyleBoxFlat" format=3]

[resource]
content_margin_left = 16.0
content_margin_top = 14.0
content_margin_right = 16.0
content_margin_bottom = 14.0
bg_color = Color(0.06, 0.04, 0.03, 0.92)
border_width_left = 2
border_width_top = 2
border_width_right = 2
border_width_bottom = 2
border_color = Color(0.85, 0.65, 0.3, 1)
corner_radius_top_left = 8
corner_radius_top_right = 8
corner_radius_bottom_right = 8
corner_radius_bottom_left = 8
```

- [ ] **Step 2: Write `character_sheet_avatar.tres`**

```
[gd_resource type="StyleBoxFlat" format=3]

[resource]
bg_color = Color(0.14, 0.1, 0.07, 1)
border_width_left = 2
border_width_top = 2
border_width_right = 2
border_width_bottom = 2
border_color = Color(0.85, 0.65, 0.3, 1)
corner_radius_top_left = 48
corner_radius_top_right = 48
corner_radius_bottom_right = 48
corner_radius_bottom_left = 48
```

- [ ] **Step 3: Write `character_sheet_level_badge.tres`**

```
[gd_resource type="StyleBoxFlat" format=3]

[resource]
content_margin_left = 6.0
content_margin_top = 1.0
content_margin_right = 6.0
content_margin_bottom = 1.0
bg_color = Color(0.95, 0.78, 0.3, 1)
border_width_left = 1
border_width_top = 1
border_width_right = 1
border_width_bottom = 1
border_color = Color(0.45, 0.3, 0.1, 1)
corner_radius_top_left = 8
corner_radius_top_right = 8
corner_radius_bottom_right = 8
corner_radius_bottom_left = 8
```

- [ ] **Step 4: Write `character_sheet_close_btn.tres`**

```
[gd_resource type="StyleBoxFlat" format=3]

[resource]
content_margin_left = 12.0
content_margin_top = 4.0
content_margin_right = 12.0
content_margin_bottom = 4.0
bg_color = Color(0.18, 0.14, 0.08, 0.95)
border_width_left = 1
border_width_top = 1
border_width_right = 1
border_width_bottom = 1
border_color = Color(0.65, 0.5, 0.3, 1)
corner_radius_top_left = 4
corner_radius_top_right = 4
corner_radius_bottom_right = 4
corner_radius_bottom_left = 4
```

- [ ] **Step 5: Write `progress_bar_bg.tres`**

```
[gd_resource type="StyleBoxFlat" format=3]

[resource]
bg_color = Color(0.1, 0.08, 0.06, 0.9)
border_width_left = 1
border_width_top = 1
border_width_right = 1
border_width_bottom = 1
border_color = Color(0.4, 0.3, 0.18, 1)
corner_radius_top_left = 3
corner_radius_top_right = 3
corner_radius_bottom_right = 3
corner_radius_bottom_left = 3
```

- [ ] **Step 6: Write `progress_bar_fill.tres`**

```
[gd_resource type="StyleBoxFlat" format=3]

[resource]
bg_color = Color(0.85, 0.65, 0.3, 1)
corner_radius_top_left = 3
corner_radius_top_right = 3
corner_radius_bottom_right = 3
corner_radius_bottom_left = 3
```

- [ ] **Step 7: Verify file content**

Run: `ls -la assets/ui/styles/character_sheet_*.tres assets/ui/styles/progress_bar_*.tres`

Expected: all six files present with non-zero size. Godot will re-import them on next launch; if any are malformed they'll surface in Task 2 as ext_resource load failures.

- [ ] **Step 8: Commit**

```bash
git add assets/ui/styles/character_sheet_panel.tres assets/ui/styles/character_sheet_avatar.tres assets/ui/styles/character_sheet_level_badge.tres assets/ui/styles/character_sheet_close_btn.tres assets/ui/styles/progress_bar_bg.tres assets/ui/styles/progress_bar_fill.tres
git commit -m "feat(ui): styleboxes for character sheet + reusable progress bar"
```

---

### Task 2: SkillRow widget — script + scene + test

A single skill row: glyph + name + level label + progress bar + percent label, all in one HBox. Configured via `configure()` so external callers don't poke @onready references directly.

**Files:**
- Create: `scripts/SkillRow.gd`
- Create: `scenes/SkillRow.tscn`
- Modify: `tests/run_tests.gd` (add character-sheet test section)

- [ ] **Step 1: Write the failing test**

Append to `tests/run_tests.gd` — at the end of the file (near other helpers):

```gdscript
const SkillRowScene = preload("res://scenes/SkillRow.tscn")
const CharacterSheetScene = preload("res://scenes/CharacterSheet.tscn")


func _run_character_sheet_tests() -> void:
	print("[character sheet]")

	_run("SkillRow.configure sets glyph, name, level, percent labels", func():
		var row = SkillRowScene.instantiate()
		add_child(row)
		row.configure("planting", "❀", "种植", 7, 0.42)
		var glyph_text: String = row.get_node("Glyph").text
		var name_text: String = row.get_node("Name").text
		var level_text: String = row.get_node("LevelLabel").text
		var bar_value: float = row.get_node("Bar").value
		var percent_text: String = row.get_node("PercentLabel").text
		row.queue_free()
		if glyph_text != "❀": return "glyph: expected '❀', got '%s'" % glyph_text
		if name_text != "种植": return "name: expected '种植', got '%s'" % name_text
		if level_text != "Lv 7": return "level: expected 'Lv 7', got '%s'" % level_text
		if abs(bar_value - 42.0) > 0.001: return "bar: expected 42.0, got %f" % bar_value
		if percent_text != "42%": return "percent: expected '42%%', got '%s'" % percent_text
		return ""
	)
```

Then in `_ready()` add a call to it. Find the existing block:

```gdscript
	_run_state_machine_tests()
	_run_time_progression_tests()
	_run_rain_tests()
	_run_mining_tests()
	_run_drop_tests()
	_run_world_clock_tests()
	_run_energy_tests()
```

Change to:

```gdscript
	_run_state_machine_tests()
	_run_time_progression_tests()
	_run_rain_tests()
	_run_mining_tests()
	_run_drop_tests()
	_run_world_clock_tests()
	_run_energy_tests()
	_run_character_sheet_tests()
```

- [ ] **Step 2: Run test to verify it fails**

Run: `./run-tests.sh`
Expected: parse error or "Failed to load res://scenes/SkillRow.tscn" — the scene doesn't exist yet.

- [ ] **Step 3: Write `scripts/SkillRow.gd`**

```gdscript
class_name SkillRow extends HBoxContainer

# Single-skill widget — one row in the character sheet's skill grid.
# Configured by CharacterSheet.gd at populate-time. Keeping the configure
# surface narrow (one method, all fields) so this widget stays a pure
# display unit; future skill systems push data here, never read state back.

@onready var glyph: Label = $Glyph
@onready var name_label: Label = $Name
@onready var level_label: Label = $LevelLabel
@onready var bar: ProgressBar = $Bar
@onready var percent_label: Label = $PercentLabel


# percent is 0.0..1.0 (fractional). Bar uses 0..100 internally so it
# renders correctly with default ProgressBar bounds.
func configure(_id: String, glyph_text: String, name_text: String, level: int, percent: float) -> void:
	glyph.text = glyph_text
	name_label.text = name_text
	level_label.text = "Lv %d" % level
	bar.value = percent * 100.0
	percent_label.text = "%d%%" % int(round(percent * 100.0))
```

- [ ] **Step 4: Write `scenes/SkillRow.tscn`**

```
[gd_scene load_steps=4 format=3 uid="uid://csr0001skillrow"]

[ext_resource type="Script" path="res://scripts/SkillRow.gd" id="1_script"]
[ext_resource type="StyleBox" path="res://assets/ui/styles/progress_bar_bg.tres" id="2_bar_bg"]
[ext_resource type="StyleBox" path="res://assets/ui/styles/progress_bar_fill.tres" id="3_bar_fill"]

[node name="SkillRow" type="HBoxContainer"]
custom_minimum_size = Vector2(220, 22)
script = ExtResource("1_script")
theme_override_constants/separation = 6

[node name="Glyph" type="Label" parent="."]
custom_minimum_size = Vector2(20, 0)
layout_mode = 2
theme_override_colors/font_color = Color(1, 0.92, 0.6, 1)
theme_override_font_sizes/font_size = 14
text = "?"
horizontal_alignment = 1
vertical_alignment = 1

[node name="Name" type="Label" parent="."]
custom_minimum_size = Vector2(46, 0)
layout_mode = 2
theme_override_colors/font_color = Color(0.95, 0.9, 0.75, 1)
theme_override_font_sizes/font_size = 11
text = "?"
vertical_alignment = 1

[node name="LevelLabel" type="Label" parent="."]
custom_minimum_size = Vector2(36, 0)
layout_mode = 2
theme_override_colors/font_color = Color(0.85, 0.65, 0.3, 1)
theme_override_font_sizes/font_size = 11
text = "Lv 0"
vertical_alignment = 1

[node name="Bar" type="ProgressBar" parent="."]
custom_minimum_size = Vector2(0, 10)
layout_mode = 2
size_flags_horizontal = 3
size_flags_vertical = 4
show_percentage = false
theme_override_styles/background = ExtResource("2_bar_bg")
theme_override_styles/fill = ExtResource("3_bar_fill")

[node name="PercentLabel" type="Label" parent="."]
custom_minimum_size = Vector2(36, 0)
layout_mode = 2
theme_override_colors/font_color = Color(0.7, 0.65, 0.5, 1)
theme_override_font_sizes/font_size = 10
text = "0%"
horizontal_alignment = 2
vertical_alignment = 1
```

- [ ] **Step 5: Run test to verify it passes**

Run: `./run-tests.sh`
Expected: `[character sheet]` section runs, `✓ SkillRow.configure sets glyph, name, level, percent labels` line appears.

- [ ] **Step 6: Commit**

```bash
git add scripts/SkillRow.gd scenes/SkillRow.tscn tests/run_tests.gd
git commit -m "feat(ui): SkillRow widget + configure() test"
```

---

### Task 3: CharacterSheet skeleton — toggle visibility

The minimum viable overlay: scene + script with a `toggle()` method, hidden by default. No content yet — that arrives in later tasks. This task locks in the open/close primitive that everything downstream uses.

**Files:**
- Create: `scripts/CharacterSheet.gd`
- Create: `scenes/CharacterSheet.tscn`
- Modify: `tests/run_tests.gd`

- [ ] **Step 1: Write the failing test**

Append inside `_run_character_sheet_tests()`, after the SkillRow test:

```gdscript
	_run("CharacterSheet starts hidden and toggle() flips visibility", func():
		var sheet = CharacterSheetScene.instantiate()
		add_child(sheet)
		var initial: bool = sheet.visible
		sheet.toggle()
		var after_open: bool = sheet.visible
		sheet.toggle()
		var after_close: bool = sheet.visible
		sheet.queue_free()
		if initial != false: return "expected hidden initially, was visible"
		if after_open != true: return "toggle should open, still hidden"
		if after_close != false: return "toggle should close, still visible"
		return ""
	)
```

- [ ] **Step 2: Run test to verify it fails**

Run: `./run-tests.sh`
Expected: "Failed to load res://scenes/CharacterSheet.tscn" — scene doesn't exist.

- [ ] **Step 3: Write `scripts/CharacterSheet.gd`**

```gdscript
extends Control

# Character sheet overlay — centered panel layered above the HUD.
# Hidden by default; opens on C / avatar-click / character-button, closes
# on Esc / scrim-click / close button. No pause — world keeps ticking.
#
# v1 wires only energy (体力) to live data via Stats.energy_changed; level/
# exp/gold/title/skills are stubbed for design-reference. When a backing
# system lands, swap the corresponding stub read for the autoload read —
# one line per row.


func _ready() -> void:
	visible = false


func toggle() -> void:
	visible = not visible
```

- [ ] **Step 4: Write `scenes/CharacterSheet.tscn`**

```
[gd_scene load_steps=3 format=3 uid="uid://ccs0001charsht"]

[ext_resource type="Script" path="res://scripts/CharacterSheet.gd" id="1_script"]
[ext_resource type="StyleBox" path="res://assets/ui/styles/character_sheet_panel.tres" id="2_panel"]

[node name="CharacterSheet" type="Control"]
anchors_preset = 15
anchor_right = 1.0
anchor_bottom = 1.0
mouse_filter = 1
script = ExtResource("1_script")

[node name="Scrim" type="ColorRect" parent="."]
anchors_preset = 15
anchor_right = 1.0
anchor_bottom = 1.0
color = Color(0, 0, 0, 0.55)
mouse_filter = 0

[node name="Panel" type="PanelContainer" parent="."]
anchors_preset = 8
anchor_left = 0.5
anchor_top = 0.5
anchor_right = 0.5
anchor_bottom = 0.5
offset_left = -260.0
offset_top = -230.0
offset_right = 260.0
offset_bottom = 230.0
mouse_filter = 0
theme_override_styles/panel = ExtResource("2_panel")
```

The `Control` root + `mouse_filter` settings (Scrim STOP, Panel STOP) ensure clicks on the scrim go to the scrim, clicks on the panel go to the panel, and nothing leaks to the HUD behind. `anchors_preset = 15` = full-rect; `anchors_preset = 8` = center.

- [ ] **Step 5: Run test to verify it passes**

Run: `./run-tests.sh`
Expected: `✓ CharacterSheet starts hidden and toggle() flips visibility`.

- [ ] **Step 6: Commit**

```bash
git add scripts/CharacterSheet.gd scenes/CharacterSheet.tscn tests/run_tests.gd
git commit -m "feat(ui): CharacterSheet skeleton + toggle() test"
```

---

### Task 4: CharacterSheet identity rows + stub render

Build out the top half of the sheet: header (title + close button), avatar Panel, and the 5-row identity column (nickname, level+EXP, energy, gold, title). All values are stubs except the energy row, which is wired in Task 6. A `_render_stubs()` method runs in `_ready` so opening the sheet shows defaults.

**Files:**
- Modify: `scenes/CharacterSheet.tscn`
- Modify: `scripts/CharacterSheet.gd`
- Modify: `tests/run_tests.gd`

- [ ] **Step 1: Write the failing test**

Append inside `_run_character_sheet_tests()`:

```gdscript
	_run("CharacterSheet renders stub values for level/exp/gold/title/nickname", func():
		var sheet = CharacterSheetScene.instantiate()
		add_child(sheet)
		var nickname: String = sheet.get_node("Panel/VB/IdentityHB/IdentityVB/NicknameRow/Value").text
		var level: String = sheet.get_node("Panel/VB/IdentityHB/IdentityVB/LevelExpRow/LevelBadge/L").text
		var exp_max: float = sheet.get_node("Panel/VB/IdentityHB/IdentityVB/LevelExpRow/ExpBar").max_value
		var exp_value: float = sheet.get_node("Panel/VB/IdentityHB/IdentityVB/LevelExpRow/ExpBar").value
		var gold: String = sheet.get_node("Panel/VB/IdentityHB/IdentityVB/GoldRow/Value").text
		var title: String = sheet.get_node("Panel/VB/IdentityHB/IdentityVB/TitleRow/Value").text
		sheet.queue_free()
		if nickname != "—": return "nickname stub: expected '—', got '%s'" % nickname
		if level != "1": return "level stub: expected '1', got '%s'" % level
		if exp_max != 100.0: return "exp max: expected 100, got %f" % exp_max
		if exp_value != 0.0: return "exp value: expected 0, got %f" % exp_value
		if gold != "0g": return "gold stub: expected '0g', got '%s'" % gold
		if title != "—": return "title stub: expected '—', got '%s'" % title
		return ""
	)
```

- [ ] **Step 2: Run test to verify it fails**

Run: `./run-tests.sh`
Expected: "Node not found" or similar — the nodes don't exist yet.

- [ ] **Step 3: Update `scenes/CharacterSheet.tscn` to add identity rows**

Replace the existing scene file with this fuller version. Adds StyleBox ext_resources for avatar + level badge, and builds out the VBox tree below the Panel.

```
[gd_scene load_steps=8 format=3 uid="uid://ccs0001charsht"]

[ext_resource type="Script" path="res://scripts/CharacterSheet.gd" id="1_script"]
[ext_resource type="StyleBox" path="res://assets/ui/styles/character_sheet_panel.tres" id="2_panel"]
[ext_resource type="StyleBox" path="res://assets/ui/styles/character_sheet_avatar.tres" id="3_avatar"]
[ext_resource type="StyleBox" path="res://assets/ui/styles/character_sheet_level_badge.tres" id="4_levelbadge"]
[ext_resource type="StyleBox" path="res://assets/ui/styles/character_sheet_close_btn.tres" id="5_closebtn"]
[ext_resource type="StyleBox" path="res://assets/ui/styles/progress_bar_bg.tres" id="6_bar_bg"]
[ext_resource type="StyleBox" path="res://assets/ui/styles/progress_bar_fill.tres" id="7_bar_fill"]

[node name="CharacterSheet" type="Control"]
anchors_preset = 15
anchor_right = 1.0
anchor_bottom = 1.0
mouse_filter = 1
script = ExtResource("1_script")

[node name="Scrim" type="ColorRect" parent="."]
anchors_preset = 15
anchor_right = 1.0
anchor_bottom = 1.0
color = Color(0, 0, 0, 0.55)
mouse_filter = 0

[node name="Panel" type="PanelContainer" parent="."]
anchors_preset = 8
anchor_left = 0.5
anchor_top = 0.5
anchor_right = 0.5
anchor_bottom = 0.5
offset_left = -260.0
offset_top = -230.0
offset_right = 260.0
offset_bottom = 230.0
mouse_filter = 0
theme_override_styles/panel = ExtResource("2_panel")

[node name="VB" type="VBoxContainer" parent="Panel"]
layout_mode = 2
theme_override_constants/separation = 10

[node name="HeaderRow" type="HBoxContainer" parent="Panel/VB"]
layout_mode = 2

[node name="Title" type="Label" parent="Panel/VB/HeaderRow"]
layout_mode = 2
size_flags_horizontal = 3
theme_override_colors/font_color = Color(1, 0.92, 0.6, 1)
theme_override_font_sizes/font_size = 16
text = "角色 / Character"

[node name="CloseBtn" type="Button" parent="Panel/VB/HeaderRow"]
layout_mode = 2
focus_mode = 0
theme_override_styles/normal = ExtResource("5_closebtn")
theme_override_styles/hover = ExtResource("5_closebtn")
theme_override_styles/pressed = ExtResource("5_closebtn")
theme_override_colors/font_color = Color(1, 0.92, 0.6, 1)
theme_override_font_sizes/font_size = 11
text = "关闭"

[node name="IdentityHB" type="HBoxContainer" parent="Panel/VB"]
layout_mode = 2
theme_override_constants/separation = 16

[node name="Avatar" type="Panel" parent="Panel/VB/IdentityHB"]
custom_minimum_size = Vector2(96, 96)
layout_mode = 2
theme_override_styles/panel = ExtResource("3_avatar")

[node name="IdentityVB" type="VBoxContainer" parent="Panel/VB/IdentityHB"]
layout_mode = 2
size_flags_horizontal = 3
theme_override_constants/separation = 6

[node name="NicknameRow" type="HBoxContainer" parent="Panel/VB/IdentityHB/IdentityVB"]
layout_mode = 2
theme_override_constants/separation = 8

[node name="L" type="Label" parent="Panel/VB/IdentityHB/IdentityVB/NicknameRow"]
custom_minimum_size = Vector2(40, 0)
layout_mode = 2
theme_override_colors/font_color = Color(0.7, 0.65, 0.5, 1)
theme_override_font_sizes/font_size = 11
text = "昵称"

[node name="Value" type="Label" parent="Panel/VB/IdentityHB/IdentityVB/NicknameRow"]
layout_mode = 2
size_flags_horizontal = 3
theme_override_colors/font_color = Color(0.95, 0.9, 0.75, 1)
theme_override_font_sizes/font_size = 12
text = "—"

[node name="LevelExpRow" type="HBoxContainer" parent="Panel/VB/IdentityHB/IdentityVB"]
layout_mode = 2
theme_override_constants/separation = 8

[node name="LevelBadge" type="Panel" parent="Panel/VB/IdentityHB/IdentityVB/LevelExpRow"]
custom_minimum_size = Vector2(40, 18)
layout_mode = 2
theme_override_styles/panel = ExtResource("4_levelbadge")

[node name="LvLabel" type="Label" parent="Panel/VB/IdentityHB/IdentityVB/LevelExpRow/LevelBadge"]
layout_mode = 0
offset_left = 4.0
offset_right = 16.0
offset_bottom = 18.0
theme_override_colors/font_color = Color(0.18, 0.1, 0.04, 1)
theme_override_font_sizes/font_size = 9
text = "Lv"

[node name="L" type="Label" parent="Panel/VB/IdentityHB/IdentityVB/LevelExpRow/LevelBadge"]
layout_mode = 0
offset_left = 18.0
offset_right = 38.0
offset_bottom = 18.0
theme_override_colors/font_color = Color(0.18, 0.1, 0.04, 1)
theme_override_font_sizes/font_size = 11
text = "1"
horizontal_alignment = 1

[node name="ExpBar" type="ProgressBar" parent="Panel/VB/IdentityHB/IdentityVB/LevelExpRow"]
custom_minimum_size = Vector2(0, 12)
layout_mode = 2
size_flags_horizontal = 3
size_flags_vertical = 4
max_value = 100.0
value = 0.0
show_percentage = false
theme_override_styles/background = ExtResource("6_bar_bg")
theme_override_styles/fill = ExtResource("7_bar_fill")

[node name="ExpValue" type="Label" parent="Panel/VB/IdentityHB/IdentityVB/LevelExpRow"]
custom_minimum_size = Vector2(56, 0)
layout_mode = 2
theme_override_colors/font_color = Color(0.7, 0.65, 0.5, 1)
theme_override_font_sizes/font_size = 10
text = "0/100"
horizontal_alignment = 2

[node name="EnergyRow" type="HBoxContainer" parent="Panel/VB/IdentityHB/IdentityVB"]
layout_mode = 2
theme_override_constants/separation = 8

[node name="L" type="Label" parent="Panel/VB/IdentityHB/IdentityVB/EnergyRow"]
custom_minimum_size = Vector2(40, 0)
layout_mode = 2
theme_override_colors/font_color = Color(0.65, 1, 0.55, 1)
theme_override_font_sizes/font_size = 11
text = "体力"

[node name="EnergyBar" type="ProgressBar" parent="Panel/VB/IdentityHB/IdentityVB/EnergyRow"]
custom_minimum_size = Vector2(0, 12)
layout_mode = 2
size_flags_horizontal = 3
size_flags_vertical = 4
max_value = 100.0
value = 100.0
show_percentage = false
theme_override_styles/background = ExtResource("6_bar_bg")
theme_override_styles/fill = ExtResource("7_bar_fill")

[node name="EnergyValue" type="Label" parent="Panel/VB/IdentityHB/IdentityVB/EnergyRow"]
custom_minimum_size = Vector2(56, 0)
layout_mode = 2
theme_override_colors/font_color = Color(0.7, 0.65, 0.5, 1)
theme_override_font_sizes/font_size = 10
text = "100/100"
horizontal_alignment = 2

[node name="GoldRow" type="HBoxContainer" parent="Panel/VB/IdentityHB/IdentityVB"]
layout_mode = 2
theme_override_constants/separation = 8

[node name="L" type="Label" parent="Panel/VB/IdentityHB/IdentityVB/GoldRow"]
custom_minimum_size = Vector2(40, 0)
layout_mode = 2
theme_override_colors/font_color = Color(0.7, 0.65, 0.5, 1)
theme_override_font_sizes/font_size = 11
text = "金币"

[node name="Value" type="Label" parent="Panel/VB/IdentityHB/IdentityVB/GoldRow"]
layout_mode = 2
size_flags_horizontal = 3
theme_override_colors/font_color = Color(1, 0.85, 0.45, 1)
theme_override_font_sizes/font_size = 12
text = "0g"

[node name="TitleRow" type="HBoxContainer" parent="Panel/VB/IdentityHB/IdentityVB"]
layout_mode = 2
theme_override_constants/separation = 8

[node name="L" type="Label" parent="Panel/VB/IdentityHB/IdentityVB/TitleRow"]
custom_minimum_size = Vector2(40, 0)
layout_mode = 2
theme_override_colors/font_color = Color(0.7, 0.65, 0.5, 1)
theme_override_font_sizes/font_size = 11
text = "称号"

[node name="Value" type="Label" parent="Panel/VB/IdentityHB/IdentityVB/TitleRow"]
layout_mode = 2
size_flags_horizontal = 3
theme_override_colors/font_color = Color(0.85, 0.65, 0.3, 1)
theme_override_font_sizes/font_size = 12
text = "—"

[node name="HSep" type="HSeparator" parent="Panel/VB"]
layout_mode = 2

[node name="SkillsHeader" type="Label" parent="Panel/VB"]
layout_mode = 2
theme_override_colors/font_color = Color(1, 0.92, 0.6, 1)
theme_override_font_sizes/font_size = 13
text = "技能 / Skills"

[node name="SkillsGrid" type="GridContainer" parent="Panel/VB"]
layout_mode = 2
columns = 2
theme_override_constants/h_separation = 16
theme_override_constants/v_separation = 6
```

The scene-authored values for the labels (`—`, `0g`, `1`, `0/100`, `100/100`) match the documented stubs from the spec; `_render_stubs()` in the script writes them again at runtime so the source-of-truth is one place even though the .tscn already shows them in the editor.

- [ ] **Step 4: Update `scripts/CharacterSheet.gd` with stub constants and render**

Replace the file contents:

```gdscript
extends Control

# Character sheet overlay — centered panel layered above the HUD.
# Hidden by default; opens on C / avatar-click / character-button, closes
# on Esc / scrim-click / close button. No pause — world keeps ticking.
#
# v1 wires only energy (体力) to live data via Stats.energy_changed; level/
# exp/gold/title/skills are stubbed for design-reference. When a backing
# system lands, swap the corresponding stub read for the autoload read —
# one line per row.

const STUB_LEVEL := 1
const STUB_EXP := 0
const STUB_EXP_MAX := 100
const STUB_GOLD := 0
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

@onready var nickname_value: Label = $Panel/VB/IdentityHB/IdentityVB/NicknameRow/Value
@onready var level_value: Label = $Panel/VB/IdentityHB/IdentityVB/LevelExpRow/LevelBadge/L
@onready var exp_bar: ProgressBar = $Panel/VB/IdentityHB/IdentityVB/LevelExpRow/ExpBar
@onready var exp_value: Label = $Panel/VB/IdentityHB/IdentityVB/LevelExpRow/ExpValue
@onready var gold_value: Label = $Panel/VB/IdentityHB/IdentityVB/GoldRow/Value
@onready var title_value: Label = $Panel/VB/IdentityHB/IdentityVB/TitleRow/Value


func _ready() -> void:
	visible = false
	_render_stubs()


func toggle() -> void:
	visible = not visible


func _render_stubs() -> void:
	nickname_value.text = STUB_NICKNAME
	level_value.text = "%d" % STUB_LEVEL
	exp_bar.max_value = float(STUB_EXP_MAX)
	exp_bar.value = float(STUB_EXP)
	exp_value.text = "%d/%d" % [STUB_EXP, STUB_EXP_MAX]
	gold_value.text = "%dg" % STUB_GOLD
	title_value.text = STUB_TITLE
```

- [ ] **Step 5: Run test to verify it passes**

Run: `./run-tests.sh`
Expected: `✓ CharacterSheet renders stub values for level/exp/gold/title/nickname`.

- [ ] **Step 6: Commit**

```bash
git add scripts/CharacterSheet.gd scenes/CharacterSheet.tscn tests/run_tests.gd
git commit -m "feat(ui): character sheet identity rows + stub render"
```

---

### Task 5: Skill grid populates from SKILLS const

`CharacterSheet._ready()` instances 6× `SkillRow.tscn` into `SkillsGrid` and configures each from the `SKILLS` const. All skills start at `Lv 0 / 0%` (stub).

**Files:**
- Modify: `scripts/CharacterSheet.gd`
- Modify: `tests/run_tests.gd`

- [ ] **Step 1: Write the failing test**

Append inside `_run_character_sheet_tests()`:

```gdscript
	_run("CharacterSheet skill grid has 6 rows showing stub Lv 0 / 0%", func():
		var sheet = CharacterSheetScene.instantiate()
		add_child(sheet)
		var grid: GridContainer = sheet.get_node("Panel/VB/SkillsGrid")
		var row_count: int = grid.get_child_count()
		var error := ""
		# Verify each row matches the SKILLS const it was configured from.
		var skills := sheet.SKILLS
		for i in skills.size():
			if i >= grid.get_child_count():
				error = "row %d missing" % i
				break
			var row: Node = grid.get_child(i)
			var name_text: String = row.get_node("Name").text
			var glyph_text: String = row.get_node("Glyph").text
			var level_text: String = row.get_node("LevelLabel").text
			var bar_value: float = row.get_node("Bar").value
			if name_text != skills[i]["name"]:
				error = "row %d name: expected '%s', got '%s'" % [i, skills[i]["name"], name_text]
				break
			if glyph_text != skills[i]["glyph"]:
				error = "row %d glyph: expected '%s', got '%s'" % [i, skills[i]["glyph"], glyph_text]
				break
			if level_text != "Lv 0":
				error = "row %d level: expected 'Lv 0', got '%s'" % [i, level_text]
				break
			if bar_value != 0.0:
				error = "row %d bar: expected 0.0, got %f" % [i, bar_value]
				break
		sheet.queue_free()
		if error != "": return error
		if row_count != 6: return "expected 6 skill rows, got %d" % row_count
		return ""
	)
```

- [ ] **Step 2: Run test to verify it fails**

Run: `./run-tests.sh`
Expected: "expected 6 skill rows, got 0" — `_ready()` doesn't populate the grid yet.

- [ ] **Step 3: Add `_populate_skills()` to `scripts/CharacterSheet.gd`**

Add the const at the top of the script (it's already there from Task 4 — confirm the const exists). Below `_ready()`, add:

```gdscript
const SkillRowScene := preload("res://scenes/SkillRow.tscn")

@onready var skills_grid: GridContainer = $Panel/VB/SkillsGrid


func _populate_skills() -> void:
	for skill in SKILLS:
		var row: SkillRow = SkillRowScene.instantiate()
		skills_grid.add_child(row)
		# Stub: every skill at Lv 0 / 0% until a Skills autoload lands.
		row.configure(skill["id"], skill["glyph"], skill["name"], 0, 0.0)
```

Then update `_ready()` to call it after stub render:

```gdscript
func _ready() -> void:
	visible = false
	_render_stubs()
	_populate_skills()
```

- [ ] **Step 4: Run test to verify it passes**

Run: `./run-tests.sh`
Expected: `✓ CharacterSheet skill grid has 6 rows showing stub Lv 0 / 0%`.

- [ ] **Step 5: Commit**

```bash
git add scripts/CharacterSheet.gd tests/run_tests.gd
git commit -m "feat(ui): character sheet skill grid populates from SKILLS const"
```

---

### Task 6: Energy bar wired to Stats

`CharacterSheet` subscribes to `Stats.energy_changed` and updates its `EnergyBar` + `EnergyValue` label live. Initial value seeded from `Stats` in `_ready` so the bar reads correctly the first time the sheet opens.

**Files:**
- Modify: `scripts/CharacterSheet.gd`
- Modify: `tests/run_tests.gd`

- [ ] **Step 1: Write the failing test**

Append inside `_run_character_sheet_tests()`:

```gdscript
	_run("CharacterSheet energy bar updates when Stats.energy changes", func():
		Stats.energy = Stats.max_energy  # known starting state
		var sheet = CharacterSheetScene.instantiate()
		add_child(sheet)
		var bar: ProgressBar = sheet.get_node("Panel/VB/IdentityHB/IdentityVB/EnergyRow/EnergyBar")
		var value_label: Label = sheet.get_node("Panel/VB/IdentityHB/IdentityVB/EnergyRow/EnergyValue")
		var initial_bar: float = bar.value
		var initial_text: String = value_label.text
		Stats.try_spend(40)
		var post_bar: float = bar.value
		var post_text: String = value_label.text
		sheet.queue_free()
		if initial_bar != float(Stats.max_energy):
			return "initial bar: expected %d, got %f" % [Stats.max_energy, initial_bar]
		if initial_text != "%d/%d" % [Stats.max_energy, Stats.max_energy]:
			return "initial text: got '%s'" % initial_text
		if post_bar != float(Stats.max_energy - 40):
			return "post-spend bar: expected %d, got %f" % [Stats.max_energy - 40, post_bar]
		if post_text != "%d/%d" % [Stats.max_energy - 40, Stats.max_energy]:
			return "post-spend text: got '%s'" % post_text
		return ""
	)
```

- [ ] **Step 2: Run test to verify it fails**

Run: `./run-tests.sh`
Expected: initial bar mismatch — the scene's hardcoded `100` doesn't reflect `Stats.max_energy` if it differs, and `try_spend` doesn't affect a sheet that hasn't subscribed.

- [ ] **Step 3: Wire energy in `scripts/CharacterSheet.gd`**

Add @onready references for the energy widgets (right after `gold_value`):

```gdscript
@onready var energy_bar: ProgressBar = $Panel/VB/IdentityHB/IdentityVB/EnergyRow/EnergyBar
@onready var energy_value: Label = $Panel/VB/IdentityHB/IdentityVB/EnergyRow/EnergyValue
```

Update `_ready()` to subscribe and seed:

```gdscript
func _ready() -> void:
	visible = false
	_render_stubs()
	_populate_skills()
	Stats.energy_changed.connect(_on_energy_changed)
	_on_energy_changed(Stats.energy, Stats.max_energy)
```

Add the handler:

```gdscript
func _on_energy_changed(value: int, max_value: int) -> void:
	energy_bar.max_value = float(max_value)
	energy_bar.value = float(value)
	energy_value.text = "%d/%d" % [value, max_value]
```

- [ ] **Step 4: Run test to verify it passes**

Run: `./run-tests.sh`
Expected: `✓ CharacterSheet energy bar updates when Stats.energy changes`.

- [ ] **Step 5: Commit**

```bash
git add scripts/CharacterSheet.gd tests/run_tests.gd
git commit -m "feat(ui): character sheet energy row wired to Stats"
```

---

### Task 7: Close interactions — close button, scrim click, Esc key

Three close paths. The `toggle()` method is already in place; this task adds the input/click hooks that drive it. Esc handling uses `ui_cancel` (built-in Godot action), so no project.godot edit needed for that part.

**Files:**
- Modify: `scripts/CharacterSheet.gd`
- Modify: `tests/run_tests.gd`

- [ ] **Step 1: Write the failing test**

Append inside `_run_character_sheet_tests()`:

```gdscript
	_run("CharacterSheet CloseBtn press closes the sheet", func():
		var sheet = CharacterSheetScene.instantiate()
		add_child(sheet)
		sheet.toggle()  # open
		var pre: bool = sheet.visible
		var close_btn: Button = sheet.get_node("Panel/VB/HeaderRow/CloseBtn")
		close_btn.pressed.emit()
		var post: bool = sheet.visible
		sheet.queue_free()
		if pre != true: return "expected sheet open before close, was hidden"
		if post != false: return "expected sheet closed after CloseBtn, still visible"
		return ""
	)

	_run("CharacterSheet scrim left-click closes the sheet", func():
		var sheet = CharacterSheetScene.instantiate()
		add_child(sheet)
		sheet.toggle()  # open
		var scrim: ColorRect = sheet.get_node("Scrim")
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = true
		scrim.gui_input.emit(event)
		var post: bool = sheet.visible
		sheet.queue_free()
		if post != false: return "expected sheet closed after scrim click, still visible"
		return ""
	)
```

- [ ] **Step 2: Run test to verify it fails**

Run: `./run-tests.sh`
Expected: Both new tests fail — close button has no listener, scrim's `gui_input` isn't routed.

- [ ] **Step 3: Wire close interactions in `scripts/CharacterSheet.gd`**

Add @onready references at the top (with the others):

```gdscript
@onready var close_btn: Button = $Panel/VB/HeaderRow/CloseBtn
@onready var scrim: ColorRect = $Scrim
```

In `_ready()`, after the energy connect, add:

```gdscript
	close_btn.pressed.connect(_on_close_pressed)
	scrim.gui_input.connect(_on_scrim_input)
```

Add handlers (anywhere after `_on_energy_changed`):

```gdscript
func _on_close_pressed() -> void:
	visible = false


func _on_scrim_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		visible = false


# Esc closes the sheet when it's visible. Built-in action `ui_cancel` covers
# Esc; consume the event so it doesn't propagate (e.g. to a future pause menu).
func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_cancel"):
		visible = false
		accept_event()
```

- [ ] **Step 4: Run test to verify it passes**

Run: `./run-tests.sh`
Expected: both new tests pass.

- [ ] **Step 5: Commit**

```bash
git add scripts/CharacterSheet.gd tests/run_tests.gd
git commit -m "feat(ui): character sheet close button + scrim click + Esc"
```

---

### Task 8: `toggle_character_sheet` input action + C-key handling

Add the `C` key binding via a project-level input action and have the sheet's `_unhandled_input` toggle on it. Authored in `project.godot` directly (matches the existing `move_*` / `use_tool` action format).

**Files:**
- Modify: `project.godot`
- Modify: `scripts/CharacterSheet.gd`
- Modify: `tests/run_tests.gd`

- [ ] **Step 1: Write the failing test**

Append inside `_run_character_sheet_tests()`:

```gdscript
	_run("toggle_character_sheet input action exists with KEY_C", func():
		if not InputMap.has_action("toggle_character_sheet"):
			return "InputMap missing 'toggle_character_sheet' action"
		var events := InputMap.action_get_events("toggle_character_sheet")
		if events.is_empty():
			return "action has no events bound"
		var key_event: InputEventKey = events[0] as InputEventKey
		if key_event == null:
			return "first event is not InputEventKey"
		if key_event.physical_keycode != KEY_C:
			return "expected physical_keycode KEY_C, got %d" % key_event.physical_keycode
		return ""
	)

	_run("CharacterSheet toggles when toggle_character_sheet action fires", func():
		var sheet = CharacterSheetScene.instantiate()
		add_child(sheet)
		var pre: bool = sheet.visible
		var event := InputEventAction.new()
		event.action = "toggle_character_sheet"
		event.pressed = true
		sheet._unhandled_input(event)
		var post: bool = sheet.visible
		sheet.queue_free()
		if pre != false: return "expected sheet hidden before action, was visible"
		if post != true: return "expected sheet visible after action, still hidden"
		return ""
	)
```

- [ ] **Step 2: Run test to verify it fails**

Run: `./run-tests.sh`
Expected: First test fails ("InputMap missing"), second fails (sheet doesn't react to the action).

- [ ] **Step 3: Add the action to `project.godot`**

Open `project.godot` and find the `[input]` section. After the existing `use_tool={...}` entry, add:

```
toggle_character_sheet={
"deadzone": 0.5,
"events": [Object(InputEventKey,"resource_local_to_scene":false,"resource_name":"","device":-1,"window_id":0,"alt_pressed":false,"shift_pressed":false,"ctrl_pressed":false,"meta_pressed":false,"pressed":false,"keycode":0,"physical_keycode":67,"key_label":0,"unicode":99,"location":0,"echo":false,"script":null)
]
}
```

`physical_keycode 67` = `KEY_C`. Format mirrors `use_tool` exactly so the editor accepts it cleanly on next open.

- [ ] **Step 4: Handle the action in `scripts/CharacterSheet.gd`**

Update `_unhandled_input` to also handle `toggle_character_sheet`. The action toggles regardless of current visibility:

```gdscript
func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_character_sheet"):
		toggle()
		accept_event()
		return
	if visible and event.is_action_pressed("ui_cancel"):
		visible = false
		accept_event()
```

(Note the structural change — toggle handling comes first because it works whether the sheet is open or closed; Esc only fires when visible.)

- [ ] **Step 5: Run test to verify it passes**

Run: `./run-tests.sh`
Expected: both new tests pass. The earlier Esc test should still pass because the visibility-gate is preserved.

- [ ] **Step 6: Commit**

```bash
git add project.godot scripts/CharacterSheet.gd tests/run_tests.gd
git commit -m "feat(ui): C key toggles character sheet via input action"
```

---

### Task 9: Wire CharacterSheet into HUD

Instance `CharacterSheet.tscn` as a child of `HUD.tscn` (added at the top of the canvas-layer's child list so it renders above the existing HUD elements? — actually below in the hierarchy renders on top in Godot CanvasLayer ordering, so add it last). Update `HUD._on_action("char")` to call `$CharacterSheet.toggle()` so all three existing entry points (avatar click, character button, future C key via the action above) all open the sheet.

**Files:**
- Modify: `scenes/HUD.tscn`
- Modify: `scripts/HUD.gd`
- Modify: `tests/run_tests.gd`

- [ ] **Step 1: Write the failing test**

Append inside `_run_character_sheet_tests()`:

```gdscript
	_run("HUD instances CharacterSheet and _on_action('char') toggles it", func():
		var hud_scene = preload("res://scenes/HUD.tscn")
		var hud = hud_scene.instantiate()
		add_child(hud)
		# `_on_action` is a direct method call — it doesn't depend on the
		# deferred player/weather wiring, so no need to wait a frame here.
		# The deferred minimap setup might log a warning ("no player found"),
		# which is harmless for this test.
		var sheet: Control = hud.get_node_or_null("CharacterSheet")
		if sheet == null:
			hud.queue_free()
			return "HUD has no CharacterSheet child"
		var pre: bool = sheet.visible
		hud._on_action("char")
		var post: bool = sheet.visible
		hud.queue_free()
		if pre != false: return "sheet should start hidden, was visible"
		if post != true: return "_on_action('char') should open sheet, still hidden"
		return ""
	)
```

The test instantiates the full HUD (including its dependent Player-group lookup that won't find a player in the test scene). HUD's existing code handles a missing player with `push_warning` and proceeds, so the test runs cleanly. The warning will appear in test output — that's expected.

- [ ] **Step 2: Run test to verify it fails**

Run: `./run-tests.sh`
Expected: "HUD has no CharacterSheet child" — the .tscn doesn't reference it yet.

- [ ] **Step 3: Add CharacterSheet to `scenes/HUD.tscn`**

At the **top of the file** (the load_steps line + ext_resource block), bump `load_steps` by 1 and add a new ext_resource line (insert it after the existing ones, e.g. after the `5_heldbox` line):

```
[ext_resource type="PackedScene" path="res://scenes/CharacterSheet.tscn" id="6_charsheet"]
```

Bump `load_steps` accordingly: the existing header is `[gd_scene load_steps=11 format=3 uid="uid://da8yyj6u2ktgp"]` — change to `load_steps=12`.

At the **bottom of the file** (after the `Slot16/LockLabel` node — the very last node entry), append:

```
[node name="CharacterSheet" parent="." instance=ExtResource("6_charsheet")]
```

This places the sheet as the last child of `HUD` (the CanvasLayer root), so it renders on top of the other panels.

- [ ] **Step 4: Update `scripts/HUD.gd._on_action`**

Find the existing `_on_action`:

```gdscript
func _on_action(name: String) -> void:
	# Single entry point for ActionStack triggers (button click OR keyboard
	# hotkey). When the corresponding overlay scenes land, dispatch here:
	#   match name:
	#     "tasks":    $TasksOverlay.toggle()
	#     "char":     $CharacterSheet.toggle()
	#     ...
	Log.debug("Action: %s (no panel yet)" % name)
```

Replace with:

```gdscript
func _on_action(name: String) -> void:
	match name:
		"char":
			$CharacterSheet.toggle()
		_:
			Log.debug("Action: %s (no panel yet)" % name)
```

- [ ] **Step 5: Run test to verify it passes**

Run: `./run-tests.sh`
Expected: `✓ HUD instances CharacterSheet and _on_action('char') toggles it`. All previously-passing tests still pass.

- [ ] **Step 6: Manual smoke test**

Run: `godot --path .`

Then in the editor: press F5 (or play). The game launches; click the avatar (top-left of HUD) — the sheet should open over the world, with the dim scrim, panel centered, all stub values visible, energy bar matching the live HUD energy bar. Press `C` — closes. Press `C` again — opens. Press `Esc` — closes. Click outside the panel (on the scrim) — closes. Click the 关闭 button — closes. Move with WASD while open — player still moves (no pause).

If any of these interactions fail, fix the issue before the commit. Common failure modes:
- Sheet renders behind HUD: confirm CharacterSheet is the **last** child of the CanvasLayer.
- C key doesn't toggle: confirm the InputMap action was added correctly (re-open `project.godot` in the editor; check Project Settings → Input Map for `toggle_character_sheet`).
- Scrim click also closes when clicking inside the panel: the inner Panel's `mouse_filter` might be set to PASS (1) instead of STOP (0). Open `scenes/CharacterSheet.tscn` in the editor and confirm `Panel.mouse_filter = 0`.

- [ ] **Step 7: Commit**

```bash
git add scenes/HUD.tscn scripts/HUD.gd tests/run_tests.gd
git commit -m "feat(hud): wire character sheet overlay into HUD action bus"
```

---

## Self-review

**Spec coverage check:**

| Spec section            | Implementing task(s) |
|-------------------------|----------------------|
| Goal — wireframe overlay, energy wired, rest stubbed | Tasks 3–6 |
| Reference vs ours — kept/dropped/added fields | Task 4 (identity rows match the trim) + Task 5 (skill list) |
| Layout — centered overlay, scrim, panel sizing | Task 3 (skeleton) + Task 4 (filled in) |
| Scene structure — CharacterSheet root + SkillRow | Task 2 (SkillRow) + Tasks 3–5 (CharacterSheet) |
| Data wiring — energy live, rest stubbed | Task 6 (energy) + Tasks 4–5 (stubs) |
| Open / close behavior — 3 open, 3 close | Tasks 7–9 |
| Hotkey C — input action + handler | Task 8 |
| UI asset substitution — external .tres, SkillRow.tscn, generic progress styles | Task 1 (.tres files) + Task 2 (SkillRow.tscn structure) + scenes throughout reference ExtResource only |
| Edge cases — sheet open + energy change | Task 6 test covers this |
| Testing — open/close + energy wiring + stub render | Tasks 3, 4, 5, 6, 7, 8, 9 — every task is test-first |
| Files touched | All listed; matches spec's "Files touched" section |

**Placeholder scan:** none of "TBD / TODO / fill in / similar to" appear. Every step has exact code or exact commands.

**Type consistency check:** `configure(_id, glyph_text, name_text, level, percent)` signature in Task 2 matches the call in Task 5 (`row.configure(skill["id"], skill["glyph"], skill["name"], 0, 0.0)`). Stub constants `STUB_LEVEL`, `STUB_EXP`, `STUB_EXP_MAX`, `STUB_GOLD`, `STUB_NICKNAME`, `STUB_TITLE` introduced in Task 4 are used consistently in `_render_stubs()`. Node paths match between the .tscn (Task 4) and the @onready references / test selectors (Tasks 4, 5, 6, 7).

**One nuance to flag:** the manual smoke test in Task 9 Step 6 is the only place a real game window opens. If you're running this in a strict headless agent context, skip Step 6 and rely on the test from Step 1 plus visual review later.

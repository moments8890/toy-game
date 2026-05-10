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

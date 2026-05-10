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

extends Node

# Global log bus. Two channels:
#   system — player-facing events (rain, crop ready, harvest, ore drop)
#   debug  — developer-facing messages (state transitions, startup, errors)
# Anything that calls Log.system()/Log.debug() also gets printed to the
# editor console so existing print-based debugging still works.
#
# Typed wrappers (weather/crop/ore on system; warn/error on debug) wrap the
# message in BBCode color tags. RichTextLabel renders the color in the HUD's
# LogPanel; the editor console ignores BBCode and just prints the text.

signal system_added(line: String)
signal debug_added(line: String)

# Color palette per event class. Hex strings keep BBCode tags compact.
const C_WEATHER := "79b8ff"  # sky blue
const C_CROP    := "7ed957"  # leaf green
const C_ORE     := "c08a5a"  # warm brown
const C_WARN    := "ffd33d"  # warning yellow
const C_ERROR   := "ff6b6b"  # alert red


func system(msg: String) -> void:
	print("[SYS] ", msg)
	system_added.emit(msg)


func debug(msg: String) -> void:
	print("[DBG] ", msg)
	debug_added.emit(msg)


# Typed system wrappers — color-coded by event class.
func weather(msg: String) -> void:
	system("[color=#%s]%s[/color]" % [C_WEATHER, msg])


func crop(msg: String) -> void:
	system("[color=#%s]%s[/color]" % [C_CROP, msg])


func ore(msg: String) -> void:
	system("[color=#%s]%s[/color]" % [C_ORE, msg])


# Typed debug wrappers — color-coded by severity.
func warn(msg: String) -> void:
	debug("[color=#%s]%s[/color]" % [C_WARN, msg])


func error(msg: String) -> void:
	debug("[color=#%s]%s[/color]" % [C_ERROR, msg])

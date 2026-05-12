class_name ItemDef extends Resource

# Per-item metadata: the canonical record of what an item is.
# Lives as `.tres` files in `assets/items/` so designers can author/tune
# items without code changes. `ItemRegistry` autoload scans the directory
# at startup and exposes `get(id)` lookups.
#
# Drops carry an ItemDef reference, not just a string id. HUD, inventory
# UI, shops, and crafting all read from the same fields.

@export var id: String                       # "rock", "iron_ore", "copper_ore", "crop", ...
@export var display_name: String             # "Rock", "Iron Ore", "Copper Ore", "Crop"
@export var sprite: Texture2D                # 16x16 drop sprite
@export var category: String = "misc"        # "ore", "crop", "wood", ...
@export var stack_size: int = 999            # max stack in inventory
@export var sell_price: int = 0              # economics — see ECONOMICS_DESIGN.md
@export var food_energy: int = 0             # eating restores this much energy (0 = inedible)
@export_multiline var description: String = ""  # InfoBtn / tooltip text

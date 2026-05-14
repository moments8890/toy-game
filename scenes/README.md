# scenes/

Scene-file layout for the project. The folder structure mirrors the
runtime scene tree — what you see in `Manor.tscn` (Content / Actors /
Systems / ScreenFX) determines where each `.tscn` lives on disk.

## Layout (current)

```
scenes/
├── README.md                   this file
├── Game.tscn                   run/main_scene — persistent root
│
├── maps/                       one folder per world
│   └── manor/
│       ├── Manor.tscn          world scene (WorldRoot.gd)
│       └── ManorProps.tscn     map-specific entity content
│
├── actors/                     things that move, get clicked, or hold state
│   ├── Player.tscn             persistent (lives in Game.tscn, not the world)
│   ├── Drop.tscn               item pickup entity
│   ├── Forge.tscn              crafting station
│   └── props/                  hand-placed world props instanced into maps
│       ├── WorldObject.tscn    base prop (y-sort, sprite, area + static body)
│       ├── Tree.tscn           inherits WorldObject, choppable
│       ├── FruitTree.tscn      inherits WorldObject, harvestable
│       ├── House.tscn          inherits WorldObject, enterable
│       └── Decoration.tscn     inherits WorldObject, non-interactive
│
└── ui/                         everything that draws to CanvasLayer
    ├── HUD.tscn                persistent HUD (lives in Game.tscn)
    ├── ForgeUI.tscn            modal crafting panel
    ├── CharacterSheet.tscn     character + skills modal
    ├── SettingsUI.tscn         settings modal
    └── SkillRow.tscn           reusable HUD widget
```

## Layout (as the game grows)

This is the projected shape once the game picks up the systems most
farming/life-sim titles ship — outdoor zones, building interiors, a
town, dungeons, NPCs, livestock, festival events, dialogue, shops,
menus. None of these folders need to exist today; create each one when
its first occupant arrives. Use this as the "where would it go?" guide
so the first instance lands in a place that scales.

```
scenes/
├── README.md
├── Game.tscn
│
├── maps/                       one folder per world / region
│   ├── manor/                  the home farm — current
│   │   ├── Manor.tscn
│   │   ├── ManorProps.tscn
│   │   └── interiors/          per-building interiors on this map
│   │       ├── ManorHouseInterior.tscn
│   │       ├── BarnInterior.tscn
│   │       └── CoopInterior.tscn
│   ├── town/                   shopping / NPC hub
│   │   ├── Town.tscn
│   │   ├── TownProps.tscn
│   │   └── interiors/
│   │       ├── BlacksmithInterior.tscn
│   │       ├── GeneralStoreInterior.tscn
│   │       ├── ClinicInterior.tscn
│   │       └── InnInterior.tscn
│   ├── cave/                   dungeon root + per-floor layouts
│   │   ├── CaveEntrance.tscn
│   │   └── levels/
│   │       ├── CaveLevel.tscn  template scene (procedural floors)
│   │       └── CaveBoss.tscn   floor-N boss arena
│   ├── forest/                 foraging zone
│   │   ├── Forest.tscn
│   │   └── ForestProps.tscn
│   ├── beach/                  fishing / shells zone
│   │   ├── Beach.tscn
│   │   └── BeachProps.tscn
│   ├── mountain/               winter foraging + lookout
│   │   ├── Mountain.tscn
│   │   └── MountainProps.tscn
│   └── festivals/              one-shot seasonal event maps
│       ├── HarvestFestival.tscn
│       ├── SummerFair.tscn
│       └── WinterMarket.tscn
│
├── actors/                     anything with behavior or interaction
│   ├── Player.tscn
│   ├── Drop.tscn
│   ├── Forge.tscn
│   ├── props/                  hand-placed reusable world objects
│   │   ├── WorldObject.tscn    (base; everything below inherits it)
│   │   ├── Tree.tscn, FruitTree.tscn, House.tscn, Decoration.tscn
│   │   ├── OreNode.tscn        hand-placed ore vein clusters
│   │   ├── Sign.tscn           readable signs / lore plates
│   │   ├── Door.tscn           map-transition trigger (calls Game.load_world)
│   │   └── Chest.tscn          interactive storage container
│   ├── npcs/                   dialogue partners, shopkeepers, villagers
│   │   ├── NPC.tscn            base (sprite + interact Area2D + DialogueRunner)
│   │   ├── Blacksmith.tscn
│   │   ├── Merchant.tscn
│   │   ├── Innkeeper.tscn
│   │   └── Doctor.tscn
│   ├── livestock/              pets + farm animals
│   │   ├── Animal.tscn         base (state machine: idle / wander / produce)
│   │   ├── Cow.tscn
│   │   ├── Chicken.tscn
│   │   └── Dog.tscn            follows player; not a livestock product
│   ├── monsters/               cave / dungeon hostiles
│   │   ├── Monster.tscn        base (HP, drop table, aggro behavior)
│   │   ├── Slime.tscn
│   │   ├── Bat.tscn
│   │   └── Boss.tscn           base for cave/level bosses
│   └── stations/               placeable / crafted production stations
│       ├── Furnace.tscn        smelting (uses Recipes)
│       ├── PreservesJar.tscn   crop → preserves
│       ├── Keg.tscn            crop → drink
│       └── MailBox.tscn        mail interaction point
│
└── ui/                         CanvasLayer scenes
    ├── HUD.tscn
    ├── ForgeUI.tscn
    ├── CharacterSheet.tscn
    ├── SettingsUI.tscn
    ├── SkillRow.tscn
    ├── menus/                  full-screen menus outside the game world
    │   ├── TitleScreen.tscn
    │   ├── SaveLoadMenu.tscn
    │   ├── PauseMenu.tscn
    │   └── GameOver.tscn
    ├── dialogue/               NPC conversation surface
    │   ├── DialogueBox.tscn
    │   ├── ChoiceButton.tscn
    │   └── PortraitFrame.tscn
    ├── widgets/                reusable HUD pieces (siblings of SkillRow)
    │   ├── BagSlot.tscn
    │   ├── TooltipPanel.tscn
    │   ├── QuestPin.tscn
    │   └── HeartMeter.tscn
    └── modals/                 full-screen modals spawned from HUD
        ├── ShopUI.tscn         NPC shop interface
        ├── MailUI.tscn         mail / quest journal
        ├── MapUI.tscn          full world map
        ├── CookbookUI.tscn     cooking recipe browser
        └── CalendarUI.tscn     festival / season schedule
```

### Patterns this assumes

- **Every map gets its own folder under `maps/`.** Outdoor zones, indoor
  interiors hanging off them, and one-shot event maps all live here.
  Building interiors go under the *map* they hang off (`maps/town/interiors/`),
  not in a flat `maps/interiors/`, so deletion of a region doesn't strand
  orphan files.
- **Dungeons get a `levels/` subfolder** when the dungeon has more than one
  scene (template + boss, hand-authored floors, procedural mix). One-shot
  dungeons can stay flat in their own folder.
- **`actors/<kind>/` per category.** New kind = new subfolder. The categories
  here are the ones every farming/life-sim ends up needing; if you have
  fewer than three of a kind, leave it as a single file in `actors/` and
  promote to a subfolder when the third arrives.
- **`ui/` splits by *render context*, not by feature.** `widgets/` for
  things composed *into* HUD; `modals/` for things HUD opens fullscreen;
  `menus/` for things outside the game loop (title, pause, gameover);
  `dialogue/` for the conversation overlay because it spans many panels.
- **Scripts mirror the scene path 1:1.** When a scene moves, the script
  moves with it. `scenes/actors/npcs/Blacksmith.tscn` → `scripts/actors/npcs/Blacksmith.gd`.
  Today's `scripts/entities/Tree.gd` should follow this rule once the
  refactor touches the `scripts/` side.

## What goes where

| Kind | Folder | Rule |
|---|---|---|
| World root / boot | top-level | Only `Game.tscn`. Persistent across maps. |
| Per-map world | `maps/<name>/` | One subfolder per map. Lives under `WorldHost` at runtime. |
| Map-specific content | `maps/<name>/` | Props instances unique to one map (e.g. `ManorProps.tscn`). |
| Player / NPCs / interactable entities | `actors/` | Anything that joins the `"player"`, `"forge"`, `"npc"`, or `"drop"` groups. |
| Reusable world props | `actors/props/` | Hand-placeable trees, houses, decorations. Usually inherit from `WorldObject.tscn`. |
| HUD + modals + reusable widgets | `ui/` | Anything that renders on a CanvasLayer. |

**Systems and ScreenFX have no folder** because they're scripts attached
to nodes inside a world scene, not standalone `.tscn` files. Scripts live
in `scripts/`; `Manor.tscn` instantiates them inline.

## Conventions

- **`.tscn` per scene.** A scene = a reusable scene-tree fragment with its
  own root. UI components (`SkillRow`) and entities (`Tree`) qualify. A
  one-shot node configuration that lives inside one scene does not — keep
  those inline.
- **Inheritance for prop families.** New world props should
  `[ext_resource path="res://scenes/actors/props/WorldObject.tscn"]` as a
  base. This gives you the y-sort, area, and static body for free.
- **Per-map subfolder.** When you add a second map, create
  `scenes/maps/cave/` (or whatever) and put both `Cave.tscn` and any
  `CaveProps.tscn` / `CaveDecoration.tscn` under it. Don't pollute the
  shared `actors/` folder with map-specific content.
- **Names are `PascalCase`.** Match the root node's name.
- **Paths in code are absolute (`res://...`).** Don't use `..` relative
  paths inside `.tscn` ext_resources.

## Adding a new map

1. Pick a folder: `scenes/maps/<map_name>/` (e.g. `cave`, `forest`,
   `manor_interior`).
2. Create `<MapName>.tscn` whose root is a `Node2D` with `WorldRoot.gd`
   attached. Mirror Manor's layout:
   ```
   <MapName>
   ├── WorldBounds          (Node + WorldBounds.gd, set cols/rows)
   ├── Content
   │   ├── Background
   │   ├── Tiles            (Ground, Water, TerrainOverlay, TilledOverlay, Decorations)
   │   └── Props            (optional, instance MapNameProps.tscn)
   ├── Systems
   │   ├── TerrainQuery     (paths point into Content/Tiles)
   │   ├── Farm             (only if the map has farming)
   │   ├── Mining           (only if the map has mining)
   │   ├── Weather          (only if outdoor)
   │   └── DropSpawner      (drop_layer_path = ../../Actors/Drops)
   ├── Actors
   │   ├── Drops            (Node2D, group "drop_layer")
   │   ├── PlayerSpawn      (Marker2D — Game.gd teleports Player here on load)
   │   └── Forge            (optional, instance Forge.tscn)
   └── ScreenFX
       └── RainOverlay      (optional, only if Weather is present)
           └── Tint         (ColorRect + RainDriver.gd, weather_path = ../../../Systems/Weather)
   ```
3. Paint terrain on `Content/Tiles/Ground` + `TerrainOverlay`. Use
   `terrain_set 0` and the named terrains: `dirt` (6) for farmable cells,
   `mine` (5) for mineable cells.
4. Set `WorldBounds.cols` / `rows` to match the painted region.
5. Drop a `PlayerSpawn` Marker2D where the player should appear on entry.
6. Trigger a transition from any door / teleporter:
   ```gdscript
   get_node("/root/Game").load_world("res://scenes/maps/cave/Cave.tscn")
   ```
   `Game.gd` tears down the old world, instances the new one, repositions
   Player at `Actors/PlayerSpawn`, and rebinds HUD signals automatically.

## Adding a new actor

- **Persistent actor** (carries across maps, e.g. Player, pets): instance
  it under `Game.tscn` at root. Game.gd manages binding.
- **Per-map actor** (NPCs, shopkeepers, monsters): place under the
  world's `Actors/` bucket directly, or instance a scene from
  `scenes/actors/<name>.tscn`.
- **Reusable interactable prop** (trees, ore nodes, doors): create under
  `scenes/actors/props/`, inheriting from `WorldObject.tscn` when
  possible.

## Adding a UI panel

- **Persistent HUD elements**: edit `scenes/ui/HUD.tscn` directly. HUD is
  a child of Game.tscn, so HUD elements survive map transitions
  automatically. World-scoped wiring (weather subscriptions, world
  bounds) happens via `HUD.bind_world(w)`.
- **Modal panel** (settings, character sheet, modal forge UI): create
  `scenes/ui/<Name>UI.tscn`. Trigger from HUD or a hotkey via
  `HUD._on_action(name)`.

## Anti-patterns to avoid

- **Don't put a world scene at `scenes/<Name>.tscn` root.** Always under
  `scenes/maps/<name>/`. Even a single-map project benefits — the second
  map is now zero-friction.
- **Don't reach into a world from an autoload.** Autoloads are for state
  that crosses maps (Inventory, Stats, WorldClock) or stateless services
  (ToolAction, Log). Scene-tree access from autoloads breaks under
  multi-world or split-screen scenarios.
- **Don't `get_node("/root/Manor/...")`.** Use group lookup
  (`get_first_node_in_group("farm")`) for plural / optional refs,
  `@export NodePath` for mandatory siblings, or the `bind_world(w)`
  pattern when Game.gd already has the world reference.
- **Don't duplicate per-map content into `actors/`.** If a building is
  unique to Manor, it goes in `scenes/maps/manor/`, not `actors/props/`.
  Shared world props live in `actors/props/`; instantiation positions
  live in the map's `<Map>Props.tscn`.

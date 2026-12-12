# Florence Liberation

A 3D first-person game set in Nazi-occupied Florence, 1944 (Godot 4). Single player for now; co-op multiplayer later. You spawn in a partisan safe house on the west side of the Piazza del Duomo.

## Run it

```
godot --path .
```

| Key | Action |
|---|---|
| WASD | move |
| Shift | sprint |
| Space | jump / grab a hold |
| **E** | **interact** (hatches, ladders, crates, people, shops, boards) |
| **LMB / RMB** | fire / aim down sights |
| **R** | reload |
| **1-5**, mouse wheel | knife, Beretta, Carcano, Sten, Molotov |
| **Q** | heal (bread, bandage, tonic...) |
| **V** | first / third person |
| Esc | release the mouse (or close a panel) |

### Combat

- **HUD:** health (green), armour (blue, soaks damage first; buy a helmet and vest at the armeria) and stamina (yellow, for sprinting). The hotbar and ammo are bottom right, the minimap (enemies within 45 m show as red dots), compass and kill feed top right, plus a dynamic crosshair with hitmarkers.
- **Health:** comes back slowly after 6 seconds without being hit. Die and you wake in the safe house, minus 20% of your lire.
- **Weapons:** hitscan with spread (tighter when aiming, wider when moving or jumping) and recoil that settles back. Headshots do 2.5x damage. Molotovs leave a 7-second fire patch.
- **Soldiers:**
  - 18 patrol the streets on a nav grid, and 10 sentries walk rooftop loops, including snipers on Palazzo Vecchio and the Loggia.
  - They spot you by line of sight inside a view cone: instantly up close, after a moment at range.
  - They hear gunshots within 70 m, shout to their friends, chase you to where they last saw you, and shoot with distance-based accuracy.
  - Killed soldiers ragdoll and drop lire and sometimes ammo, then respawn after 35 to 50 s somewhere you can't see.
- **Civilians:** 16 of them walk the streets and run from gunfire. Talk to them with E.
- **Your face:** drop a 256 x 256 face image at `assets/faces/chaz.png` (same layout as `assets/textures/face_*.png`) and Chaz wears it.

### Climbing

You can't climb blank wall. Only things you could actually hold: window sills, lintels and bars, balconies, string-course ledges, drainpipes, pilasters, door frames, cathedral stonework.

- **Jump at a hold** to grab it.
- While hanging: **W/S** up and down, **A/D** shimmy. You can only move where there's a hold under your hands.
- **Space + a direction** hops to the next hold (up to about 3 m).
- **W** pulls you up over a ledge, a sill (that's how you get in through a window) or a roof edge.
- **S + Space** (or **C**) lets go.

### Inside and on top

Every house with a street frontage is hollow from the ground floor to the attic: a switchback staircase between storeys, windows on every floor that you can come in through, and a **ladder and a roof hatch** at the top. Open the hatch (E) and you can come in from the roof, drop down, and walk all the way to the ground floor. Flat roofs have terraces, parapets, rooftop loggias, chimneys; some have coins on them.

### Things to use

Look at something and press **E**: ladders (E again to climb, W/S, Space leaps off), hatches, loot crates, boards, the radio, the map table, people. Shopkeepers open a shop; spend **lire** on arms, tools, food, medicine. Combat is not built yet, so weapons are just things you own for now.

## The safe house

Spawn point: the 8 x 16 m lot at x -104..-96, z 16..32, door facing the piazza (patrols keep 26 m away). Three boards (briefing, how to play, rumours), a map table, a radio, a supply chest (150 lire, bread, a knife) and Marta to talk to. Extend it in `_furnish_home()` in `scripts/florence_map.gd`.

## Textures are generated

The wall, stone, tile, wood, marble, iron and ivy textures in `assets/textures/` come from a script (not committed, 77 MB). Blender's bundled Python has numpy:

```
blender --background --python tools/gen_textures.py -- assets/textures
```

Run it once after cloning (about 8 seconds). The extra street surfaces (flagstone, setts, dark and warm cobbles) come from `tools/gen_street_textures.py`, run the same way. After adding new scripts with `class_name`, run `godot --headless --import --path .` once so Godot learns the names.

## Where things are

| File | What |
|---|---|
| `scripts/city_layout.gd` | the city plan on a 4 m grid: hand-drawn curved streets, squares, the Arno, auto-cut alleys; the single source for what is street, water or building |
| `scripts/river_builder.gd` | the Arno (water shader in `shaders/water.gdshader`), quays, ground, and the bridges: Santa Trinita, Ponte Vecchio with shops and Vasari Corridor, alle Grazie |
| `scripts/florence_map.gd` | the map: Duomo, Signoria, courtyards, lot packing and building generation, street paving, safe house, people, props |
| `scripts/building_factory.gd` | one house from a spec: walls with real openings, interiors on every floor, stairs, ladder + hatch, roofs, handholds |
| `scripts/mesh_builder.gd` | quads/triangles per material + collision triangles |
| `scripts/city_materials.gd` | loads the textures, builds materials |
| `scripts/player.gd` | first-person controller, climbing, ladders, interaction |
| `scripts/game_state.gd` | autoload `Game`: lire, inventory, item and shop catalogue |
| `scripts/hud.gd` | money, prompt, toasts, text and shop panels |
| `scripts/interactable.gd`, `trapdoor.gd`, `ladder.gd`, `person.gd`, `loot.gd`, `coin.gd`, `board.gd` | the things you can use |
| `scripts/main.gd` | lighting, sky, post-processing, player spawn, debug flags |
| `scripts/human_model.gd` | procedural people: jointed body, sculpted textured head, uniforms, IK arms, walk/run/aim animation, ragdoll |
| `scripts/weapons.gd` | weapon stats and 3D models (Kar98k, MP 40, Sten, Carcano, Beretta, knife, Molotov) |
| `scripts/player_combat.gd` | shooting, aiming, reload, hotbar, first-person view model |
| `scripts/soldier.gd`, `nav_grid.gd`, `enemy_director.gd` | soldier AI, street navigation, spawning / respawning |
| `scripts/fx.gd`, `molotov.gd`, `fire_zone.gd`, `ammo_pickup.gd` | tracers, flashes, blood, synthesized sounds, fire, pickups |

Houses come in five styles (casa, palazzo, bottega, torre, chiesa). Bottegas get shopkeepers (armeria, ferramenta, panetteria, farmacia). Add a shop type in `Game.SHOPS`.

## Debug flags (after `--`)

```
godot --path . -- --overview                 # whole-map camera
godot --path . -- --cam=x,y,z,tx,ty,tz       # camera at (x,y,z) looking at (tx,ty,tz)
godot --path . -- --shot=/path/out.png [--shot-wait=90]   # save a screenshot after N frames and quit (combine with --cam / --overview)
godot --path . -- --stats                    # prints fps, draw calls, triangle count after 4 s
godot --path . -- --lineup [--lineup-close --who=N]   # character models up close
godot --path . -- --give --weapon=sten --tp --pos=x,y,z,yaw --pitch=deg   # spawn armed, third person
godot --path . -- --duel [--autofire]        # a soldier 13 m in front of you, already fighting
godot --path . -- --no-enemies               # empty city
godot --path . --write-movie out.png --fixed-fps 10 --quit-after 8 -- --cam=...   # screenshot
```

### Missions, map and tools

- **Rated 18+.** Mature war game: heavy blood spray and spreading blood pools on kills, adult themes (hostages, assassination, a wartime nightclub). Not for children.
- **Story:** you are Chas Boden, call sign GHOSTHOUND, an Allied soldier clearing the Nazis out of Florence, 1944. Historical events stay as they were; Chas does not change the outcome. His face comes from `assets/faces/chaz.png`.
- **Missions** (`scripts/mission_manager.gd`, auto-start; `-- --mission=N` starts at N, 0-based; `--no-missions` skips them): 1 Nightly Infiltration into Florence (night), 2 Liberate the Duomo, 3 Free the Signoria, 4 The Uffizi Job, 5 Blow the Ammo Dumps (bombing), 6 Free the Hostages, 7 A Night at Il Gatto Nero (assassination), 8 The Bells of Santa Croce (ends in a chase), 9 Air Raid on the Ponte Vecchio, Final: The Battle of Florence (with a Generalmajor to kill). The HUD shows the objective, a gold pointer on the compass and minimap, and a light beam at the target.
- **M** opens the full-screen map: the whole plan, named landmarks, shops by colour, enemies you can hear, your objective and the nightclub.
- **F** uses a tool on what you are looking at: crowbar on a crate (better loot, loud), lockpick or crowbar on a locked hatch, or a rope at any wall with a flat roof above it (it hangs a climbable rope; E to climb). Weapons: pick up what soldiers drop with E; the armeria buys weapons back.

## Tests

Headless physics tests. **Always pass `--fixed-fps 60`**; without it physics runs in real time and takes half an hour.

```
godot --headless --fixed-fps 60 --path . -s tests/building_test.gd      # every door + every flight of stairs
LIMIT=80 godot --headless --fixed-fps 60 --path . -s tests/climb_test.gd # a simulated player climbs street -> roof on real holds
LIMIT=40 godot --headless --fixed-fps 60 --path . -s tests/interact_test.gd  # ladders, hatches, loot, shops, coins
godot --headless --fixed-fps 60 --path . -s tests/mission_test.gd      # plays all ten missions end to end
godot --headless --fixed-fps 60 --path . -s tests/gun_test.gd          # weapons, slots, selling, pickups
godot --headless --fixed-fps 60 --path . -s tests/tools_test.gd        # rope, crowbar, lockpick
godot --headless --fixed-fps 60 --path . -s tests/ai_test.gd           # patrols, spotting, combat, ragdoll, respawn, civilians
godot --headless --fixed-fps 60 --path . -s tests/landmark_climb.gd     # Campanile, Duomo, Baptistery, Palazzo Vecchio
godot --headless --fixed-fps 60 --path . -s tests/boundary_test.gd      # street ends, Duomo walls
godot --headless --fixed-fps 60 --path . -s tests/camlist.gd            # prints --cam= strings for sample buildings
godot --headless --path . -s tests/layout_preview.gd -- out.png         # draws the street plan (open ground, water, buildings) to a PNG
```

Note: a `-s` script compiles before autoloads exist, so test scripts reach `Game` with `root.get_node("Game")` and load `loot.gd` / `coin.gd` at runtime.

## Known limits

- The map is 256 x 480 m: Piazza del Duomo and the old city in the north, the Signoria and Uffizi in the middle, the Arno at about z = 214, and the Oltrarno with Palazzo Pitti in the south.
- No multiplayer or levels/rounds yet; enemies roam freely.
- People are built from smooth primitives with textured faces: clearly human, but stylised, not photoreal.
- Soldiers stay at street level or on their own roof; they don't climb or enter houses (yet).
- Roofs of the cathedral landmarks are climbable from the stonework; house roofs only via drainpipes, hops and window routes.
- Textures load from disk at startup (`Image.load_from_file`), so an exported build needs them shipped as raw files.

# Tethershot: menus, level select, settings and save data (2026-11-06)

## Status
Done and run-tested in the editor: main menu, level select (2 rows x 5, 20 planned levels, sliding pages), settings overlay, in-level pause menu, persistent settings and save data. The main scene is now `ui/main_menu.tscn` (it was `levels/level_01.tscn`).
**Not verified:** resolution, borderless and fullscreen. The editor runs the game embedded, and an embedded window can't be resized, moved or made fullscreen. Run the exported game, or turn off "Embed Game on Next Play", and try each option once.

## Flow
Main menu -> Play -> Level select -> level. Esc in a level opens the pause menu; Esc in level select goes back to the main menu. Clearing a level marks it completed and returns to level select (it used to reload the level).

## Files
| What | Files |
|---|---|
| Autoloads | `autoload/game_manager.gd` (scene flow, pause menu owner), `autoload/save_data.gd` (progress), `autoload/game_settings.gd` (resolution, window mode, volume) |
| Theme | `ui/menu_theme.tres` (types: `BigButton`, `LevelButton`, `ArrowButton`, plus Button, OptionButton, HSlider, PanelContainer) |
| Menus | `ui/main_menu.tscn/.gd`, `ui/level_select.tscn/.gd`, `ui/level_button.tscn/.gd`, `ui/settings_menu.tscn/.gd`, `ui/pause_menu.tscn/.gd` |
| Changed | `levels/base_level.gd` (`complete_level()` now calls `GameManager.on_level_completed()`) |

## How it works
- **Settings** are saved to `user://settings.cfg`. Progress is saved to `user://save_data.json`. They are separate files, so wiping progress never resets settings.
- **Settings menu** is one scene, opened with `open(allow_wipe)`. Main menu passes `true` (shows "Wipe All Save Data", press twice within 4 s to confirm). The pause menu passes `false`. Level select has no settings access.
- **Display mode:** Windowed and Borderless use the chosen resolution as the window size. Fullscreen is exclusive fullscreen at the desktop resolution, so the resolution dropdown is disabled then.
- **Volume** drives the Master bus (one setting, SFX only).
- **Level select:** page count is `ceil(TOTAL_LEVELS / 10)` (`GameManager.TOTAL_LEVELS`, now 20). Arrows only show when a page exists in that direction. Changing page slides the whole strip of buttons (0.28 s). Keyboard: PageUp/PageDown, or Left/Right past the edge column. A level button is enabled only if `levels/level_NN.tscn` exists, so only level 1 is playable right now. It reopens on the page of the last level played.
- **Levels** must be named `level_NN.tscn` (two digits) and inherit `base_level.tscn`; the number comes from the file name.
- Scripts reach the new autoloads with `get_node("/root/Name")` because the editor did not pick up the autoloads added through the tool. After restarting the editor you can switch these to plain `GameManager.` / `SaveData.` calls if you prefer.

## Swapping in image assets
Open `ui/menu_theme.tres`. Each button type has `normal`, `hover`, `pressed`, `disabled` and `focus` styles. Replace a style with a StyleBoxTexture (or call `theme_manage set_stylebox_texture`) and every button of that type updates, with no script changes. The completed tick on level buttons is a Label named `CompletedMark` in `level_button.tscn`; swap it for a TextureRect if you want an icon. Panel and slider looks are in the same theme file.

## Next steps
- Check the three display modes and resolutions in an exported build.
- Add `level_02.tscn` and onward as inherited scenes of `base_level.tscn`. They show up in level select on their own.
- Optional: load the next level after a clear instead of returning to level select (`GameManager.on_level_completed()`).

---

# Tethershot: puzzle objects progress (2026-11-02)

## Status
All five features are written and the scripts parse. Nothing has been verified in a running level yet (see "Not yet verified").

## Files
| Feature | Files |
|---|---|
| Arrow shooter | `arrow_shooter.gd`, `arrow_shooter.tscn` (art: `ARROWSHOOTER.png`, 3x3 plus sheet, centre cell unused) |
| Door | `door.gd`, `door.tscn` (art: `DoorClose.png`, `DoorOpen.png`) |
| Logic trigger | `logic_trigger.gd`, `logic_trigger.tscn` |
| Spikes | `levels/spike_layer.gd` (TileMapLayer script) |
| Torch | `torch.gd`, `torch.tscn` (art: `Torch.png`, 2 frames) |
| Shared | `trigger_util.gd` (trigger helpers), `grid_snap.gd` (editor grid snapping) |

## How each works
- **ArrowShooter**: `direction` (UP/RIGHT/DOWN/LEFT) picks the cell of the sheet. `interval` > 0 shoots on a timer; `interval` = 0 shoots once per trigger activation (`start_enabled` ignored; `shoot_on_deactivate` optional). `arrow_speed`, `arrow_gravity_scale`, `initial_delay` adjustable. `start_enabled` true = shooting at start, active triggers switch it off; false = the reverse. Normal arrows only.
- **Door**: closed = 1x3 tiles, solid. Open = 2x3 tiles, no collision, arrows stuck in it are released and fall. `start_open` false: triggers open it; true: triggers close it. `open_side` LEFT/RIGHT. Signals: `opened`, `closed`, `state_changed`.
- **LogicTrigger**: invisible gate, itself a trigger (can be nested). Modes `GateMode` AND / OR / XOR, plus `invert` for NAND/NOR/XNOR. Draws an editor-only marker with lines to what it watches.
- **SpikeLayer**: paint SpikesUp (tileset source 5 of `world_tileset.tres`) on a TileMapLayer with this script. Player overlap calls `die()`. `hit_inset` shrinks the deadly area.
- **Torch**: 1x2 tiles, placed as an object, flickers between 2 frames. Cuts any rope crossing `cut_rect` via `rope.snap()`.
- All objects snap to the grid in the editor (`snap_to_grid`, `grid_size` = 32). The logic trigger does not snap.
- Triggers on shooters and doors must ALL be active (AND). Use a LogicTrigger in front for OR/XOR/NOT.

## Fixes this session
- `logic_trigger.gd`: enum `Mode` renamed to `GateMode` (it clashed). The script now loads and the level runs with no script errors. Note: patching it in place still reports "reload failed (code 43)" from the MCP tool, even though a fresh load is clean. Restarting the editor should clear that.
- Door art: `DoorClose.png` is a 48x72 canvas meant to display at 64x96. `door.gd` scales the art by height (96 / 72 = 1.333) and `door.tscn` has the same scale, so it should draw at 64x96 with the 16 px slab centred. Not yet confirmed on screen.
- Deleted the leftover `tmp_wire.gd` helper.

## Not yet verified
The running-game check failed: the game window was in the background, so the eval tool couldn't run. Still to check by eye in a level:
1. Door draws at 64x96 closed and 2x3 tiles open, and aligns with the grid.
2. Shooter faces the right way for all 4 directions and arrows stick/fall off doors correctly.
3. Spike touch restarts the level. Paint with source 5, atlas (0,0).
4. Torch cuts a rope on contact.
5. Wiring triggers: array exports of nodes can't be set through the MCP tool. Assign them in the Inspector (or in code).

## Next steps
- Place one of each object in `levels/level_01.tscn` (test objects were removed to keep the level clean), wire a lever and plate through a LogicTrigger to a door and a shooter, then playtest.
- Confirm the spikes atlas (source 5 is 192x192) uses the tile coordinates you want.

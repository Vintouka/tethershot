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

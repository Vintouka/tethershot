# Tethershot

A 2D puzzle-platformer about two arrows. One **cuts** ropes. The other **ties** things together. Use them to get past traps, move heavy objects, unlock the exit and reach the end of 16 levels.

https://vintouka.itch.io/tethershot?secret=7Cx36M9xwZHUcyNi5NsSzuAhTTE

---

## Quick start

The game is a **web build on itch.io**, so nothing needs to be installed.

1. Open the Tethershot page on itch.io in a desktop browser (Chrome, Edge or Firefox).
2. Click **Run game** and wait for the loading bar to finish.
3. Click inside the game once so it receives keyboard input.
4. Choose **Play** in the main menu, then pick **Level 1**.
5. Use the itch.io fullscreen button (bottom right of the game frame) for a bigger view.

A keyboard and mouse are required. Progress is saved automatically in your browser.

---

## Controls

| Action | Input |
| --- | --- |
| Move left / right | **A** / **D** or **Left** / **Right** arrow |
| Jump | **W** or **Up** arrow |
| Drop through a one-way platform | Hold **S** or **Down** arrow while standing on it |
| Aim | Move the **mouse** |
| Draw the bow | Hold the **left mouse button** |
| Shoot | **Release** the left mouse button |
| Switch arrow type (cutting / rope) | **Q**, or click the arrow icon in the HUD |
| Interact (flip a lever, use the exit) | **E** |
| Pause | **Esc**, or click the menu button in the HUD |

In menus, **W/A/S/D** move the selection just like the arrow keys.

---

## How to play

**Goal.** Every level has one **exit**. Walk into it and press **E** to finish the level. Many exits start **locked** until you solve the puzzle, for example by shooting a target or flipping a lever. An `[E] Interact` prompt appears above your head whenever pressing **E** will do something. Levels unlock one at a time: finish a level to open the next.

**Shooting.** Hold the left mouse button to draw the bow and release to shoot. A dotted line previews the arrow's path, including the drop from gravity. The farther the mouse is from your character, the faster the arrow flies, up to full speed at about 500 pixels away. Arrows stick into what they hit and move with it.

**Two arrow types.** Press **Q** to switch. The HUD icon shows which one you have.

- **Cutting arrow:** cuts any rope it flies through, hits targets and levers, and sets off explosive barrels. It also kills you if it hits you, including arrows fired by arrow shooters.
- **Rope arrow:**
  - The **first** rope arrow ties you to where it lands. The rope is fixed at the length it travelled. While hanging from a taut rope, press left or right to swing.
  - The **second** rope arrow frees you and ties its landing spot to the first arrow's. If either arrow sticks into a crate or platform, that object is tied to the other point and gets pulled or held by the rope.
  - Shooting the second arrow before the first one lands ties the two arrows together without tying you.

**Ropes.** A rope limits how far apart the things it connects can get. Ropes are cut by cutting arrows, torches and explosions. A cut rope is gone for good, so shoot a new one.

**Things in the levels**

- **Levers:** flip by standing next to one and pressing **E**, or by shooting it. An arrow pushes a lever the way it was flying.
- **Arrow targets:** switch on when shot. Some switch themselves off again after a short time.
- **Pressure plates:** stay pressed while a crate rests on them.
- **Doors:** open and close when the levers, plates or targets wired to them change.
- **Gems:** glowing lights that show whether the switch they are wired to is on.
- **Wooden and stone blocks:** push them by walking into them. Wood is light and can be blown up. Stone is heavy and survives explosions.
- **Moving platforms:** run along a fixed track.
- **Hazards:** arrow shooters, explosive barrels (they chain-react and destroy wood and ropes), spike strips, and being crushed between something heavy and something solid. Torches do not hurt you, but they burn any rope that touches them.

**If you die.** A **You Died** menu lets you retry instantly, return to level select or go to the main menu. You can also restart from the pause menu (**Esc**) at any time.

**Tips**

- Check the trajectory line before every important shot.
- If a gem next to a door is dark, something it depends on is not switched on yet.
- The first levels teach one mechanic at a time, so experiment. A mistake only costs a retry.

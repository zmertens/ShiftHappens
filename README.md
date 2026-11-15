# Shift Happens

A submission project for GitHub GameOff 2026 gamejam. https://itch.io/jam/game-off-2026

# Game

A 2D incremental points game: follow a friendly mouse through yellow maze tiles,
collect cheese checkpoints and off-path bonus books, and avoid snakes (also known
as **sneks**). An animated fire swarm follows the player and intensifies as their
current points approach the run's target.

Snakes spawn at one per 250 tiles (scaled by difficulty, with a minimum of one
when space permits) and move once every three hazard movement ticks.

Gain points and movement speed while exploring. **Shift** teleports back to your
latest cheese checkpoint, using the shift shader animation without rebuilding
the world.

The default auto-run mode follows one route through every configured board.
Space or gamepad A provides a visual jump, while Shift returns to the latest
checkpoint. Manual pointer and touch movement remain available when both
`auto_run` and `platform_movement` are disabled.

The game opens at the menu. Choose **Start** to play; after collecting cheese,
the menu offers **Continue** for the current in-memory game.

## Requirements

- Windows x64, Git, and CMake 3.24 or newer (3.x).
- Visual Studio 2022 or Build Tools with the **Desktop development with C++**
  workload and a Windows SDK.
- For VS Code, the Microsoft C/C++ extension for the launch configuration.

The first configure downloads the LÖVE and Megasource repositories. Their
revisions are pinned in `CMakeLists.txt`: LÖVE identifies itself as 12.0, but
these are development snapshots, not a 12.0 release. They may differ from
another 12.0 executable. The first build can take a while and needs disk space.

## Build and Run

From the repository root in PowerShell:

```powershell
cmake --preset windows-x64
cmake --build --preset love-debug
$env:PATH = "$PWD\extlibs;$env:PATH"
.\build\love\Debug\love.exe .\shifthappens
```

In VS Code, run the **Run Shift Happens** task or press F5 with **Shift Happens
(DEBUG)** selected. Both configure and build LÖVE first. The launch configuration
uses the native C++ debugger; it does not provide Lua breakpoints.

The game uses LuaJIT FFI to load `extlibs\maze.dll`, so the run configurations
add `extlibs` to `PATH`. Keep the DLL compatible with the x64 build.

Run the game regression tests with the same runtime:

```powershell
$env:PATH = "$PWD\extlibs;$env:PATH"
.\build\love\Debug\love.exe --console .\shifthappens --test
```

The test run exits with code 0 when all assertions pass, or 1 on failure.

## Windows distribution

Run the **Package Shift Happens (Windows)** VS Code task, or:

```powershell
cmake --preset windows-x64
cmake --build --preset dist-windows
```

The package task builds the Release runtime first and writes
`dist\ShiftHappens-win64`. Distribute the whole folder and launch
`ShiftHappens.cmd`; it runs `love.exe` with `ShiftHappens.love`, even when
started from another working directory. The folder includes the game archive,
LÖVE runtime DLLs, MSVC runtime DLLs, and `maze.dll`. The archive contains the
contents of `shifthappens` at its root.

`shifthappens\conf.lua` sets the LÖVE 12.0 compatibility version, save identity,
and window title. It otherwise retains LÖVE's default window settings. The
archive is not fused into the executable and is not portable by itself because
the game requires the Windows Maze DLL.

The build disables FreeType's optional bzip2, Brotli, PNG, and HarfBuzz integrations to
avoid linking libraries from unrelated local toolchains. LÖVE's own bundled
HarfBuzz text-shaping library remains enabled.

## Input Events

Touch Event - Short press = 1 second <br />
Touch Event - Long press = 3 seconds <br />

| Action | Keyboard | Gamepad | Mouse | Touchscreen |
| --- | --- | --- | --- | --- |
| Move | Automatic (`auto_run`) | Automatic (`auto_run`) | Auto-run: N/A | Auto-run: N/A |
| Select | Enter | A | Left-click menu option | Short press |
| Return to cheese checkpoint | Shift L/R | X/Y | Scroll wheel | Horizontal swipe (3-finger) |
| Jump | Space | A | Prototype: N/A | Prototype: N/A |
| Rotate level view | Q / E | LB / RB | N/A | N/A |
| Book ability (random from collected books) | B | B | Middle-click once | Long press (and release to activate) |
| Pause | Ctrl / Esc | Start | N/A | Swipe upwards from bottom (3-finger) |

### Levels, Games and Incremental Difficulty

All configured boards remain available in a game; following the yellow path is
optional. Both the player and mouse illuminate yellow tiles, but only the
player's first visit earns path points. The mouse follows its board's yellow path
at 110% of the player's running speed, including speed powers.
It stops at the endpoint rather than forcing a gap or moving the player.
Touching it earns points and replaces it four path tiles ahead, clamped to the
endpoint.

Each board has cheese one path step from its top-left start and then every ten
path tiles. Cheese saves the player's position and current points. Manual Shift
preserves current points and collected items; before any cheese is collected,
it returns to the game's top-left start. Books spawn off-path when a board has
an available off-path cell and grant bonus points and book abilities.

Games start with 25 points. Earn a randomly selected 100-150 **net new points**
to win the first game, without needing to collect every book or visit every board.
The win is saved before the shift effect automatically generates a fresh game,
with a fresh point vector, 25 starting points, and no visit to the menu.
Subsequent point-target ranges grow by 25%, with the next target at least 25%
above the previous target (up to the DLL's signed-integer limit). Player and mouse
movement speed also increase with the player's current points. JSON board
dimensions stay unchanged; the single-board fallback grows along its difficulty
ladder.

Fire trails behind the player as a visual indicator rather than a board hazard.
Its particle density and brightness rise with current points and cap when the
current run target is reached; fire never subtracts points.

At zero or fewer points, gameplay freezes on a scoreboard showing the highest
score, games won, and levels played. Non-Escape input starts a shift animation
back to the last cheese in the **same world**, restoring its saved points and
target progress without awarding them again. Without a checkpoint, recovery
returns to the top-left with 25 points and zero target progress. Escape opens the
menu. Checkpoints do not survive closing the application.

With `auto_run` enabled, the player is tethered to a global route built from
each board's yellow mouse path plus valid bridge cells between boards. One guide
mouse runs ahead on the same route, continues across board boundaries, and loops
from the final configured board back toward the first without stopping or
regenerating the world. Route tethering prevents the player from falling
off-screen. Shift recovery uses the existing transition and returns to the
nearest route position for the saved cheese checkpoint.

Setting `auto_run` to `false` while leaving `platform_movement` enabled uses
connected solid yellow mouse paths across the configured boards. Only the first
mouse starts immediately; at its endpoint it stops and spawns the next mouse on
the adjacent tile of the next board. Each following mouse traces a path from that
entry to its board's exit, with edge connectors for boards of different heights.
Completed mice remain at their endpoints and touching them does not restart them
or award mouse-contact points in this mode. Gravity and momentum are active,
and A/D plus Space control screen-relative movement and jumping. Q/E or the
gamepad shoulder buttons rotate the world in quarter turns: gravity remains
screen-down, movement remains screen-horizontal, and jumping pushes against the
new gravity direction.
Setting both options to `false` restores four-direction arcade movement, visual
hops, pointer navigation, and the rotatable view.

### Generating a Level from a maze

```lua
local res = maze("-r 8 -c 8 --seed=19937 --distances -o result.txt")
```

This could be a `result.txt`:

```txt
+---+---+---+---+---+---+---+---+
| 0   1   2   3   4   5   6   7 |
+   +   +---+   +   +   +---+   +
| 1 | 2 | 5   4 | 5 | 6 | 9   8 |
+   +   +---+   +   +---+---+   +
| 2 | 3 | 6   5 | 6 | B   A   9 |
+   +   +   +---+---+   +   +   +
| 3 | 4 | 7 | E   D   C | B | A |
+   +   +---+---+---+   +   +   +
| 4 | 5 | G   F   E   D | C | B |
+   +---+   +   +---+   +   +   +
| 5 | I   H | G | F   E | D | C |
+---+   +---+---+---+---+---+   +
| K   J | I   H   G   F   E   D |
+---+---+---+---+---+   +---+   +
| L   K   J   I   H   G | F   E |
+---+---+---+---+---+---+---+---+
```

Using the `--mask` parameter allows for blocking-out regions or boundaries and thus more level design control.

```
XXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXX
X..........XXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXX
X................XXXXXXXXXXXXXXXXX..XXXXXXXXXXXXXXXXXXXXXXXXXXX
X......................XXX..........XXXXXXXXXXXXXXXXXXXXXXXXXXX
X............................XXX....XXXXXXXXXXXXXXX..........XX
X.........XXXXXXXXX.......XXXXXXX..........XXXX.......XXXX...XX
X.............XXX............XXXX..........XXXX...XXXXXXXXXXXXX
X......XXXXXXXXXXXXXXXXXXXXXXXXXXXXXXX..............XXXXXXXXXXX
X............XXXXXXXXXXXXXXXXXXXXXXXXXXXXX..................XXX
X.....XXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXX...XX............X
X.........XXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXX....XXX..........X
X.....XXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXX.....X
X................XXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXX.....X
X.....XXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXX......X
XXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXX
```

The mask conventions are *X* is an unlinked cell (one that has no neighbors), and *.* represents a linkable and traversable cell for the player. Note that the text has to be rectangular in area.

### Graphics and Effects

The decorative background is not traversable. It is generated once per application and cached as a
texture. It stays unchanged through new games, checkpoint shifts, and loss recovery,
including window resizing. Two faint depth layers follow player movement with
smoothed parallax; it settles when standing still and freezes while paused. The foreground
board is slightly translucent so the pattern remains visible beneath it and
in the margins. Background geometry has no effect on movement or scoring.
Tune the artwork in `shifthappens\background.lua` and depth offsets in
`shifthappens\Shaders\background.fs.glsl`.

### Point System

| Event | Points |
| --- | --- |
| Path step (first visit to scoring-path cell *n*) | +n |
| Book collected | +50 |
| Cheese collected | +25 |
| Mouse found | +10 |
| Fire | -5 |
| Snake bite | -10 |
| Snake constricts | -25 |
| Win (net-point target reached) | +500 |
| Shift to checkpoint | 0 |
| Loss | Show scoreboard; restore checkpoint points after input |

### Scoreboards and statistics

The configured `scores.json` is written through LÖVE's save filesystem, not into
the source directory. Losses, wins, and closing an unfinished game record the
score, peak score, seed, point vector, target progress, and levels played.
Wins use the `"win"` outcome. High scores compare peak scores, so losing all
points does not erase the player's best performance.

History keeps the newest 50 records plus the best record. Lifetime games won and
levels played are stored separately and survive trimming. A level counts once
per game when visited; retrying the same checkpoint does not count it twice.
Older version-1 files are upgraded in memory without deleting their existing
records; totals can only be reconstructed from records still present in an old
file. Corrupt/unreadable files are not overwritten, and persistence errors appear
in the status bar.

### Gameplay module boundaries

- `game.lua`: coordinates input, physics, world rendering, and transition effects.
- `guide.lua`: yellow paths, guide traversal, illumination, checkpoint placement,
  and off-path book placement.
- `run.lua`: point targets, point vectors, score-scaled movement, and checkpoint
  snapshots/recovery.
- `game_ui.lua`: menu, status bar, and loss scoreboard presentation/selection.
- `scoring.lua`: score history, highest score, and lifetime statistics.

---

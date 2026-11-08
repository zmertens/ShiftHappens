# Shift Happens

A submission project for GitHub GameOff 2026 gamejam. https://itch.io/jam/game-off-2026

# Game

A simple 2D roguelike game where the player shifts through challenges by collecting books and avoiding hazards and maintaining distance from snakes (also known as **snaeks**).

During gameplay, the player moves strategically through levels from top-left to bottom-right where there is a guaranteed book spot. On the way, the player will uncover paths that reward points, and finding a cheese that can unlock special powers and trigger audio and graphical effects.

The player moves using keyboard/gamepad/mouse/touch controls as shown in the [Input Events table](#input-events).

Other game entites are a randomly spawned piece of cheese and a mouse. It is a friendly mouse that doesn't want to find the snake either.

## Requirements

- Windows x64, Git, and CMake 3.24 or newer (3.x).
- Visual Studio 2022 or Build Tools with the **Desktop development with C++**
  workload and a Windows SDK.
- For VS Code, the Microsoft C/C++ extension for the launch configuration.

The first configure downloads the LÖVE and Megasource repositories. Their
revisions are pinned in `CMakeLists.txt`: LÖVE identifies itself as 12.0, but
these are development snapshots, not a 12.0 release. They may differ from
another 12.0 executable. The first build can take a while and needs disk space.

## Build and run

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

---

### Input Events

Short press = 1 second <br />
Long press = 3 seconds <br />

| Action | Keyboard | Gamepad | Mouse | Touchscreen |
| --- | --- | --- | --- | --- |
| Move | Arrow keys | D-pad, analog stick | Left-click and drag | Swipe (1-finger) | 
| Select | Enter | A | N/A | Short press |
| Shift Difficulty | Shift L/R | X/Y | Scroll wheel | Swipe (3-finger) |
| Jump (visual hop) | Space | A | Right-click once | Double-tap |
| Special ability | B | B | Middle-click once | Long press (and release to activate) |
| Pause | Ctrl / Esc | Start | N/A | Swipe upwards from bottom (3-finger) |

## Levels and the Game Enviornment

Levels are formed using the included  *maze* library.
To trigger a maze generation, call the *maze* function:
```lua
local res = maze("-r 8 -c 8 --seed=19937 --distances -o b64")
```
  * `-c` or `--columns` are the number of columns in the 2D orthographic maze.
  * `-d` or `--distances` is the optional setting to compute a shortest-path from `[a:b]`, which is from cell "a" to "b", inclusive.
  * `-l` or `--levels` are the number of levels or stacks of a 2D orthographic maze, laid out left-to-right in plain text.
  * `-m` or `--mask` is the mask source string or file for maze generation.
  * `-o` or `--output` is the optional setting to format maze return values (base64, Wavefront object, plain ASCII text, and/or image files).
  * `-r` or `--rows` are the number of rows in the 2D orthographic maze.
  * `-s` or `--seed` is the maze library's random number generator seed setting.

### Entity sprites

`init.json` selects `snake_spritesheet`, `mouse_spritesheet`, and
`cheese_spritesheet`, and `fire_spritesheet`. Sheets are loaded once per game and reused across level
shifts. Missing settings retain the colored entity markers; invalid configured
images fail at load time.

* Snake: 320x160, 32x32 frames; the ten frames in row 1 loop at 8 frames/second.
* Mouse: 96x128, 32x32 frames; three frames per directional row loop at
  8 frames/second. Rows are down, left, right, up; movement selects the row.
* Cheese: 128x128, 16x16 tiles; fixed tile at row 7, column 2 (1-based).
* Fire: 512x512, three rows and three columns; nine frames animate in row
  order at 12 frames/second in a looping particle system. Atlas regions use
  one third of the sheet per axis (512 is not evenly divisible by three).

Sprites are centered and scaled to fit cells, using nearest-neighbor filtering.
Animations freeze while paused. Snakes leave no green trail and cause damage
only on their currently occupied tile, including when moving onto the player.
Fire trails retain
their persistent orange markers and existing contact damage, with flames at
55% size and 45% opacity. Flames do not expire while their trail remains
hazardous. One shared particle system renders visible active/trailing fire
cells, avoiding a particle system per trail cell.

### Player aura

The green 960x1152 sheet in `particle_textures` supplies thirty 192x192 frames
(five columns, six rows). Aura particles animate left-to-right, top-to-bottom
at 24 frames/second. A faint aura surrounds the player even at zero books;
brightness and emission rate increase with lifetime books collected, reaching
their visual cap at ten books. This is cosmetic, not a shield or gameplay power.

The aura follows movement, camera scrolling, and jumping, renders behind the
player, and freezes while paused. Its cached particle system persists across
level changes. Existing bursts use individual sheet frames, while legacy
single-image particle textures remain supported. Fire uses its separate
`fire_spritesheet`, not the green aura texture.

### Background

A decorative maze background is generated once per game and cached as a
512x512 texture. It stays unchanged through level shifts, and loss recovery,
including window resizing. Two faint depth layers follow player movement with
smoothed parallax; it settles when standing still and freezes while paused. The foreground
board is slightly translucent so the pattern remains visible beneath it and
in the margins. Background geometry has no effect on movement or scoring.
Tune the artwork in `shifthappens\background.lua` and depth offsets in
`shifthappens\Shaders\background.fs.glsl`.

### Generating a new level

The number of cells in a level is a factor that determines how difficult it is for the player.
Each cell contains a probability of spawning an obstacle like fire or snakes, and so with a larger population of cells there may be more of these obstacles.

`init.json` selects `maze_file`, read through `love.filesystem` so the same
relative source works from a directory or a packaged `.love` archive. The file
contains one JSON object or an ordered array of objects. Each object becomes
one board on a **top-aligned horizontal scrolling field**, with readable
32-pixel tiles and a camera following the player. Players freely cross touching
boundaries; empty space below shorter boards blocks movement. Clicking/dragging
steers toward a cell in the visible field (not a pathfinder around gaps).

Supported settings:

* `rows`, `columns`: required integers from **2 to 100**.
* `seed`: required integer from 0 to 2147483647.
* `algo`: required `dfs`, `prims`, `sidewinder`, or `binary_tree`.
* `levels`: omitted or **1**. Use multiple JSON objects for multiple boards.
* `distances`: omitted or **true**; all cells always receive distances.
* `output`: omitted or **`b64`**.

Unsupported settings and values fail with an explanatory error rather than
silently generating defaults, dropping boards, or truncating dimensions.

### Difficulty and completing a game

See [Input Events table](#input-events) for player controls to change difficulty settings in game.

Collect **all boards' books** to trigger one automatic shift up in difficulty and start a new game. Book and path progress reset on regeneration, while score, lifetime books, powers, and the decorative background persist.

The six difficulties keep JSON dimensions unchanged. Starting at **Steady (3)**,
they scale fire/snake spawn counts by `difficulty / 3`, requesting at least one of
each per board (limited by unreserved spawn space), and set their movement interval to `1.8 - 0.2 * difficulty`
seconds: Tutorial Hell 1.6s, Warm Up 1.4s, Steady 1.2s, Tricky 1.0s,
Hairy 0.8s, Snaek Pit 0.6s. At difficulty six, collecting all books
regenerates a fresh group at six; manual upward shifts are capped. Loss
recovery resets the run's score/negative shifts and returns the whole group to
Tutorial Hell, clearing active powers. Without `maze_file`, the original
single-board 6x6 through 20x20 size ladder remains available.

Graded paths are passed to the *maze* function with the `--distances=[a:b]` parameter representing a path between "a" and "b". In order to represent game entities and obstacles, a mask source is created such as the following:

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

Mask conventions: *X* is an unlinked cell (has no neighbors), *.* represents a linkable and traversable cell, and the lines of text in the mask source are rectangular in area.

## Game Logic and Scoring

The player maintains a scoring system of points. Points are awarded and taken
away during progression, such as sharing a tile with a snake or walking through
fire's orange trail. Tiles previously occupied by snakes are safe; snakes leave
no damaging or visual trail.

Graders will place "corrections" into the mask source before finally converting it into 'X' and '.' values. These indicators can be read by other graders and changed. The idea being each grader tries
to predict a final score.
Example, a `FanGrader` may mark a 'S' to denote where a snake spawn starts, and a '$' to denote the end of that respective path.

### Point System

| Entity | Point(+/-) |
| --- | --- |
| Book Collected | +50 |
| Cheese Collected | +25 |
| Fire | -5 |
| Loss | Shift down, zero pts |
| Mouse Found | +10 |
| Shift Up | 0 (free) |
| Snake Constricts (current-tile contact) | -25 |
| Win | +500 |

Shifting up is free, with no minimum score required. It regenerates all boards
at the next of the six difficulties described above, capped at difficulty six.
The +500 win bonus is awarded once when the final book in the group is
collected; automatic upward progression is also free.
Shifting down still counts as negative progression, with no direct point penalty.
Too many negative shifts cause a loss; recovery returns the player to Tutorial
Hell with zero points and resets the negative-shift count.

### Grading and Point Balances

Levels are graded based off of (total positive shifts * (total positive shifts + 1)) / (2 * total negative shifts) + "collected book(s)" ^^ (player's remaining points)

---

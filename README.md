# Shift Happens

A submission project for GitHub GameOff 2026 gamejam. https://itch.io/jam/game-off-2026

# Game

A simple 2D inremental points game where the player shifts through challenges by collecting books and avoiding hazards and maintaining distance from snakes (also known as **snaeks**).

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

---

### Input Events

Short press = 1 second <br />
Long press = 3 seconds <br />

| Action | Keyboard | Gamepad | Mouse | Touchscreen |
| --- | --- | --- | --- | --- |
| Move | Arrow keys | D-pad, analog stick | Left-click and drag | Swipe (1-finger) | 
| Select | Enter | A | N/A | Short press |
| Shift Difficulty | Shift L/R | X/Y | Scroll wheel | Swipe (3-finger) |
| Lunar hop (angled thrust against gravity) | Space | A | Right-click once | Double-tap |
| Rotate level (gravity rotates with it) | Q / E | L/R shoulder | N/A | N/A |
| Book ability (random from collected books) | B | B | Middle-click once | Long press (and release to activate) |
| Pause | Ctrl / Esc | Start | N/A | Swipe upwards from bottom (3-finger) |

### Book Abilities and Juice

`init.json` maps tome atlas indices (row-major, 0-based) to abilities in `book_abilities` (`shield`, `speed`, `surge`). Each board's goal book is a random mapped tome; collecting it adds its ability to your inventory. Pressing the ability input draws one collected book at random and grants its power for 15 seconds (60-second cooldown): **shield** blocks hazards, **speed** is +50% movement, **surge** doubles positive points. Returning to Tutorial Hell clears the inventory.

Score changes show floating numbers (larger for bigger gains), a combo multiplier with rising pitch, screen shake on big hits and hazards, and a flash on book pickups and activations.

---

### Games and Incremental Difficulty

Games are scored as win or loss based on the player's final point count. Points are given using a [Point System](#point-system), for example, crossing a level that's 100x100 pixels may award 100 points depending on the grader.
Whether the player reaches the final point count after crossing a level or through other means will generate a new game.

Levels are generated from the imported `maze` library function. The number of cells in a maze is a factor that determines how difficult it is for the player to move through it. Each cell contains a probability of spawning an obstacle like fire or snakes, and so with a larger population of cells there may be more of these obstacles.

`init.json` has a field to configure a `maze_file`, which is read through `love.filesystem` so the same
relative source works from a directory or a packaged `.love` archive. The file
contains one JSON object or an ordered array of objects. Each object becomes
one board on a **top-aligned horizontal scrolling field**, with readable
32-pixel tiles and a camera following the player. Players freely cross levels from left to right, and top to down.

Visible board tiles and visited-path highlights use one reusable streaming
LÖVE `SpriteBatch`; visible goal books use another. Batches grow as needed for
larger windows and retain viewport culling, tile-wall gaps, and transition effects.
Entities, fire particles, and player effects keep their existing rendering path.
No geometry shader or additional graphics API support is required.

Unsupported settings and values fail with an explanatory error rather than
silently generating defaults, dropping boards, or truncating dimensions.

See [Input Events table](#input-events) for player controls to manually shift the difficulty.

---

The wins and losses table chosen by the Fans is finally converted by a designated Referee grader into X's and dot characters like below. This format is type-strict as it is passed to the imported library `maze` function. This is called the "mask source".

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

Unsupported settings and values fail with an explanatory error rather than
silently generating defaults, dropping boards, or truncating dimensions.

### Difficulty and completing a game

See [Input Events table](#input-events) for player controls to change difficulty settings in game.

Collect **all boards' books** to trigger one automatic shift up in difficulty and start a new game. Book and path progress reset on regeneration, while score, lifetime books, book abilities, and the decorative background persist.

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

### Background

A decorative maze background is generated once per game and cached as a
512x512 texture. It stays unchanged through level shifts, and loss recovery,
including window resizing. Two faint depth layers follow player movement with
smoothed parallax; it settles when standing still and freezes while paused. The foreground
board is slightly translucent so the pattern remains visible beneath it and
in the margins. Background geometry has no effect on movement or scoring.
Tune the artwork in `shifthappens\background.lua` and depth offsets in
`shifthappens\Shaders\background.fs.glsl`.

## Scoring, Grading, and Persistence

Scoring lives in `shifthappens\scoring.lua`. It is pure Lua (no LÖVE calls
except the default filesystem), so it can be tested on its own. Scoring
**records** shifts but never changes difficulty: shift up/down stays entirely
under the player's control, and the only automatic shift is still the one
earned by collecting every book.

### Point System

Points are incremental. Every event below is added to the run total as it
happens; the active grader may multiply it (see [Graders](#graders)).

| Event | Points |
| --- | --- |
| Path step (first visit to scoring-path cell *n*) | +n |
| Book collected | +50 |
| Cheese collected | +25 |
| Mouse found | +10 |
| Fire | -5 |
| Snake bite | -10 |
| Snake constricts | -25 |
| Win (all books in the group) | +500 |
| Shift up / shift down | 0 |
| Loss | Run ends; score resets to 0 |

### Levels as a data set

A run starts fresh and ends on a loss (or when the window closes). During a
run, each completed level (all books collected) is closed into the graded data
set as an **integer percentage of par**:

- **par** = path points × grader bonus multiplier + 50 per book + 500 win
- **percent** = round(level points × 100 / par), clamped to 0..100
- each entry also stores the difficulty (1-6) it was earned at

A manual shift regenerates the level, so its partial points stay in the run
total but the level is *not graded* (counted as abandoned). Shifting therefore
never hurts or inflates a grade. A finished run's data set looks like:

```lua
local game_scores = {97, 95, 89, 99, 89, 95, 96, 100, 98, 89}
```

### Statistics and grades

`Scoring.stats(values)` validates an integer sequence and returns `count`,
`sum`, `min`, `max`, `mean`, `median`, `mode`, `mode_count`, `variance`, and
`stddev` (population). Results are deterministic: mode ties pick the smallest
value, and fractional grader points are rounded per event (half away from zero).

`Scoring.grade(values, pass_mark)` turns the data set into:

- a **letter** from the mean: S ≥ 95, A ≥ 85, B ≥ 70, C ≥ 55, D ≥ 40, else F
- **wins/losses**: each level at or above the pass mark (default 70) is a `W`,
  otherwise an `L`, also given as an outcome string such as `"WWLW"`

The sample above is an **A** (mean 94.7, median 95.5, mode 89, sd 4.0, 10 W).

### String format and persistence

`Scoring.format_run(run)` renders one line, shown on the game-over screen:

```
loss | 547 pts | grade A | levels 1 (W) | mean 92.0% sd 0.0 | peak difficulty 3 | shifts +1/-1
```

Runs are saved to the `scores` file named in `init.json` (`scores.json`) in
LÖVE's save directory for the `scores` identity, as deterministic JSON
(`{"version": 1, "runs": [...], "best": {...}}`). The newest 50 runs and the
best score are kept. A run is written once, on loss or on quit. A corrupt or
unknown-version file is reported and left untouched; saving is disabled for
that session instead of overwriting it. Remove `scores` from `init.json` to
disable persistence.

### Graders

Graders (`grader.lua`, switched from the pause menu) weight events:
Classic ×1, Fan ×1.5 bonuses / ×0.75 hazards, Player ×2 bonuses / ×0.5 hazards.
Par uses the same bonus multiplier, so grades stay comparable across graders.

### Level Grade Formula

The transition screen shows a per-level formula grade:

(total positive shifts × (total positive shifts + 1)) / (2 × total negative
shifts) + collected books ^ remaining points. With zero negative shifts the
divisor is 2. Very large results display as `LEGENDARY`.

### Iteration plan

Implemented now: incremental points, per-level percentages, statistics,
letter grades, W/L outcomes, string output, and JSON history.

Next iterations, each small and testable on its own:

1. **History view**: show `Scoring.format_history(history, 5)` in the pause
   menu or About screen.
2. **Difficulty-aware results**: report grades per difficulty (1-6) so players
   see how they score where they choose to play. Advisory only; never shift
   automatically.
3. **Referee mask**: map a run's `W`/`L` outcome string onto the maze mask
   source (`W` → `.`, `L` → `X`) to seed the next background or level shape.
4. **Fans and referees**: let multiple graders score the same data set and
   pick the reported grade (Fans prefer the Player grade unless it loses and
   the Referee grade mostly wins).

---

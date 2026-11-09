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
| Jump (visual hop) | Space | A | Right-click once | Double-tap |
| Special ability | B | B | Middle-click once | Long press (and release to activate) |
| Pause | Ctrl / Esc | Start | N/A | Swipe upwards from bottom (3-finger) |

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

### Background

A decorative maze background is generated once per game and cached as a
512x512 texture. It stays unchanged through level shifts, and loss recovery,
including window resizing. Two faint depth layers follow player movement with
smoothed parallax; it settles when standing still and freezes while paused. The foreground
board is slightly translucent so the pattern remains visible beneath it and
in the margins. Background geometry has no effect on movement or scoring.
Tune the artwork in `shifthappens\background.lua` and depth offsets in
`shifthappens\Shaders\background.fs.glsl`.

## Difficulty Settings and How Levels are Made

A game contains multiple levels (formed by interconnected mazes), each of which is scored discretely to determine difficulty. New levels are created with increasing difficulty to keep things interesting and active.

A grading set of a finished game is similar to the following Lua code:

```lua
local game_scores = {97,95,89,99,89,95,96,100,98,89}
```

Each grader in the pipeline has access to a common `stats` method. The `stats` method yields a mean and mode which helps graders in determining from the data whether the player beat the level and it was a win or the level was just a loss.

```lua
function stats(scores)
  local freq = {}
  local len = table.length(scores)
  local sum = 0
  -- Set score frequency table and sum the scores
  for i, val in ipair(scores):
    if val is in freq:
      freq.assign(val, freq.get(val) + 1)
    else
      freq.insert(val, 1)
    end
    sum = sum + val
  end
  -- Get the most frequent score
  local most_freq = table.get(freq, 0)
  for i, val in ipair(freq):
    if val > most_freq:
      most_freq = val
    end
  end
  return sum / len, most_freq
end
```

The players and referees will check the scoreboard routinely throughout the game for updates. When a level is completed, the scores are computed asynchronously by both sides. The task of calling the `stats` is distributed throughout the player side and referee side since there can be multiples of each. Once a `stats` call has been signaled, the graders that volunteered to invoke their `compile` function are also notified how many point shift ups the next game requires.

The call to the `maze` function requires a rectangular string containing X's and dot characters. The W and L characters can map to the X's and dot's effectively 
It's expected that the Fans grade last. Referees and players grade asynchronously throughout gameplay. Since a game can last for several minutes the players and ref's may call their respective `compile` functions several times each.

```lua
-- Player sub-class uses their compile function
function compile(scores, avg, most_freq):
  -- Determine what the new Game Completion Points should be is grader-specific
end
-- Returns JSON string
```

The player may determine from the scores that there were this many wins and losses:

```json
{
  "wins": 8,
  "losses": 2
}
```

The Fans have the choice of looking at the Player's final grades or the Ref's. The Fans always pick their favorite
player's final grades, and will only pick the Ref's if their favorite player's final grades are considered losing
and the Ref's grades are mostly winning. Otherwise, it is believed that the Fans are still evaluating the grades.

### Point System

| Entity | Point(+/-) |
| --- | --- |
| Book Collected | +100 |
| Cheese Collected | +50 |
| Fire | -10 |
| Loss | Restart. -50 |
| Mouse Found | +25 |
| Shift Down | 0 |
| Shift Up | +5 |
| Snake Bite | -100 |
| Win | +500 |

### Grading Formula

Levels are graded based off of (total positive shifts * (total positive shifts + 1)) / (2 * total negative shifts) + "collected book(s)" ^^ (player's remaining points)

---

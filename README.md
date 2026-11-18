# Shift Happens

A submission project for GitHub GameOff 2026 gamejam. https://itch.io/jam/game-off-2026

# Game

A 2D incremental points game where you follow a friendly mouse over maze-like levels and dodge snakes.
Collect books and gain abilities. Snatch the cheese to store a checkpoint.
Avoid snakes along the way.
An animated fire swarm follows the player and intensifies as their current points approach the run's target (this does not penalize the player's points).

**Shift** forward and backwards to new and exciting cheeses.

The [Input Controls](#input-events) are listed below. The game contains an `init.json` in addition to `conf.lua` for adding start-up configurations.

A brief example of the `init.json` fields:
```json
{
    "audio_volume": 40,
    "auto_run": false,
    "books": "TinyTomes/TinyTomes_Atlas_16x16.png",
    "cheese_spritesheet": "Sprites/materials1.png",
    "game_details": ["Iterate and catch mice, collect books, and shift happens\n", "games,puzzles,mazes,lua,love2d\n"],
    "players": ["Players/warrior_m.png",
        "Players/mage_f.png",
        "Players/ranger_m.png",
        "Players/healer_f.png"
    ],
    "scores": "scores.json",
    "tutorial_hell_enabled": true
}
```

The `tutorial_hell_enabled` is an automated walkthrough of how the game is played. Disabling at startup means the player always receives a `W` or `L` after a game; where enabling it starts a game with endless levels and no scoring.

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
| Book ability | B | B | N / A | Long press (and release to activate) |
| Fullscreen Enter/Exit | F | N / A | N / A | N / A |
| Move | W / A / S / D and Arrow keys | Joystick | N / A | N / A |
| Select | Enter | A | Left-click menu option | Short press |
| Shift - Return to previous cheese | Shift L / R | X / Y | N / A | Horizontal swipe (3-finger) |
| Jump | Space | A | N / A | N / A |
| Rotate level view | Q / E | LB / RB | Scroll wheel | N / A |
| Pause/Resume | Ctrl / Esc | Start | N / A | Swipe upwards from bottom (3-finger) |

Note that the `init.json` file contains a configurable field (boolean) called, "auto_run".

### Games, Levels and Incremental Difficulty

Levels are generated using the included `maze` library.
The levels are connected seamlessly and the player can wrap through levels until the meet the necessary point level to win a Game.
For example, the first game requires 1000 points and has two levels.
The player obtains only 100 points in the first level and 800 points in the second level; then the player repeats levels one and maybe level two until they reach the extra 100 points to beat the game.
The amount of points in a level, and the required goal points is chosen randomly with incremental sizes to match difficulty.

Wins and losses are stored as a string of `W` or `L` until the player chooses to exit the game, and then the scores are written to a file - [scoring](#scoreboards-and-persistence).


### Generating a Level from a Maze

```lua
local res = maze("-r 8 -c 8 --seed=19937 --distances -o result.txt")
```

This could be a `result.txt` output:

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

Using the `--mask` parameter allows for blocking-out cells and thus more level design control.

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

### Point System

Players gain points by iterating over cells on the golden path, and a cheese, a mouse, or a book cell also gives points.
Gaining points adds particles to the trailing particles on the player.
Players lose points when hitting a snake or flying off a level.
Additionally, players can shift to return to the last cheese or starting cell, which also gives a few points.

| Event | Points |
| --- | --- |
| Book collected | +512 |
| Cheese collected | +256 |
| Golden path cell | +16 |
| Mouse caught | +1024 |
| Snake bite | -2048 |
| Game win | +4096 |
| Shift | +8 |

When a player reaches a sub-zero point threshold their points reset with an automated shift and a new set of levels and a new game.

### Scoreboards and Persistence

The `scoring.lua` file handles writing persistence of scores using JSON format:

```json
[
  {
    "game_points_required": 1000,
    "maze_arguments": "-r 10 -c 10 -l 2 -a dfs -s 42 -o b64",
    "score": "W"
  },
  {
    "game_points_required": 2000,
    "maze_arguments": "-r 20 -c 20 -l 4 -a sidewinder -s 64 -o b64",
    "score": "W"
  },
  {
    "game_points_required": 3000,
    "maze_arguments": "-r 30 -c 30 -l 6 -a binary_tree -s 42 -o b64",
    "score": "L"
  },
  {
    "game_points_required": 4000,
    "maze_arguments": "-r 40 -c 40 -l 8 -a prims -s 42 -o b64",
    "score": ""
  }
]
```
Note the last game's score is an empty string, which means the game did not complete when exiting the app.

---

### Graphics and Effects

The decorative background is not traversable.
It is generated once per application and cached as a texture. It stays unchanged through new games, checkpoint shifts, and loss recovery, including window resizing.
Two faint depth layers follow player movement with smoothed parallax; it settles when standing still and freezes while paused.
The foreground board is slightly translucent so the pattern remains visible beneath it and in the margins.
Background geometry has no effect on movement or scoring.
Tune the artwork in `shifthappens\background.lua` and depth offsets in `shifthappens\Shaders\background.fs.glsl`.
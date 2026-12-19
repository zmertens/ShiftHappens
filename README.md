# Shift Happens

A submission project for GitHub GameOff 2026 gamejam. https://itch.io/jam/game-off-2026

# Game

A cozy, diorama-style tile painting game. Every level is a procedurally generated maze of covered paper tiles. Glide your painter anywhere on the board to uncover tiles; completing hidden sub-paths will trigger unique visual effects and awards points. A fully painted tile pops up with a tween, a shine and ripple shader, and a musical chime that climbs the scale as you chain tiles together.

Hidden under random tiles are **books**, **cheese**, **mice**, and **snakes**. Nine generated maze images form one continuous scrolling quilt with one shared playing field, so crossing an image boundary never swaps levels or interrupts movement. Each gathered book is stacked as one Shift charge, and using Shift consumes the most recently gathered book. Random collision tiles rebound the player and reveal nearby floor. Speed and rapid discoveries strengthen the neon shader, leave a glow trail, and build a score multiplier that decays after the combo window.
One special tile hides a **cheese** that wakes a **mouse**, which wanders the maze and helps paint.

<<<<<<< HEAD
Dismiss the opening tutorial with Enter, Space, Esc, gamepad A/Start, a click,
or a tap to start playing with ten procedurally generated dioramas stacked.
Painting every tile flips the top diorama up and off the stack, revealing the
already-prepared next level without a full-screen fade. One new level is added
at the bottom after each pop, so the stack stays ten levels deep as play continues.
Only the active level updates; score carries over and brush size resets per level.
=======
The maze images are hidden under a paper cover. Painting a tile immediately starts cutting a soft-edged rectangle out of it (`Shaders/cover.fs.glsl`), revealing more of the maze image as paint accumulates; player velocity smears the cut edges and drives the post-process shader. Paint every tile to reveal the whole 3x3 quilt.

On startup, an interruptible tutorial demonstrates movement and painting,
introduces books after 15 seconds and Shift after 20 seconds, then loops after
30 seconds. Press any keyboard, gamepad, mouse, wheel, or touch button to begin
playing immediately.

Filling the flame bar triggers a whole-quilt regeneration with nine new images.
>>>>>>> origin/dev
Score only tracks your progress; there is no losing. Progress is written
into a JSON file which can also be modified to customize gameplay.

Changing the radius of the brush size also modifies points awarded (larger radii will award less points since tile painting is done faster).

## Scoring

| Action | Points +/- | Desc |
| --- | --- | --- |
| Book | +50 x multiplier | Read a book and gain knowledge |
| Cheese | +100 x multiplier | Get the cheese |
| Mouse | +75 x multiplier | Wake a helpful wandering mouse |
| Paint | +10 x multiplier | Fully light a hidden tile |
| Snake! | +25 x multiplier | Reveal a wandering snake |

# Configuration

The game reads start-up options from `init.json` (volume, brush radii, sprite sheets, music, shaders) in addition to `conf.lua`:
```json
{
    "audio_volume": 50,
    "brush_radii": [0.5, 1.5, 2.5, 3.5],
    "books": "TinyTomes/TinyTomes_Atlas_16x16.png",
    "mouse_spritesheet": "Sprites/mouse.png",
    "flame_shader": "Shaders/flame.fs.glsl",
    "player": "Players/mage_f.png",
    "shader": "Shaders/diorama.fs.glsl"
}
```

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

The game optionally uses LuaJIT FFI to load `extlibs\maze` as a DLL or shared-object file, so the run configurations
add `extlibs` to `PATH`. Keep the DLL compatible with the x64 build; without it the game falls back to a Lua maze generator.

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
LÖVE runtime DLLs, MSVC runtime DLLs, and the MazeBuilder state-tree DLLs. The
archive contains the contents of `shifthappens` at its root.

`shifthappens\conf.lua` sets the LÖVE 12.0 compatibility version, save identity,
and window title. It otherwise retains LÖVE's default window settings. The
archive is not fused into the executable and is not portable by itself unless the
Maze DLL is alongside it (otherwise the Lua maze fallback is used).

The build disables FreeType's optional bzip2, Brotli, PNG, and HarfBuzz integrations to
avoid linking libraries from unrelated local toolchains. LÖVE's own bundled
HarfBuzz text-shaping library remains enabled.

# Input Events

| Action | Keyboard | Gamepad | Mouse | Touchscreen |
| --- | --- | --- | --- | --- |
| Move player | W / A / S / D, arrows | D-pad / left stick | Hold left button and guide player | Drag to glide toward your finger |
| Shift Up | Shift L/R / E | Y / RB | N / A | Pinch-in |
| Zoom | N / A | N / A | Wheel up / down | N / A |
| Pause / resume | P | Start | N / A | 3-finger swipe up |
| Book power | B | R-trigger | Right click | Double tap |
| Fullscreen | F | N / A | N / A | N / A |

Each gathered book adds one Shift to a LIFO stack. Shift Up consumes the most
recently gathered book, advances through the configured brush radii, and adds an
equal share of completion to the flame bar at the bottom of the screen. It also
reveals previously unpainted tiles outside the active brush circle so the board
visually reflects that progress. Painting and shifting contribute to the same
progress. A final Shift paints all remaining tiles, including those inside the
brush, before the diorama flips off the stack.

## Mazes

Gameplay topology is generated by the deterministic recursive backtracker in
`shifthappens\level.lua`. The same seed produces the same connected perfect
maze in plain Lua and LÖVE without a native gameplay DLL.

Rendered quilt images remain native. `shifthappens\maze_states.lua` uses
`mazebuilder_8.13.213.dll` and `mazebuildercore_shared.dll` to generate and
persist the nine PNG maze states displayed behind the gameplay grid.

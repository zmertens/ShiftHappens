# Shift Happens

A submission project for GitHub GameOff 2026 gamejam. https://itch.io/jam/game-off-2026

# Game

A cozy, diorama-style tile painting game. Every level is a procedurally generated maze of
covered paper tiles. Glide your painter anywhere on the board to uncover tiles; tiles linked by maze paths paint faster. A fully painted
tile pops up with a tween, a shine and ripple shader, and a musical chime that climbs the
scale as you chain tiles together.

Hidden under some tiles are **books** (+50) and **snakes** (+25) that slither off to wander the maze.
One special tile hides a **cheese** (+100) that wakes a **mouse**, which wanders the maze and helps paint.
Painting every tile completes the diorama (+200) and starts a larger one.
Score only tracks your progress; there is no losing and nothing is saved.

**Shift** the brush: Shift grows the painting radius and Ctrl shrinks it. A larger brush
covers more tiles but paints the outer ones more slowly.

The game reads start-up options from `init.json` (volume, sprite sheets, music, shader) in addition to `conf.lua`:
```json
{
    "audio_volume": 50,
    "books": "TinyTomes/TinyTomes_Atlas_16x16.png",
    "mouse_spritesheet": "Sprites/mouse.png",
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

The game optionally uses LuaJIT FFI to load `extlibs\maze.dll`, so the run configurations
add `extlibs` to `PATH`. Keep the DLL compatible with the x64 build; without it the game
falls back to a Lua maze generator.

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
archive is not fused into the executable and is not portable by itself unless the
Maze DLL is alongside it (otherwise the Lua maze fallback is used).

The build disables FreeType's optional bzip2, Brotli, PNG, and HarfBuzz integrations to
avoid linking libraries from unrelated local toolchains. LÖVE's own bundled
HarfBuzz text-shaping library remains enabled.

## Input Events

| Action | Keyboard | Gamepad | Mouse | Touchscreen |
| --- | --- | --- | --- | --- |
| Move freely | W / A / S / D, arrows | D-pad / left stick | Hold left button to glide toward the pointer | Drag to glide toward your finger |
| Bigger brush (shift up) | Shift, E | Y / RB | Wheel up | Double tap (cycles sizes) |
| Smaller brush (shift down) | Ctrl, Q | X / LB | Wheel down | Double tap (cycles sizes) |
| Pause / resume | Esc, P | Start | N / A | 3-finger swipe up |
| New maze (while paused) | R | N / A | N / A | N / A |
| Fullscreen | F | N / A | N / A | N / A |

## Mazes

Levels use the native `maze` library (`extlibs\maze.dll`) through LuaJIT FFI when it can be
loaded, and fall back to an equivalent Lua recursive-backtracker otherwise, so the game also
runs on platforms without the DLL. Output of the native library looks like:

```txt
+---+---+---+---+
| 0   1   2   3 |
+   +   +---+   +
| 1 | 2 | 5   4 |
+---+---+---+---+
```

## Code Map

| File | Role |
| --- | --- |
| `board.lua` | Pure game model: tiles, painting, brush radius, hidden contents, wandering mouse/snakes |
| `level.lua`, `maze.lua` | Maze generation (native library or Lua fallback) |
| `game.lua` | LÖVE glue: input, layout, drawing, event feedback |
| `tween.lua`, `effects.lua`, `audio.lua` | Easing, particles/text/shake, synthesized chimes |
| `Shaders/diorama.fs.glsl` | Warm grade, vignette, completion ripple |

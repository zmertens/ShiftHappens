# Maze Builder

Include shared library contains the following functions:

```cpp
// Returns a random integer in the range [low, high].
MAZE_API int get_int(int low, int high) noexcept;

// Returns a random float in the range [low, high].
MAZE_API float get_float(float low, float high) noexcept;

MAZE_API void seed(unsigned long long s) noexcept;

// args: CLI-style string, e.g. "--rows=10 --columns=10 --algo=dfs"
// Returns a NULL-terminated string (or NULL on failure). Release it with maze_free().
MAZE_API char *maze(const char *args);
MAZE_API void maze_free(char *s);
```
 
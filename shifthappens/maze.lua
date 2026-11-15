local ffi = require("ffi")

ffi.cdef[[
  char *maze(const char *args);
  void maze_free(char *s);
  int get_int(int low, int high);
  float get_float(float low, float high);
  void seed(unsigned long long s);
  char *version();
]]

-- Generation and gameplay share the DLL's process-wide RNG.
return ffi.load("maze")

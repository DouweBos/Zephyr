#include <stdlib.h>
#include <string.h>
#include "FrozenDesign.h"

// ZephyrKit's Swift world is kept only for parity with the engine's goldens, which build main's bridged design
// (ride-engine/tests/golden/world/aeolia.json): point it there before any test reads the design.
__attribute__((constructor)) static void zephyr_use_frozen_design(void) {
  char path[4096];
  const char *file = __FILE__;
  const char *cut = strstr(file, "Packages/ZephyrKit/Tests/");
  if (!cut || (size_t)(cut - file) + 64 > sizeof(path)) return;
  size_t n = (size_t)(cut - file);
  memcpy(path, file, n);
  strcpy(path + n, "ride-engine/tests/golden/world/aeolia.json");
  setenv("ZEPHYR_AEOLIA_DESIGN", path, 0);
}

int zephyr_frozen_design_linked(void) { return 1; }

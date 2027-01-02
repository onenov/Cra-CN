// swap.dylib, inserted into Cra by scripts/scenario.sh (app-swapped): before Cra's own code runs, another build of its
// binary takes its place on disk, as when an update installs under a Cra that is starting. No waiting: the process is
// the old build, and the app on disk the new one, for all that follows.
#include <stdio.h>
#include <stdlib.h>

__attribute__((constructor)) static void swap(void) {
  const char *from = getenv("CRA_TEST_SWAP_FROM"), *to = getenv("CRA_TEST_SWAP_TO");
  if (from && to) rename(from, to);
}

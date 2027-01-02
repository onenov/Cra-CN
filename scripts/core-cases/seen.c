// While recording: how much of CraCore's code a question reached that no earlier question to the same function did
// (clang's own coverage counters, on each of its sections of code). Which cases to keep is chosen on it.
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
uint64_t *__llvm_profile_begin_counters_fn(void) __asm("___llvm_profile_begin_counters");
uint64_t *__llvm_profile_end_counters_fn(void) __asm("___llvm_profile_end_counters");
static uint8_t *had;
static size_t size(void) { return __llvm_profile_end_counters_fn() - __llvm_profile_begin_counters_fn(); }
void seen_reset(void) { if (!had) had = malloc(size()); memset(had, 0, size()); }
void seen_start(void) { memset(__llvm_profile_begin_counters_fn(), 0, size() * 8); }
/* The way a question took: one number for the set of sections it reached. */
int64_t seen_way(void) {
    uint64_t *c = __llvm_profile_begin_counters_fn(), h = 14695981039346656037ULL;
    for (size_t i = 0, e = size(); i < e; i++) if (c[i]) h = (h ^ i) * 1099511628211ULL;
    return (int64_t)(h >> 12);
}
int64_t seen_new(void) {
    uint64_t *c = __llvm_profile_begin_counters_fn();
    int64_t n = 0;
    for (size_t i = 0, e = size(); i < e; i++) {
        if (!c[i]) continue;
        uint8_t much = c[i] == 1 ? 1 : c[i] == 2 ? 2 : c[i] < 8 ? 4 : 8;
        if (!(had[i] & much)) { had[i] |= much; n++; }
    }
    return n;
}

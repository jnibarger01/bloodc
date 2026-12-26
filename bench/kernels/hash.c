#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
/* Integer mixing, unpredictable branches and cache misses. */
struct E { uint64_t k; uint32_t v, used; };
int main(void) {
  uint32_t cap = 1u << 21; struct E *t = calloc(cap, sizeof *t); uint64_t x = 88172645463325252ull, s = 0;
  for (int i = 0; i < 24000000; i++) {
    x ^= x << 13; x ^= x >> 7; x ^= x << 17;
    uint64_t k = x % 1000003; uint32_t h = (uint32_t)((k * 0x9e3779b97f4a7c15ull) >> 43);
    while (t[h].used && t[h].k != k) h = (h + 1) & (cap - 1);
    if (!t[h].used) { t[h].used = 1; t[h].k = k; }
    s += ++t[h].v;
  }
  printf("%llu\n", (unsigned long long)s); free(t);
  return 0;
}

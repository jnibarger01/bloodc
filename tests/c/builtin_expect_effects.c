/* Both arguments of __builtin_expect are evaluated; the second is usually a constant, but need not be. */
#include <stdio.h>

static int calls;
static long hint(void) { calls++; return 1; }

int main(void) {
    int x = 5, y = 0, z = 0;
    long r = __builtin_expect(x, hint());
    if (__builtin_expect(x > 1, (y = 7, 1))) r++;
    int hints = 0;
    while (__builtin_expect(z < 3, ++hints)) z++;
    printf("%ld %d %d %d %d %zu\n", r, calls, y, z, hints, sizeof __builtin_expect(x, hint()));
    return 0;
}

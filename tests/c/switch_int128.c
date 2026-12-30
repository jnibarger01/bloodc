/* Case labels of a 128-bit switch keep their sign: -1 is all 128 bits set, not 2^64 - 1. */
#include <stdio.h>

typedef __int128 s128;
typedef unsigned __int128 u128;

static int s(s128 v) {
    switch (v) {
    case -1: return 1;
    case -10 ... -5: return 2;
    case -4 ... -2: return 3;
    case 0: return 4;
    case 1 ... 3: return 5;
    case 0xffffffffffffffffULL: return 6;
    case -9223372036854775807LL - 1: return 7;
    case 4294967295u: return 8;
    default: return 0;
    }
}
static int u(u128 v) {
    switch (v) {
    case -1: return 1;
    case 0xffffffffffffffffULL: return 2;
    case -8L ... -3L: return 3;
    case 5u ... 7u: return 4;
    default: return 0;
    }
}
/* A range that crosses zero. */
static int cross(s128 v) { switch (v) { case -2 ... 2: return 1; default: return 0; } }

int main(void) {
    volatile s128 zero = 0;
    const long long at[] = {-11, -10, -5, -4, -2, -1, 0, 1, 3, 4, 4294967295LL, -9223372036854775807LL - 1};
    for (int i = 0; i < (int)(sizeof at / sizeof *at); i++)
        printf("%d%d%d ", s(zero + at[i]), u((u128)(zero + at[i])), cross(zero + at[i]));
    s128 high = (s128)1 << 64;
    printf("| %d %d %d %d ", s(high - 1), u((u128)(high - 1)), s(-high), u((u128)-high));
    printf("%d %d\n", s(high + zero), cross(high - 1));
    return 0;
}

#include <stdio.h>
#include <stdint.h>
typedef unsigned __int128 u128; static __int128 gs = -5; static u128 gu = 7; struct P { char c; u128 v; };
static void show(const char *n, u128 v) { printf("%s %016llx%016llx\n", n, (unsigned long long)(v >> 64), (unsigned long long)v); }
__attribute__((noinline)) static u128 mul(uint64_t a, uint64_t b, int k, u128 c, struct P p) { return (u128)a * b + k + c + p.v; }
__attribute__((noinline)) static __int128 many(int a, int b, int c, int d, int e, __int128 x, long y) { return a + b + c + d + e + x * y; }
int main(void) { struct P p = {1, 9}; show("mul", mul(0xffffffffffffffffu, 0xfffffffffffffffeu, 3, gu, p)); show("many", many(1, 2, 3, 4, 5, gs, 1000000007L)); u128 x = 1; x <<= 100; show("shl", x); show("not", ~x); show("div", x / 1000003); show("rem", x % 1000003); show("neg", -(__int128)x); __int128 s = gs; show("sar", s >> 3); show("sdiv", s * x / 7);
  printf("%d %d %d %d %zu %zu\n", s < 0, (u128)s > x, !x, x == (u128)1 << 100, sizeof s, _Alignof(struct P)); x++; x += -1; show("inc", x); show("f", (u128)1e30); printf("%g %g\n", (double)x, (double)gs); show("or", (x | 5) ^ gu); __int128_t t = (int8_t)-3; show("sext", t); u128 r; printf("%d ", __builtin_mul_overflow(x, x, &r)); show("ovf", r); switch ((int)(x >> 98)) { case 4: puts("four"); } return 0; }

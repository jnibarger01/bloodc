#include "abi2.h"
#include <stdio.h>
#include "abi.h"
static double mycb(S2 s, int n) { return s.x * n + s.y; }
int main(void) { S1 a = {1, 2}; a = f1(a, 10); printf("%ld %ld\n", a.a, a.b); S2 b = {1.25, 2.5}; b = f2(b); printf("%g %g\n", b.x, b.y); S3 c = f3((S3){1.5, 9}); printf("%g %d\n", c.d, c.i);
  S4 d = {{1, 2, 3, 4, 5}}; S4 d2 = f4(d, 3); printf("%ld %ld %ld\n", d.v[3], d2.v[3], d2.v[4]); S5 e = {"ab"}; printf("%c%c\n", f5(e).c[0], f5(e).c[2]); S6 f = f6((S6){1, 2, 3}); printf("%g %g %g\n", f.x, f.y, f.z);
  printf("%ld\n", mix(1, c, 2.0, a, d2, c, a, a, -4, -300, 7.9f)); printf("%d\n", nc(100, 100)); printf("%g\n", cb(mycb, 3)); S1 p = {9, 4}; S5 q = {"xyz"}; S3 m = {2.5, 3}; S2 n = {1.5, 4}; S6 o = {1, 2, 3}; printf("%ld %g\n", vs(1, p, q, p, q, p, q, p, q, p, q, p, q), vmix(2, m, n, m, n, m, n, m, n, m, n, m, n, m, n, o, d2)); S0 z; z = r0(1); S7 s7 = {{}, 5}; printf("%d %d\n", f0(1, z, 2, z), f7(s7, z, 30L).x); {
    struct half h = {1, 20}; struct fhalf q = {1.5f}; struct ldi l = {2.5L, 3}; struct odd o = {1, {{2, 3}}}; struct nine n = {4, 50};
    __int128 b = ((__int128)5 << 64) + 6;
    printf("%d %g %d\n", t_half(3, h, 4).i, t_fhalf(2, q, 3).f, t_ldi(1, 2, 3, 4, 5, 6, 7, l, h, 9));
    printf("%d %ld %ld\n", t_odd(3, o, 4).m.s.b, t_nine(3, n, 4).l, t_i128(1, 2, 3, 4, 5, b, h, 6));
    struct msbf ms = {5, 1000}; struct strad st = {-7, -123456789012L, 9}; st = t_strad(3, st, 4);
    printf("%d %ld %d %d\n", (int)t_msbf(3, ms, 4).b, (long)st.b, st.a, st.c);
    printf("%ld\n", t_va(3, h, b, l, q, n, o, 1, h, b, l, q, n, o, 2, h, b, l, q, n, o, 3));
  }
  return 0; }

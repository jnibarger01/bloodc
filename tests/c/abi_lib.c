#include "abi.h"
S1 f1(S1 a, int k) { a.a += k; a.b *= 2; return a; }
S2 f2(S2 a) { S2 r = {a.y, a.x}; return r; }
S3 f3(S3 a) { a.d += 0.5; a.i -= 1; return a; }
S4 f4(S4 a, int i) { a.v[i] = i; return a; }
S5 f5(S5 a) { a.c[2] = 'z'; return a; }
S6 f6(S6 a) { a.x = -a.x; a.z += 1; return a; }
long mix(int a, S3 b, double c, S1 d, S4 e, S3 f, S1 g, S1 h, char i, short j, float k) { return a + b.i + (long)b.d + (long)c + d.a + d.b + e.v[4] + f.i + g.a * 3 + h.b * 7 + i + j + (long)k; }
signed char nc(signed char c, unsigned short s) { return c + s; }
double cb(double (*f)(S2, int), int n) { S2 s = {1.5, 2.5}; return f(s, n); }
int f0(int a, S0 e, int b, S0 g) { return a * 10 + b; }
S0 r0(int x) { S0 e; return e; }
S7 f7(S7 a, S0 e, long k) { a.x += k; return a; }
#include <stdarg.h>
long vs(int n, ...) { va_list p; long t = n; va_start(p, n); for (int i = 0; i < 6; i++) { S1 a = va_arg(p, S1); S5 b = va_arg(p, S5); t = t * 3 + a.a - a.b + b.c[1]; } va_end(p); return t; }
double vmix(int n, ...) { va_list p; double t = n; va_start(p, n); for (int i = 0; i < 7; i++) { S3 a = va_arg(p, S3); S2 b = va_arg(p, S2); t = t * 2 + a.d - a.i + b.x * b.y; } S6 c = va_arg(p, S6); S4 d = va_arg(p, S4); t += c.x + c.y * c.z + d.v[4]; va_end(p); return t; }

#include "abi2.h"
struct half t_half(int k, struct half x, int z) { x.i += k * z + x.c + (int)((unsigned long)&x % 16); return x; }
struct fhalf t_fhalf(double k, struct fhalf x, double z) { x.f += k * z; return x; }
int t_ldi(long a, long b, long c, long d, long e, long f, long g, struct ldi x, struct half y, int z) { return (int)(a + b + c + d + e + f + g * 10 + x.x * 100 + x.y * 1000 + y.i * 7 + z); }
struct odd t_odd(int k, struct odd x, int z) { x.m.s.b += k + z + x.m.s.a + x.c; return x; }
struct nine t_nine(int k, struct nine x, int z) { x.l += k * z + x.c; return x; }
long t_i128(long a, long b, long c, long d, long e, __int128 x, struct half y, int z) { return a + b + c + d + e + (long)(x >> 64) + (long)x + y.i + z; }
long t_va(int n, ...) {
  va_list ap; va_start(ap, n); long r = 0;
  for (int i = 0; i < n; i++) {
    r = r * 3 + va_arg(ap, struct half).i; __int128 v = va_arg(ap, __int128); r += (long)(v >> 64) * 2 + (long)v;
    r += (long)va_arg(ap, struct ldi).x; r = r * 5 + (long)va_arg(ap, struct fhalf).f; r += va_arg(ap, struct nine).l + va_arg(ap, struct odd).m.s.b + va_arg(ap, int);
  }
  va_end(ap); return r;
}
struct msbf t_msbf(int k, struct msbf x, int z) { x.b += k * z + x.a; return x; }
struct strad t_strad(int k, struct strad x, int z) { x.b += k * z + x.a; x.c++; return x; }
X1 x1(X1 a, int n) { a.l += n; return a; }
X2 x2(X2 a) { a.in[0].l *= 2; return a; }
X3 x3(int n, X3 a) { a.l += n; return a; }
X4 x4(X4 a, int n) { a.w[0] += n; a.w[1] += 2 * n; return a; }
X5 x5(X5 a) { a.l += 1; return a; }
X6 x6(X6 a) { a.l += 1; return a; }
X7 x7(X7 a, long k) { a.w[0] += k; a.w[1] += 2 * k; return a; }
X8 x8(X8 a, long k) { a.w[0] += k; a.w[1] += 2 * k; return a; }
X9 x9(X9 a, long k) { a.w[0] += k; a.w[1] += 2 * k; return a; }
X10 x10(X10 a, long k) { a.w[0] += k; a.w[1] += 2 * k; return a; }
X11 x11(X11 a, long k) { a.w[0] += k; a.w[1] += 2 * k; return a; }
X1 x1p(X1 (*f)(X1, int), X1 a) { a = f(a, 5); a.l += 1; return a; }
struct flex fl(struct flex a, int n) { a.x += n; return a; }
struct flexc flc(struct flexc a, struct flexc b) { a.n += b.n * 3; return a; }
X1 x1v(int n, ...) { va_list ap; va_start(ap, n); X1 r = {0}; for (int i = 0; i < n; i++) { r.l = r.l * 3 + va_arg(ap, X1).l + va_arg(ap, int); } va_end(ap); return r; }

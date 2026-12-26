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

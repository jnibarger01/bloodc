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

// A designator moves the position, and what follows without one continues from there (C11 6.7.9).
#include <stdio.h>
#include <string.h>
#define D(x) do { const unsigned char *p = (const void *)&x; printf(#x ":"); for (unsigned i = 0; i < sizeof x / 4; i++) { int v; memcpy(&v, p + 4 * i, 4); printf(" %d", v); } puts(""); } while (0)
struct XY { int x, y; };
struct XY r1[3] = {[0 ... 1].x = 4, 5};
struct XY r2[3] = {[0 ... 1].x = 4, [2] = {9, 9}};
struct P { struct XY in; int z; } p1 = { .in.x = 1, 2, 3 }, p2 = { .in.x = 1, .z = 7 }, p3 = { .in.y = 1, 2 };
struct AN { struct { int a, b; }; int c; } an1 = { .a = 1, 2, 3 }, an2 = { .b = 1, 2 };
struct UA { union { struct { int a, b; }; int u; }; int c; } ua = { .a = 1, 2, 3 };
struct U { union { int i, j; } u; int k; } u1 = { .u.i = 1, 2 };
struct BF { struct { int a; int :32; int b; } s; int t; } bf = { .s.a = 1, 2, 3 };
int m[3][4] = { [0][1] = 4, 5 }, m2[2][2][2] = { [0][1][0] = 1, 2, 3, 4 }, m3[3][2] = { [1][1] = 7, 8, 9 };
int open1[][3] = { [1][2] = 5, 6 };
struct S3 { struct { int q[3]; } a[2]; int z; } s3 = { .a[0].q[1] = 1, 2, 3, 4, 5 };
int br[2][3] = { { [1] = 1, 2 }, [1][0] = 3, 4 };
int main(void) { D(r1); D(r2); D(p1); D(p2); D(p3); D(an1); D(an2); D(ua); D(u1); D(bf); D(m); D(m2); D(m3); D(open1); D(s3); D(br); return 0; }

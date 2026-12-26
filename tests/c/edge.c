#include <stdio.h>
#include <stdarg.h>
#include <stddef.h>
#include <stdint.h>
#include <string.h>
struct Big { long v[4]; }; struct In { char c; struct { int a[2]; union { short s; char b[2]; } u; } n[2]; };
static struct In in = {'q', {{{1, 2}, {.b = {3, 4}}}, {.a[1] = 9, .u.s = 7}}}; static struct In elide = {'r', 1, 2, 3, 4, 5, 6};
static long big(int n, ...) { va_list ap; va_start(ap, n); struct Big b = va_arg(ap, struct Big); int x = va_arg(ap, int); va_end(ap); return b.v[3] * 10 + x; }
static int many(int a, int b, int c, int d, int e, int f, int g, int h, double i, char *s) { return a + b * 2 + c * 3 + d + e + f + g * 7 + h * 8 + (int)i + s[0]; }
static int ev[8], ne; static int note(int x) { ev[ne++] = x; return x; }
static int des[] = {[3] = 7, 8, [1] = 5}; static char str2[][4] = {"ab", "xyz", {'q'}}; static int (*ops[2])(int); static int neg(int x) { return -x; }
static const double K = 2.0 * 3.5 - 1; static float fk = 1 / 3.0f; static uintptr_t addr = (uintptr_t)&des[2]; extern int later[]; int later[4] = {1};
static int og; static struct { int f : 9; } ob; static int oa[4]; static int of(void) { og = 10; ob.f = 10; oa[1] = 10; return 1; } static _Atomic int oat = 3;
struct List { struct List *next; int v; }; typedef int Fn(int); static Fn *pick(int i) { return i ? neg : note; }
static unsigned duff(const char *s, int n) { unsigned h = 0; int k = (n + 3) / 4; switch (n % 4) { case 0: do { h = h * 31 + *s++; case 3: h = h * 31 + *s++; case 2: h = h * 31 + *s++; case 1: h = h * 31 + *s++; } while (--k > 0); } return h; }
int main(void) { og = 1; og += of(); ob.f = 1; ob.f *= of() + 1; oa[1] = 1; oa[1] -= of(); int oc = 0; oa[oc++] |= of(); oat += of() + of(); printf("%d %d %d %d %d %d\n", og, ob.f, oa[1], oa[0], oc, oat);
  printf("%d %d %d %d %d %d\n", in.n[0].u.b[1], in.n[1].a[0], in.n[1].a[1], in.n[1].u.s, elide.n[1].a[1], elide.n[0].u.s);
  struct Big b = {{1, 2, 3, 4}}; printf("%ld %d\n", big(1, b, 6), many(1, 2, 3, 4, 5, 6, 7, 8, 9.9, "A"));
  (void)(note(1) && note(0) && note(2)); (void)(note(0) || note(3)); int t = note(4) ? note(5) : note(6); for (int i = 0; i < ne; i++) printf("%d", ev[i]); printf(" %d\n", t);
  printf("%zu %d %d %s %c %g %g %d %d\n", sizeof des / sizeof *des, des[4], des[1], str2[1], str2[2][0], K, fk, addr == (uintptr_t)(des + 2), later[0]);
  unsigned char uc = 200; signed char sc = (signed char)uc; short sh = (short)70000; printf("%d %d %d %d\n", sc, sh, uc << 1, (unsigned char)(uc << 1)); uc = ~uc; printf("%d %d\n", uc, ~uc);
  unsigned u = 1; long l = -1; printf("%d %d %d\n", l < u, -1 < u, (long)-1 < 1u); printf("%lld %llu\n", 1LL << 40, (unsigned long long)-1 >> 60); int sx = 33; printf("%lx\n", (unsigned long)1 << sx);
  int m[3][4]; for (int i = 0; i < 12; i++) m[i / 4][i % 4] = i; int (*row)[4] = m + 1; printf("%d %d %zu %td\n", (*row)[2], *(*(m + 2) + 1), sizeof *row, &m[2][0] - &m[0][0]);
  struct List c = {0, 3}, d = {&c, 2}, e = {&d, 1}; int s = 0; for (struct List *p = &e; p; p = p->next) s = s * 10 + p->v; printf("%d %d\n", s, pick(1)(5));
  volatile int vi = 5; vi += 2; vi--; int arr[3] = {0}, *p = arr; *p++ = 1; *p++ += 2; (*p)++; ++*p; printf("%d %d %d %d\n", vi, arr[0], arr[1], arr[2]);
  double z = 0.0, nan = z / z; printf("%d %d %d %d %d\n", nan == nan, nan != nan, nan < 1, !(nan >= 1), z == -z); printf("%u %d\n", duff("hello world", 11), (int)offsetof(struct In, n[1].u.b[1]));
  float f = 16777217; double dd = (float)0.1; long double L = 0.1L; printf("%.1f %.17g %d %.18Lf\n", f, dd, (double)L == 0.1, L * 3); printf("%d %u\n", (int)1e9, (unsigned)3e9);
  goto in; { int skip; out: skip = 4; printf("%d\n", skip); return 0; } in: { enum { A = -2, B, C } en = B; switch (en) { case A: puts("A"); break; case B: puts("B"); default: puts("fall"); } } goto out;
}

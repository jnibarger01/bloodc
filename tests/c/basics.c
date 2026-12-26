#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include <stdint.h>
typedef unsigned char u8; typedef struct P { int x, y; } P;
enum Color { RED, GREEN = 5, BLUE };
static int fib(int n) { return n < 2 ? n : fib(n - 1) + fib(n - 2); }
static int sw(int x) { switch (x) { case 1: return 10; case 2: x++; case 3: return x * 2; case 5 ... 8: return 58; default: return -1; } }
static int gt(int n) { int s = 0; again: if (n > 0) { s += n--; goto again; } return s; }
int g1 = 3, *gp = &g1; const char *names[] = {"a", "bc", "def"}; int tent; int tent;
static struct { int a; const char *s; double d; short h[3]; } tab[] = {{1, "one", 1.5, {1, 2, 3}}, {.s = "two", .d = -2.25, .a = 2}, {3}};
int grid[2][3] = {1, 2, 3, {4, 5}}; char buf[8] = "hi"; char *mid = &buf[1]; long diff = (char *)&tab[1].d - (char *)&tab[0];
int main(void) {
  printf("%d %d %d %d %d\n", fib(15), sw(1), sw(2), sw(7), sw(99));
  printf("%d %d %s %s\n", gt(10), *gp, names[2], names[0]);
  for (int i = 0; i < 3; i++) printf("%d %s %g %d\n", tab[i].a, tab[i].s ? tab[i].s : "-", tab[i].d, tab[i].h[2]);
  printf("%d %d %d %s %s %ld\n", grid[1][0], grid[1][1], grid[1][2], buf, mid, diff);
  unsigned u = 0; u--; long long ll = -5; u8 b = 250; b += 10; signed char sc = -1;
  printf("%u %lld %d %d %d\n", u, ll / 2, b, sc >> 1, (unsigned)sc > 5u);
  printf("%d %d %d\n", -7 / 2, -7 % 3, (int)((unsigned)-7 >> 28));
  int a[5] = {5, 4, 3}; int *p = a, *q = a + 3; printf("%ld %d %d %d\n", (long)(q - p), *p++, *p, p[1]);
  P s = {1, 2}, t; t = s; t.x += 10; P *pp = &t; pp->y <<= 3; printf("%d %d %d %d\n", s.x, s.y, t.x, t.y);
  int k = 0; do { if (k == 3) continue; if (k > 5) break; } while (++k < 100); printf("%d\n", k);
  int n = 0; n = (n++, n + 5); int c = n && !k || n > 3; printf("%d %d %d\n", n, c, (n > 1) + (n == 6));
  float f = 1.1f; double d = f; long double ld = 1.0e+100L; printf("%.10f %.3f %.20Lg %d\n", d, 1e10 / 3, ld, (int)-3.9);
  printf("%d %zu %zu %zu\n", BLUE, sizeof(tab), sizeof(P), sizeof("abc"));
  printf("%llx %llu\n", 0xdeadbeefcafebabeULL, (unsigned long long)1e19);
  uint64_t big = 18446744073709551615ULL; printf("%g %g\n", (double)big, (float)big); int64_t mn = (-9223372036854775807LL - 1); printf("%lld\n", (long long)mn);
  char *h = malloc(10); strcpy(h, "heap\t\x41\101"); printf("%s %zu\n", h, strlen(h)); free(h);
  _Bool bb = 0.5; bb |= 0; printf("%d %d\n", bb, !!4); printf("%s\n", __func__);
  P *arr = (P[]){{1, 2}, {3, 4}}; printf("%d %d\n", arr[1].y, ((P){7, 8}).y);
  int v = ({ int z = 4; z * z; }); printf("%d %c\n", v, "xyz"[1]);
  int (*fp)(int) = fib; printf("%d %d\n", fp(10), (*fp)(11)); printf("%d\n", tent);
  return 3;
}

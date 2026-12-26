#include <stdio.h>
#include <string.h>
#include <float.h>
/* long double data from every kind of constant */
long double ld[] = {31.1, 0.1f, -2, 0xffffffffffffffffu, 1, 0.1L, -0.0, 4.9406564584124654e-324, 1e308, 2.0 * 3.5}; struct { char c; long double v; } sv = {1, -7.25};
struct S { unsigned char a, b, c[2]; }; struct T { unsigned char s[6]; unsigned char a; }; struct W { void (*f)(void); const char *n; struct S s; }; static int hits; static void hit(void) { hits++; }
struct S one = (struct S){1, 2, {3, 4}}; struct W ws[] = {(struct W){hit, "x", {5, 6, 7, 8}}, {hit, .s = (struct S){9}}, [3] = ((struct W){.n = "z"})}; struct T str = {"hi", 42};
static const int rng[10] = {[0 ... 9] = 1, [2 ... 4] = 7, 8, [9] = 2}; void (*const tab[4])(void) = {[0 ... 3] = hit, [2] = 0}; static struct S srng[4] = {[1 ... 2] = {1, .c = {2, 3}}};
typedef struct {} E; struct He { char a; E e; char b; } he = {1, {}, 2}; int casted[(int)3.7] = {(int)2.9, 1.5 < 2.0, !0.0}; struct S *ptr = &(struct S){4, 5}; char *names[2] = {[1] = (char[]){"lit"}};
static struct S over[2] = {{1, 2, {3, 4}}, [0].c[1] = 9, [0].b = 8};
int main(void) { for (unsigned i = 0; i < sizeof ld / sizeof *ld; i++) { printf("%.21Lg ", ld[i]); unsigned char b[16]; memcpy(b, &ld[i], 10); for (int k = 9; k >= 0; k--) printf("%02x", b[k]); puts(""); }
  printf("%Lg %d %d\n", sv.v, one.c[1], str.a); for (int i = 0; i < 4; i++) { if (ws[i].f) ws[i].f(); printf("%s %d %d\n", ws[i].n ? ws[i].n : "-", ws[i].s.a, ws[i].s.c[1]); }
  for (int i = 0; i < 10; i++) printf("%d", rng[i]); for (int i = 0; i < 4; i++) if (tab[i]) tab[i](); printf(" %d %d %d %d\n", hits, srng[0].a, srng[2].c[1], srng[3].a);
  printf("%d %d %zu %d %d %d %d %s %d %d\n", he.a, he.b, sizeof he, casted[0], casted[1], casted[2], ptr->b, names[1], over[0].c[1], over[0].b); 
  static struct S inner = (struct S){7, 7, {7, 7}}; int lo[8] = {[1 ... 5] = 9, [6 ... 7] = hits, [4 ... 6] = hits + 1}; for (int i = 0; i < 8; i++) printf("%d ", lo[i]); printf("%d\n", inner.c[1]); return 0; }

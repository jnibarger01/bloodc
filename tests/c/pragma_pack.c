#include <stddef.h>
#include <stdio.h>
/* #pragma pack changes layout from where it appears, even inside a function. */
#define P(t) printf(#t " %d %d %d\n", (int)sizeof(struct t), (int)_Alignof(struct t), (int)offsetof(struct t, i))
#pragma pack(2)
struct a { char c; int i __attribute__((aligned(8))); };
struct __attribute__((aligned(8))) b { char c; int i; };
struct c { char c; _Alignas(8) int i; };
typedef int I8 __attribute__((aligned(8)));
struct d { char c; I8 i; };
struct e { char c; long double i; };
union u { char c[3]; int i; };
struct f { char c; struct { int x; } n; union u i; };
struct f2 { char c; struct { char q; int w; } i; };
#pragma pack()
struct g { char c; struct a i; };
#pragma pack(push, 1)
struct h { char c; int i; };
struct h garr[3] = {{1, 2}, {3, 4}, {5, 6}};
#pragma pack(pop)
struct i { char c; int i; };
#pragma pack(16)
struct j { char c; long i; unsigned bf : 3, bg : 9; };
#pragma pack(0)
_Pragma("pack(push, 4)") struct k { char c; long i; }; _Pragma("pack(pop)")
#pragma unknown to every compiler
int byval(struct h x) { return x.c * 10 + x.i; }
int main(void) {
  P(a); P(b); P(c); P(d); P(e); P(f); P(f2); P(g); P(h); P(i); P(j); P(k);
#pragma pack(push, 2)
#pragma pack(push, tag, 1)
#pragma pack(4)
  struct l { char c; long i; };
#pragma pack(pop, tag)
  struct m { char c; long i; };
#pragma pack(pop)
  struct n { char c; long i; };
#pragma pack(1)
#pragma pack(push)
#pragma pack(8)
#pragma pack(pop)
  struct o { char c; long i; };
#pragma pack(pop, nosuch)
  struct q { char c; long i; };
#pragma pack()
  P(l); P(m); P(n); P(o); P(q);
  int s = 0;
  for (int i = 0; i < 3; i++) s = s * 7 + byval(garr[i]);
  garr[1].i = -9;
  printf("%d %d %d %d\n", s, garr[1].i, garr[2].c, (int)((char *)&garr[2].i - (char *)garr));
  return 0;
}

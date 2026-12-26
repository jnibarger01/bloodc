#include <stdio.h>
#define P(d, n) { struct d; printf("%-60s %d %d\n", #d, (int)sizeof(struct n), (int)_Alignof(struct n)); }
int main(void) {
P(a { char c; int x : 5 __attribute__((packed)); }, a)
P(b { char c; short x : 11 __attribute__((packed)); }, b)
P(c { short x : 11 __attribute__((packed)); }, c)
P(d { char c; int x : 5 __attribute__((packed)); int : 0; }, d)
P(e { char c; int x : 5; int : 0 __attribute__((packed)); char q; }, e)
P(__attribute__((packed)) f { char c; int x : 5; char q; }, f)
P(__attribute__((packed)) g { char c; long x : 3; long : 0; char q; }, g)
P(h { char c; int x : 5 __attribute__((packed)); int y : 30; }, h)
P(i { char c; int x : 30 __attribute__((packed)); int y : 5; }, i)
#pragma pack(1)
P(j { char c; int x : 30 __attribute__((packed)); int y : 5; }, j)
P(k { char c; int x : 30; short y; }, k)
P(l { union { int x : 3; char q; } u; short y; }, l)
#pragma pack(4)
P(m { char c; int x : 30 __attribute__((packed)); int y : 5; }, m)
P(n { int x : 30 __attribute__((packed)); }, n)
P(o { int x : 30; }, o)
return 0; }

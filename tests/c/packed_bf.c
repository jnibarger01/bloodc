/* Bit-fields in packed structs: contiguous, straddling units, and ending at the last byte. */
#include <stdio.h>
#include <string.h>
#pragma pack(push,1)
struct a { char c; int x : 5; int y : 30; unsigned long z : 40; short w; };
struct b { int x : 3; long : 0; int y : 7; };
struct c { int x : 3; int : 0; char q; int y : 31; };
struct c2 { char q; int : 9; int y : 31; };
#pragma pack(pop)
#pragma pack(push,2)
struct d { char c; int x : 5; int y : 30; short w; int z : 17; };
struct e { int x : 3; int : 0; char q; int y : 31; };
#pragma pack(pop)
#pragma pack(push,4)
struct f { char c; long x : 40; long y : 30; int z; };
struct g { char c; long x : 60; char d; };
#pragma pack(pop)
struct __attribute__((packed)) h { char c; int x : 5; int y : 30; unsigned long z : 40; short w; };
struct __attribute__((packed)) i { int x : 3; int : 0; char q; int y : 31; };
struct j { char c; int x : 5; int y : 30 __attribute__((packed)); int z : 9; };
struct k { char c; int x : 5; __attribute__((packed)) int y : 30, z : 9; char e; };
union __attribute__((packed)) l { int x : 5; long y : 33; };
#define P(t, M...) { struct t v; memset(&v, 255, sizeof v); printf(#t " %d %d", (int)sizeof v, (int)_Alignof(struct t)); M; puts(""); }
#define F(m) { memset(&v, 0, sizeof v); v.m = -1; printf("  " #m); for (int i = 0; i < sizeof v; i++) printf(" %02x", ((unsigned char *)&v)[i]); }
int main(void) { P(a, F(x) F(y) F(z) F(w)) P(b, F(x) F(y)) P(c, F(x) F(q) F(y)) P(c2, F(q) F(y)) P(d, F(x) F(y) F(w) F(z)) P(e, F(x) F(q) F(y)) P(f, F(x) F(y) F(z)) P(g, F(x) F(d)) P(h, F(x) F(y) F(z) F(w)) P(i, F(x) F(q) F(y)) P(j, F(x) F(y) F(z)) P(k, F(x) F(y) F(z) F(e)) printf("%d\n", (int)sizeof(union l)); return 0; }

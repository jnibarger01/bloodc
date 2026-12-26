#include <stdio.h>
#include <string.h>
struct A { unsigned a : 3; int b : 5; unsigned c : 24; unsigned char d; unsigned long long e : 40; long long f : 20; };
struct B { unsigned char x : 1; unsigned char y : 7; unsigned short z : 9; int : 0; int w : 2; };
union U { unsigned v; struct { unsigned lo : 16, hi : 16; } p; unsigned char b[4]; };
struct A ga = {5, -3, 0xabcdef, 9, 0x12345678ffULL, -77};
struct An { int k; union { int i; float f; }; struct { short p, q; }; } an = {1, {.f = 2.5f}, {3, 4}};
int main(void) {
  struct A a; memset(&a, 0, sizeof a); a.a = 9; a.b = -7; a.c = 0x1ffffff; a.d = 200; a.e = ~0ULL; a.f = -1;
  printf("%u %d %u %d %llu %lld %zu\n", a.a, a.b, a.c, a.d, (unsigned long long)a.e, (long long)a.f, sizeof a);
  printf("%u %d %x %d %llx %lld\n", ga.a, ga.b, ga.c, ga.d, (unsigned long long)ga.e, (long long)ga.f);
  struct B b = {1, 100, 300, -1}; b.y++; b.z += 300; b.x ^= 1; printf("%d %d %d %d %zu\n", b.x, b.y--, b.z, b.w, sizeof b); printf("%d %d\n", b.y, (b.w = 5));
  union U u; u.v = 0x12345678; u.p.hi = 0xbeef; printf("%x %x %x\n", u.v, u.p.lo, u.b[3]);
  printf("%d %g %d %d %zu\n", an.k, an.f, an.p, an.q, sizeof an); printf("%d\n", a.a - 10 < 0);
  unsigned char raw[sizeof a]; memcpy(raw, &a, sizeof a); for (unsigned i = 0; i < sizeof a; i++) printf("%02x", raw[i]); puts("");
  return 0;
}

#include <stddef.h>
#include <stdio.h>
#include <stdint.h>
/* `packed` and `aligned` in every position that takes them. */
struct a { char c; int i __attribute__((packed)); long z; };
struct b { char c; __attribute__((packed)) int j, i; long z; };
struct c { char c; int j __attribute__((packed)), i; };
struct d { char c; int i[3] __attribute__((packed, aligned(2))); };
struct e { char c; struct { char q; int w; } i __attribute__((packed)); };
struct f { char c; int __attribute__((aligned(16))) i; char z; };
struct g { char c; __attribute__((aligned(16))) int j, i; };
struct h { char c; __extension__ union { int i; char w; } __attribute__((packed)); long z; };
typedef struct { char c; int i; } __attribute__((packed)) T1;
typedef struct { char c; int i; } T2 __attribute__((aligned(16)));
typedef struct __attribute__((aligned(16))) { char c; int i; } T3;
struct i { char c; T2 i; char z; };
struct j { char c; T1 i; char z; };
typedef int A1 __attribute__((aligned(1)));
struct k { char c; A1 i; char z; };
enum __attribute__((packed)) e1 { E1A, E1B = 200 };
enum e2 { E2A, E2B = 300 } __attribute__((packed));
enum __attribute__((__packed__)) e3 { E3A = -1, E3B = 100 };
enum e4 { E4A = -1, E4B = 200 } __attribute__((packed));
enum e5 { E5A, E5B = 200 };
struct l { char c; enum e1 i; enum e2 q; enum e3 r; enum e5 s; };
struct m { char i; unsigned long : 0; };
struct n { char c[3]; short i; unsigned x : 3, : 0; };
union o { char i; unsigned : 0; };
__attribute__((aligned(64))) char v1, v2;
char v3 __attribute__((aligned(64))), v4;
static __attribute__((aligned(128))) int v5[3];
_Alignas(64) char v6;
extern int ext __attribute__((aligned(64)));
int ext;
#define P(t) printf(#t " %d %d %d\n", (int)sizeof(struct t), (int)_Alignof(struct t), (int)offsetof(struct t, i))
#define Q(x) printf(#x " %d\n", (int)((uintptr_t)&x % _Alignof(x)))
int main(void) {
  P(a); P(b); P(c); P(d); P(e); P(f); P(g); P(h); P(i); P(j); P(k); P(l); P(m); P(n); printf("%d\n", (int)sizeof(union o));
  printf("%d %d %d %d %d %d\n", (int)sizeof(T1), (int)_Alignof(T1), (int)sizeof(T2), (int)_Alignof(T2), (int)sizeof(T3), (int)_Alignof(T3));
  printf("%d %d %d %d %d\n", (int)sizeof(enum e1), (int)sizeof(enum e2), (int)sizeof(enum e3), (int)sizeof(enum e4), (int)sizeof(enum e5));
  enum e1 x = E1B; enum e3 y = E3A; enum e4 w = E4B; struct l z = {1, E1B, E2B, E3A, E5B};
  printf("%d %d %d %d %d %d %d\n", x, y, w, z.i, z.q, z.r, (int)z.s);
  __attribute__((aligned(64))) char l1; int l2 __attribute__((aligned(32))) = 5; static char l3 __attribute__((aligned(64)));
  Q(v1); Q(v2); Q(v3); Q(v5); Q(v6); Q(ext); Q(l1); Q(l2); Q(l3);
  printf("%d %d %d %d\n", (int)_Alignof(v1), (int)_Alignof(v2), (int)_Alignof(v3), (int)_Alignof(l2));
  return l2 - 5;
}

#include <stddef.h>
#include <stdio.h>
/* Attributes between `struct` and the tag, or after the brace, belong to the struct. */
struct __attribute__((aligned(16))) a { char c; int i; };
struct __attribute__((packed)) b { char c; int i; };
struct __attribute__((packed, aligned(2))) c { char c; int i; };
struct __attribute__((packed)) d { char c; struct { char q; int w; } i; int z; };
struct __attribute__((aligned(16))) e { char c; struct { char q; int w; } i; };
struct f { char c; struct __attribute__((aligned(16))) { char q; } i; char z; };
struct g { char c; int i; } __attribute__((aligned(32)));
struct __attribute__((aligned(8))) h { char c; int i; } __attribute__((packed));
union __attribute__((aligned(16))) u { char c; int i; };
struct __attribute__((aligned(32))) k { char c; int i; } x = {1, 2}, *px = &x;
struct l { char c; struct k *i; char z; };
#define P(t) printf(#t " %d %d %d\n", (int)sizeof(struct t), (int)_Alignof(struct t), (int)offsetof(struct t, i))
int main(void) {
  P(a); P(b); P(c); P(d); P(e); P(f); P(g); P(h); P(k); P(l);
  printf("%d %d %d\n", (int)sizeof(union u), (int)_Alignof(union u), (int)((size_t)px % 32));
  return 0;
}

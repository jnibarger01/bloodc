#include <stdio.h>
#include <stdint.h>
#include <stddef.h>
typedef int A32 __attribute__((aligned(32))); typedef uint32_t U1 __attribute__((aligned(1))); typedef struct { char c; } __attribute__((aligned(16))) S16;
struct M { char c; _Alignas(16) char buf[3]; char d; }; struct N { char c; A32 v; }; union V { _Alignas(8) char c; int i; }; _Alignas(64) static char big[5]; static A32 g; struct Tail { long a; } __attribute__((aligned(32))) tail;
static _Alignas(double) char ad[3]; __attribute__((section(".bcdata"), used)) static int placed = 11; __attribute__((section(".bctext"))) static int code(void) { return 12; }
int main(void) { _Alignas(128) char loc[3]; static const char ps[] = ("paren"); char pl[] = (("pl")); printf("%zu %zu %s %s %zu\n", __alignof__(loc), __alignof__(big), ps, pl, sizeof ps); A32 l2 = 1; loc[0] = 1; char raw[9] = {0, 1, 2, 3, 4, 5, 6, 7, 8}; U1 *p = (U1 *)(raw + 1); *p += 1;
  printf("%zu %zu %zu %zu %zu %zu\n", sizeof(struct M), offsetof(struct M, d), sizeof(struct N), offsetof(struct N, v), sizeof(S16), sizeof(union V)); printf("%zu %zu %zu %zu\n", _Alignof(A32), _Alignof(U1), _Alignof(struct Tail), _Alignof(union V));
  printf("%d %d %d %d %d %d\n", (int)((uintptr_t)big % 64), (int)((uintptr_t)&g % 32), (int)((uintptr_t)loc % 128), (int)((uintptr_t)&l2 % 32), (int)((uintptr_t)&tail % 32), (int)((uintptr_t)ad % 8)); printf("%x %d %d %d\n", *p, raw[1], placed, code()); return 0; }

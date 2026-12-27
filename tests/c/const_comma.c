#include <stdio.h>
/* A comma expression whose operands are constant is folded, as GCC and Clang do. */
#define CHECK(c) ((void)sizeof(struct { int d; _Static_assert(c, #c); }), 0)
#define LEN(a) (sizeof(a) / sizeof((a)[0]) + CHECK(!__builtin_types_compatible_p(__typeof__(a), __typeof__(&(a)[0]))))
static int a[] = {1, 2, 3};
static const unsigned long n = LEN(a);
static char b[LEN(a)][2];
int calls;
int f(void) { return ++calls; }
int main(void) { int x = (f(), 5), y = (3, f()); printf("%lu %d %d %d %d\n", n, (int)sizeof b, x, y, calls); return (1, 0); }

// The x86-64 ABI: a function returning a structure in memory gets its address as a hidden first argument and returns
// that address in %rax. Declaring it that way here reads both.
#include <stdio.h>
struct big { long a[4]; };
extern struct big *make_raw(struct big *, long) __asm__("make");
int main(void) {
    struct big b;
    struct big *r = make_raw(&b, 5);
    printf("%d %ld %ld\n", r == &b, b.a[0], b.a[3]);
    return 0;
}

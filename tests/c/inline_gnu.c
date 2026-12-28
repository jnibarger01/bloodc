/* gnu_inline: one declaration that is not `extern inline` makes the definition an external one. */
#include <stdio.h>
#define G __attribute__((gnu_inline))
extern inline G int f(void); inline G int f(void) { return 1; }
inline G int h(void); extern inline G int h(void) { return 3; }
extern inline G int k(void); extern int k(void); inline G int k(void) { return 4; }
int main(void) { printf("%d %d %d\n", f(), h(), k()); return 0; }

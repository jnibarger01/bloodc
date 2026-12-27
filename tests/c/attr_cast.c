/* Attributes in the type names of casts, sizeof and compound literals. */
#include <stdio.h>
#define COLD __attribute__((cold))
static long add(long a, long b) { return a + b; }
static long pick(const void *t, int i) { return ((long (*const COLD *)(long, long))t)[i](i, 40); }
int main(void) {
  long (*const table[])(long, long) = {add, add};
  long (*f)(long, long) = (COLD long (*)(long, long))(void *)table[0];
  printf("%ld %ld %ld\n", f(1, 2), pick(table, 1), (*(long (COLD **)(long, long))&f)(5, 6));
  printf("%d %d\n", (int)sizeof(int (COLD *)(void)), (int)sizeof(struct { char c; COLD int (*p)(void); }));
  return (*(long (*COLD[1])(long, long)){add})(3, -3);
}

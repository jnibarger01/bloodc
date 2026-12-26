#include <stdio.h>
#include "abi_gcc.h"
int main(void) {
  struct tdef a = {40, 2}; struct tdef1 b = {3, 50}; struct tdef2 c = {4, 5, 60};
  printf("%d %d %ld\n", t_tdef(3, a, 4).a, t_tdef1(3, b, 4).b, t_tdef2(3, c, 4).c);
  printf("%ld\n", t_va(4, a, b, c, 1, a, b, c, 2, a, b, c, 3, a, b, c, 4));
  return 0;
}

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
/* Byte stores and loop bounds. */
int main(void) {
  int n = 60000000, c = 0; char *s = malloc(n + 1);
  for (int r = 0; r < 2; r++) {
    memset(s, 1, n + 1);
    for (long i = 2; i * i <= n; i++) if (s[i]) for (long j = i * i; j <= n; j += i) s[j] = 0;
    for (int i = 2; i <= n; i++) c += s[i];
  }
  printf("%d\n", c); free(s);
  return 0;
}

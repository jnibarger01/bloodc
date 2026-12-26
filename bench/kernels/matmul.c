#include <stdio.h>
/* Vectorizable loops over 2-D arrays. */
#define N 700
static double a[N][N], b[N][N], c[N][N];
int main(void) {
  for (int i = 0; i < N; i++) for (int j = 0; j < N; j++) { a[i][j] = i + j; b[i][j] = i - j; }
  for (int r = 0; r < 6; r++) for (int i = 0; i < N; i++) for (int k = 0; k < N; k++) { double t = a[i][k]; for (int j = 0; j < N; j++) c[i][j] += t * b[k][j]; }
  printf("%g\n", c[17][31]);
  return 0;
}

#include <math.h>
#include <stdio.h>
/* Floating point over an array of structs. */
struct B { double p[3], v[3], m; };
static struct B b[5] = {{{0, 0, 0}, {0, 0, 0}, 39.5}, {{4.84, -1.16, -.1}, {.6, 2.8, -.02}, .037}, {{8.34, 4.12, -.4}, {-1.01, 1.8, .008}, .011}, {{12.9, -15.1, -.22}, {1.08, .86, -.01}, .0017}, {{15.4, -25.9, .18}, {.98, .59, -.03}, .002}};
int main(void) {
  for (int s = 0; s < 4000000; s++) {
    for (int i = 0; i < 5; i++)
      for (int j = i + 1; j < 5; j++) {
        double d[3], q = 0;
        for (int k = 0; k < 3; k++) { d[k] = b[i].p[k] - b[j].p[k]; q += d[k] * d[k]; }
        double g = .001 / (q * sqrt(q));
        for (int k = 0; k < 3; k++) { b[i].v[k] -= d[k] * b[j].m * g; b[j].v[k] += d[k] * b[i].m * g; }
      }
    for (int i = 0; i < 5; i++) for (int k = 0; k < 3; k++) b[i].p[k] += .001 * b[i].v[k];
  }
  printf("%.6f\n", b[0].p[0]);
  return 0;
}

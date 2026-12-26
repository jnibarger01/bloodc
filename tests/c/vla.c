#include <stdio.h>
#include <string.h>
#include <stddef.h>
typedef float opaque_vec __attribute__((__vector_size__(16))); struct regs { opaque_vec v[2]; int k; };
static int trace(int n, int a[n][n]) { int s = 0; for (int i = 0; i < n; i++) s += a[i][i]; return s; }
static size_t row(int n, int m, int a[][m + 1]) { return sizeof a[0] + (size_t)n; } static int proto(int n, int m, int a[n][*]); static int proto(int n, int m, int a[n][m]) { return a[1][m - 1]; }
static int calls; static int side(void) { return ++calls; }
int main(void) { for (int n = 1; n < 4; n++) { int a[n][n]; for (int i = 0; i < n; i++) for (int j = 0; j < n; j++) a[i][j] = i * n + j; printf("%d %zu %zu\n", trace(n, a), sizeof a, sizeof a[0]); }
  int n = 5, m = 3; char s[n * 2 + 1]; strcpy(s, "abcdefghij"); n = 99; printf("%s %zu\n", s, sizeof s); double g[2][m]; g[1][2] = 1.5; double (*p)[m] = g; p++; printf("%g %td %zu\n", (*p)[2], &g[1] - g, sizeof(int[m][4]));
  int h[2][3] = {{1, 2, 3}, {4, 5, 6}}; printf("%zu %d\n", row(2, m, (int (*)[m + 1])0 ? 0 : (void *)h), proto(2, 3, h)); int q[side()]; printf("%zu %zu %d\n", sizeof q, sizeof q, calls); typedef int T[m]; m = 50; T t; t[2] = 4; printf("%zu %d\n", sizeof(T), t[2]);
  long sum = 0; for (int i = 0; i < 200000; i++) { int big[1000 + i % 3]; big[i % 1000] = i; if (i % 5 == 0) continue; if (i == 199999) break; sum += big[i % 1000]; } printf("%ld\n", sum); int k = 0; while (k < 100000) { char w[4096 + k]; w[k] = 1; k += w[k]; if (k > 3000) k += 50; } printf("%d %zu\n", k, sizeof(struct regs));
  return 0; }

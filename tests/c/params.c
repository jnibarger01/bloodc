#include <stdio.h>
/* Array parameters: qualifiers, static, [*], and bounds naming earlier parameters. */
void a(int x[const 5]); void a(int x[static const 5]); void b(int n, int x[*]); void b(int n, int x[const *]); void a(int *const x) { x[0]++; }
void b(int n, int x[n]) { x[n - 1] = n; }
static int sum(int n, int m, int g[static 2][3]) { int s = 0; for (int i = 0; i < n; i++) for (int j = 0; j < m; j++) s += g[i][j]; return s; }
static int vol(int x[volatile 2]) { x++; return *x; }
#define ATTR __attribute__((__noinline__))
static ATTR int plain(void) { return 7; } static int (ATTR *fp)(void) = plain; static int (*ATTR(*fpp))(void) = &fp;
int main(void) { int q[3] = {1, 2, 3}, g[2][3] = {{1, 2, 3}, {4, 5, 6}}; void *p = (void *)plain;
  a(q); b(3, q); printf("%d %d %d\n", q[0], q[2], sum(2, 3, g)); printf("%d %d %d %d\n", vol(q), fp(), (*fpp)(), ((int (ATTR *)(void))p)() + ((ATTR int (*)(void))p)()); return 0; }

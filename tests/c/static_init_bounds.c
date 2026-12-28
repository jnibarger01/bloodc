#include <stdio.h>
// Zero-valued static data costs nothing, so it is not held to the static data budget.
static char zeros[(1 << 28) + 8] = {0};
static char empty[(1 << 28) + 8] = "";
static int table[] = {[0 ... 99] = 3, [200] = 4};
static int grid[2][2] = {[1][1] = 7, [0][1] = 5};
struct S { int a[2]; int z; };
static struct S s = {.a[1] = 9, .z = 2};
struct F { int n; char d[]; };
static struct F f = {2, {[0] = 'a', [3] = 'b'}};
int main(void) {
    int local[2][2] = {[1][1] = 6};
    int ranged[8] = {[1 ... 6] = 4};
    printf("%d %d %zu %zu\n", zeros[sizeof zeros - 1], empty[100], sizeof zeros, sizeof empty);
    printf("%d %d %d %zu\n", table[99], table[200], table[150], sizeof table);
    printf("%d %d %d\n", grid[1][1], grid[0][1], grid[0][0]);
    printf("%d %d %d %c %c\n", s.a[1], s.z, f.n, f.d[0], f.d[3]);
    printf("%d %d %d\n", local[1][1], ranged[6], ranged[7]);
    return 0;
}

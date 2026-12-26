#include <stdarg.h>
/* Cases found by tests/fuzz_layout.py. */
struct __attribute__((aligned(16))) half { char c; int i; };      /* the second eightbyte is padding */
struct __attribute__((aligned(16))) fhalf { float f; };
struct ldi { long double x; int y; };                             /* 16-aligned on the stack */
struct sub { struct __attribute__((aligned(2))) { char a, b; } s; };
struct __attribute__((packed)) odd { char c; struct sub m; };     /* a misaligned struct field: memory */
struct __attribute__((packed)) nine { char c; long l; };
struct half t_half(int k, struct half x, int z);
struct fhalf t_fhalf(double k, struct fhalf x, double z);
int t_ldi(long a, long b, long c, long d, long e, long f, long g, struct ldi x, struct half y, int z);
struct odd t_odd(int k, struct odd x, int z);
struct nine t_nine(int k, struct nine x, int z);
long t_i128(long a, long b, long c, long d, long e, __int128 x, struct half y, int z);
long t_va(int n, ...);

typedef struct { long a, b; } S1; typedef struct { double x, y; } S2; typedef struct { double d; int i; } S3; typedef struct { long v[5]; } S4; typedef struct { char c[3]; } S5; typedef struct { float x, y, z; } S6;
S1 f1(S1, int); S2 f2(S2); S3 f3(S3); S4 f4(S4, int); S5 f5(S5); S6 f6(S6); long mix(int, S3, double, S1, S4, S3, S1, S1, char, short, float); signed char nc(signed char, unsigned short); double cb(double (*)(S2, int), int);
typedef struct {} S0; int f0(int, S0, int, S0); S0 r0(int); typedef struct { S0 e; int x; } S7; S7 f7(S7, S0, long);
long vs(int n, ...); double vmix(int, ...);
/* A long double and nothing else travels in memory as an argument and comes back in st0. */
typedef struct { long double l; } X1; typedef struct { X1 in[1]; } X2; typedef union { long double l; long double m; } X3;
/* A union with a long double and integers: two integer registers, or memory when the second half is not covered. */
typedef union { long double l; long w[2]; } X4; typedef union { long double l; char c; } X5; typedef union { long double l; double d; } X6;
/* A flexible array member sends the whole structure to memory. */
struct flex { int x; double z[]; }; struct flexc { long n; char c[]; };
X1 x1(X1, int); X2 x2(X2); X3 x3(int, X3); X4 x4(X4, int); X5 x5(X5); X6 x6(X6); X1 x1p(X1 (*)(X1, int), X1);
/* With x87 the merge depends on member order: a long double first and then a double is memory, the other way round
   is two integer registers. Each nested union is merged on its own first. */
typedef union { long double l; double d; long w[2]; } X7; typedef union { long double l; double d[2]; long w[2]; } X8;
typedef union { union { long double l; double d; } in; long w[2]; } X9; typedef union { long w[2]; double d; long double l; } X10;
typedef union { long w[2]; union { double d; long double l; } in; } X11;
X7 x7(X7, long); X8 x8(X8, long); X9 x9(X9, long); X10 x10(X10, long); X11 x11(X11, long);
struct flex fl(struct flex, int); struct flexc flc(struct flexc, struct flexc); X1 x1v(int, ...);

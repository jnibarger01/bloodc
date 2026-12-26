typedef struct { long a, b; } S1; typedef struct { double x, y; } S2; typedef struct { double d; int i; } S3; typedef struct { long v[5]; } S4; typedef struct { char c[3]; } S5; typedef struct { float x, y, z; } S6;
S1 f1(S1, int); S2 f2(S2); S3 f3(S3); S4 f4(S4, int); S5 f5(S5); S6 f6(S6); long mix(int, S3, double, S1, S4, S3, S1, S1, char, short, float); signed char nc(signed char, unsigned short); double cb(double (*)(S2, int), int);
typedef struct {} S0; int f0(int, S0, int, S0); S0 r0(int); typedef struct { S0 e; int x; } S7; S7 f7(S7, S0, long);
long vs(int n, ...); double vmix(int, ...);

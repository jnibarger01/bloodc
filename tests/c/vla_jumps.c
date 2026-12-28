/* Jumps around variable-length arrays: into a block before one is declared, out of its scope, and back.
   Each loop would run out of stack if the arrays it leaves were not released. */
#include <stdio.h>
#include <string.h>
volatile int three = 3;
struct pair { long a, b; };
static int into(int n) { goto L; { L: ; int A[n]; A[n - 1] = 4; return A[n - 1] + (int)sizeof A; } }
static void into2(int n) { goto L; { L: ; typedef int T[n]; T A; A[0] = 1; printf("%d ", A[0]); } puts("after"); }
static void into_loop(int n) { int i = 5; goto L; for (i = 0; i < 9; i++) { L: ; char A[n]; memset(A, i, n); printf("%d ", A[n - 1]); } puts("after"); }
static void by_case(int n) { switch (n) { case 3: ; int A[n]; A[2] = 7; printf("%d ", A[2]); } puts("after"); }
static void only_type(int n) { goto L; { L: ; typedef int A[n]; int (*p)[n] = 0; printf("%d ", p == (A *)0); } puts("after"); }
static long back(int n) { long s = 0; int i = 0; again: ; char A[n * 1000]; A[i % n] = 1; s += A[i % n]; if (++i < 50000) goto again; return s; }
static long out(int n) { long s = 0; int i = 0; again: if (i < 50000) { i++; { char A[n * 1000]; { char B[n * 500]; B[1] = A[2] = 1; s += B[1] + A[2]; goto again; } } } return s; }
static long steps(int n) { long s = 0; for (int i = 0; i < 50000; i++) { if (i % 2) continue; char A[n * 1000]; A[1] = 1; if (i % 3) continue; { char B[n * 10]; B[0] = 1; if (i > 49990) break; s += A[1] + B[0]; } } return s; }
static long in_switch(int n) { long s = 0; int i = 0; while (i < 50000) { switch (i++ % 3) { case 0: { char A[n * 1000]; A[5] = 2; s += A[5]; break; } case 1: { char A[n * 900]; A[5] = 3; s += A[5]; continue; } default: s++; } s++; } return s; }
static long in_for(int n) { long s = 0; for (int k = 0; k < 50000; k++) for (char A[n * 1000], *p = A; p < A + 2; p++) { *p = 1; s += *p; if (k % 5 == 0) break; } return s; }
static long value(int n) { long s = 0; for (int i = 0; i < 50000; i++) { s += ({ char A[n * 1000]; A[3] = 3; A[3]; }); struct pair p = ({ struct pair A[n * 60]; A[n] = (struct pair){i, 1}; A[n]; }); char C[n * 100]; memset(C, 9, n * 100); s += p.a % 2 + p.b; } return s; }
static long doing(int n) { long s = 0; int i = 0; do { char A[n * 1000]; A[0] = 1; if (i % 7 == 0) continue; s += A[0]; } while (++i < 50000); return s; }
int main(void) {
  int n = three;
  printf("%d\n", into(n)); into2(n); into_loop(n); by_case(n); only_type(n);
  printf("%ld %ld %ld %ld %ld %ld %ld\n", back(n), out(n), steps(n), in_switch(n), in_for(n), value(n), doing(n));
  return 0;
}

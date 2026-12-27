/* Compatible redeclarations, which must not be diagnosed. */
int f(); int f(int); int f(int a); extern int g[]; int g[3]; extern int g[];
int h(int *restrict p, const int n); int h(int *p, int n);
typedef unsigned long T; T k(T); unsigned long k(unsigned long);
int m(int a[3], int (*fn)(void)); int m(int *a, int fn(void));
static int s(void); extern int s(void); static int s(void) { return 0; }
enum e { A, B }; unsigned en(enum e); unsigned en(unsigned);
int main(void) { extern int g[3]; return s() + f(1) * 0 + g[0]; }
int f(int x) { return x; }

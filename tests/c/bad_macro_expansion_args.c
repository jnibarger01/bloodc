// expect: macro expansion produces too much text
#define f(x) x x x x x x x x
int f(f(f(f(f(f(f(f(f(f(a))))))))));

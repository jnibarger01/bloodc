#include <stdio.h>
typedef struct { int a; char s[20]; } R; typedef struct { short x; } T1; typedef struct { char c[5]; } T5;
static R mk(int a, const char *s) { R r = {a}; int i = 0; for (; s[i]; i++) r.s[i] = s[i]; return r; }
static R pick(int c, R a, R b) { return c ? a : b; } static T5 t5(T5 a, T1 b) { a.c[4] = (char)b.x; return a; }
static int ft(int x) { int r = 0; switch (x) { case 1: r++; __attribute__((fallthrough)); case 2: r += 10; break; case 3: { __attribute__((unused)) int z = 3; r = z; } } return r; }
static int deep(int n) { int a[8]; for (int i = 0; i < 8; i++) a[i] = n * i; return n ? deep(n - 1) + a[7] : 0; }
int main(void) { R a = mk(1, "one"), b = mk(2, "two"), c; c = pick(0, a, b); printf("%d %s %s\n", c.a, c.s, pick(1, a, b).s); R *p = &a; *p = c; printf("%s %c\n", a.s, mk(3, "xyz").s[2]);
  T5 q = {{1, 2, 3, 4, 5}}; T1 w = {99}; q = t5(q, w); printf("%d %d %d\n", q.c[0], q.c[3], q.c[4]); R arr[2] = {mk(7, "s"), b}; arr[1] = arr[0]; printf("%d %s\n", arr[1].a, arr[1].s); c = (b = a, a); printf("%s %d\n", c.s, deep(50)); printf("%d %d %d\n", ft(1), ft(2), ft(3)); return a.a; }

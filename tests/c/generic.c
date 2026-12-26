#include <stdio.h>
#include <string.h>
#define T(x) _Generic((x), char *: "char*", const char *: "const char*", int: "int", unsigned: "unsigned", long: "long", char: "char", signed char: "schar", float: "float", double: "double", void *: "void*", const void *: "const void*", int (*)(int): "fn", default: "other")
struct S { const int a; int b; char s[4]; }; static int id(int x) { return x; }
int main(void) {
  const char *p = "ab"; char q[3] = "xy"; const struct S s = {1, 2, "abc"}; const int k = 5; volatile int v = 6; short h = 1; char *const r = q; const int arr[2] = {3, 4};
  printf("%s %s %s %s %s %s %s\n", T(p), T(q), T(k), T(v), T(h), T(r), T(s.s)); printf("%s %s %s %s %s %s\n", T(1u), T(1L), T((char)1), T(1.0f), T(id), T(h + h));
  printf("%s %s %s\n", T(0 ? p : (void *)1), T(0 ? q : (void *)1), T(0 ? q : p)); printf("%s %s\n", T(1 ? p : (void *)0), T(&s));
  *r = 'z'; printf("%s %d %d %d\n", strchr(q, 'y'), arr[1], s.a + s.b, k * v); return 0;
}

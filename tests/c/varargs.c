#include <stdarg.h>
#include <stdio.h>
#include <setjmp.h>
static long sum(int n, ...) { va_list ap, aq; long t = 0; va_start(ap, n); va_copy(aq, ap); while (n--) { t += va_arg(ap, int); t += va_arg(ap, long); t += (long)va_arg(ap, double); }
  t = t * 1000 + va_arg(aq, int); va_end(ap); va_end(aq); return t; }
static void fmt(char *b, const char *f, ...) { va_list ap; va_start(ap, f); vsprintf(b, f, ap); va_end(ap); }
static const char *next(va_list *p) { return va_arg(*p, char *); }
static void two(int n, ...) { va_list ap; va_start(ap, n); const char *a = next(&ap); const char *b = next(&ap); printf("%s%s %Lf\n", a, b, va_arg(ap, long double)); va_end(ap); }
static jmp_buf jb; static int depth(volatile int n) { if (n == 0) longjmp(jb, 7); return depth(n - 1); }
int main(void) { char b[100]; printf("%ld\n", sum(4, 1, 2L, 3.5, 4, 5L, 6.5, 7, 8L, 9.5, 10, 11L, 12.5)); fmt(b, "%s-%d-%.2f-%c", "abc", 42, 3.14159, 'x'); puts(b); two(3, "l", "r", 2.5L);
  volatile int seen = 1; int r = setjmp(jb); if (r == 0) { seen = 2; depth(5); } printf("%d %d\n", r, seen); return 0; }

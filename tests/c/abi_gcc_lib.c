#include <stdarg.h>
#include "abi_gcc.h"
struct tdef t_tdef(int k, struct tdef x, int z) { x.a += k * z + x.b; return x; }
struct tdef1 t_tdef1(int k, struct tdef1 x, int z) { x.b += k * z + x.a; return x; }
struct tdef2 t_tdef2(int k, struct tdef2 x, int z) { x.c += k * z + x.a + x.b; return x; }
long t_va(int n, ...) { va_list ap; va_start(ap, n); long r = 0; for (int i = 0; i < n; i++) { r = r * 3 + va_arg(ap, struct tdef).a; r += va_arg(ap, struct tdef1).b + va_arg(ap, struct tdef2).c + va_arg(ap, int); } va_end(ap); return r; }

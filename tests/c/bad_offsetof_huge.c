// expect: offsetof subscript is out of range
struct E { char c[1ull << 34]; };
struct F { int n; struct E d[]; };
unsigned long x = __builtin_offsetof(struct F, d[4294967295]);
int main(void) { return 0; }

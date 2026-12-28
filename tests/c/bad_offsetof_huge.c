// expect: offsetof subscript is out of range
struct E { char c[1024]; };
struct F { int n; struct E d[]; };
unsigned long v = __builtin_offsetof(struct F, d[4294967296].c[0]);
int main(void) { return 0; }

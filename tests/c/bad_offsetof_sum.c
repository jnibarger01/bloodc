// expect: offsetof subscript is out of range
struct E { char c[4294967296ull]; int x; };
struct F { int n; struct E d[]; };
unsigned long v = __builtin_offsetof(struct F, d[4294967292].x);
int main(void) { return 0; }

// expect: offsetof subscript is out of range
struct S { int m[2][3]; int z; };
unsigned long x = __builtin_offsetof(struct S, m[2][0]);
int main(void) { return 0; }

// expect: offsetof subscript is out of range
struct S { int a[2]; int z; };
unsigned long x = __builtin_offsetof(struct S, a[3]);
int main(void) { return 0; }

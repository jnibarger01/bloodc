// expect: offsetof subscript is out of range
struct S { int a[2]; };
unsigned long x = __builtin_offsetof(struct S, a[2]);
int main(void) { return 0; }

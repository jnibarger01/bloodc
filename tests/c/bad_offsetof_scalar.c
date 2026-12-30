// expect: offsetof subscript applies only to an array
struct S { int a[1]; };
unsigned long x = __builtin_offsetof(struct S, a[0][0]);
int main(void) { return 0; }

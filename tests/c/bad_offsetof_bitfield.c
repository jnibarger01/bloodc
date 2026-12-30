// expect: cannot compute offset of a bit-field
struct S { int a : 3; int b; };
unsigned long x = __builtin_offsetof(struct S, a);
int main(void) { return 0; }

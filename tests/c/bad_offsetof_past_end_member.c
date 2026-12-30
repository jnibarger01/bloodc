// expect: offsetof subscript is out of range
struct T { int x; };
struct S { struct T r[2]; int z; };
unsigned long x = __builtin_offsetof(struct S, r[2].x);
int main(void) { return 0; }

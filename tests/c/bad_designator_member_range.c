// expect: designator is past the end of the array
struct S { int a[2]; int z; } s = {.a[2] = 1};
int main(void) { return 0; }

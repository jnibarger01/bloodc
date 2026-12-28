// expect: array designator applies only to an array
struct S { int x; } s = {.x[5] = 1};
int main(void) { return 0; }

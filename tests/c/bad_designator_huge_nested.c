// expect: array is too large
struct S { int n; long d[]; } s = {.d[1ull << 62] = 1};
int main(void) { return 0; }

// expect: static data is too large
struct S { int x; char d[]; } s = {1, {[1ull << 31] = 1}};
int main(void) { return 0; }

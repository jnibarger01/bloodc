// expect: array is too large
struct S { char pad[1ull << 40]; int m; };
struct T { struct S arr[1ull << 24]; };
int main(void) { return 0; }

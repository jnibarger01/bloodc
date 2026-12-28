// expect: struct is too large
struct Q { char a[1ull << 55]; char b[1ull << 55]; char c[1ull << 55]; };
int main(void) { return 0; }

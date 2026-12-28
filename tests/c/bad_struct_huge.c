// expect: struct is too large
struct Q { char a[1ull << 31]; char b[1ull << 31]; char c[1ull << 31]; };
int main(void) { return 0; }

// expect: static data is too large
char a[1 << 27] = {1}, b[(1 << 27) + 1] = {1};
int main(void) { return 0; }

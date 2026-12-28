// expect: initializer is too large
int a[] = {[0 ... 1 << 27] = 1};
int main(void) { return 0; }

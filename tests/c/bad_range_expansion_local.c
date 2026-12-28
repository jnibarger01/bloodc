// expect: initializer is too large
void f(void) { int a[1 << 21] = {[0 ... (1 << 21) - 1] = 1}; }
int main(void) { return 0; }

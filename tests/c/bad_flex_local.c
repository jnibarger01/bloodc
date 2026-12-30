// expect: a flexible array member can only be initialized in static storage
struct S { int n; char d[]; };
void f(void) { struct S s = {1, {[100] = 1}}; }
int main(void) { return 0; }

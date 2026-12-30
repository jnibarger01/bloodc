// expect: a flexible array member can only be initialized in static storage
struct S { int n; int d[]; };
int f(void) { return ((struct S){1, {2, 3}}).n; }
int main(void) { return 0; }

// expect: jumps into the scope of a variable-length array
int f(int n) { goto in; { int a[n]; in: a[0] = 1; return a[0]; } }

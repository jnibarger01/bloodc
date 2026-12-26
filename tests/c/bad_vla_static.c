// expect: variable-length array cannot have static storage
int f(int n){static int a[n];return a[0];}

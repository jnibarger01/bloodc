// expect: a case label is in the scope of a variably modified name
int f(int n) { switch (n) { int a[n]; case 1: a[0] = 1; return a[0]; } return 0; }

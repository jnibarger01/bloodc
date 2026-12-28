// expect: a case label is in the scope of a variably modified name
void f(int n) { switch (n) { int *(*p)[n]; case 1: ; } }

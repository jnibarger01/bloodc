// expect: jumps into the scope of a variably modified name
void f(int n) { goto L; int (*p)[n]; L: ; }

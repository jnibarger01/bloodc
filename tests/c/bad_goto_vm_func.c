// expect: jumps into the scope of a variably modified name
void f(int n) { typedef int A[n]; goto L; typedef A *F(void); L: ; }

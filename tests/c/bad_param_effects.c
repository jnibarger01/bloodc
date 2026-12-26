// expect: side effects in a parameter's array bound
int f(int n,int a[n++]){return a[0];}

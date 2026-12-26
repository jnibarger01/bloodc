// expect: attribute 'cleanup' is not supported
void g(int*);void f(void){__attribute__((cleanup(g))) int x=1;}

// expect: a thread-local variable needs static storage
int f(void){_Thread_local int x=0;return x;}

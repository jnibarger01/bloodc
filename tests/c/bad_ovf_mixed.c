// expect: overflow builtin with mixed operand types
int f(int a,long b,int*r){return __builtin_add_overflow(a,b,r);}

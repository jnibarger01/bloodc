// expect: no matching type in _Generic
int f(void){return _Generic(1.0,int:2);}

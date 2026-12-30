// expect: duplicate default association
int main(void){return _Generic(0, default: 1, default: 2);}

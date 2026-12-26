// expect: asm goto is not supported
void f(void){__asm__ goto("jmp %l0"::::out);out:;}

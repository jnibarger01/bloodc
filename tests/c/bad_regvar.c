// expect: variables bound to a register are not supported
int f(void){register int r __asm__("r13");return r;}

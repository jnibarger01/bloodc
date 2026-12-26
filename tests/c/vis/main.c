#include <stdio.h>
/* Every name the library kept to itself, and every one it left replaceable, is defined here too. */
int by_flag(void) { return 90; }
int shown(void) { return 9; }
int hidden(void) { return 90; }
int prot(void) { return 90; }
int pushed(void) { return 9; }
int nested(void) { return 90; }
int later(void) { return 9; }
int var = 90;
int from_main(void) { return 500000000; }
int total(void);
int main(void) { printf("%d\n", total()); return 0; }

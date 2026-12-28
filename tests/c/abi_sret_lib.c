#include <stdio.h>
struct big { long a[4]; };
// puts leaves its own value in %rax, so the function has to put the result address back.
struct big make(long x) { struct big b = {{x, x + 1, x + 2, x + 3}}; puts("made"); return b; }

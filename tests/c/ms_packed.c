/* `ms_struct` bit-fields with `packed` and `#pragma pack`. GCC 13 differs here; Clang 18, Clang 23 and GCC 16 agree. */
#include <stdio.h>
#define P(d, n) { struct d; printf("%-70s %d %d\n", #d, (int)sizeof(struct n), (int)_Alignof(struct n)); }
int main(void) {
#pragma pack(1)
P(a { char c; __attribute__((aligned(4))) int x; }, a)
P(__attribute__((ms_struct)) b { char c; int x : 5; }, b)
P(__attribute__((ms_struct)) c { char c; int x : 5; long : 0; char d; }, c)
P(__attribute__((ms_struct)) c2 { int x : 5; long : 0; char d; }, c2)
#pragma pack(4)
P(__attribute__((ms_struct)) d { char c; long x : 5; long : 0; char d; }, d)
P(__attribute__((ms_struct)) e { char c; long x : 5; }, e)
P(__attribute__((ms_struct)) f { short c; int x : 5 __attribute__((packed)); }, f)
#pragma pack()
P(__attribute__((ms_struct, packed)) g { char c; int x : 5; }, g)
P(__attribute__((ms_struct)) h { char c; int x : 5 __attribute__((packed)); }, h)
P(__attribute__((ms_struct, packed)) i { char c; int x : 5; int y : 20; short z : 3; }, i)
return 0; }

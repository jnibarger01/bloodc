/* `ms_struct` bit-fields under `#pragma pack`. tests/fuzz_ms.py covers the rest. */
#include <stdio.h>
#define P(d, n) { struct d; printf("%-70s %d %d\n", #d, (int)sizeof(struct n), (int)_Alignof(struct n)); }
int main(void) {
#pragma pack(1)
P(a { char c; __attribute__((aligned(4))) int x; }, a)
P(__attribute__((ms_struct)) b { char c; int x : 5; }, b)
#pragma pack(4)
P(__attribute__((ms_struct)) e { char c; long x : 5; }, e)
P(__attribute__((ms_struct)) f { short c; int x : 5 __attribute__((packed)); }, f)
return 0; }

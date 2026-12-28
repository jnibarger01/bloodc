#include <stddef.h>
#include <stdio.h>
struct In { int pad; struct { char c; short s[3]; } r[2]; };
union U { char c; struct { int a; int b[4]; } m[2]; };
struct S { char x; struct In in[3]; union U u; int tail[5]; };
struct Fam { int n; double d[]; };
struct Fam8 { int n; char d[]; };
int main(void) {
    printf("%zu\n", offsetof(struct S, in[2].r[1].s[2]));
    printf("%zu\n", offsetof(struct S, u.m[1].b[3]));
    printf("%zu\n", offsetof(struct S, in[0].r[0].c));
    printf("%zu\n", offsetof(struct S, tail[4]));
    printf("%zu\n", offsetof(struct Fam, d[0]));
    printf("%zu\n", offsetof(struct Fam, d[3]));
    printf("%zu\n", offsetof(struct Fam8, d[4294967295]));
    return 0;
}

#include <stddef.h>
#include <stdio.h>
struct In { int pad; struct { char c; short s[3]; } r[2]; };
union U { char c; struct { int a; int b[4]; } m[2]; };
struct S { char x; struct In in[3]; union U u; int tail[5]; };
struct Fam { int n; double d[]; };
struct Fam8 { int n; char d[]; };
struct Ends { int m[2][3]; struct { short x; char c[5]; } r[2]; union { int i; char b[8]; } u; int z; };
struct Hack { int n; char d[1]; };
struct Anon { int n; struct { int k; char d[2]; }; };
union Tail { int i; char d[1]; };
int main(void) {
    printf("%zu\n", offsetof(struct S, in[2].r[1].s[2]));
    printf("%zu\n", offsetof(struct S, u.m[1].b[3]));
    printf("%zu\n", offsetof(struct S, in[0].r[0].c));
    printf("%zu\n", offsetof(struct S, tail[4]));
    printf("%zu\n", offsetof(struct Fam, d[0]));
    printf("%zu\n", offsetof(struct Fam, d[3]));
    printf("%zu\n", offsetof(struct Fam8, d[4294967295]));
    // One past the end, as the last step.
    printf("%zu\n", offsetof(struct S, tail[5]));
    printf("%zu\n", offsetof(struct Ends, m[2]));
    printf("%zu\n", offsetof(struct Ends, m[1][3]));
    printf("%zu\n", offsetof(struct Ends, r[2]));
    printf("%zu\n", offsetof(struct Ends, r[1].c[5]));
    printf("%zu\n", offsetof(struct Ends, u.b[8]));
    // An array that ends the object is used as a flexible one (GCC and Clang extension).
    printf("%zu\n", offsetof(struct Hack, d[16]));
    printf("%zu\n", offsetof(struct Anon, d[16]));
    printf("%zu\n", offsetof(union Tail, d[7]));
    return 0;
}
